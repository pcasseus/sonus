// CHART-ADMIN PHASE 3 (owner-authorised 2026-12-10): the integrated local
// schema path, v51 Expression baseline -> v52 Stage 2 -> v53 correction
// effects and arrival metadata, on a real release database (the SN-42 v31
// fixture run through the real migrations). Proved here:
// - 50 -> 51 -> 52 -> 53 one version per open, and 51 -> 53 and 50 -> 53 in
//   one open: every pre-existing row identical, new tables empty, the
//   result identical to a fresh install;
// - a fresh install at 53;
// - a failure inside the 53 step rolls back the 52 step of the same open
//   (one upgrade transaction), and the next open completes;
// - older backups (as builds 50, 51 and 52 wrote them) restore into 53;
//   no older build can restore a 53 backup.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/sonus100_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_data_payload.dart';
import 'package:sonus_next/features/recovery/application/models/backup_manifest.dart';
import 'package:sonus_next/features/recovery/application/services/backup_archive_verifier.dart';
import 'package:sonus_next/features/recovery/application/services/backup_archive_writer.dart';
import 'package:sonus_next/features/recovery/application/services/backup_integrity_codec.dart';
import 'package:sonus_next/features/recovery/application/services/restore_preflight_service.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';

import '../../support/recovery_fixtures.dart';

final _v31Fixture = File(
  path.join('test', 'fixtures', 'recovery', 'sonus_v31.db'),
);

/// The tables each step adds.
const _added = {
  51: [DatabaseTables.typographyAssets, DatabaseTables.entityTitleStyles],
  52: [DatabaseTables.momentRuleStarts, DatabaseTables.momentStoryWordings],
  53: [
    DatabaseTables.chartCorrectionEffects,
    DatabaseTables.chartCorrectionEffectMarks,
    DatabaseTables.chartAuditStandings,
  ],
  54: [
    DatabaseTables.livingPlaylists,
    DatabaseTables.playlistExclusions,
    DatabaseTables.playlistPresentations,
    DatabaseTables.chartForecastSnapshots,
    DatabaseTables.chartForecastEntries,
    DatabaseTables.editorialPosts,
  ],
  55: [DatabaseTables.audioAnalysis],
  56: [DatabaseTables.audioEdits, DatabaseTables.songMarks],
  57: [DatabaseTables.autoLyricsStatus],
  58: [DatabaseTables.playbackSessionEndings],
};
final _allAdded = [for (final tables in _added.values) ...tables];

const _correction = {
  'id': 'c1',
  'song_id': 'song-x',
  'kind': 'adjust',
  'count_delta': -2,
  'play_count': 0,
  'previous_total': 10,
  'resulting_total': 8,
  'song_title': 'Song X',
  'artist_name': 'Artist X',
  'created_at_utc': '2026-12-01T12:00:00.000Z',
};

Future<int> _userVersion(DatabaseExecutor db) async =>
    (await db.rawQuery('PRAGMA user_version')).single['user_version']! as int;

Object? _portable(Object? value) =>
    value is Uint8List ? base64Encode(value) : value;

/// Every table's row count and checksum; chart_corrections without the v53
/// arrival column (checked separately: null on every existing row).
Future<Map<String, (int, String)>> _checksums(DatabaseExecutor db) async {
  final out = <String, (int, String)>{};
  for (final table in await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%' ORDER BY name",
  )) {
    final name = table['name']! as String;
    if (_allAdded.contains(name)) continue;
    final rows = [
      for (final row in await db.query('"$name"'))
        jsonEncode({
          for (final key in row.keys.toList()..sort())
            if (!(name == DatabaseTables.chartCorrections &&
                key == 'received_at_utc'))
              key: _portable(row[key]),
        }),
    ]..sort();
    out[name] = (
      rows.length,
      sha256.convert(utf8.encode(rows.join('\n'))).toString(),
    );
  }
  return out;
}

/// The schema of everything 51 to 53 added (and the arrival column).
Future<List<String>> _addedSchema(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    "SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL AND "
    "tbl_name IN (${List.filled(_allAdded.length, '?').join(', ')}) "
    'ORDER BY name',
    _allAdded,
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
  for (final column in await db.rawQuery(
    'PRAGMA table_info(${DatabaseTables.chartCorrections})',
  ))
    if (column['name'] == 'received_at_utc')
      'column received_at_utc ${column['type']}',
];

void main() {
  sqfliteFfiInit();

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_phase3_path_');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<Database> openAt(String file, int version) =>
      databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: version,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onUpgrade: (db, oldVersion, newVersion) => DatabaseMigrations.migrate(
            db,
            oldVersion: oldVersion,
            newVersion: newVersion,
          ),
        ),
      );

  /// The real v31 release database, migrated to [version] (never past it),
  /// with one chart correction recorded at 50.
  Future<String> realisticAt(int version, {String name = 'db'}) async {
    final file = path.join(root.path, '$name.db');
    await _v31Fixture.copy(file);
    final at50 = await openAt(file, 50);
    try {
      await at50.insert(DatabaseTables.chartCorrections, _correction);
    } finally {
      await at50.close();
    }
    if (version > 50) {
      final db = await openAt(file, version);
      try {
        expect(await _userVersion(db), version);
      } finally {
        await db.close();
      }
    }
    return file;
  }

  Future<List<String>> freshAddedSchema() async {
    final fresh = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(root.path, 'fresh.db'),
    );
    try {
      return await _addedSchema(await fresh.database);
    } finally {
      await fresh.close();
    }
  }

  Future<void> expectUpgradedTo53(
    String file,
    Map<String, (int, String)> before,
  ) async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: file,
    );
    try {
      final db = await app.database;
      expect(AppDatabase.databaseVersion, 58);
      expect(await _userVersion(db), 58);
      expect(await _checksums(db), before);
      for (final table in _allAdded) {
        expect(await db.query(table), isEmpty, reason: table);
      }
      final ledger = await db.query(DatabaseTables.chartCorrections);
      expect(ledger, hasLength(1));
      expect(ledger.single['received_at_utc'], isNull);
      expect(await _addedSchema(db), await freshAddedSchema());
    } finally {
      await app.close();
    }
  }

  test('50 -> 51 -> 52 -> 53, one version per open', () async {
    final file = await realisticAt(50);
    final db50 = await openAt(file, 50);
    final before = await _checksums(db50);
    expect(before[DatabaseTables.songs]!.$1, greaterThan(0));
    await db50.close();
    for (final version in [51, 52]) {
      final db = await openAt(file, version);
      try {
        expect(await _userVersion(db), version);
        for (final MapEntry(key: added, value: tables) in _added.entries) {
          for (final table in tables) {
            final exists = (await db.rawQuery(
              "SELECT 1 FROM sqlite_master WHERE name = ?",
              [table],
            )).isNotEmpty;
            expect(exists, added <= version, reason: '$table at $version');
          }
        }
        expect(await _checksums(db), before);
      } finally {
        await db.close();
      }
    }
    await expectUpgradedTo53(file, before);
  });

  for (final from in [50, 51, 52]) {
    test('$from -> 53 in one open', () async {
      final file = await realisticAt(from, name: 'from$from');
      final db = await openAt(file, from);
      final before = await _checksums(db);
      await db.close();
      await expectUpgradedTo53(file, before);
    });
  }

  test(
    'a fresh install is version 53 with every table present and empty',
    () async {
      final app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: path.join(root.path, 'new.db'),
      );
      try {
        final db = await app.database;
        expect(await _userVersion(db), 58);
        for (final table in _allAdded) {
          expect(await db.query(table), isEmpty, reason: table);
        }
      } finally {
        await app.close();
      }
    },
  );

  test('a failure in step 53 rolls back step 52 of the same open; the next '
      'open completes', () async {
    final file = await realisticAt(51, name: 'broken');
    // Make step 53 fail after step 52 ran: its arrival column cannot be
    // added to a view.
    final db51 = await openAt(file, 51);
    final before = await _checksums(db51);
    await db51.execute('DROP TABLE ${DatabaseTables.chartCorrectionPlays}');
    await db51.execute(
      'ALTER TABLE ${DatabaseTables.chartCorrections} '
      'RENAME TO saved_corrections',
    );
    await db51.execute(
      'CREATE VIEW ${DatabaseTables.chartCorrections} AS '
      'SELECT * FROM saved_corrections',
    );
    await db51.close();

    final failing = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: file,
    );
    await expectLater(failing.database, throwsA(anything));
    await failing.close();

    final after = await databaseFactoryFfi.openDatabase(file);
    try {
      expect(await _userVersion(after), 51, reason: 'nothing committed');
      for (final table in [..._added[52]!, ..._added[53]!]) {
        expect(
          await after.rawQuery("SELECT 1 FROM sqlite_master WHERE name = ?", [
            table,
          ]),
          isEmpty,
          reason: '$table rolled back',
        );
      }
      // Repair what the test broke, exactly as it was.
      await after.execute('DROP VIEW ${DatabaseTables.chartCorrections}');
      await after.execute(
        'ALTER TABLE saved_corrections RENAME TO '
        '${DatabaseTables.chartCorrections}',
      );
      await Sonus100Schema.create(after);
    } finally {
      await after.close();
    }
    await expectUpgradedTo53(file, before);
  });

  group('backups across versions', () {
    late AppDatabase target;

    setUp(() async {
      target = fileAppDatabase(root, 'target.db');
      await target.database;
    });

    tearDown(() => target.close());

    /// A version 53 backup with a correction, one effect, its mark and its
    /// standing.
    Future<VerifiedBackupContents> current() => verifiedFixtureContents(
      directory: root,
      seed: (db) async {
        await seedConnectedLibrary(db, key: 'a');
        await db.insert(DatabaseTables.chartCorrections, {
          ..._correction,
          'received_at_utc': '2026-12-01T12:05:00.000Z',
        });
        await db.insert(DatabaseTables.chartCorrectionEffects, {
          'id': 'c1|k:key-1',
          'cause_id': 'c1',
          'kind': 'recognised',
          'achievement_key': 'key-1',
          'cause_kind': 'adjust',
          'cause_created_at_utc': '2026-12-01T12:00:00.000Z',
          'cause_received_at_utc': '2026-12-01T12:05:00.000Z',
          'recorded_at_utc': '2026-12-01T12:06:00.000Z',
          'corrected_json': '{"key":"key-1"}',
        });
        await db.insert(DatabaseTables.chartCorrectionEffectMarks, {
          'entry_id': 'c1',
          'processed_at_utc': '2026-12-01T12:06:00.000Z',
        });
        await db.insert(DatabaseTables.chartAuditStandings, {
          'correction_id': 'c1',
          'rank_before': 3,
          'rank_after': 9,
          'recorded_at_utc': '2026-12-01T12:00:00.000Z',
        });
      },
    );

    /// [contents] as a build of [version] wrote it: without the tables
    /// added after it, and without the arrival column before 53; written
    /// to a real archive and verified again.
    Future<VerifiedBackupContents> asWrittenBy(
      VerifiedBackupContents contents,
      int version,
    ) async {
      final dropped = {
        for (final MapEntry(key: v, value: tables) in _added.entries)
          if (v > version) ...tables,
      };
      final tables = {
        for (final MapEntry(:key, :value)
            in contents.backup.payload.tables.entries)
          if (!dropped.contains(key))
            key: [
              for (final row in value)
                if (version < 53 && key == DatabaseTables.chartCorrections)
                  ({...row}..remove('received_at_utc'))
                else
                  row,
            ],
      };
      final payload = BackupDataPayload(tables: tables);
      final manifest = BackupManifest(
        backupId: 'v$version',
        createdAtUtc: DateTime.utc(2026, 12, 10),
        databaseVersion: version,
        rowCounts: {
          for (final entry in tables.entries) entry.key: entry.value.length,
        },
      );
      final staging = Directory(path.join(root.path, 'staging-$version'));
      await staging.create();
      await File(path.join(staging.path, 'manifest.json')).writeAsString(
        jsonEncode({'manifest': manifest.toJson(), 'artwork': <Object>[]}),
      );
      await File(path.join(staging.path, 'library.json')).writeAsString(
        const BackupIntegrityCodec().encode(
          manifest: manifest,
          payload: payload,
        ),
      );
      final file = await const BackupArchiveWriter().write(
        stagingDirectory: staging,
        destination: File(path.join(root.path, 'v$version.sonusbackup')),
      );
      return const BackupArchiveVerifier().verifyAndExtract(
        backupFile: file,
        targetDirectory: Directory(path.join(root.path, 'extract-$version')),
      );
    }

    for (final version in [50, 51, 52, 53]) {
      test('a version $version backup restores into 53', () async {
        final backup = await asWrittenBy(await current(), version);
        final db = await target.database;
        // This device's own entry and effects, from before the restore.
        await db.insert(DatabaseTables.chartCorrections, {
          ..._correction,
          'id': 'local',
        });
        await db.insert(DatabaseTables.chartCorrectionEffectMarks, {
          'entry_id': 'local',
          'processed_at_utc': '2026-12-02T00:00:00.000Z',
        });

        final preflight = await RestorePreflightService(
          appDatabase: target,
        ).assess(backup);
        expect(preflight.blockers, isEmpty);
        await db.transaction(
          (transaction) => const SqliteRestoreExecutor().apply(
            transaction: transaction,
            backup: backup.backup,
            artworkPaths: const {},
          ),
        );

        final ledger = await db.query(DatabaseTables.chartCorrections);
        expect([for (final r in ledger) r['id']], ['c1']);
        expect(
          ledger.single['received_at_utc'],
          version == 53 ? '2026-12-01T12:05:00.000Z' : isNull,
        );
        final restored = version == 53;
        expect([
          for (final r in await db.query(DatabaseTables.chartCorrectionEffects))
            r['id'],
        ], restored ? ['c1|k:key-1'] : isEmpty);
        expect(
          [
            for (final r in await db.query(
              DatabaseTables.chartCorrectionEffectMarks,
            ))
              r['entry_id'],
          ],
          restored ? ['c1'] : isEmpty,
          reason: 'effects older backups lack are worked out again',
        );
        expect(
          await db.query(DatabaseTables.chartAuditStandings),
          hasLength(restored ? 1 : 0),
        );
      });
    }

    test('no older build restores a version 53 backup; a later one is '
        'refused here', () async {
      for (final older in [50, 51, 52]) {
        final olderBuild = {
          for (final v in BackupCompatibility.restorableDatabaseVersions)
            if (v <= older) v,
        };
        expect(olderBuild.contains(53), isFalse, reason: 'build $older');
      }
      expect(BackupCompatibility.restorableDatabaseVersions, contains(53));
      expect(
        () => BackupManifest(
          backupId: 'v54',
          createdAtUtc: DateTime.utc(2026, 12, 10),
          databaseVersion: 54,
          rowCounts: const {},
        ),
        throwsFormatException,
      );
    });
  });
}

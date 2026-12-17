// Sonus 1.7 AutoLyrics, AL1, local schema v57: the device-local per-song
// AutoLyrics status (`auto_lyrics_status`). Disposable in-memory and
// temporary databases only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/auto_lyrics_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_fingerprint_service.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';
import 'package:sonus_next/features/settings/domain/models/settings_data_coverage.dart';

import '../../support/recovery_fixtures.dart';

const _table = DatabaseTables.autoLyricsStatus;
const _stamp = '2026-12-14T09:00:00.000Z';

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await db.execute('PRAGMA foreign_keys = ON');
  return db;
}

/// The v57 objects' definitions, whitespace folded.
Future<List<String>> _schema(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    "SELECT type, name, sql FROM sqlite_master "
    "WHERE tbl_name = ? AND sql IS NOT NULL ORDER BY name",
    [_table],
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

Map<String, Object?> _row({
  String song = 'song-one',
  Map<String, Object?> extra = const {},
}) => {
  'song_id': song,
  'state': 'none',
  'need': 'transcription',
  'detected_at': _stamp,
  'updated_at': _stamp,
  ...extra,
};

Map<String, Object?> _generated(Map<String, Object?> extra) => _row(
  extra: {
    'state': 'generated',
    'need': 'timing',
    'method': 'alignment',
    'quality_tier': 2,
    'confidence': 0.8,
    'processed_at': _stamp,
    ...extra,
  },
);

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'a fresh version 57 database has the table and its index, empty',
    () async {
      final app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      try {
        final db = await app.database;
        expect(AppDatabase.databaseVersion, 59);
        expect(
          (await db.rawQuery('PRAGMA user_version')).single['user_version'],
          59,
        );
        expect(await db.query(_table), isEmpty);
        expect(await _schema(db), hasLength(2), reason: 'table and index');
      } finally {
        await app.close();
      }
    },
  );

  test('56 to 57 adds exactly what a fresh install has, and running it '
      'again changes nothing', () async {
    final upgraded = await _open();
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 56,
        newVersion: 57,
      );
      expect(await _schema(upgraded), await _schema(await app.database));
      await AutoLyricsSchema.create(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  test('upgrading a populated version 56 database keeps every existing row '
      'and table identical and adds the table empty', () async {
    final dir = await Directory.systemTemp.createTemp('sonus_al1_');
    final file = path.join(dir.path, 'v56.db');
    try {
      final seeded = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: file,
      );
      final db = await seeded.database;
      await seedConnectedLibrary(db, key: 'one');
      await seedMediaBinding(db, key: 'one');
      await db.execute('DROP TABLE $_table');
      // Version 58 (Sonus 1.7 D3) is rolled back too.
      await db.execute('DROP TABLE ${DatabaseTables.playbackSessionEndings}');
      await db.execute('PRAGMA user_version = 56');
      final before = await snapshotDatabase(db);
      expect(before[DatabaseTables.songs], isNotEmpty);
      expect(before[DatabaseTables.trackLyrics], isNotEmpty);
      await seeded.close();

      final upgraded = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: file,
      );
      try {
        final udb = await upgraded.database;
        expect(
          (await udb.rawQuery('PRAGMA user_version')).single['user_version'],
          59,
        );
        final after = await snapshotDatabase(udb);
        expect(after.remove(_table), isEmpty);
        expect(after.remove(DatabaseTables.playbackSessionEndings), isEmpty);
        expect(after, before);
      } finally {
        await upgraded.close();
      }
    } finally {
      await dir.delete(recursive: true);
    }
  });

  group('constraints', () {
    late AppDatabase app;
    late Database db;

    setUp(() async {
      app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      db = await app.database;
      await seedConnectedLibrary(db, key: 'one');
    });

    tearDown(() => app.close());

    Future<void> rejects(Map<String, Object?> row) => expectLater(
      db.insert(_table, row),
      throwsA(isA<DatabaseException>()),
      reason: '$row',
    );

    test('valid rows are stored', () async {
      await db.insert(_table, _row());
      await db.delete(_table);
      await db.insert(_table, _generated({}));
      await db.delete(_table);
      await db.insert(
        _table,
        _row(
          extra: {
            'state': 'generated',
            'method': 'transcription',
            'quality_tier': 1,
            'confidence': 0.4,
            'processed_at': _stamp,
          },
        ),
      );
      await db.delete(_table);
      await db.insert(
        _table,
        _row(
          extra: {
            'state': 'failed',
            'failure_code': 'engineUnavailable',
            'processed_at': _stamp,
          },
        ),
      );
    });

    test('tier 3 (production quality) cannot be stored: it is not met', () {
      return rejects(_generated({'quality_tier': 3}));
    });

    test('a method carries its own tier only', () async {
      await rejects(_generated({'quality_tier': 1}));
      await rejects(
        _row(
          extra: {
            'state': 'generated',
            'method': 'transcription',
            'quality_tier': 2,
            'confidence': 0.4,
            'processed_at': _stamp,
          },
        ),
      );
    });

    test('generated text has a method, tier and confidence', () async {
      await rejects(_generated({'confidence': null}));
      await rejects(_generated({'method': null, 'quality_tier': null}));
      await rejects(_generated({'confidence': 1.5}));
    });

    test(
      'only a failure has a failure code, and every failure has one',
      () async {
        await rejects(_row(extra: {'state': 'failed', 'processed_at': _stamp}));
        await rejects(_generated({'failure_code': 'x'}));
      },
    );

    test('waiting rows record no result', () async {
      await rejects(_row(extra: {'confidence': 0.5}));
      await rejects(_row(extra: {'state': 'pending', 'processed_at': _stamp}));
      await rejects(_row(extra: {'state': 'withheld'}));
    });

    test('alignment only for a song that needed timing', () {
      return rejects(_generated({'need': 'transcription'}));
    });

    test('unknown states and needs, and a missing song, are refused', () async {
      await rejects(_row(extra: {'state': 'accurate'}));
      await rejects(_row(extra: {'need': 'everything'}));
      await rejects(_row(song: 'song-missing'));
      await rejects(_row(extra: {'lines_total': 3, 'lines_timed': 4}));
    });

    test("a song's deletion removes its row (ON DELETE CASCADE)", () async {
      await db.insert(_table, _row());
      await db.delete(
        DatabaseTables.trackLyrics,
        where: 'song_id = ?',
        whereArgs: ['song-one'],
      );
      // Only the status row may remain pointing at the song; remove the
      // song's other dependents as the deletion service would.
      for (final table in [
        DatabaseTables.chartEntries,
        DatabaseTables.qualifiedPlays,
        DatabaseTables.playbackListeningSegments,
        DatabaseTables.playbackSessions,
        DatabaseTables.playlistItems,
        DatabaseTables.songArtistCredits,
        DatabaseTables.albumEditionTracks,
      ]) {
        await db.delete(table);
      }
      await db.delete(DatabaseTables.songs);
      expect(await db.query(_table), isEmpty);
    });
  });

  group('backup, restore and sync', () {
    test('device-local: never backed up, never restored, never synced', () {
      final coverage = BackupCoverageContract.tables.singleWhere(
        (entry) => entry.table == _table,
      );
      expect(coverage.policy, BackupTablePolicy.deviceLocal);
      expect(
        BackupCoverageContract.portableTables.map((c) => c.table),
        isNot(contains(_table)),
      );
      expect(SqliteRestoreExecutor.optionalTables, isNot(contains(_table)));
      expect(SqliteRestoreExecutor.dependentTables, isNot(contains(_table)));
      expect(
        RecoveryFingerprintService.cloudRepresentedTables,
        isNot(contains(_table)),
      );
      expect(
        RecoveryFingerprintService.syncStateTables,
        isNot(contains(_table)),
      );
      final label = SettingsDataCoverage.backupTableLabels[_table];
      expect(label, isNotNull);
      expect(SettingsDataCoverage.notInBackups, contains(label));
      expect(SettingsDataCoverage.inBackups, isNot(contains(label)));
      expect(SettingsDataCoverage.cloudSynced, isNot(contains(label)));
      expect(BackupCompatibility.restorableDatabaseVersions, contains(57));
    });

    test('the sync code never mentions the AutoLyrics status', () {
      for (final file in Directory(
        'lib/features/sync',
      ).listSync(recursive: true).whereType<File>()) {
        final source = file.readAsStringSync();
        for (final word in ['auto_lyrics', 'autoLyrics', 'AutoLyrics']) {
          expect(source, isNot(contains(word)), reason: '${file.path}: $word');
        }
      }
    });

    test('a real backup leaves the table out, and a restore leaves this '
        "device's rows as they are", () async {
      final dir = await Directory.systemTemp.createTemp('sonus_al1_restore_');
      final target = fileAppDatabase(dir, 'target.db');
      try {
        final contents = await verifiedFixtureContents(
          directory: dir,
          seed: (db) async {
            await seedConnectedLibrary(db, key: 'one');
            await db.insert(_table, _row());
          },
        );
        expect(contents.backup.payload.tables.containsKey(_table), isFalse);
        expect(contents.backup.manifest.rowCounts.containsKey(_table), isFalse);

        final db = await target.database;
        await seedConnectedLibrary(db, key: 'one');
        await db.insert(
          _table,
          _row(extra: {'state': 'pending', 'need': 'timing'}),
        );
        final before = await db.query(_table);
        await db.transaction(
          (transaction) => const SqliteRestoreExecutor().apply(
            transaction: transaction,
            backup: contents.backup,
            artworkPaths: const {},
          ),
        );
        expect(await db.query(_table), before);
      } finally {
        await target.close();
        await dir.delete(recursive: true);
      }
    });
  });
}

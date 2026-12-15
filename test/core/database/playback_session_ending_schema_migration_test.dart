// Sonus 1.7 D3, local schema v58: the device-local listening-session ending
// records (`playback_session_endings`). Disposable in-memory and temporary
// databases only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/playback_session_ending_schema.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_ending_repository.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session_ending.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_fingerprint_service.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';
import 'package:sonus_next/features/settings/domain/models/settings_data_coverage.dart';

import '../../support/recovery_fixtures.dart';

const _table = DatabaseTables.playbackSessionEndings;

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await db.execute('PRAGMA foreign_keys = ON');
  return db;
}

/// The v58 objects' definitions, whitespace folded.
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
  String session = 'session-one',
  Map<String, Object?> extra = const {},
}) => {
  'playback_session_id': session,
  'ending_kind': 'naturalCompletion',
  'credited_ms': 1000,
  'audible_ms': 1000,
  ...extra,
};

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'a fresh version 58 database has the table and its index, empty',
    () async {
      final app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      try {
        final db = await app.database;
        expect(AppDatabase.databaseVersion, 58);
        expect(
          (await db.rawQuery('PRAGMA user_version')).single['user_version'],
          58,
        );
        expect(await db.query(_table), isEmpty);
        expect(await _schema(db), hasLength(2), reason: 'table and index');
      } finally {
        await app.close();
      }
    },
  );

  test('57 to 58 adds exactly what a fresh install has, and running it '
      'again changes nothing', () async {
    final upgraded = await _open();
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      // The table references playback_sessions.
      await upgraded.execute(
        'CREATE TABLE ${DatabaseTables.playbackSessions} '
        '(id TEXT PRIMARY KEY NOT NULL)',
      );
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 57,
        newVersion: 58,
      );
      expect(await _schema(upgraded), await _schema(await app.database));
      await PlaybackSessionEndingSchema.create(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  test('T33: upgrading a populated version 57 database keeps every existing '
      'row (listening history included) byte-identical and adds the table '
      'empty; no history is backfilled', () async {
    final dir = await Directory.systemTemp.createTemp('sonus_d3_v58_');
    final file = path.join(dir.path, 'v57.db');
    try {
      final seeded = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: file,
      );
      final Map<String, List<Map<String, Object?>>> before;
      try {
        final db = await seeded.database;
        await seedConnectedLibrary(db, key: 'one');
        await db.execute('DROP TABLE $_table');
        await db.execute('PRAGMA user_version = 57');
        before = await snapshotDatabase(db);
      } finally {
        await seeded.close();
      }
      expect(before[DatabaseTables.playbackSessions], hasLength(1));
      expect(before[DatabaseTables.qualifiedPlays], isNotNull);

      final upgraded = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: file,
      );
      try {
        final udb = await upgraded.database;
        expect(
          (await udb.rawQuery('PRAGMA user_version')).single['user_version'],
          58,
        );
        final after = await snapshotDatabase(udb);
        expect(after.remove(_table), isEmpty);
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

    test('every ending kind and transition kind is accepted', () async {
      for (final kind in PlaybackEndingKind.values) {
        await db.delete(_table);
        await db.insert(
          _table,
          _row(
            extra: {
              'ending_kind': kind.name,
              if (kind.isHandoff) 'crossover_at': '2026-12-15T12:00:00.000Z',
              if (kind.isHandoff) 'transition_kind': 'blend',
              if (kind == PlaybackEndingKind.editEnd) 'audio_edit_id': 'e1',
            },
          ),
        );
      }
      expect(
        PlaybackSessionEndingSchema.endingKinds,
        PlaybackEndingKind.values.map((k) => k.name).toList(),
      );
    });

    test(
      'unknown kinds, a handoff without C, C without a handoff, an edit '
      'end without an edit, and audible below credited are refused',
      () async {
        for (final extra in <Map<String, Object?>>[
          {'ending_kind': 'skipped'},
          {'transition_kind': 'beatMix'},
          {'ending_kind': 'fusionHandoff'},
          {'crossover_at': '2026-12-15T12:00:00.000Z'},
          {'ending_kind': 'editEnd'},
          {'audible_ms': 999},
          {'credited_ms': -1, 'audible_ms': 0},
          {'outgoing_reached_effective_end': 2},
          {'dropped_content_ms': -5},
        ]) {
          await expectLater(
            db.insert(_table, _row(extra: extra)),
            throwsA(isA<DatabaseException>()),
            reason: '$extra',
          );
        }
      },
    );

    test('a record needs its session, and goes with it (permanent deletion, '
        'restore)', () async {
      await expectLater(
        db.insert(_table, _row(session: 'nope')),
        throwsA(isA<DatabaseException>()),
      );
      await db.insert(_table, _row());
      await db.delete(
        DatabaseTables.playbackListeningSegments,
        where: 'playback_session_id = ?',
        whereArgs: ['session-one'],
      );
      await db.delete(
        DatabaseTables.qualifiedPlays,
        where: 'playback_session_id = ?',
        whereArgs: ['session-one'],
      );
      await db.delete(
        DatabaseTables.playbackSessions,
        where: 'id = ?',
        whereArgs: ['session-one'],
      );
      expect(await db.query(_table), isEmpty);
    });

    test('the repository writes once and never rewrites', () async {
      final repository = SqlitePlaybackSessionEndingRepository(db);
      final first = PlaybackSessionEnding(
        playbackSessionId: 'session-one',
        kind: PlaybackEndingKind.fusionHandoff,
        transitionKind: 'blend',
        crossoverAt: DateTime.utc(2026, 12, 15, 12),
        creditedDuration: const Duration(seconds: 176),
        audibleDuration: const Duration(seconds: 180),
        outgoingAudibleAfterCredit: const Duration(seconds: 4),
        outgoingReachedEffectiveEnd: true,
        droppedContent: const Duration(seconds: 1),
      );
      await repository.record(first);
      await repository.record(
        PlaybackSessionEnding(
          playbackSessionId: 'session-one',
          kind: PlaybackEndingKind.userSkip,
          creditedDuration: Duration.zero,
          audibleDuration: Duration.zero,
        ),
      );
      expect(await repository.getBySessionId('session-one'), first);
      expect(await repository.kindsFor(['session-one', 'missing']), {
        'session-one': PlaybackEndingKind.fusionHandoff,
      });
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
      expect(BackupCompatibility.restorableDatabaseVersions, contains(58));
    });

    test('the sync code never mentions the ending records', () {
      for (final file in Directory(
        'lib/features/sync',
      ).listSync(recursive: true).whereType<File>()) {
        final source = file.readAsStringSync();
        for (final word in [
          'playback_session_endings',
          'playbackSessionEndings',
          'ending_kind',
          'PlaybackSessionEnding',
        ]) {
          expect(source, isNot(contains(word)), reason: '${file.path}: $word');
        }
      }
    });

    test('a real backup leaves the table out, and a restore of the same '
        'history passes its integrity checks', () async {
      final dir = await Directory.systemTemp.createTemp('sonus_d3_restore_');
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
        await db.insert(_table, _row());
        await db.transaction(
          (transaction) => const SqliteRestoreExecutor().apply(
            transaction: transaction,
            backup: contents.backup,
            artworkPaths: const {},
          ),
        );
        expect(
          (await db.rawQuery('PRAGMA foreign_key_check')),
          isEmpty,
          reason: 'no record outlives its session',
        );
        // The restore replaced the listening history; this device's
        // diagnostics of the replaced sessions went with them.
        expect(await db.query(_table), isEmpty);
      } finally {
        await target.close();
        await dir.delete(recursive: true);
      }
    });
  });
}

// App Update 1.7 Audio Lab, F1-1, local schema v55: the analysis cache.
// Disposable in-memory and temporary databases only.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/audio_analysis_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';
import 'package:sonus_next/features/settings/domain/models/settings_data_coverage.dart';

import '../../support/recovery_fixtures.dart';

const _table = DatabaseTables.audioAnalysis;

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await db.execute('PRAGMA foreign_keys = ON');
  return db;
}

/// The v55 objects' definitions, whitespace folded.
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
  String status = 'complete',
  Map<String, Object?> extra = const {},
}) => {
  'audio_signature': 'v1:5000:aaa',
  'analysis_version': 1,
  'status': status,
  'decoded_duration_ms': 180000,
  'leading_silence_ms': 400,
  'trailing_silence_ms': 2539,
  'analysed_at': '2026-12-14T09:00:00.000Z',
  ...extra,
};

void main() {
  setUpAll(sqfliteFfiInit);

  test('a fresh version 55 database has the cache table, empty', () async {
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
  });

  test('54 to 59 (the cache table at 55, its harmony column at 59) adds '
      'exactly what a fresh install has, and running it again changes '
      'nothing', () async {
    final upgraded = await _open();
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 54,
        newVersion: 59,
      );
      expect(await _schema(upgraded), await _schema(await app.database));
      await AudioAnalysisSchema.create(upgraded);
      await AudioAnalysisSchema.addHarmonyProfile(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));
      expect(await upgraded.query(_table), isEmpty);
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  test('upgrading a populated version 54 database keeps every existing row '
      'and table identical', () async {
    final dir = await Directory.systemTemp.createTemp('sonus_f11_');
    final file = path.join(dir.path, 'v54.db');
    try {
      // A version 54 database: today's schema without the v55 table, with
      // library and listening rows.
      final seeded = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: file,
      );
      final db = await seeded.database;
      await seedConnectedLibrary(db, key: 'one');
      await seedMediaBinding(db, key: 'one');
      await db.execute('DROP TABLE $_table');
      await db.execute('PRAGMA user_version = 54');
      final before = await snapshotDatabase(db);
      expect(before[DatabaseTables.songs], isNotEmpty);
      await seeded.close();

      final upgraded = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: file,
      );
      try {
        final after = await snapshotDatabase(await upgraded.database);
        expect(after.remove(_table), isEmpty);
        expect(after, before);
      } finally {
        await upgraded.close();
      }
    } finally {
      await dir.delete(recursive: true);
    }
  });

  group('constraints: no misleading success can be stored', () {
    late Database db;

    setUp(() async {
      db = await _open();
      await AudioAnalysisSchema.create(db);
    });

    tearDown(() => db.close());

    Future<void> refused(Map<String, Object?> row) =>
        expectLater(db.insert(_table, row), throwsA(isA<DatabaseException>()));

    test(
      'a well-formed complete, partial and failed row are accepted',
      () async {
        await db.insert(_table, _row());
        await db.insert(
          _table,
          _row(
            status: 'partial',
            extra: {'audio_signature': 'v1:2:b', 'trailing_silence_ms': null},
          ),
        );
        await db.insert(_table, {
          'audio_signature': 'v1:3:c',
          'analysis_version': 1,
          'status': 'failed',
          'failure_code': 'malformed_stream',
          'analysed_at': '2026-12-14T09:00:00.000Z',
        });
        expect(await db.query(_table), hasLength(3));
      },
    );

    test('unknown status, version 0 or an empty signature', () async {
      await refused(_row(status: 'done'));
      await refused(_row(extra: {'analysis_version': 0}));
      await refused(_row(extra: {'audio_signature': ''}));
    });

    test('complete without its boundaries', () async {
      await refused(_row(extra: {'trailing_silence_ms': null}));
      await refused(_row(extra: {'leading_silence_ms': null}));
      await refused(_row(extra: {'decoded_duration_ms': null}));
    });

    test('failed with a measurement, or without a failure code', () async {
      await refused({..._row(status: 'failed'), 'failure_code': 'unreadable'});
      await refused({
        'audio_signature': 'v1:3:c',
        'analysis_version': 1,
        'status': 'failed',
        'analysed_at': 'x',
      });
      await refused(_row(extra: {'failure_code': 'unreadable'}));
    });

    test('trusted silence on anything but a complete row', () async {
      await refused(_row(status: 'partial', extra: {'silence_trusted': 1}));
      await refused(_row(extra: {'silence_trusted': 2}));
    });

    test('negative times and impossible values', () async {
      await refused(_row(extra: {'leading_silence_ms': -1}));
      await refused(_row(extra: {'loudness_range_lu': -0.5}));
      await refused(_row(extra: {'tempo_confidence': 1.5}));
      await refused(_row(extra: {'sample_rate': 0}));
    });

    test('one row per signature', () async {
      await db.insert(_table, _row());
      await refused(_row());
    });
  });

  group('backup, restore and sync', () {
    test('the cache is device-local: never in a backup, kept by a restore', () {
      final coverage = BackupCoverageContract.tables.singleWhere(
        (entry) => entry.table == _table,
      );
      expect(coverage.policy, BackupTablePolicy.deviceLocal);
      expect(
        BackupCoverageContract.portableTableNames,
        isNot(contains(_table)),
      );
      expect(SqliteRestoreExecutor.optionalTables, isNot(contains(_table)));
      expect(
        SqliteRestoreExecutor.clearedWhenAbsentTables,
        isNot(contains(_table)),
      );
      expect(
        SettingsDataCoverage.notInBackups,
        contains(SettingsDataCoverage.backupTableLabels[_table]),
      );
      expect(
        SettingsDataCoverage.cloudSynced,
        isNot(contains(SettingsDataCoverage.backupTableLabels[_table])),
      );
    });

    test('a real backup leaves the cache out, and restoring one keeps this '
        "device's cache", () async {
      final dir = await Directory.systemTemp.createTemp('sonus_f11_restore_');
      final target = fileAppDatabase(dir, 'target.db');
      try {
        final contents = await verifiedFixtureContents(
          directory: dir,
          seed: (db) async {
            await seedConnectedLibrary(db, key: 'src');
            await db.insert(
              _table,
              _row(extra: {'audio_signature': 'v1:9:src'}),
            );
          },
        );
        expect(
          contents.backup.manifest.rowCounts.keys,
          isNot(contains(_table)),
        );
        expect(contents.backup.payload.tables.keys, isNot(contains(_table)));

        final db = await target.database;
        await db.insert(_table, _row());
        await db.transaction(
          (transaction) => const SqliteRestoreExecutor().apply(
            transaction: transaction,
            backup: contents.backup,
            artworkPaths: const {},
          ),
        );
        final cached = await db.query(_table);
        expect([for (final r in cached) r['audio_signature']], ['v1:5000:aaa']);
        expect(await db.query(DatabaseTables.songs), isNotEmpty);
      } finally {
        await target.close();
        await dir.delete(recursive: true);
      }
    });
  });

  group('v59 harmony_profile column', () {
    Future<Database> v58WithRow() async {
      final db = await _open();
      await AudioAnalysisSchema.create(db);
      await db.insert(_table, _row(extra: {'integrated_lufs': -9.5}));
      return db;
    }

    test('58 to 59 adds the column, NULL on every existing row, and keeps '
        'every value', () async {
      final db = await v58WithRow();
      try {
        final before = await db.query(_table);
        await DatabaseMigrations.migrate(db, oldVersion: 58, newVersion: 59);
        final after = await db.query(_table);
        expect(after.single['harmony_profile'], isNull);
        expect({...after.single}..remove('harmony_profile'), before.single);
      } finally {
        await db.close();
      }
    });

    test('running it again changes nothing', () async {
      final db = await v58WithRow();
      try {
        await AudioAnalysisSchema.addHarmonyProfile(db);
        final once = await _schema(db);
        await AudioAnalysisSchema.addHarmonyProfile(db);
        expect(await _schema(db), once);
      } finally {
        await db.close();
      }
    });

    test('the column only takes a 28-byte profile', () async {
      final db = await v58WithRow();
      try {
        await AudioAnalysisSchema.addHarmonyProfile(db);
        await db.update(_table, {'harmony_profile': Uint8List(28)});
        await expectLater(
          db.update(_table, {'harmony_profile': Uint8List(27)}),
          throwsA(isA<DatabaseException>()),
        );
      } finally {
        await db.close();
      }
    });
  });
}

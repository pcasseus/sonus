// App Update 1.6, local schema v54: Living Playlists, playlist sleeves and
// exclusions, Chart Forecasting editions and Sonus Base posts. Disposable
// in-memory databases only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/chart_correction_effects_schema.dart';
import 'package:sonus_next/core/database/schema/intelligence_schema.dart';
import 'package:sonus_next/core/database/schema/sonus100_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';

const _newTables = [
  DatabaseTables.livingPlaylists,
  DatabaseTables.playlistExclusions,
  DatabaseTables.playlistPresentations,
  DatabaseTables.chartForecastSnapshots,
  DatabaseTables.chartForecastEntries,
  DatabaseTables.editorialPosts,
];

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await db.execute('PRAGMA foreign_keys = ON');
  return db;
}

/// The v54 objects' definitions, whitespace folded.
Future<List<String>> _schema(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    'SELECT type, name, sql FROM sqlite_master '
    'WHERE tbl_name IN (${List.filled(_newTables.length, '?').join(', ')}) '
    'AND sql IS NOT NULL ORDER BY name',
    _newTables,
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

const _snapshot = {
  'chart_type': 'songs',
  'week_start_utc': '2026-12-06T05:00:00.000Z',
  'edition': 'early',
  'week_end_utc': '2026-12-13T05:00:00.000Z',
  'generated_at_utc': '2026-12-07T12:00:00.000Z',
  'rules_version': 1,
  'chart_size': 100,
  'status': 'ready',
  'week_play_count': 12,
  'entry_count': 1,
};

const _post = {
  'post_id': 'base:1',
  'publisher': 'sonusBase',
  'kind': 'recordWatch',
  'chart_type': 'songs',
  'occurred_at_utc': '2026-12-06T05:00:00.000Z',
  'speculative': 1,
  'headline': 'A record is within reach',
  'kicker': 'RECORD WATCH',
  'status': 'RECORD WATCH',
  'subject_json': '[]',
  'facts_json': '[]',
  'created_at_utc': '2026-12-07T05:00:00.000Z',
};

void main() {
  setUpAll(sqfliteFfiInit);

  test('a fresh version 54 database has the six tables, empty', () async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      final db = await app.database;
      expect(AppDatabase.databaseVersion, 54);
      for (final table in _newTables) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    } finally {
      await app.close();
    }
  });

  test('53 to 54 adds exactly what a fresh install has, and running it '
      'again changes nothing', () async {
    final upgraded = await _open();
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      await Sonus100Schema.create(upgraded);
      await ChartCorrectionEffectsSchema.create(upgraded);
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 53,
        newVersion: 54,
      );
      expect(await _schema(upgraded), await _schema(await app.database));
      expect(await _schema(upgraded), isNotEmpty);

      await IntelligenceSchema.create(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));
      for (final table in _newTables) {
        expect(await upgraded.query(table), isEmpty, reason: table);
      }
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  group('published records are never changed', () {
    late Database db;

    setUp(() async {
      db = await _open();
      await IntelligenceSchema.create(db);
    });

    tearDown(() => db.close());

    test('a Sonus Base post cannot be rewritten', () async {
      await db.insert(DatabaseTables.editorialPosts, _post);
      await expectLater(
        db.update(
          DatabaseTables.editorialPosts,
          {'headline': 'Rewritten'},
          where: 'post_id = ?',
          whereArgs: ['base:1'],
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        (await db.query(DatabaseTables.editorialPosts)).single['headline'],
        'A record is within reach',
      );
    });

    test('a forecast edition cannot be rewritten', () async {
      await db.insert(DatabaseTables.chartForecastSnapshots, _snapshot);
      await expectLater(
        db.update(DatabaseTables.chartForecastSnapshots, {
          'week_play_count': 99,
        }),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('an editorial post must say whether it is speculative', () async {
      await expectLater(
        db.insert(DatabaseTables.editorialPosts, {..._post, 'speculative': 2}),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  test('backups carry the six tables; older backups restore without them '
      'and leave this device\'s own', () {
    final portable = {
      for (final c in BackupCoverageContract.portableTables) c.table: c,
    };
    for (final table in _newTables) {
      expect(portable[table]?.requiredInEveryBackup, isFalse, reason: table);
      expect(SqliteRestoreExecutor.optionalTables, contains(table));
      expect(
        SqliteRestoreExecutor.clearedWhenAbsentTables,
        isNot(contains(table)),
        reason: table,
      );
    }
    final order = SqliteRestoreExecutor.optionalTables;
    expect(
      order.indexOf(DatabaseTables.livingPlaylists),
      lessThan(order.indexOf(DatabaseTables.playlistExclusions)),
    );
    expect(
      order.indexOf(DatabaseTables.chartForecastSnapshots),
      lessThan(order.indexOf(DatabaseTables.chartForecastEntries)),
    );
  });
}

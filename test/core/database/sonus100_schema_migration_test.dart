// App Update 1.5 Expression (B7): version 50 adds the lifetime Sonus 100's
// recorded weeks and the chart correction ledger. Five new, empty tables;
// a fresh install and an upgrade from 49 are identical; every existing row
// is untouched; recorded weeks and corrections can never be updated.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/chart_correction_effects_schema.dart';
import 'package:sonus_next/core/database/schema/sonus100_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';

const _tables = [
  DatabaseTables.sonus100WeekSnapshots,
  DatabaseTables.sonus100WeekEntries,
  DatabaseTables.sonus100HistoryState,
  DatabaseTables.chartCorrections,
  DatabaseTables.chartCorrectionPlays,
];

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await db.execute('PRAGMA foreign_keys = ON');
  return db;
}

Future<List<String>> _schema(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    "SELECT type, name, sql FROM sqlite_master "
    "WHERE (tbl_name LIKE 'sonus100_%' OR tbl_name LIKE 'chart_correction%') "
    "AND sql IS NOT NULL ORDER BY name",
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

Map<String, Object?> _snapshot(String week) => {
  'chart_type': 'songs',
  'week_start_utc': week,
  'week_end_utc': '${week}Z',
  'recorded_at_utc': '2026-12-08T00:00:00.000Z',
  'rules_version': 1,
  'source_play_count': 3,
  'correction_count': 0,
  'entry_count': 1,
};

Map<String, Object?> _entry(String week, {int rank = 1}) => {
  'chart_type': 'songs',
  'week_start_utc': week,
  'rank': rank,
  'entity_id': 'song-$rank',
  'title': 'Song $rank',
  'artist_name': 'Artist',
  'lifetime_streams': 3,
  'previous_rank': null,
  'movement': 'newEntry',
  'peak_rank': rank,
  'weeks_on_chart': 1,
};

Map<String, Object?> _correction(
  String id, {
  String kind = 'adjust',
  int delta = -2,
  int plays = 0,
  String? reverses,
}) => {
  'id': id,
  'song_id': 'song-1',
  'kind': kind,
  'count_delta': delta,
  'play_count': plays,
  'reverses_id': reverses,
  'previous_total': 5,
  'resulting_total': 3,
  'song_title': 'Song 1',
  'artist_name': 'Artist',
  'created_at_utc': '2026-12-08T00:00:00.000Z',
};

void main() {
  sqfliteFfiInit();

  test('a fresh database has the five tables empty', () async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      final db = await app.database;
      expect(AppDatabase.databaseVersion, 53);
      for (final table in _tables) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    } finally {
      await app.close();
    }
  });

  test('49 to 50 adds exactly what a fresh install has, touches no other '
      'table, and running it again changes nothing', () async {
    final upgraded = await _open();
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      await upgraded.execute(
        'CREATE TABLE keep_me (id TEXT PRIMARY KEY NOT NULL)',
      );
      await upgraded.insert('keep_me', {'id': 'a'});
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 49,
        newVersion: 50,
      );
      await Sonus100Schema.create(upgraded);
      // A fresh install is now version 53 (proposed): the later additions
      // to the same tables, applied in turn.
      await ChartCorrectionEffectsSchema.create(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));
      expect(await _schema(upgraded), isNotEmpty);
      expect(await upgraded.query('keep_me'), [
        {'id': 'a'},
      ]);
      for (final table in _tables) {
        expect(await upgraded.query(table), isEmpty, reason: table);
      }
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  group('recorded weeks', () {
    late Database db;
    setUp(() async {
      db = await _open();
      await Sonus100Schema.create(db);
    });
    tearDown(() => db.close());

    test('are never updated, snapshot or entry', () async {
      await db.insert(Sonus100Schema.snapshotsTable, _snapshot('2026-12-06'));
      await db.insert(Sonus100Schema.entriesTable, _entry('2026-12-06'));
      await expectLater(
        db.update(Sonus100Schema.snapshotsTable, {'entry_count': 0}),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update(Sonus100Schema.entriesTable, {'lifetime_streams': 99}),
        throwsA(isA<DatabaseException>()),
      );
    });

    test(
      'one snapshot per chart and week; an entry needs its snapshot',
      () async {
        await db.insert(Sonus100Schema.snapshotsTable, _snapshot('2026-12-06'));
        await expectLater(
          db.insert(Sonus100Schema.snapshotsTable, _snapshot('2026-12-06')),
          throwsA(isA<DatabaseException>()),
        );
        await expectLater(
          db.insert(Sonus100Schema.entriesTable, _entry('2026-11-29')),
          throwsA(isA<DatabaseException>()),
        );
      },
    );

    test('a new entry has no previous rank; a mover has one', () async {
      await db.insert(Sonus100Schema.snapshotsTable, _snapshot('2026-12-06'));
      await expectLater(
        db.insert(Sonus100Schema.entriesTable, {
          ..._entry('2026-12-06'),
          'previous_rank': 4,
        }),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert(Sonus100Schema.entriesTable, {
          ..._entry('2026-12-06'),
          'movement': 'up',
        }),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('the correction ledger', () {
    late Database db;
    setUp(() async {
      db = await _open();
      await Sonus100Schema.create(db);
    });
    tearDown(() => db.close());

    test('is append-only', () async {
      await db.insert(Sonus100Schema.correctionsTable, _correction('c1'));
      await expectLater(
        db.update(Sonus100Schema.correctionsTable, {'count_delta': -1}),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('an undo names what it reverses, at most once', () async {
      await db.insert(Sonus100Schema.correctionsTable, _correction('c1'));
      await db.insert(
        Sonus100Schema.correctionsTable,
        _correction('u1', kind: 'undo', delta: 2, reverses: 'c1'),
      );
      await expectLater(
        db.insert(
          Sonus100Schema.correctionsTable,
          _correction('u2', kind: 'undo', delta: 2, reverses: 'c1'),
        ),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert(
          Sonus100Schema.correctionsTable,
          _correction('u3', kind: 'undo', delta: 2),
        ),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('an adjustment removes streams; a removal names plays', () async {
      await expectLater(
        db.insert(Sonus100Schema.correctionsTable, _correction('c1', delta: 3)),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert(
          Sonus100Schema.correctionsTable,
          _correction('c2', kind: 'removeSessions', delta: 0),
        ),
        throwsA(isA<DatabaseException>()),
      );
      await db.insert(
        Sonus100Schema.correctionsTable,
        _correction('c3', kind: 'removeSessions', delta: 0, plays: 1),
      );
    });

    test('excludes a removal\'s plays until it is undone', () async {
      await db.execute('CREATE TABLE plays (id TEXT PRIMARY KEY NOT NULL)');
      for (final id in ['p1', 'p2', 'p3']) {
        await db.insert('plays', {'id': id});
      }
      Future<List<Object?>> counted() async => [
        for (final row in await db.rawQuery(
          'SELECT id FROM plays WHERE ${Sonus100Schema.countedPlay('id')} '
          'ORDER BY id',
        ))
          row['id'],
      ];
      expect(await counted(), ['p1', 'p2', 'p3']);

      await db.insert(
        Sonus100Schema.correctionsTable,
        _correction('c1', kind: 'removeSessions', delta: 0, plays: 1),
      );
      await db.insert(Sonus100Schema.correctionPlaysTable, {
        'correction_id': 'c1',
        'play_id': 'p2',
        'song_id': 'song-1',
        'qualified_at': '2026-12-01T00:00:00.000Z',
      });
      expect(await counted(), ['p1', 'p3']);

      await db.insert(
        Sonus100Schema.correctionsTable,
        _correction('u1', kind: 'undo', delta: 0, plays: 1, reverses: 'c1'),
      );
      expect(await counted(), ['p1', 'p2', 'p3']);
    });
  });

  test('backups carry the history and the ledger; older backups restore '
      'without them and clear the ledger', () {
    expect(BackupCompatibility.restorableDatabaseVersions, contains(50));
    for (final table in [
      DatabaseTables.sonus100WeekSnapshots,
      DatabaseTables.sonus100WeekEntries,
      DatabaseTables.chartCorrections,
      DatabaseTables.chartCorrectionPlays,
    ]) {
      expect(
        BackupCoverageContract.portableTableNames,
        contains(table),
        reason: table,
      );
      expect(
        BackupCoverageContract.requiredPortableTableNames,
        isNot(contains(table)),
        reason: table,
      );
      expect(SqliteRestoreExecutor.optionalTables, contains(table));
    }
    expect(SqliteRestoreExecutor.clearedWhenAbsentTables, [
      DatabaseTables.chartCorrections,
      DatabaseTables.chartCorrectionPlays,
      // Stage 2 (version 52): published wording goes with the Moments a
      // backup replaces.
      DatabaseTables.momentStoryWordings,
      // Chart Administration Phase 2 (version 53, proposed).
      DatabaseTables.chartCorrectionEffects,
      DatabaseTables.chartCorrectionEffectMarks,
      DatabaseTables.chartAuditStandings,
    ]);
    expect(
      BackupCoverageContract.tables
          .singleWhere(
            (entry) => entry.table == DatabaseTables.sonus100HistoryState,
          )
          .policy,
      BackupTablePolicy.internalState,
    );
  });
}

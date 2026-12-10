// App Update 1.4: version 49 adds the Sonus Cover Archive. Two new, empty
// tables and one trigger; a fresh install and an upgrade from 48 are
// identical; every existing row is untouched; issues can never be updated.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/magazine_cover_archive_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';

const _issues = DatabaseTables.magazineCoverIssues;
const _state = DatabaseTables.magazineCoverArchiveState;

Future<Database> _open() => databaseFactoryFfi.openDatabase(
  inMemoryDatabasePath,
  options: OpenDatabaseOptions(singleInstance: false),
);

Future<List<String>> _schema(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    "SELECT type, name, sql FROM sqlite_master "
    "WHERE name IN (?, ?, ?) ORDER BY name",
    [_issues, _state, MagazineCoverArchiveSchema.immutableTrigger],
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

Map<String, Object?> _published(String week, {int number = 1}) => {
  'week_start': week,
  'week_end': week,
  'status': 'published',
  'issue_number': number,
  'artist_id': 'artist-1',
  'artist_name': 'Mira Solenne',
  'headline_id': 'AR-001',
  'headline': 'Front and center',
  'streams': 12,
  'finalized_at_utc': '2026-12-07T08:00:00.000Z',
};

void main() {
  sqfliteFfiInit();

  test('a fresh database is version 49 with both tables empty and the '
      'archive not begun', () async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      final db = await app.database;
      expect(AppDatabase.databaseVersion, 52);
      expect(await db.query(_issues), isEmpty);
      expect(await db.query(_state), isEmpty);
      expect(await _schema(db), hasLength(3));
    } finally {
      await app.close();
    }
  });

  test('48 to 49 adds exactly what a fresh install has, and touches no '
      'other table', () async {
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
        oldVersion: 48,
        newVersion: 49,
      );
      // Running it again changes nothing (IF NOT EXISTS throughout).
      await MagazineCoverArchiveSchema.create(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));
      expect(await upgraded.query('keep_me'), [
        {'id': 'a'},
      ]);
      expect(await upgraded.query(_issues), isEmpty);
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  group('the issues table', () {
    late Database db;
    setUp(() async {
      db = await _open();
      await MagazineCoverArchiveSchema.create(db);
    });
    tearDown(() => db.close());

    test('a finalized issue can never be updated', () async {
      await db.insert(_issues, _published('2026-11-30'));
      await expectLater(
        db.update(_issues, {'headline': 'Changed'}),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.rawUpdate(
          "UPDATE $_issues SET status = 'unpublished', "
          "issue_number = NULL, unpublished_reason = 'noListening'",
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect((await db.query(_issues)).single['headline'], 'Front and center');
      // Deletion (permanent deletion, restore) is still possible.
      expect(await db.delete(_issues), 1);
    });

    test('one row per week; issue numbers unique', () async {
      await db.insert(_issues, _published('2026-11-30'));
      await expectLater(
        db.insert(_issues, _published('2026-11-30', number: 2)),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert(_issues, _published('2026-12-07')),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('a published issue has its artist, headline and streams; an '
        'unpublished one has a reason and no number', () async {
      for (final bad in [
        {..._published('2026-11-30'), 'artist_name': null},
        {..._published('2026-11-30'), 'headline': null},
        {..._published('2026-11-30'), 'streams': 0},
        {..._published('2026-11-30'), 'issue_number': null},
        {..._published('2026-11-30'), 'week_start': '30/11/2026'},
        {
          'week_start': '2026-11-30',
          'week_end': '2026-12-06',
          'status': 'unpublished',
          'issue_number': 3,
          'unpublished_reason': 'noListening',
          'finalized_at_utc': 'x',
        },
        {
          'week_start': '2026-11-30',
          'week_end': '2026-12-06',
          'status': 'unpublished',
          'finalized_at_utc': 'x',
        },
        {..._published('2026-11-30'), 'chart_rank': 4},
      ]) {
        await expectLater(
          db.insert(_issues, bad),
          throwsA(isA<DatabaseException>()),
          reason: '$bad',
        );
      }
      await db.insert(_issues, {
        'week_start': '2026-11-30',
        'week_end': '2026-12-06',
        'status': 'unpublished',
        'unpublished_reason': 'belowThreshold',
        'finalized_at_utc': '2026-12-07T08:00:00.000Z',
      });
    });
  });

  test('backups: issues are portable and optional; the state is internal '
      'and never restored; version 49 backups restore', () {
    final issues = BackupCoverageContract.tables.singleWhere(
      (t) => t.table == _issues,
    );
    expect(issues.policy, BackupTablePolicy.portableData);
    expect(issues.requiredInEveryBackup, isFalse);
    final state = BackupCoverageContract.tables.singleWhere(
      (t) => t.table == _state,
    );
    expect(state.policy, BackupTablePolicy.internalState);
    expect(BackupCompatibility.restorableDatabaseVersions, contains(49));
  });
}

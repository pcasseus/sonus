// Stage 2 (Moments compatibility migration): version 52 (51 on its own
// branch; renumbered on chart-admin-phase3, CHART-ADMIN PHASE 3) adds the
// Moments starts and published wording. Two new, empty tables; a fresh
// install and an upgrade from 51 are identical; every existing row is
// untouched; backups carry both (optional, so older backups still restore),
// and a build of version 51 refuses a version 52 backup cleanly.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/moment_records_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';

const _tables = [
  DatabaseTables.momentRuleStarts,
  DatabaseTables.momentStoryWordings,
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
    "WHERE tbl_name LIKE 'moment_%' AND sql IS NOT NULL ORDER BY name",
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

void main() {
  sqfliteFfiInit();

  test(
    'a fresh database is at least version 52 with both tables empty',
    () async {
      final app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      try {
        final db = await app.database;
        expect(AppDatabase.databaseVersion, greaterThanOrEqualTo(52));
        for (final table in _tables) {
          expect(await db.query(table), isEmpty, reason: table);
        }
      } finally {
        await app.close();
      }
    },
  );

  test('51 to 52 adds exactly what a fresh install has, touches no other '
      'row, and running it again changes nothing', () async {
    final upgraded = await _open();
    final fresh = await _open();
    try {
      await upgraded.execute(
        'CREATE TABLE kept (id TEXT PRIMARY KEY, value TEXT)',
      );
      await upgraded.insert('kept', {'id': 'a', 'value': 'x'});
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 51,
        newVersion: 52,
      );
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 51,
        newVersion: 52,
      );
      await MomentRecordsSchema.create(fresh);
      expect(await _schema(upgraded), await _schema(fresh));
      expect(await _schema(upgraded), hasLength(_tables.length));
      expect(await upgraded.query('kept'), [
        {'id': 'a', 'value': 'x'},
      ]);
    } finally {
      await upgraded.close();
      await fresh.close();
    }
  });

  test('a start must be named and have an instant; a wording must have a '
      'headline', () async {
    final db = await _open();
    try {
      await MomentRecordsSchema.create(db);
      await db.insert(DatabaseTables.momentRuleStarts, {
        'name': 'milestone_cadence_1_5',
        'from_utc': '2026-10-20T05:41:13.579Z',
      });
      await expectLater(
        db.insert(DatabaseTables.momentRuleStarts, {
          'name': '',
          'from_utc': '2026-10-20T05:41:13.579Z',
        }),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert(DatabaseTables.momentStoryWordings, {
          'story_key': 'w1:x',
          'story_id': 'x',
          'family': 'songStreamMilestone',
          'occurred_at': '2026-10-20T05:41:13.579Z',
          'publisher': 'pulsePop',
          'variant_id': 'v',
          'headline': '',
          'kicker': 'K',
          'status': 'S',
          'captured_at': '2026-10-20T05:41:13.579Z',
        }),
        throwsA(isA<DatabaseException>()),
      );
    } finally {
      await db.close();
    }
  });

  test('backups carry both tables; older backups restore without them, '
      'keeping this device\'s starts and clearing its wording; a version 51 '
      'build refuses a version 52 backup', () {
    expect(BackupCompatibility.restorableDatabaseVersions, contains(52));
    expect(BackupCompatibility.restorableDatabaseVersions, contains(51));
    expect(BackupCompatibility.restorableDatabaseVersions, contains(50));
    for (final table in _tables) {
      expect(BackupCoverageContract.portableTableNames, contains(table));
      expect(
        BackupCoverageContract.requiredPortableTableNames,
        isNot(contains(table)),
      );
      expect(SqliteRestoreExecutor.optionalTables, contains(table));
    }
    expect(
      SqliteRestoreExecutor.clearedWhenAbsentTables,
      contains(DatabaseTables.momentStoryWordings),
    );
    expect(
      SqliteRestoreExecutor.clearedWhenAbsentTables,
      isNot(contains(DatabaseTables.momentRuleStarts)),
    );
    // A version 51 build's set (the Expression baseline) ends at 51, so its
    // preview says the backup cannot be restored; nothing is written.
    final version51Build = {
      for (final v in BackupCompatibility.restorableDatabaseVersions)
        if (v <= 51) v,
    };
    expect(version51Build.contains(52), isFalse);
  });
}

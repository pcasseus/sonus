// CHART-ADMIN PHASE 2 design, local schema v53 since CHART-ADMIN PHASE 3
// (owner-authorised 2026-12-10): correction effects, their marks, the audit
// standings and the ledger's arrival column. Disposable in-memory
// databases only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/chart_correction_effects_schema.dart';
import 'package:sonus_next/core/database/schema/sonus100_schema.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_correction_effect_store.dart';
import 'package:sonus_next/features/charts/domain/corrections/chart_audit.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';

const _newTables = [
  DatabaseTables.chartCorrectionEffects,
  DatabaseTables.chartCorrectionEffectMarks,
  DatabaseTables.chartAuditStandings,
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
    "WHERE (tbl_name LIKE 'chart_correction%' OR tbl_name LIKE 'chart_audit%') "
    "AND sql IS NOT NULL ORDER BY name",
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

Map<String, Object?> _correction(String id, {String? reverses}) => {
  'id': id,
  'song_id': 'song-1',
  'kind': reverses == null ? 'adjust' : 'undo',
  'count_delta': reverses == null ? -2 : 2,
  'play_count': 0,
  'reverses_id': reverses,
  'previous_total': 5,
  'resulting_total': 3,
  'song_title': 'Song 1',
  'artist_name': 'Artist',
  'created_at_utc': '2026-12-08T00:00:00.000Z',
};

CorrectionEffect _effect(
  CorrectionEffectKind kind, {
  String cause = 'c1',
  String key = 'alltime|songs|numberOne|song-1|',
  String? momentId = 'alltime|songs|numberOne|song-1|',
  DateTime? recorded,
}) => CorrectionEffect(
  kind: kind,
  key: key,
  momentId: momentId,
  causeId: cause,
  causeKind: ChartCorrectionKind.adjust,
  causeCreatedAtUtc: DateTime.utc(2026, 12, 8),
  causeReceivedAtUtc: DateTime.utc(2026, 12, 9, 7),
  recordedAtUtc: recorded ?? DateTime.utc(2026, 12, 9, 8),
  previous: MomentFact(
    key: key,
    occurredAtUtc: DateTime.utc(2026, 11, 15, 15),
    sourceId: 'play-21',
    currentRank: 1,
    previousRank: 3,
  ),
  corrected: kind == CorrectionEffectKind.revised
      ? MomentFact(
          key: key,
          occurredAtUtc: DateTime.utc(2026, 11, 16, 9),
          sourceId: 'play-25',
          currentRank: 1,
          previousRank: 2,
        )
      : null,
);

void main() {
  sqfliteFfiInit();

  test('a fresh version 53 database has the three tables empty and the '
      'arrival column', () async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      final db = await app.database;
      expect(AppDatabase.databaseVersion, 53);
      for (final table in _newTables) {
        expect(await db.query(table), isEmpty, reason: table);
      }
      final columns = await db.rawQuery(
        'PRAGMA table_info(${DatabaseTables.chartCorrections})',
      );
      expect(columns.map((c) => c['name']), contains('received_at_utc'));
    } finally {
      await app.close();
    }
  });

  test('52 to 53 adds exactly what a fresh install has, rewrites no ledger '
      'row, and running it again changes nothing', () async {
    final upgraded = await _open();
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      await Sonus100Schema.create(upgraded);
      await upgraded.insert(DatabaseTables.chartCorrections, _correction('c1'));
      final before = await upgraded.query(DatabaseTables.chartCorrections);

      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 52,
        newVersion: 53,
      );
      await ChartCorrectionEffectsSchema.create(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));

      final after = await upgraded.query(DatabaseTables.chartCorrections);
      expect(after.single['received_at_utc'], isNull);
      expect({...after.single}..remove('received_at_utc'), before.single);
      for (final table in _newTables) {
        expect(await upgraded.query(table), isEmpty, reason: table);
      }
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  test('51 to 53 runs Stage 2 (52) and then the effects (53), never '
      'skipping a version (CHART-ADMIN PHASE 3)', () async {
    final db = await _open();
    try {
      await Sonus100Schema.create(db);
      await DatabaseMigrations.migrate(db, oldVersion: 51, newVersion: 53);
      for (final table in [
        DatabaseTables.momentRuleStarts,
        DatabaseTables.momentStoryWordings,
        ..._newTables,
      ]) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    } finally {
      await db.close();
    }
  });

  group('durable effects and standings', () {
    late AppDatabase app;
    late Database db;

    setUp(() async {
      app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      db = await app.database;
      await db.insert(DatabaseTables.chartCorrections, _correction('c1'));
    });

    tearDown(() => app.close());

    test('effects survive a restart exactly, facts and provenance included; '
        'recording an entry again writes nothing', () async {
      final first = SqliteCorrectionEffectStore(app);
      final effects = [
        _effect(CorrectionEffectKind.retracted),
        _effect(
          CorrectionEffectKind.revised,
          key: 'alltime|songs|newPeak|song-1|10',
          momentId: 'alltime|songs|newPeak|song-1|10',
        ),
        _effect(
          CorrectionEffectKind.recognised,
          key: 'alltime|songs|thresholdReturn|song-1|10|play-7',
          momentId: null,
        ),
      ];
      await first.record('c1', effects);
      await first.record('c1', [_effect(CorrectionEffectKind.withdrawn)]);

      final restarted = SqliteCorrectionEffectStore(app);
      expect(await restarted.processedEntryIds(), {'c1'});
      final read = await restarted.effects();
      // Within one correction, effects read back in id order: the same
      // order on every device, whatever order they were adopted in.
      expect(
        read.map((e) => e.id),
        (effects.map((e) => e.id).toList()..sort()),
      );
      final revised = read.singleWhere(
        (e) => e.kind == CorrectionEffectKind.revised,
      );
      expect(revised.previous!.occurredAtUtc, DateTime.utc(2026, 11, 15, 15));
      expect(revised.previous!.sourceId, 'play-21');
      expect(revised.corrected!.occurredAtUtc, DateTime.utc(2026, 11, 16, 9));
      expect(revised.corrected!.sourceId, 'play-25');
      expect(revised.corrected!.previousRank, 2);
      expect(revised.causeReceivedAtUtc, DateTime.utc(2026, 12, 9, 7));
      expect(
        read
            .singleWhere((e) => e.kind == CorrectionEffectKind.recognised)
            .momentId,
        isNull,
      );
      expect(
        OfficialMomentState.of(
          read,
        ).isRetracted('alltime|songs|numberOne|song-1|'),
        isTrue,
      );
    });

    test('a record is never changed; it leaves with its correction (a '
        'permanent deletion of the song)', () async {
      final store = SqliteCorrectionEffectStore(app);
      await store.record('c1', [_effect(CorrectionEffectKind.retracted)]);
      final standings = SqliteChartAuditStandingStore(app);
      await standings.record(
        'c1',
        const ChartAuditStanding(rankBefore: 3, rankAfter: 97),
      );
      await standings.record(
        'c1',
        const ChartAuditStanding(rankBefore: 1, rankAfter: 2),
      );
      expect((await standings.standing('c1'))!.rankAfter, 97);

      for (final table in [
        DatabaseTables.chartCorrectionEffects,
        DatabaseTables.chartAuditStandings,
      ]) {
        await expectLater(
          db.rawUpdate("UPDATE $table SET recorded_at_utc = 'x'"),
          throwsA(isA<DatabaseException>()),
          reason: table,
        );
      }
      await db.delete(DatabaseTables.chartCorrections);
      for (final table in _newTables) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    });

    test('an effect must name its correction', () async {
      final store = SqliteCorrectionEffectStore(app);
      await expectLater(
        store.record('missing', [
          _effect(CorrectionEffectKind.retracted, cause: 'missing'),
        ]),
        throwsA(isA<DatabaseException>()),
      );
      expect(await store.effects(), isEmpty);
      expect(await store.processedEntryIds(), isEmpty);
    });

    test('the ledger reads the arrival when it was recorded', () async {
      await db.insert(DatabaseTables.chartCorrections, {
        ..._correction('c2'),
        'received_at_utc': '2026-12-09T07:00:00.000Z',
      });
      final ledger = await SqliteChartCorrectionStore(app).ledger();
      expect(ledger.byId('c1')!.arrivedLater, isFalse);
      expect(ledger.byId('c2')!.receivedAtUtc, DateTime.utc(2026, 12, 9, 7));
      expect(ledger.byId('c2')!.arrivedLater, isTrue);
    });
  });

  test('backups carry the three tables; older backups restore without them '
      '(effects are worked out again)', () {
    final portable = {
      for (final c in BackupCoverageContract.portableTables) c.table: c,
    };
    for (final table in _newTables) {
      expect(portable[table]?.requiredInEveryBackup, isFalse, reason: table);
      expect(SqliteRestoreExecutor.optionalTables, contains(table));
      expect(SqliteRestoreExecutor.clearedWhenAbsentTables, contains(table));
    }
    expect(
      portable[DatabaseTables.chartCorrections]!.columnsAddedLater,
      contains('received_at_utc'),
    );
    final order = SqliteRestoreExecutor.optionalTables;
    for (final table in _newTables) {
      expect(
        order.indexOf(table),
        greaterThan(order.indexOf(DatabaseTables.chartCorrections)),
      );
    }
  });
}

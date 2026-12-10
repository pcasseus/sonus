import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/schema/sonus100_schema.dart';
import '../../domain/models/chart_entity_snapshot.dart';
import '../../domain/models/chart_movement.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/sonus100_week.dart';

/// When the Sonus 100's recorded history began on this device and the
/// latest week close recorded.
class Sonus100HistoryState {
  const Sonus100HistoryState({
    required this.activatedAtUtc,
    required this.firstWeekStartUtc,
    this.recordedThroughUtc,
  });

  final DateTime activatedAtUtc;

  /// The week in progress when the history began: the first one recorded,
  /// at its close. Earlier weeks are never recorded.
  final DateTime firstWeekStartUtc;

  /// The end of the latest week recorded.
  final DateTime? recordedThroughUtc;
}

/// A recorded week, without its entries.
class Sonus100RecordedWeek {
  const Sonus100RecordedWeek({
    required this.chartType,
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.recordedAtUtc,
    required this.sourcePlayCount,
    required this.correctionCount,
  });

  final ChartType chartType;
  final DateTime weekStartUtc;
  final DateTime weekEndUtc;
  final DateTime recordedAtUtc;
  final int sourcePlayCount;
  final int correctionCount;
}

/// A week to record: both charts at one close.
class Sonus100WeekRecord {
  const Sonus100WeekRecord({
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.charts,
  });

  final DateTime weekStartUtc;
  final DateTime weekEndUtc;
  final Map<ChartType, Sonus100ChartRecord> charts;
}

class Sonus100ChartRecord {
  const Sonus100ChartRecord({
    required this.entries,
    required this.sourcePlayCount,
    required this.correctionCount,
  });

  final List<Sonus100WeekEntry> entries;
  final int sourcePlayCount;
  final int correctionCount;
}

/// Where the Sonus 100's recorded weeks are kept (App Update 1.5, B7).
abstract interface class Sonus100HistoryStore {
  /// Changes whenever a backup is restored.
  int get restoreGeneration;

  Future<Sonus100HistoryState?> readState();

  /// Begins the history at [nowUtc] unless it has begun; returns the state
  /// either way.
  Future<Sonus100HistoryState> begin({
    required DateTime nowUtc,
    required DateTime firstWeekStartUtc,
  });

  Future<List<Sonus100RecordedWeek>> recordedWeeks(ChartType chartType);

  Future<List<Sonus100WeekEntry>> entries(
    ChartType chartType,
    DateTime weekStartUtc,
  );

  /// Writes [weeks] (consecutive, oldest first) once each and moves the
  /// state to the last. A week already stored is kept as it is. Nothing is
  /// written when a backup was restored since [restoreGeneration] was read
  /// or another pass recorded them first. Returns the weeks written.
  Future<int> record(
    List<Sonus100WeekRecord> weeks, {
    required int restoreGeneration,
    required DateTime recordedAtUtc,
    required int rulesVersion,
  });
}

class SqliteSonus100HistoryStore implements Sonus100HistoryStore {
  const SqliteSonus100HistoryStore(this.database);

  final AppDatabase database;

  static const _snapshots = Sonus100Schema.snapshotsTable;
  static const _entries = Sonus100Schema.entriesTable;
  static const _state = Sonus100Schema.stateTable;

  @override
  int get restoreGeneration => database.mutationCoordinator.restoreGeneration;

  @override
  Future<Sonus100HistoryState?> readState() async {
    final db = await database.database;
    return _stateOf(await db.query(_state, where: 'id = 1'));
  }

  @override
  Future<Sonus100HistoryState> begin({
    required DateTime nowUtc,
    required DateTime firstWeekStartUtc,
  }) => database.transaction((txn) async {
    await txn.insert(_state, {
      'id': 1,
      'activated_at_utc': nowUtc.toUtc().toIso8601String(),
      'first_week_start_utc': firstWeekStartUtc.toUtc().toIso8601String(),
      'recorded_through_utc': null,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    return _stateOf(await txn.query(_state, where: 'id = 1'))!;
  });

  @override
  Future<List<Sonus100RecordedWeek>> recordedWeeks(ChartType chartType) async {
    final db = await database.database;
    final rows = await db.query(
      _snapshots,
      where: 'chart_type = ?',
      whereArgs: [chartType.name],
      orderBy: 'week_start_utc DESC',
    );
    return [
      for (final row in rows)
        Sonus100RecordedWeek(
          chartType: chartType,
          weekStartUtc: _utc(row['week_start_utc']),
          weekEndUtc: _utc(row['week_end_utc']),
          recordedAtUtc: _utc(row['recorded_at_utc']),
          sourcePlayCount: row['source_play_count']! as int,
          correctionCount: row['correction_count']! as int,
        ),
    ];
  }

  @override
  Future<List<Sonus100WeekEntry>> entries(
    ChartType chartType,
    DateTime weekStartUtc,
  ) async {
    final db = await database.database;
    final rows = await db.query(
      _entries,
      where: 'chart_type = ? AND week_start_utc = ?',
      whereArgs: [chartType.name, weekStartUtc.toUtc().toIso8601String()],
      orderBy: 'rank ASC',
    );
    return [
      for (final row in rows)
        Sonus100WeekEntry(
          rank: row['rank']! as int,
          entity: ChartEntitySnapshot(
            entityId: row['entity_id']! as String,
            title: row['title']! as String,
            artistId: row['artist_id'] as String?,
            artistName: row['artist_name']! as String,
            albumTitle: row['album_title'] as String?,
          ),
          lifetimeStreams: row['lifetime_streams']! as int,
          previousRank: row['previous_rank'] as int?,
          movement: ChartMovement.values.byName(row['movement']! as String),
          peakRank: row['peak_rank']! as int,
          weeksOnChart: row['weeks_on_chart']! as int,
        ),
    ];
  }

  @override
  Future<int> record(
    List<Sonus100WeekRecord> weeks, {
    required int restoreGeneration,
    required DateTime recordedAtUtc,
    required int rulesVersion,
  }) {
    if (weeks.isEmpty) return Future.value(0);
    return database.transaction((txn) async {
      if (restoreGeneration != this.restoreGeneration) return 0;
      final state = _stateOf(await txn.query(_state, where: 'id = 1'));
      if (state == null) return 0;
      final through = state.recordedThroughUtc;
      var written = 0;
      DateTime? last;
      for (final week in weeks) {
        // Recorded by another pass already: never again.
        if (through != null && !week.weekEndUtc.isAfter(through)) continue;
        if (week.weekStartUtc.isBefore(state.firstWeekStartUtc)) continue;
        for (final MapEntry(key: type, value: chart) in week.charts.entries) {
          final start = week.weekStartUtc.toUtc().toIso8601String();
          final inserted = await txn.insert(_snapshots, {
            'chart_type': type.name,
            'week_start_utc': start,
            'week_end_utc': week.weekEndUtc.toUtc().toIso8601String(),
            'recorded_at_utc': recordedAtUtc.toUtc().toIso8601String(),
            'rules_version': rulesVersion,
            'source_play_count': chart.sourcePlayCount,
            'correction_count': chart.correctionCount,
            'entry_count': chart.entries.length,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          // A week already stored (a restored backup) is kept as it is.
          if (inserted == 0) continue;
          final batch = txn.batch();
          for (final entry in chart.entries) {
            batch.insert(_entries, {
              'chart_type': type.name,
              'week_start_utc': start,
              'rank': entry.rank,
              'entity_id': entry.entity.entityId,
              'title': entry.entity.title,
              'artist_id': entry.entity.artistId,
              'artist_name': entry.entity.artistName,
              'album_title': entry.entity.albumTitle,
              'lifetime_streams': entry.lifetimeStreams,
              'previous_rank': entry.previousRank,
              'movement': entry.movement.name,
              'peak_rank': entry.peakRank,
              'weeks_on_chart': entry.weeksOnChart,
            });
          }
          await batch.commit(noResult: true);
        }
        written++;
        last = week.weekEndUtc;
      }
      if (last != null) {
        await txn.update(_state, {
          'recorded_through_utc': last.toUtc().toIso8601String(),
        }, where: 'id = 1');
      }
      return written;
    });
  }

  static DateTime _utc(Object? value) =>
      DateTime.parse(value! as String).toUtc();

  static Sonus100HistoryState? _stateOf(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return null;
    final row = rows.single;
    final activated = DateTime.tryParse(
      row['activated_at_utc'] as String? ?? '',
    );
    final first = DateTime.tryParse(
      row['first_week_start_utc'] as String? ?? '',
    );
    if (activated == null || first == null) return null;
    final through = row['recorded_through_utc'] as String?;
    return Sonus100HistoryState(
      activatedAtUtc: activated.toUtc(),
      firstWeekStartUtc: first.toUtc(),
      recordedThroughUtc: through == null
          ? null
          : DateTime.tryParse(through)?.toUtc(),
    );
  }
}

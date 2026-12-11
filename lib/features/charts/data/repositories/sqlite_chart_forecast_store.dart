import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../domain/forecast/chart_forecast.dart';
import '../../domain/models/chart_type.dart';

/// One published edition, without its entries.
class ForecastEditionSummary {
  const ForecastEditionSummary({
    required this.chartType,
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.edition,
    required this.generatedAtUtc,
    required this.status,
    required this.entryCount,
  });

  final ChartType chartType;
  final DateTime weekStartUtc;
  final DateTime weekEndUtc;
  final ForecastEdition edition;
  final DateTime generatedAtUtc;
  final ForecastStatus status;
  final int entryCount;
}

abstract interface class ChartForecastStore {
  /// Publishes [forecast] once. Returns false, changing nothing, when that
  /// edition of that week was already published with positions: such an
  /// edition is never overwritten. An edition published without enough
  /// listening holds no positions and gives way to a [ForecastStatus.ready]
  /// one.
  Future<bool> publish(ChartForecast forecast);

  /// Every published edition of [chartType], newest week first, editions
  /// in publishing order.
  Future<List<ForecastEditionSummary>> editions(ChartType chartType);

  Future<ChartForecast?> read(
    ChartType chartType,
    DateTime weekStartUtc,
    ForecastEdition edition,
  );
}

/// Sonus App Update 1.6 (database version 54): published forecast editions,
/// apart from the official chart tables. Rows are read-only (triggers).
class SqliteChartForecastStore implements ChartForecastStore {
  SqliteChartForecastStore(this._database);

  final AppDatabase _database;

  static const _snapshots = DatabaseTables.chartForecastSnapshots;
  static const _entries = DatabaseTables.chartForecastEntries;

  @override
  Future<bool> publish(ChartForecast forecast) =>
      _database.transaction((txn) async {
        final key = [
          forecast.chartType.name,
          _iso(forecast.weekStartUtc),
          forecast.edition.storageName,
        ];
        const match = 'chart_type = ? AND week_start_utc = ? AND edition = ?';
        final existing = await txn.query(
          _snapshots,
          columns: ['status'],
          where: match,
          whereArgs: key,
        );
        if (existing.isNotEmpty) {
          final empty =
              existing.single['status'] == ForecastStatus.insufficientData.name;
          if (!empty || forecast.status != ForecastStatus.ready) return false;
          // Deleting is allowed; only changing a published row is not.
          await txn.delete(_snapshots, where: match, whereArgs: key);
        }
        await txn.insert(_snapshots, {
          'chart_type': key[0],
          'week_start_utc': key[1],
          'edition': key[2],
          'week_end_utc': _iso(forecast.weekEndUtc),
          'generated_at_utc': _iso(forecast.generatedAtUtc),
          'rules_version': forecast.rulesVersion,
          'chart_size': forecast.chartSize,
          'status': forecast.status.name,
          'week_play_count': forecast.weekPlayCount,
          'entry_count': forecast.entries.length,
        });
        final batch = txn.batch();
        for (final e in forecast.entries) {
          batch.insert(_entries, {
            'chart_type': key[0],
            'week_start_utc': key[1],
            'edition': key[2],
            'rank': e.rank,
            'entity_id': e.entityId,
            'title': e.title,
            'artist_id': e.artistId,
            'artist_name': e.artistName,
            'album_title': e.albumTitle,
            'current_total': e.currentTotal,
            'projected_total': e.projectedTotal,
            'low_total': e.lowTotal,
            'high_total': e.highTotal,
            'best_rank': e.bestRank,
            'worst_rank': e.worstRank,
            'week_streams': e.weekStreams,
            'previous_rank': e.previousRank,
            'peak_rank': e.peakRank,
            'weeks_on_chart': e.weeksOnChart,
            'movement': e.movement.name,
          });
        }
        await batch.commit(noResult: true);
        return true;
      });

  @override
  Future<List<ForecastEditionSummary>> editions(ChartType chartType) async {
    final db = await _database.database;
    final rows = await db.query(
      _snapshots,
      where: 'chart_type = ?',
      whereArgs: [chartType.name],
      orderBy: 'week_start_utc DESC, generated_at_utc ASC',
    );
    final out = [
      for (final row in rows)
        if (ForecastEdition.fromStorage(row['edition']) case final edition?)
          ForecastEditionSummary(
            chartType: chartType,
            weekStartUtc: _time(row['week_start_utc']),
            weekEndUtc: _time(row['week_end_utc']),
            edition: edition,
            generatedAtUtc: _time(row['generated_at_utc']),
            status: _status(row['status']),
            entryCount: (row['entry_count']! as num).toInt(),
          ),
    ];
    // Newest week first; a week's editions in publishing order.
    out.sort((a, b) {
      final byWeek = b.weekStartUtc.compareTo(a.weekStartUtc);
      return byWeek != 0 ? byWeek : a.edition.index.compareTo(b.edition.index);
    });
    return out;
  }

  @override
  Future<ChartForecast?> read(
    ChartType chartType,
    DateTime weekStartUtc,
    ForecastEdition edition,
  ) async {
    final db = await _database.database;
    final args = [chartType.name, _iso(weekStartUtc), edition.storageName];
    const where = 'chart_type = ? AND week_start_utc = ? AND edition = ?';
    final heads = await db.query(_snapshots, where: where, whereArgs: args);
    if (heads.isEmpty) return null;
    final head = heads.single;
    final rows = await db.query(
      _entries,
      where: where,
      whereArgs: args,
      orderBy: 'rank ASC',
    );
    return ChartForecast(
      chartType: chartType,
      edition: edition,
      weekStartUtc: _time(head['week_start_utc']),
      weekEndUtc: _time(head['week_end_utc']),
      generatedAtUtc: _time(head['generated_at_utc']),
      status: _status(head['status']),
      chartSize: (head['chart_size']! as num).toInt(),
      weekPlayCount: (head['week_play_count']! as num).toInt(),
      rulesVersion: (head['rules_version']! as num).toInt(),
      entries: [for (final row in rows) _entry(row)],
    );
  }

  static ForecastEntry _entry(Map<String, Object?> row) {
    int i(String k) => (row[k]! as num).toInt();
    int? n(String k) => (row[k] as num?)?.toInt();
    return ForecastEntry(
      rank: i('rank'),
      entityId: row['entity_id']! as String,
      title: row['title']! as String,
      artistId: row['artist_id'] as String?,
      artistName: row['artist_name'] as String?,
      albumTitle: row['album_title'] as String?,
      currentTotal: i('current_total'),
      projectedTotal: i('projected_total'),
      lowTotal: i('low_total'),
      highTotal: i('high_total'),
      bestRank: i('best_rank'),
      worstRank: i('worst_rank'),
      weekStreams: i('week_streams'),
      previousRank: n('previous_rank'),
      peakRank: n('peak_rank'),
      weeksOnChart: i('weeks_on_chart'),
      movement: ForecastMovement.values.firstWhere(
        (m) => m.name == row['movement'],
        orElse: () => ForecastMovement.same,
      ),
    );
  }

  static ForecastStatus _status(Object? name) =>
      name == 'ready' ? ForecastStatus.ready : ForecastStatus.insufficientData;

  static String _iso(DateTime t) => t.toUtc().toIso8601String();
  static DateTime _time(Object? v) => DateTime.parse(v! as String).toUtc();
}

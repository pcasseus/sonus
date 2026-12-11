import '../../charts/application/services/sonus100_history_service.dart';
import '../../charts/domain/models/chart_type.dart';
import '../../charts/domain/models/sonus100_week.dart';
import '../../library/data/repositories/merge_history_remap.dart';
import '../domain/listening_facts.dart';

/// App Update 1.6 device QA: Living Playlists, the Records Ledger and Sonus
/// Base read the Sonus 100 itself, the lifetime standings at each week's
/// close, as its chart history shows them. (They first read the
/// weekly-streams charts, where a lifetime No. 2 could read "No. 30".)
abstract final class Sonus100ChartWeeks {
  /// A week recorded before a merge can still name the merged-away
  /// duplicate: [remap] follows it to the song or release that remains, and
  /// two duplicates on one week count once, at the better place.
  static Future<List<FinalizedChartWeek>> read(
    Sonus100HistoryService history,
    ChartType chartType, {
    MergeHistoryRemap? remap,
  }) async {
    final chain = chartType == ChartType.albums ? 'albums' : 'songs';
    return [
      for (final week in await history.weeks(chartType))
        FinalizedChartWeek(
          weekStartUtc: week.weekStartUtc,
          weekEndUtc: week.weekEndUtc,
          entries: _entries(week.entries, remap, chain),
        ),
    ];
  }

  static List<FinalizedChartEntry> _entries(
    List<Sonus100WeekEntry> entries,
    MergeHistoryRemap? remap,
    String chain,
  ) {
    final seen = <String>{};
    final out = <FinalizedChartEntry>[];
    for (final e in entries) {
      if (e.rank > 100) continue;
      final original = e.entity.entityId;
      final id = remap?.chains.resolveValue(chain, original) ?? original;
      if (!seen.add(id)) continue;
      out.add(
        FinalizedChartEntry(
          entityId: id,
          rank: e.rank,
          title: e.entity.title,
          artistId: e.entity.artistId,
          artistName: e.entity.artistName,
          albumTitle: e.entity.albumTitle,
        ),
      );
    }
    return out;
  }
}

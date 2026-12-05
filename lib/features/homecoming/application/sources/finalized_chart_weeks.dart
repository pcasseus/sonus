import 'package:flutter/foundation.dart';

import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/repositories/chart_repository.dart';
import '../services/magazine_cover_service.dart';

/// The finalized weekly charts Home reads (the shared read contract,
/// Phase 3): the Sonus Hot 100 and the Albums & EPs chart, newest week
/// first, exactly as stored.
@immutable
class FinalizedChartWeeks {
  const FinalizedChartWeeks({this.hot100 = const [], this.albums = const []});

  static const FinalizedChartWeeks none = FinalizedChartWeeks();

  /// Finalized Sonus Hot 100 weeks, newest first.
  final List<ChartSnapshot> hot100;

  /// Finalized Albums & EPs weeks, newest first.
  final List<ChartSnapshot> albums;

  /// The chart history the cover rules read (D1: only finalized weeks).
  MagazineChartHistory get forCovers =>
      MagazineChartHistory(hot100: hot100, albums: albums);
}

/// Reads finalized chart weeks for Home. Read-only: it never builds,
/// finalizes, reconciles or writes a chart.
abstract interface class FinalizedChartWeeksReader {
  Future<FinalizedChartWeeks> read();
}

/// Reads finalized weeks straight from the chart store, so Home never
/// depends on the Hot 100 page's controller: its loading, its selected
/// chart type or the week it shows.
///
/// Weeks are finalized by the existing Charts pipeline only. A week still
/// being finalized simply appears on the next read.
class RepositoryFinalizedChartWeeksReader implements FinalizedChartWeeksReader {
  const RepositoryFinalizedChartWeeksReader(
    this._charts, {
    this.weeks = defaultWeeks,
  });

  /// Enough weeks for the latest Bulletin and for cover chart facts, which
  /// come only from weeks ending in the current or the previous month (D1).
  static const int defaultWeeks = 12;

  final ChartRepository _charts;

  /// The newest finalized weeks read per chart.
  final int weeks;

  @override
  Future<FinalizedChartWeeks> read() async {
    final hot100 = await _charts.getHistory(ChartType.songs, limit: weeks);
    final albums = await _charts.getHistory(ChartType.albums, limit: weeks);
    return FinalizedChartWeeks(
      hot100: _finalized(hot100, ChartType.songs),
      albums: _finalized(albums, ChartType.albums),
    );
  }

  /// Only finalized weeks of [type], newest first (the store already
  /// returns them so; kept explicit so a live week can never be shown).
  static List<ChartSnapshot> _finalized(
    List<ChartSnapshot> snapshots,
    ChartType type,
  ) {
    final kept = [
      for (final snapshot in snapshots)
        if (snapshot.chartType == type && snapshot.isFinalized) snapshot,
    ]..sort((a, b) => b.weekStartUtc.compareTo(a.weekStartUtc));
    return List.unmodifiable(kept);
  }
}

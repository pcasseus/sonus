import '../models/chart_type.dart';
import 'chart_forecast_engine.dart';

/// Sonus App Update 1.6: Sonus 100 forecasting.
///
/// A forecast projects where the lifetime Sonus 100 (or the album chart)
/// will stand at the coming week close. Three editions are published per
/// chart week; each is a read-only snapshot, never written into the
/// official charts, which stay the historical authority.

/// The three editions of a week, by the day of the chart week they are
/// published on. The chart week starts Sunday 00:00 local and closes the
/// next Sunday 00:00 ([ChartWeekResolver]), so the final edition is the
/// last full day before the close: Saturday.
enum ForecastEdition {
  early('Early Forecast', 'MONDAY'),
  midweek('Midweek Forecast', 'WEDNESDAY'),
  finalPredictions('Final Predictions', 'SATURDAY');

  const ForecastEdition(this.title, this.dayLabel);

  final String title;
  final String dayLabel;

  /// Stored name (`chart_forecast_snapshots.edition`); never renamed.
  String get storageName => switch (this) {
    ForecastEdition.early => 'early',
    ForecastEdition.midweek => 'midweek',
    ForecastEdition.finalPredictions => 'final',
  };

  static ForecastEdition? fromStorage(Object? name) {
    for (final e in values) {
      if (e.storageName == name) return e;
    }
    return null;
  }

  /// Days after the week's start the edition is published, for a week of
  /// [daysInWeek] calendar days: Monday, Wednesday, and the last day.
  int dayOffset(int daysInWeek) => switch (this) {
    ForecastEdition.early => 1,
    ForecastEdition.midweek => 3,
    ForecastEdition.finalPredictions => daysInWeek - 1,
  };
}

enum ForecastStatus { ready, insufficientData }

enum ForecastMovement { newEntry, reentry, up, down, same }

/// How sure a projection is, from how many places it could fall within.
enum ForecastConfidence {
  high('Likely'),
  medium('Possible'),
  low('Uncertain');

  const ForecastConfidence(this.label);
  final String label;

  static ForecastConfidence of(int bestRank, int worstRank) {
    final spread = worstRank - bestRank;
    if (spread <= 2) return ForecastConfidence.high;
    if (spread <= 8) return ForecastConfidence.medium;
    return ForecastConfidence.low;
  }
}

class ForecastEntry {
  const ForecastEntry({
    required this.rank,
    required this.entityId,
    required this.title,
    required this.currentTotal,
    required this.projectedTotal,
    required this.lowTotal,
    required this.highTotal,
    required this.bestRank,
    required this.worstRank,
    required this.weekStreams,
    required this.weeksOnChart,
    required this.movement,
    this.artistId,
    this.artistName,
    this.albumTitle,
    this.previousRank,
    this.peakRank,
  });

  /// Projected position at the close.
  final int rank;
  final String entityId;
  final String title;
  final String? artistId;
  final String? artistName;
  final String? albumTitle;

  /// Lifetime streams when the edition was published.
  final int currentTotal;

  /// Projected lifetime streams at the close, and the likely range.
  final int projectedTotal;
  final int lowTotal;
  final int highTotal;

  /// The best and worst positions the range allows.
  final int bestRank;
  final int worstRank;

  /// Streams so far this chart week when published.
  final int weekStreams;

  /// Official position at the previous close; null when off the chart.
  final int? previousRank;

  /// Official peak and weeks on chart before this week.
  final int? peakRank;
  final int weeksOnChart;
  final ForecastMovement movement;

  ForecastConfidence get confidence =>
      ForecastConfidence.of(bestRank, worstRank);

  /// Places up (positive) or down from the previous close.
  int? get placesMoved => previousRank == null ? null : previousRank! - rank;

  /// Would be its best position yet.
  bool get projectsNewPeak => peakRank == null || rank < peakRank!;

  bool get isPossibleDebut => movement == ForecastMovement.newEntry;
  bool get isPossibleReentry => movement == ForecastMovement.reentry;
}

class ChartForecast {
  const ChartForecast({
    required this.chartType,
    required this.edition,
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.generatedAtUtc,
    required this.status,
    required this.chartSize,
    required this.weekPlayCount,
    required this.entries,
    this.rulesVersion = ForecastRules.version,
  });

  final ChartType chartType;
  final ForecastEdition edition;
  final DateTime weekStartUtc;
  final DateTime weekEndUtc;
  final DateTime generatedAtUtc;
  final ForecastStatus status;

  /// The chart's official size (Top 100 for songs and albums).
  final int chartSize;

  /// Qualified plays this week when published.
  final int weekPlayCount;
  final int rulesVersion;

  /// Rank ascending.
  final List<ForecastEntry> entries;

  bool get isReady => status == ForecastStatus.ready;

  /// The gap in projected streams to the position above, or null at No. 1.
  int? gapAbove(ForecastEntry entry) {
    final i = entries.indexOf(entry);
    if (i <= 0) return null;
    return entries[i - 1].projectedTotal - entry.projectedTotal;
  }
}

/// The projection rules ([ChartForecastEngine]).
abstract final class ForecastRules {
  /// Bumped when the projection rules change, so each stored edition says
  /// which rules made it.
  static const int version = 1;
}

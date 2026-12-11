import 'dart:math' as math;

import '../models/chart_entity_snapshot.dart';
import '../models/chart_type.dart';
import '../models/chart_week.dart';
import '../services/chart_ranking_engine.dart';
import '../services/lifetime_week_replay.dart';
import 'chart_forecast.dart';

/// Projects the lifetime chart at a week's close (Sonus App Update 1.6).
///
/// Deterministic and documented, never a guess dressed as a fact:
///
/// 1. **Now.** Each entity's lifetime total as of publishing, by the
///    lifetime Sonus 100's own rule (plays and corrections in time order,
///    never below zero).
/// 2. **Pace.** Its streaming rate is this week's plays per elapsed day,
///    steadied by the previous [baselineDays] days' daily average counted
///    as [baselineWeightDays] days of evidence: early in the week the
///    baseline leads; by Saturday this week's listening does.
/// 3. **Projection.** Total at the close = now + rate x days left.
/// 4. **Range.** Streams still to come are treated as a count with
///    variance [varianceFactor] x the expected count; the likely range is
///    the projection +/- [rangeZ] standard deviations (about 80%).
/// 5. **Order.** Projected total, then current total, then who reached it
///    first, then id, like the chart itself. Best and worst places come
///    from where the range sits among everyone else's range.
///
/// With too little listening ([minimumPlays] plays in the last four weeks
/// and this week, or fewer than [minimumEntities] ranked entities) the
/// edition is published as insufficient data, with no positions.
class ChartForecastEngine {
  const ChartForecastEngine({
    this.chartSize = ChartRankingEngine.officialChartLimit,
    this.replay = const LifetimeWeekReplay(),
  });

  static const int baselineDays = 28;
  static const double baselineWeightDays = 2;
  static const double varianceFactor = 1.5;
  static const double rangeZ = 1.28;
  static const int minimumPlays = 10;
  static const int minimumEntities = 10;

  final int chartSize;
  final LifetimeWeekReplay replay;

  ChartForecast project({
    required ChartType chartType,
    required ForecastEdition edition,
    required ChartWeek week,
    required DateTime nowUtc,
    required List<ChartRankingEvent> events,
    required Map<String, ChartEntitySnapshot> entities,
  }) {
    final now = nowUtc.toUtc();
    final eligible = entities.keys.toSet();
    final ordered = events.toList(growable: false)
      ..sort(ChartRankingEvent.chronological);

    // The previous official close: positions, peaks, weeks and history.
    final closes = replay.run(
      events: ordered,
      throughUtc: week.startUtc,
      eligibleEntityIds: eligible,
    );
    final lastClose = closes.isEmpty ? null : closes.last;
    final previous = {
      for (final s in lastClose?.standings ?? const <LifetimeWeekStanding>[])
        s.entityId: s,
    };
    final everCharted = <String>{};
    final peak = <String, int>{};
    final weeksOn = <String, int>{};
    for (final close in closes) {
      for (final s in close.standings) {
        everCharted.add(s.entityId);
        peak[s.entityId] = s.peakRank;
        weeksOn[s.entityId] = s.weeksOnChart;
      }
    }

    // Totals now, this week's plays and the baseline.
    final totals = <String, int>{};
    final reached = <String, DateTime>{};
    final weekPlays = <String, int>{};
    final baselinePlays = <String, int>{};
    final baselineStart = week.startUtc.subtract(
      const Duration(days: baselineDays),
    );
    var weekPlayCount = 0;
    var recentPlayCount = 0;
    for (final event in ordered) {
      final at = event.qualifiedAt.toUtc();
      if (at.isAfter(now)) break;
      final id = event.entityId;
      final next = (totals[id] ?? 0) + event.countDelta;
      totals[id] = next < 0 ? 0 : next;
      reached[id] = at;
      if (event.isCorrection) continue;
      if (!at.isBefore(week.startUtc)) {
        weekPlays[id] = (weekPlays[id] ?? 0) + 1;
        weekPlayCount++;
        recentPlayCount++;
      } else if (!at.isBefore(baselineStart)) {
        baselinePlays[id] = (baselinePlays[id] ?? 0) + 1;
        recentPlayCount++;
      }
    }

    final elapsedDays = _days(now.difference(week.startUtc)).clamp(0.0, 7.0);
    final remainingDays = _days(week.endUtc.difference(now)).clamp(0.0, 7.0);

    final candidates = <_Projection>[];
    for (final MapEntry(key: id, value: total) in totals.entries) {
      if (!eligible.contains(id)) continue;
      final baselineRate = (baselinePlays[id] ?? 0) / baselineDays;
      final rate =
          ((weekPlays[id] ?? 0) + baselineRate * baselineWeightDays) /
          (elapsedDays + baselineWeightDays);
      final expected = rate * remainingDays;
      if (total <= 0 && expected <= 0) continue;
      final sd = math.sqrt(expected * varianceFactor);
      candidates.add(
        _Projection(
          id: id,
          current: total,
          mean: total + expected,
          low: total + math.max(0, expected - rangeZ * sd),
          high: total + expected + rangeZ * sd,
          reachedAt: reached[id]!,
        ),
      );
    }
    candidates.sort((a, b) {
      final byMean = b.mean.compareTo(a.mean);
      if (byMean != 0) return byMean;
      final byCurrent = b.current.compareTo(a.current);
      if (byCurrent != 0) return byCurrent;
      final byReached = a.reachedAt.compareTo(b.reachedAt);
      return byReached != 0 ? byReached : a.id.compareTo(b.id);
    });

    final insufficient =
        recentPlayCount < minimumPlays || candidates.length < minimumEntities;
    if (insufficient) {
      return ChartForecast(
        chartType: chartType,
        edition: edition,
        weekStartUtc: week.startUtc,
        weekEndUtc: week.endUtc,
        generatedAtUtc: now,
        status: ForecastStatus.insufficientData,
        chartSize: chartSize,
        weekPlayCount: weekPlayCount,
        entries: const [],
      );
    }

    // Best and worst places: how many others are surely ahead (their low
    // above this high) and how many could be ahead (their high above this
    // low).
    final lows = [for (final c in candidates) c.low]..sort();
    final highs = [for (final c in candidates) c.high]..sort();
    int countAbove(List<double> sorted, double value) =>
        sorted.length - _upperBound(sorted, value);

    final entries = <ForecastEntry>[];
    for (final (i, c) in candidates.take(chartSize).indexed) {
      final rank = i + 1;
      final surelyAhead = countAbove(lows, c.high);
      final mayBeAhead = countAbove(highs, c.low) - (c.high > c.low ? 1 : 0);
      final best = math.min<int>(rank, 1 + surelyAhead);
      final worst = math.max(rank, 1 + math.max<int>(0, mayBeAhead));
      final entity = entities[c.id]!;
      final before = previous[c.id];
      entries.add(
        ForecastEntry(
          rank: rank,
          entityId: c.id,
          title: entity.title,
          artistId: entity.artistId,
          artistName: entity.artistName,
          albumTitle: entity.albumTitle,
          currentTotal: c.current,
          projectedTotal: c.mean.round(),
          lowTotal: c.low.floor(),
          highTotal: c.high.ceil(),
          bestRank: best,
          worstRank: worst,
          weekStreams: weekPlays[c.id] ?? 0,
          previousRank: before?.rank,
          peakRank: peak[c.id],
          weeksOnChart: weeksOn[c.id] ?? 0,
          movement: before == null
              ? (everCharted.contains(c.id)
                    ? ForecastMovement.reentry
                    : ForecastMovement.newEntry)
              : rank < before.rank
              ? ForecastMovement.up
              : rank > before.rank
              ? ForecastMovement.down
              : ForecastMovement.same,
        ),
      );
    }
    return ChartForecast(
      chartType: chartType,
      edition: edition,
      weekStartUtc: week.startUtc,
      weekEndUtc: week.endUtc,
      generatedAtUtc: now,
      status: ForecastStatus.ready,
      chartSize: chartSize,
      weekPlayCount: weekPlayCount,
      entries: List.unmodifiable(entries),
    );
  }

  static double _days(Duration d) => d.inSeconds / Duration.secondsPerDay;

  /// The index of the first value greater than [value].
  static int _upperBound(List<double> sorted, double value) {
    var lo = 0;
    var hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (sorted[mid] <= value) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

class _Projection {
  _Projection({
    required this.id,
    required this.current,
    required this.mean,
    required this.low,
    required this.high,
    required this.reachedAt,
  });

  final String id;
  final int current;
  final double mean;
  final double low;
  final double high;
  final DateTime reachedAt;
}

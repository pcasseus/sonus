// ignore_for_file: prefer_initializing_formals

import '../models/chart_movement.dart';
import '../models/chart_week.dart';
import 'chart_ranking_engine.dart';
import 'chart_week_resolver.dart';

/// An entity's place in the lifetime standings at one week's close.
class LifetimeWeekStanding {
  const LifetimeWeekStanding({
    required this.entityId,
    required this.rank,
    required this.total,
    required this.previousRank,
    required this.movement,
    required this.peakRank,
    required this.weeksOnChart,
  });

  final String entityId;
  final int rank;
  final int total;
  final int? previousRank;
  final ChartMovement movement;
  final int peakRank;
  final int weeksOnChart;
}

/// The lifetime standings at one week's close.
class LifetimeWeekClose {
  const LifetimeWeekClose({
    required this.week,
    required this.standings,
    required this.playCount,
    required this.correctionCount,
  });

  final ChartWeek week;
  final List<LifetimeWeekStanding> standings;

  /// Plays and corrections that had happened by the close.
  final int playCount;
  final int correctionCount;
}

/// Replays plays and corrections to the lifetime standings at each chart
/// week's close (App Update 1.5 Expression, B7).
///
/// A week closes at the chart week boundary, Sunday 00:00 local time
/// ([ChartWeekResolver]); a week that crosses a daylight-saving change is
/// one hour shorter or longer. Ranking is the lifetime Sonus 100's: total
/// descending, then the entity that reached its total first, then the id.
/// A correction changes a total at the instant it was made and never goes
/// below zero; an entity on zero is not ranked.
///
/// Movement compares with the previous week's close. An entity with no
/// place there is a re-entry when it held a place at any earlier close,
/// otherwise new. Peak and weeks on chart count week closes only.
class LifetimeWeekReplay {
  const LifetimeWeekReplay({
    ChartWeekResolver weeks = const ChartWeekResolver(),
    this.limit = ChartRankingEngine.officialChartLimit,
  }) : _weeks = weeks;

  final ChartWeekResolver _weeks;
  final int limit;

  /// Every week close from the week of the first play through the last
  /// week that ended at or before [throughUtc], oldest first. Entities not
  /// in [eligibleEntityIds] (when given) take no place.
  List<LifetimeWeekClose> run({
    required Iterable<ChartRankingEvent> events,
    required DateTime throughUtc,
    Set<String>? eligibleEntityIds,
  }) {
    final ordered = events.toList(growable: false)
      ..sort((a, b) {
        final byTime = a.qualifiedAt.toUtc().compareTo(b.qualifiedAt.toUtc());
        return byTime != 0 ? byTime : a.entityId.compareTo(b.entityId);
      });
    ChartRankingEvent? firstPlay;
    for (final event in ordered) {
      if (!event.isCorrection) {
        firstPlay = event;
        break;
      }
    }
    if (firstPlay == null) return const [];

    final through = throughUtc.toUtc();
    final totals = <String, int>{};
    final reached = <String, DateTime>{};
    final previous = <String, int>{};
    final peaks = <String, int>{};
    final weeksOn = <String, int>{};
    final closes = <LifetimeWeekClose>[];
    var plays = 0;
    var corrections = 0;
    var index = 0;

    var week = _weeks.resolve(firstPlay.qualifiedAt.toLocal());
    while (!week.endUtc.isAfter(through)) {
      final end = week.endUtc;
      while (index < ordered.length &&
          ordered[index].qualifiedAt.toUtc().isBefore(end)) {
        final event = ordered[index++];
        final id = event.entityId;
        final next = (totals[id] ?? 0) + event.countDelta;
        totals[id] = next < 0 ? 0 : next;
        reached[id] = event.qualifiedAt.toUtc();
        if (event.isCorrection) {
          corrections++;
        } else {
          plays++;
        }
      }

      final ranked =
          [
            for (final MapEntry(:key, :value) in totals.entries)
              if (value > 0 &&
                  (eligibleEntityIds == null ||
                      eligibleEntityIds.contains(key)))
                key,
          ]..sort((a, b) {
            final byTotal = totals[b]!.compareTo(totals[a]!);
            if (byTotal != 0) return byTotal;
            final byReached = reached[a]!.compareTo(reached[b]!);
            return byReached != 0 ? byReached : a.compareTo(b);
          });

      final standings = <LifetimeWeekStanding>[];
      final current = <String, int>{};
      for (var i = 0; i < ranked.length && i < limit; i++) {
        final id = ranked[i];
        final rank = i + 1;
        current[id] = rank;
        final before = previous[id];
        final peak = peaks[id] == null || rank < peaks[id]! ? rank : peaks[id]!;
        peaks[id] = peak;
        final onChart = (weeksOn[id] ?? 0) + 1;
        weeksOn[id] = onChart;
        standings.add(
          LifetimeWeekStanding(
            entityId: id,
            rank: rank,
            total: totals[id]!,
            previousRank: before,
            movement: before == null
                ? (onChart > 1 ? ChartMovement.reentry : ChartMovement.newEntry)
                : rank < before
                ? ChartMovement.up
                : rank > before
                ? ChartMovement.down
                : ChartMovement.same,
            peakRank: peak,
            weeksOnChart: onChart,
          ),
        );
      }
      previous
        ..clear()
        ..addAll(current);
      closes.add(
        LifetimeWeekClose(
          week: week,
          standings: List.unmodifiable(standings),
          playCount: plays,
          correctionCount: corrections,
        ),
      );
      week = _weeks.resolve(end.toLocal());
    }
    return List.unmodifiable(closes);
  }
}

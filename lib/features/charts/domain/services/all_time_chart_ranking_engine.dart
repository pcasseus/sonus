import '../models/all_time_ranked_entity.dart';
import '../models/chart_movement.dart';
import 'chart_ranking_engine.dart';

/// Ranks entities by every qualified play they have ever received.
///
/// Totals never reset. Equal totals keep the entity that reached the total
/// first (the incumbent), then fall back to the entity id, so standings never
/// reorder without new listening.
///
/// Peaks and chart entry are replayed from every play, including plays of
/// songs that are now blocked or removed. A position an entity really held
/// stays its peak; blocking another song later never improves it.
///
/// Chart corrections (App Update 1.5 Expression, B7) change a total at the
/// instant they were made: the corrected entity reaches its new total then
/// (so it stands behind others already on that total), a total never goes
/// below zero, an entity on zero takes no place, and a correction never
/// sets a peak or a first appearance, its own or another entity's.
class AllTimeChartRankingEngine {
  const AllTimeChartRankingEngine();

  /// [comparisonStartUtc] is when movement is measured from: the standings
  /// just before it are each entity's previous rank. [eligibleEntityIds]
  /// limits who is ranked now, not the history peaks are replayed from.
  /// [onObserved] hears every Top 200 position change observed on an
  /// entity's own play, oldest first (EXPR-1.5-ACCEPTANCE, the intraday
  /// journey): its rank, when, and the position observed before (null for
  /// its first). Falls caused by others are never observed.
  List<AllTimeRankedEntity> rank({
    required Iterable<ChartRankingEvent> events,
    required DateTime comparisonStartUtc,
    Set<String>? eligibleEntityIds,
    void Function(String entityId, int rank, DateTime at, int? previousRank)?
    onObserved,
  }) {
    final ordered = events.toList(growable: false)..sort(_compareEvents);

    bool isEligible(_LifetimeState state) =>
        eligibleEntityIds == null || eligibleEntityIds.contains(state.entityId);

    final cutoff = comparisonStartUtc.toUtc();
    final states = <String, _LifetimeState>{};
    // Entities per total, so a rank is a count of totals at or above it.
    // A total never exceeds the sum of every increase.
    var maxTotal = 0;
    for (final event in ordered) {
      if (event.countDelta > 0) maxTotal += event.countDelta;
    }
    final totals = _CountTree(maxTotal);
    _Comparison? comparison;

    for (final event in ordered) {
      final at = event.qualifiedAt.toUtc();

      if (comparison == null && !at.isBefore(cutoff)) {
        comparison = _Comparison.of(states.values, isEligible);
        for (final s in states.values) {
          s.priorPeakRank = s.peakRank;
        }
      }

      final state = states.putIfAbsent(
        event.entityId,
        () => _LifetimeState(event.entityId),
      );

      if (state.count > 0) {
        totals.add(state.count, -1);
      }
      final next = state.count + event.countDelta;
      state
        ..count = next < 0 ? 0 : next
        ..reachedAt = at;
      if (state.count > 0) {
        totals.add(state.count, 1);
      }
      if (event.isCorrection || state.count == 0) continue;

      // Everyone else on this total reached it no later than now, so they
      // stay ahead; only this play can improve this entity's rank.
      final rankNow = totals.atLeast(state.count);
      // EXPR-1.5-ACCEPTANCE item 20: the chart journey, from every play
      // (not only those after the cutoff). A position is observed on the
      // entity's own play; a fall (others passing it) is not an observation.
      if (rankNow <= ChartRankingEngine.extendedStandingsLimit) {
        if (state.debutRank == null) {
          state
            ..debutRank = rankNow
            ..debutAt = at;
        }
        if (rankNow <= ChartRankingEngine.officialChartLimit) {
          state.firstHot100EverAt ??= at;
        }
        if (state.observedRank != rankNow) {
          onObserved?.call(state.entityId, rankNow, at, state.observedRank);
          state
            ..priorObservedRank = state.observedRank
            ..priorObservedAt = state.observedAt
            ..observedRank = rankNow
            ..observedAt = at;
        }
      }
      // Ranks only improve on an entity's own plays, so its first play at
      // or after the cutoff with a Top 200 / Top 100 rank is when it
      // appeared there.
      if (!at.isBefore(cutoff)) {
        if (rankNow <= ChartRankingEngine.extendedStandingsLimit &&
            state.firstChartedAt == null) {
          state
            ..firstChartedAt = at
            ..entryRank = rankNow;
        }
        if (rankNow <= ChartRankingEngine.officialChartLimit) {
          state.firstHot100At ??= at;
        }
      }
      if (state.peakRank == null || rankNow < state.peakRank!) {
        state
          ..peakRank = rankNow
          ..peakAchievedAt = at;
      }
    }

    comparison ??= _Comparison.of(states.values, isEligible);

    final standings = _sortedStates(
      states.values.where((state) => state.count > 0 && isEligible(state)),
    );
    final limit = standings.length < ChartRankingEngine.extendedStandingsLimit
        ? standings.length
        : ChartRankingEngine.extendedStandingsLimit;

    return List<AllTimeRankedEntity>.unmodifiable([
      for (var index = 0; index < limit; index++)
        _resultFor(standings[index], index + 1, comparison),
    ]);
  }

  static AllTimeRankedEntity _resultFor(
    _LifetimeState state,
    int rank,
    _Comparison comparison,
  ) {
    final previousRank = comparison.ranks[state.entityId];
    // Corrections never set a peak; an entity always has had a play.
    final peakRank = state.peakRank ?? rank;

    return AllTimeRankedEntity(
      entityId: state.entityId,
      rank: rank,
      lifetimeStreamCount: state.count,
      lastQualifiedAt: state.reachedAt!,
      peakRank: peakRank < rank ? peakRank : rank,
      peakAchievedAt: peakRank < rank
          ? state.peakAchievedAt!
          : state.peakAchievedAt ?? state.reachedAt!,
      previousRank: previousRank,
      priorPeakRank: state.priorPeakRank,
      firstChartedAt: state.firstChartedAt,
      firstHot100At: state.firstHot100At,
      entryRank: state.entryRank,
      debutRank: state.debutRank,
      debutAt: state.debutAt,
      firstHot100EverAt: state.firstHot100EverAt,
      observedRank: state.observedRank,
      observedAt: state.observedAt,
      priorObservedRank: state.priorObservedRank,
      priorObservedAt: state.priorObservedAt,
      movement: _movementFor(
        rank: rank,
        previousRank: previousRank,
        // NEW is a first appearance on the relevant chart: arriving in the
        // Hot 100 needs an earlier Hot 100 position to be a RE-ENTRY, as on
        // the weekly chart (App Update 1.3 movement rules).
        hadCharted: rank <= ChartRankingEngine.officialChartLimit
            ? comparison.chartedHot100.contains(state.entityId)
            : comparison.charted.contains(state.entityId),
      ),
    );
  }

  static ChartMovement _movementFor({
    required int rank,
    required int? previousRank,
    required bool hadCharted,
  }) {
    if (previousRank == null) {
      return hadCharted ? ChartMovement.reentry : ChartMovement.newEntry;
    }
    if (rank < previousRank) {
      return ChartMovement.up;
    }
    if (rank > previousRank) {
      return ChartMovement.down;
    }
    return ChartMovement.same;
  }

  static int _compareEvents(ChartRankingEvent a, ChartRankingEvent b) =>
      ChartRankingEvent.chronological(a, b);

  static int _compareStates(_LifetimeState a, _LifetimeState b) {
    final countComparison = b.count.compareTo(a.count);
    if (countComparison != 0) {
      return countComparison;
    }
    final reachedComparison = a.reachedAt!.compareTo(b.reachedAt!);
    if (reachedComparison != 0) {
      return reachedComparison;
    }
    return a.entityId.compareTo(b.entityId);
  }
}

/// The standings at the comparison start.
class _Comparison {
  const _Comparison({
    required this.ranks,
    required this.charted,
    required this.chartedHot100,
  });

  factory _Comparison.of(
    Iterable<_LifetimeState> states,
    bool Function(_LifetimeState) isEligible,
  ) {
    final standings = _sortedStates(
      states.where((state) => state.count > 0 && isEligible(state)),
    );
    return _Comparison(
      ranks: {
        for (
          var index = 0;
          index < standings.length &&
              index < ChartRankingEngine.extendedStandingsLimit;
          index++
        )
          standings[index].entityId: index + 1,
      },
      // Peaks only improve, so a peak inside the standings means the entity
      // had charted at some point before the comparison start.
      charted: {
        for (final state in states)
          if ((state.peakRank ??
                  ChartRankingEngine.extendedStandingsLimit + 1) <=
              ChartRankingEngine.extendedStandingsLimit)
            state.entityId,
      },
      chartedHot100: {
        for (final state in states)
          if ((state.peakRank ?? ChartRankingEngine.officialChartLimit + 1) <=
              ChartRankingEngine.officialChartLimit)
            state.entityId,
      },
    );
  }

  /// Rank among eligible entities, within the extended standings.
  final Map<String, int> ranks;

  /// Entities that had been inside the extended standings before.
  final Set<String> charted;

  /// Entities that had been in the Hot 100 (#1–100) before.
  final Set<String> chartedHot100;
}

List<_LifetimeState> _sortedStates(Iterable<_LifetimeState> states) =>
    states.toList(growable: false)
      ..sort(AllTimeChartRankingEngine._compareStates);

class _LifetimeState {
  _LifetimeState(this.entityId);

  final String entityId;

  int count = 0;
  DateTime? reachedAt;

  int? peakRank;
  DateTime? peakAchievedAt;

  int? priorPeakRank;
  DateTime? firstChartedAt;
  DateTime? firstHot100At;

  /// Rank at [firstChartedAt].
  int? entryRank;

  /// The first position it ever held in the standings, and when.
  int? debutRank;
  DateTime? debutAt;

  /// When it first reached the Hot 100, at any time.
  DateTime? firstHot100EverAt;

  /// The latest position observed on its own play, and the one before it.
  int? observedRank;
  DateTime? observedAt;
  int? priorObservedRank;
  DateTime? priorObservedAt;
}

/// Fenwick tree of how many entities hold each total.
class _CountTree {
  _CountTree(this._maxCount) : _tree = List<int>.filled(_maxCount + 1, 0);

  final int _maxCount;
  final List<int> _tree;
  int _entities = 0;

  void add(int count, int delta) {
    _entities += delta;
    for (var i = count; i <= _maxCount; i += i & -i) {
      _tree[i] += delta;
    }
  }

  /// Entities whose total is at least [count].
  int atLeast(int count) => _entities - _below(count);

  int _below(int count) {
    var sum = 0;
    for (var i = count - 1; i > 0; i -= i & -i) {
      sum += _tree[i];
    }
    return sum;
  }
}

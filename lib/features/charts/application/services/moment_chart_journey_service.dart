// ignore_for_file: prefer_initializing_formals

import '../../../analytics/domain/entities/qualified_play.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../domain/corrections/release_count_corrections.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/services/all_time_chart_ranking_engine.dart';
import '../../domain/services/all_time_history_replay.dart';
import '../../domain/services/chart_ranking_engine.dart';
import '../../domain/services/release_chart_eligibility.dart';

typedef MomentJourneyNow = DateTime Function();

/// The songs the listener blocked, which the all-time chart leaves out of
/// its current ranks.
typedef BlockedSongIds = Future<Set<String>> Function();

/// A song's or release's verified journey on the all-time Sonus chart
/// (App Update 1.1), for a Moment's expanded story.
///
/// Every number comes from replaying the stored qualified plays exactly as
/// the all-time chart ranks them: ranks at completed day closes (local
/// midnight), the best rank ever reached, when it first charted and its
/// completed days. Nothing is smoothed, interpolated or estimated; a day it
/// finished outside the Top 200 is a gap.
class MomentChartJourney {
  const MomentChartJourney({
    required this.chartType,
    required this.entityId,
    required this.days,
    required this.totals,
    this.peakRank,
    this.firstChartedAt,
    this.currentRank,
    this.observations = const [],
  });

  final ChartType chartType;
  final String entityId;

  /// Every completed day since it first charted, oldest first.
  final List<ChartDayStanding> days;
  final ChartDayTotals totals;

  /// The best Top 200 rank it ever reached.
  final int? peakRank;
  final DateTime? firstChartedAt;

  /// Its rank now, after the latest play (null: outside the Top 200), as
  /// the all-time chart ranks it now: songs the listener blocked take no
  /// place (App Update 1.3, REF-1.3-02), so it matches the chart's row.
  /// Provisional and never stored.
  final int? currentRank;

  /// Every Top 200 position observed on its own plays, oldest first
  /// (EXPR-1.5-ACCEPTANCE item 25): replayed from the stored qualified
  /// plays, exactly as the chart ranks them. A fall caused by others is
  /// never an observation, so none is drawn.
  final List<ChartRankObservation> observations;

  /// The observations since local midnight of [nowLocal], oldest first.
  List<ChartRankObservation> intraday(DateTime nowLocal) {
    final local = nowLocal.toLocal();
    final start = DateTime(local.year, local.month, local.day);
    return [
      for (final observation in observations)
        if (!observation.at.toLocal().isBefore(start)) observation,
    ];
  }

  /// How many places a climb must gain to be marked on the journey: one
  /// fixed rule for every song and release (UI polish, 2026-12-11; it was a
  /// device preference of 5, 10 or 15 until then, 10 by default).
  static const int climbMark = 10;

  /// Every marked climb, oldest first: each observation that stands at
  /// least [climbMark] places above the previous position shown on the
  /// journey, measured from that position.
  ///
  /// Within each local day, the previous position shown is the close of the
  /// day before, then each marked climb that day in turn, so a climb's "+N"
  /// is always the difference between two neighbouring ranks on the
  /// timeline. The observations' own `previousRank` is not used: it is the
  /// rank at the entity's own last play and misses every fall caused by
  /// others since, so it understated some climbs, overstated others and
  /// gave re-entries a climb.
  ///
  /// Completed days keep their climbs (1.6 production polish, 2026-12-12):
  /// until then only today's were marked, so a day's climbs vanished at
  /// midnight and the journey went straight from one close to the next.
  /// Every climb is one recorded observation, replayed from the stored
  /// plays; nothing is inferred between them.
  ///
  /// When the close before a day was off the chart (or there is none),
  /// that day's first observation is an entry or re-entry, never a climb;
  /// later climbs that day are measured from the place it entered at.
  List<ChartClimb> climbs() {
    final closes = {
      for (final day in days) _dayOf(day.dayStartLocal): day.rank,
    };
    final climbs = <ChartClimb>[];
    DateTime? day;
    int? shown;
    for (final observation in observations) {
      final local = observation.at.toLocal();
      final observedDay = _dayOf(local);
      if (observedDay != day) {
        day = observedDay;
        shown = closes[DateTime(local.year, local.month, local.day - 1)];
      }
      final from = shown;
      if (from == null) {
        shown = observation.rank;
        continue;
      }
      final gain = from - observation.rank;
      if (gain >= climbMark) {
        climbs.add(ChartClimb(observation: observation, gain: gain));
        shown = observation.rank;
      }
    }
    return climbs;
  }

  static DateTime _dayOf(DateTime local) =>
      DateTime(local.year, local.month, local.day);

  /// The last [count] completed days.
  List<ChartDayStanding> recent(int count) =>
      days.length <= count ? days : days.sublist(days.length - count);

  /// Whether there is anything to draw: two completed days with a rank.
  bool get hasJourney => days.where((day) => day.rank != null).length >= 2;
}

/// One observed position: [rank] at [at], after [previousRank] (null: its
/// first appearance in the Top 200).
class ChartRankObservation {
  const ChartRankObservation({
    required this.rank,
    required this.at,
    this.previousRank,
  });

  final int rank;
  final DateTime at;
  final int? previousRank;

  /// Positions gained (positive) since the previous observation.
  int? get gain => previousRank == null ? null : previousRank! - rank;
}

/// A climb marked on a Chart Journey: where and when it was observed, and
/// the places gained since the previous position shown.
class ChartClimb {
  const ChartClimb({required this.observation, required this.gain});

  final ChartRankObservation observation;
  final int gain;

  int get rank => observation.rank;
  DateTime get at => observation.at;
}

/// Loads [MomentChartJourney]s. Read-only: nothing is written.
class MomentChartJourneyService {
  MomentChartJourneyService({
    required QualifiedPlayRepository qualifiedPlays,
    ReleaseChartEligibility? releaseEligibility,
    AllTimeHistoryReplay replay = const AllTimeHistoryReplay(),
    AllTimeChartRankingEngine rankingEngine = const AllTimeChartRankingEngine(),
    BlockedSongIds? blockedSongIds,
    MomentJourneyNow? now,
    ChartCorrectionReader? corrections,
  }) : _qualifiedPlays = qualifiedPlays,
       _corrections = corrections,
       _releaseEligibility = releaseEligibility,
       _replay = replay,
       _rankingEngine = rankingEngine,
       _blockedSongIds = blockedSongIds,
       _now = now ?? DateTime.now;

  final QualifiedPlayRepository _qualifiedPlays;
  final ReleaseChartEligibility? _releaseEligibility;
  final AllTimeHistoryReplay _replay;
  final AllTimeChartRankingEngine _rankingEngine;
  final BlockedSongIds? _blockedSongIds;
  final MomentJourneyNow _now;

  /// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): Chart
  /// Administration's adjustments and resets, applied to the song journey
  /// exactly as the Sonus 100 applies them (removals are already left out
  /// of the plays). Before, the journey ignored count corrections.
  final ChartCorrectionReader? _corrections;

  Future<MomentChartJourney?> load({
    required ChartType chartType,
    required String entityId,
  }) async {
    final plays = await _qualifiedPlays.getAll();
    final singles = chartType == ChartType.albums
        ? await excludedReleaseIds(_releaseEligibility)
        : const <String>{};
    final events = [
      for (final QualifiedPlay play in plays)
        if (chartType == ChartType.songs || !singles.contains(play.albumId))
          ChartRankingEvent(
            entityId: chartType == ChartType.songs ? play.songId : play.albumId,
            qualifiedAt: play.qualifiedAt,
            sourceEventId: play.id,
          ),
      if (_corrections != null)
        for (final correction in switch (chartType) {
          ChartType.songs => await _corrections.countCorrections(),
          // Chart Administration: a release journey moves as the corrected
          // release chart does.
          ChartType.albums => releaseCountCorrections(
            await _corrections.countCorrections(),
            plays,
            excluded: singles,
          ),
        })
          ChartRankingEvent.correction(
            entityId: correction.songId,
            at: correction.atUtc,
            countDelta: correction.countDelta,
            correctionId: correction.id,
          ),
    ];
    final now = _now();
    final result = _replay.run(
      events: events,
      referenceLocal: now,
      collectAchievements: false,
      collectDayStandings: {entityId},
    );
    if (!result.trackedRanks.containsKey(entityId)) return null;
    final observations = <ChartRankObservation>[];
    _rankingEngine.rank(
      events: events,
      comparisonStartUtc: now.toUtc(),
      onObserved: (id, rank, at, previous) {
        if (id != entityId) return;
        observations.add(
          ChartRankObservation(rank: rank, at: at, previousRank: previous),
        );
      },
    );
    return MomentChartJourney(
      chartType: chartType,
      entityId: entityId,
      days: result.dayStandings[entityId] ?? const [],
      totals: result.daysOf(entityId),
      peakRank: result.trackedPeaks[entityId],
      firstChartedAt: result.trackedFirstCharted[entityId],
      observations: List.unmodifiable(observations),
      currentRank: await _rankNow(
        chartType: chartType,
        entityId: entityId,
        events: events,
        now: now,
        replayed: result.trackedRanks[entityId],
      ),
    );
  }

  /// The rank now under the all-time chart's eligibility: on the song
  /// chart, blocked songs take no place and a blocked song has none (as
  /// AllTimeChartService ranks it). The completed days keep the replay's
  /// closes, as recorded.
  Future<int?> _rankNow({
    required ChartType chartType,
    required String entityId,
    required List<ChartRankingEvent> events,
    required DateTime now,
    required int? replayed,
  }) async {
    final blockedSongIds = _blockedSongIds;
    if (chartType != ChartType.songs || blockedSongIds == null) {
      return replayed;
    }
    final blocked = await blockedSongIds();
    if (blocked.isEmpty) return replayed;
    if (blocked.contains(entityId)) return null;
    final ranked = _rankingEngine.rank(
      events: events,
      comparisonStartUtc: now.toUtc(),
      eligibleEntityIds: {
        for (final event in events)
          if (!blocked.contains(event.entityId)) event.entityId,
      },
    );
    for (final entity in ranked) {
      if (entity.entityId != entityId) continue;
      return entity.rank <= ChartRankingEngine.extendedStandingsLimit
          ? entity.rank
          : null;
    }
    return null;
  }
}

/// How a page asks for a journey; provided by ChartsScope.
typedef MomentJourneyLoader =
    Future<MomentChartJourney?> Function(ChartType chartType, String entityId);

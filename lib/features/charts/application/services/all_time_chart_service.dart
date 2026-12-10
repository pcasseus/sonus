// ignore_for_file: prefer_initializing_formals

import '../../domain/models/chart_journey_facts.dart';
import '../../domain/corrections/release_count_corrections.dart';
import '../../domain/models/chart_correction.dart';
import '../../../analytics/domain/entities/qualified_play.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../domain/entities/all_time_chart.dart';
import '../../domain/entities/chart_entry.dart';
import '../../domain/models/all_time_entry_stats.dart';
import '../../domain/models/all_time_ranked_entity.dart';
import '../../domain/models/chart_entity_snapshot.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/chart_view_size.dart';
import '../../domain/services/all_time_chart_ranking_engine.dart';
import '../../domain/services/all_time_history_replay.dart';
import '../../domain/services/chart_ranking_engine.dart';
import '../../domain/services/chart_week_resolver.dart';
import '../../domain/services/release_chart_eligibility.dart';
import 'play_time_identity.dart';

/// Builds the permanent all-time chart from every qualified play.
///
/// A play counts toward the song it played and the album it belonged to when
/// it qualified, so a song shared by Standard and Deluxe editions adds one
/// play to one album. This matches the lifetime totals Chart Moments use.
///
/// Only blocked songs are left out. A song or release no longer in the
/// library keeps its verified listening and shows as it was heard
/// (SN-50 R1).
class AllTimeChartService {
  const AllTimeChartService({
    required QualifiedPlayRepository qualifiedPlays,
    required LibraryQueryRepository library,
    PlaybackSessionRepository? playbackSessions,
    AllTimeChartRankingEngine rankingEngine = const AllTimeChartRankingEngine(),
    AllTimeHistoryReplay replay = const AllTimeHistoryReplay(),
    ChartWeekResolver weekResolver = const ChartWeekResolver(),
    ReleaseChartEligibility? releaseEligibility,
    ChartCorrectionReader? corrections,
  }) : _qualifiedPlays = qualifiedPlays,
       _corrections = corrections,
       _library = library,
       _playbackSessions = playbackSessions,
       _rankingEngine = rankingEngine,
       _replay = replay,
       _weekResolver = weekResolver,
       _releaseEligibility = releaseEligibility;

  final QualifiedPlayRepository _qualifiedPlays;
  final LibraryQueryRepository _library;
  final PlaybackSessionRepository? _playbackSessions;
  final AllTimeChartRankingEngine _rankingEngine;
  final AllTimeHistoryReplay _replay;
  final ChartWeekResolver _weekResolver;

  /// Singles never chart as releases; without this every album does.
  final ReleaseChartEligibility? _releaseEligibility;

  /// Chart Administration's count corrections (App Update 1.5, B7), applied
  /// to the songs chart at the instant each was made. Session removals are
  /// already left out of the plays read.
  final ChartCorrectionReader? _corrections;

  /// The plays (and, for songs, count corrections) the lifetime chart is
  /// ranked from, and the entities that may take a place, keyed by id.
  Future<LifetimeChartInputs> inputs(ChartType chartType) async {
    final excluded = chartType == ChartType.albums
        ? await excludedReleaseIds(_releaseEligibility)
        : const <String>{};
    final plays = await _qualifiedPlays.getAll();
    final (:entities, :blockedIds) = await _currentEntities(chartType);
    entities.removeWhere((id, _) => excluded.contains(id));
    entities.addAll(
      await loadPlayTimeIdentities(
        sessions: _playbackSessions,
        plays: plays.where((play) {
          final id = _entityIdFor(play, chartType);
          return !entities.containsKey(id) &&
              !blockedIds.contains(id) &&
              !excluded.contains(id);
        }),
        chartType: chartType,
      ),
    );

    // A Single's plays never enter the release chart, so it neither takes
    // a place nor pushes other releases down.
    final events = <ChartRankingEvent>[
      for (final play in plays)
        if (!excluded.contains(_entityIdFor(play, chartType)))
          ChartRankingEvent(
            entityId: _entityIdFor(play, chartType),
            qualifiedAt: play.qualifiedAt,
            sourceEventId: play.id,
          ),
      if (_corrections != null)
        for (final correction in switch (chartType) {
          ChartType.songs => await _corrections.countCorrections(),
          // CHART-ADMIN PHASE 3: a release loses the streams the corrected
          // song's taken plays gave it.
          ChartType.albums => releaseCountCorrections(
            await _corrections.countCorrections(),
            plays,
            excluded: excluded,
          ),
        })
          ChartRankingEvent.correction(
            entityId: correction.songId,
            at: correction.atUtc,
            countDelta: correction.countDelta,
            correctionId: correction.id,
          ),
    ];
    return LifetimeChartInputs(
      events: List.unmodifiable(events),
      entities: Map.unmodifiable(entities),
      playCount: plays.length,
    );
  }

  Future<AllTimeChart> load({
    required ChartType chartType,
    required DateTime referenceLocal,
    ChartViewSize viewSize = ChartViewSize.top100,
    // App Update 1.4: callers that need only the ranks (the Home magazine)
    // skip the per-entry statistics; ranks and entries are identical.
    bool includeStats = true,
  }) async {
    final comparisonStartUtc = _weekResolver.resolve(referenceLocal).startUtc;
    final LifetimeChartInputs(:events, :entities) = await inputs(chartType);
    final ranked = _rankingEngine.rank(
      events: events,
      comparisonStartUtc: comparisonStartUtc,
      eligibleEntityIds: entities.keys.toSet(),
    );
    final shown = ranked.take(viewSize.limit).toList(growable: false);

    return AllTimeChart(
      chartType: chartType,
      comparisonStartUtc: comparisonStartUtc,
      entries: List<ChartEntry>.unmodifiable([
        for (final result in shown)
          _entryFor(
            result,
            entities[result.entityId]!,
            comparisonStartUtc: comparisonStartUtc,
          ),
      ]),
      stats: includeStats
          ? _statsFor(
              shown.map((result) => result.entityId).toSet(),
              events: events,
              referenceLocal: referenceLocal,
              weekStartUtc: comparisonStartUtc,
            )
          : const {},
    );
  }

  Map<String, AllTimeEntryStats> _statsFor(
    Set<String> entityIds, {
    required List<ChartRankingEvent> events,
    required DateTime referenceLocal,
    required DateTime weekStartUtc,
  }) {
    final now = referenceLocal.toUtc();
    final lastWeekStart = _weekResolver
        .resolve(weekStartUtc.subtract(const Duration(hours: 1)).toLocal())
        .startUtc;
    final lastWeekCutoff = lastWeekStart.add(now.difference(weekStartUtc));

    final thisWeek = <String, int>{};
    final lastWeek = <String, int>{};
    for (final event in events) {
      // A count correction belongs to no week (App Update 1.5, B7).
      if (event.isCorrection) continue;
      if (!entityIds.contains(event.entityId)) continue;
      final at = event.qualifiedAt.toUtc();
      if (!at.isBefore(weekStartUtc) && !at.isAfter(now)) {
        thisWeek[event.entityId] = (thisWeek[event.entityId] ?? 0) + 1;
      } else if (!at.isBefore(lastWeekStart) && at.isBefore(lastWeekCutoff)) {
        lastWeek[event.entityId] = (lastWeek[event.entityId] ?? 0) + 1;
      }
    }

    final replayed = _replay.run(
      events: events,
      referenceLocal: referenceLocal,
      collectAchievements: false,
    );

    return Map.unmodifiable({
      for (final id in entityIds)
        id: AllTimeEntryStats(
          streamsThisWeek: thisWeek[id] ?? 0,
          streamsSameTimeLastWeek: lastWeek[id] ?? 0,
          zones: replayed.zonesOf(id),
        ),
    });
  }

  /// Songs in the library that are not blocked, or albums in the library,
  /// keyed by id, and the blocked song ids.
  Future<({Map<String, ChartEntitySnapshot> entities, Set<String> blockedIds})>
  _currentEntities(ChartType chartType) async {
    switch (chartType) {
      case ChartType.songs:
        final tracks = await _library.getTracks();
        return (
          entities: {
            for (final track in tracks)
              if (!track.isBlocked)
                track.songId: ChartEntitySnapshot(
                  entityId: track.songId,
                  title: track.title,
                  artistId: track.artistId,
                  artistName: track.artistName,
                  albumTitle: track.albumTitle,
                ),
          },
          blockedIds: {
            for (final track in tracks)
              if (track.isBlocked) track.songId,
          },
        );

      case ChartType.albums:
        final albums = await _library.getAlbums();
        return (
          entities: {
            for (final album in albums)
              album.albumId: ChartEntitySnapshot(
                entityId: album.albumId,
                title: album.title,
                artistId: album.artistId,
                artistName: album.artistName,
              ),
          },
          blockedIds: const <String>{},
        );
    }
  }

  static String _entityIdFor(QualifiedPlay play, ChartType chartType) =>
      switch (chartType) {
        ChartType.songs => play.songId,
        ChartType.albums => play.albumId,
      };

  static ChartEntry _entryFor(
    AllTimeRankedEntity result,
    ChartEntitySnapshot entity, {
    DateTime? comparisonStartUtc,
  }) {
    return ChartEntry(
      entity: entity,
      rank: result.rank,
      qualifiedStreamCount: result.lifetimeStreamCount,
      lastQualifiedAt: result.lastQualifiedAt,
      previousFinalRank: result.previousRank,
      // The all-time comparison ranks cover the Top 200.
      previousExtendedRank: result.previousRank,
      priorPeakRank: result.priorPeakRank,
      firstChartedAt: result.firstChartedAt,
      firstHot100At: result.firstHot100At,
      peakRank: result.peakRank,
      peakAchievedAt: result.peakAchievedAt,
      weeksOnChart: 0,
      movement: result.movement,
      journey: ChartJourneyFacts(
        currentRank: result.rank,
        entryRank: result.entryRank,
        debutRank: result.debutRank,
        debutAt: result.debutAt,
        firstHot100EverAt: result.firstHot100EverAt,
        observedRank: result.observedRank,
        observedAt: result.observedAt,
        priorObservedRank: result.priorObservedRank,
        priorObservedAt: result.priorObservedAt,
        comparisonStartUtc: comparisonStartUtc,
      ),
    );
  }
}

/// What the lifetime chart is ranked from (App Update 1.5 Expression, B7).
class LifetimeChartInputs {
  const LifetimeChartInputs({
    required this.events,
    required this.entities,
    required this.playCount,
  });

  /// Plays, then count corrections (songs only), in no particular order.
  final List<ChartRankingEvent> events;

  /// Entities that may take a place: in the library and not blocked, or
  /// removed but heard, keyed by id.
  final Map<String, ChartEntitySnapshot> entities;

  /// Qualified plays read (excluded ones already left out).
  final int playCount;
}

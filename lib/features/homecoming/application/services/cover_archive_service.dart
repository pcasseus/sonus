// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:developer' as developer;

import '../../../analytics/application/models/analytics_period.dart';
import '../../../analytics/application/models/analytics_time_window.dart';
import '../../../analytics/application/services/analytics_artist_listening_duration_service.dart';
import '../../../analytics/application/services/analytics_entity_ranking_service.dart';
import '../../../analytics/application/services/analytics_time_window_resolver.dart';
import '../../../analytics/application/services/listening_artist_attribution.dart';
import '../../../analytics/domain/repositories/playback_listening_segment_repository.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../data/sqlite_cover_archive_repository.dart';
import '../../presentation/editorial/magazine_headline_catalog.dart';
import '../models/cover_archive.dart';
import '../models/magazine_cover.dart';
import '../sources/finalized_chart_weeks.dart';
import 'magazine_cover_service.dart';

/// The Sonus Cover Archive (App Update 1.4): one official Artist cover per
/// calendar week, Monday to Sunday in local time.
///
/// - The archive begins the first time it runs; its first week is the
///   week it begins in. Earlier weeks are never backfilled: their plays
///   were recorded, but deletions, merges, restores and imports since may
///   have changed them, so a cover decided now would not be the one that
///   week had.
/// - A week is decided once it has ended, from the plays recorded for it,
///   and written once. A week whose top artist has fewer than
///   [MagazineCoverRules.minimumLeaderStreams] qualified streams, or no
///   reliable name, is stored as unpublished.
/// - Every fact is verified: the week's qualified streams and listening
///   time, its most-played song, whether the artist led outright, and the
///   artist's highest-placed song on the finalized Sonus Hot 100 week that
///   ended during it (when that week was finalized).
/// - The headline comes from the cover headline engine, limited to lines
///   true of a past week.
///
/// Read-only towards everything but the archive: it never builds,
/// finalizes or changes a chart.
class CoverArchiveService {
  CoverArchiveService({
    required CoverArchiveStore store,
    required LibraryQueryRepository library,
    required QualifiedPlayRepository qualifiedPlays,
    required PlaybackSessionRepository playbackSessions,
    required PlaybackListeningSegmentRepository listeningSegments,
    FinalizedChartWeeksReader? chartWeeks,
    ListeningArtistAttribution? artistAttribution,
    DateTime Function()? now,
  }) : _store = store,
       _library = library,
       _playbackSessions = playbackSessions,
       _qualifiedPlays = qualifiedPlays,
       _chartWeeks = chartWeeks,
       _attribution = artistAttribution,
       _now = now ?? DateTime.now {
    _rankings = AnalyticsEntityRankingService(
      qualifiedPlays: qualifiedPlays,
      timeWindowResolver: const _ArchiveWeekResolver(),
      artistAttribution: artistAttribution,
    );
    _durations = AnalyticsArtistListeningDurationService(
      playbackSessions: playbackSessions,
      listeningSegments: listeningSegments,
      timeWindowResolver: const _ArchiveWeekResolver(),
      artistAttribution: artistAttribution,
    );
  }

  /// At most this many weeks are decided per run (after a long absence the
  /// rest follow on the next runs).
  static const int maxWeeksPerRun = 26;

  final CoverArchiveStore _store;
  final LibraryQueryRepository _library;
  final PlaybackSessionRepository _playbackSessions;
  final QualifiedPlayRepository _qualifiedPlays;
  final FinalizedChartWeeksReader? _chartWeeks;
  final ListeningArtistAttribution? _attribution;
  final DateTime Function() _now;
  late final AnalyticsEntityRankingService _rankings;
  late final AnalyticsArtistListeningDurationService _durations;

  Future<List<CoverArchiveIssue>>? _running;

  /// The archive as it stands, without deciding anything.
  Future<CoverArchiveSnapshot> read() async {
    final (state, issues) = (
      await _store.readState(),
      await _store.readIssues(),
    );
    return CoverArchiveSnapshot(
      state: state,
      issues: List.unmodifiable(issues),
      currentWeek: CoverArchiveWeek.containing(_now()),
    );
  }

  /// Begins the archive if it has not begun, then decides every week that
  /// has ended since the last one decided. One run at a time; a call while
  /// one runs joins it. Never throws: a failure is logged and the weeks
  /// are decided on a later run.
  Future<List<CoverArchiveIssue>> finalizeDue() =>
      _running ??= _finalizeDue().whenComplete(() => _running = null);

  Future<List<CoverArchiveIssue>> _finalizeDue() async {
    try {
      final nowLocal = _now();
      final generation = _store.restoreGeneration;
      final state =
          await _store.readState() ??
          await _store.begin(
            nowUtc: nowLocal.toUtc(),
            firstWeek: CoverArchiveWeek.containing(nowLocal),
          );
      final issues = await _store.readIssues();
      var week = state.nextWeek;
      if (issues.isNotEmpty && !week.isAfter(issues.first.week)) {
        week = issues.first.week.next;
      }
      final due = <CoverArchiveWeek>[];
      while (week.hasEndedAt(nowLocal) && due.length < maxWeeksPerRun) {
        due.add(week);
        week = week.next;
      }
      if (due.isEmpty) return const [];

      final charts = await _readCharts();
      final names = _HistoricalNames(_playbackSessions);
      final decided = <CoverArchiveIssue>[];
      for (final week in due) {
        decided.add(await _decide(week, nowLocal.toUtc(), charts, names));
      }
      return await _store.finalize(decided, restoreGeneration: generation);
    } catch (error, stackTrace) {
      developer.log(
        'Could not finalize the Sonus Cover Archive',
        name: 'sonus.homecoming',
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  Future<List<ChartSnapshot>> _readCharts() async {
    final reader = _chartWeeks;
    if (reader == null) return const [];
    try {
      return (await reader.read()).hot100;
    } catch (error, stackTrace) {
      developer.log(
        'Cover Archive: chart weeks unavailable; no chart context',
        name: 'sonus.homecoming',
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  Future<CoverArchiveIssue> _decide(
    CoverArchiveWeek week,
    DateTime nowUtc,
    List<ChartSnapshot> charts,
    _HistoricalNames names,
  ) async {
    final rankings = await _rankings.load(
      period: AnalyticsPeriod.week,
      referenceLocal: week.monday,
    );
    final artists = rankings.artists;
    if (artists.isEmpty) {
      return CoverArchiveIssue.unpublished(
        week: week,
        reason: CoverArchiveUnpublishedReason.noListening,
        finalizedAtUtc: nowUtc,
      );
    }
    final leader = artists.first;
    if (leader.qualifiedStreamCount < MagazineCoverRules.minimumLeaderStreams) {
      return CoverArchiveIssue.unpublished(
        week: week,
        reason: CoverArchiveUnpublishedReason.belowThreshold,
        finalizedAtUtc: nowUtc,
      );
    }
    final artistId = leader.entityId;
    final artist = await _library.getArtistById(artistId);
    final name = artist?.name.trim().isNotEmpty == true
        ? artist!.name
        : await names.of(artistId);
    if (name == null || name.trim().isEmpty) {
      return CoverArchiveIssue.unpublished(
        week: week,
        reason: CoverArchiveUnpublishedReason.noReliableName,
        finalizedAtUtc: nowUtc,
      );
    }
    final outright =
        artists.length == 1 ||
        artists[1].qualifiedStreamCount < leader.qualifiedStreamCount;
    final listened =
        (await _durations.load(
          period: AnalyticsPeriod.week,
          referenceLocal: week.monday,
        ))[artistId] ??
        Duration.zero;
    final topSong = await _topSong(week, artistId);
    final chart = _chartContext(week, artistId, charts);

    final headline = MagazineHeadlineCatalog.select(
      HeadlineContext.weekly(
        template: MagazineCoverTemplate.artist,
        weekMondayLocal: week.monday,
        subjectId: artistId,
        subjectName: name,
        streams: leader.qualifiedStreamCount,
        listeningTime: listened,
        isOutrightLeader: outright,
      ),
    );
    final topArtists = artist?.topArtistsArtworkPath?.trim();
    final header = artist?.headerArtworkPath?.trim();

    return CoverArchiveIssue(
      week: week,
      status: CoverArchiveStatus.published,
      finalizedAtUtc: nowUtc,
      artistId: artistId,
      artistName: name,
      artworkPath: topArtists != null && topArtists.isNotEmpty
          ? topArtists
          : header != null && header.isNotEmpty
          ? header
          : null,
      headlineId: headline.id,
      headline: headline.text,
      streams: leader.qualifiedStreamCount,
      listeningTime: listened,
      isOutrightLeader: outright,
      topSongId: topSong?.$1,
      topSongTitle: topSong?.$2,
      topSongStreams: topSong?.$3,
      chart: chart,
    );
  }

  /// The artist's most-played available song that week: (id, title,
  /// streams), ties to the most recent.
  Future<(String, String, int)?> _topSong(
    CoverArchiveWeek week,
    String artistId,
  ) async {
    final plays = await _qualifiedPlays.getAll(
      qualifiedAtOrAfter: week.startUtc,
      qualifiedBefore: week.endUtc,
    );
    final attributor = await ArtistAttributor.of(_attribution);
    final tallies = <String, (int, DateTime)>{};
    for (final play in plays) {
      final owner = attributor.artistFor(
        artistId: play.artistId,
        albumId: play.albumId,
      );
      if (owner != artistId) continue;
      final at = play.qualifiedAt.toUtc();
      final known = tallies[play.songId];
      tallies[play.songId] = known == null
          ? (1, at)
          : (known.$1 + 1, at.isAfter(known.$2) ? at : known.$2);
    }
    final ordered = tallies.entries.toList()
      ..sort((a, b) {
        final byStreams = b.value.$1.compareTo(a.value.$1);
        if (byStreams != 0) return byStreams;
        final byRecent = b.value.$2.compareTo(a.value.$2);
        if (byRecent != 0) return byRecent;
        return a.key.compareTo(b.key);
      });
    for (final entry in ordered) {
      final track = await _library.getTrackById(entry.key);
      if (track == null || track.isBlocked) continue;
      return (entry.key, track.title, entry.value.$1);
    }
    return null;
  }

  /// The artist's highest-placed song (#1-100) on the finalized Sonus Hot
  /// 100 week that ended during [week]; null when there is none.
  static CoverArchiveChartContext? _chartContext(
    CoverArchiveWeek week,
    String artistId,
    List<ChartSnapshot> hot100,
  ) {
    final start = week.startUtc;
    final end = week.endUtc;
    for (final snapshot in hot100) {
      if (!snapshot.isFinalized) continue;
      final ended = snapshot.weekEndUtc.toUtc();
      if (!ended.isAfter(start) || ended.isAfter(end)) continue;
      final entries =
          snapshot.officialEntries
              .where((entry) => entry.entity.artistId == artistId)
              .toList()
            ..sort((a, b) => a.rank.compareTo(b.rank));
      if (entries.isEmpty) return null;
      final best = entries.first;
      return CoverArchiveChartContext(
        weekStartUtc: snapshot.weekStartUtc.toUtc(),
        weekEndUtc: ended,
        songId: best.entity.entityId,
        songTitle: best.entity.title,
        rank: best.rank,
      );
    }
    return null;
  }
}

/// Artist names from listening history, for an artist no longer in the
/// library (read once per run, only if needed).
class _HistoricalNames {
  _HistoricalNames(this._sessions);

  final PlaybackSessionRepository _sessions;
  Future<Map<String, String>>? _names;

  Future<String?> of(String artistId) async =>
      (await (_names ??= _read()))[artistId];

  Future<Map<String, String>> _read() async {
    final latest = <String, (DateTime, String)>{};
    for (final session in await _sessions.getAll()) {
      final name = session.artistName.trim();
      if (name.isEmpty) continue;
      final known = latest[session.artistId];
      if (known == null || session.startedAt.isAfter(known.$1)) {
        latest[session.artistId] = (session.startedAt, name);
      }
    }
    return {for (final MapEntry(:key, :value) in latest.entries) key: value.$2};
  }
}

/// Weeks run Monday to Sunday in local time for the archive; every other
/// period is the shared definition.
class _ArchiveWeekResolver extends AnalyticsTimeWindowResolver {
  const _ArchiveWeekResolver();

  @override
  AnalyticsTimeWindow resolve({
    required AnalyticsPeriod period,
    required DateTime referenceLocal,
  }) {
    if (period != AnalyticsPeriod.week) {
      return super.resolve(period: period, referenceLocal: referenceLocal);
    }
    final week = CoverArchiveWeek.containing(referenceLocal);
    return AnalyticsTimeWindow(startUtc: week.startUtc, endUtc: week.endUtc);
  }
}

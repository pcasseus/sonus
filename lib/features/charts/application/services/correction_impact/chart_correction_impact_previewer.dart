// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): the full correction
// impact preview, computed before a correction is confirmed.
//
// Read-only by construction: it never opens a write on the listening
// database. It asks [CorrectionPreviewCopies] for a disposable copy,
// measures every surface on it with the app's own services, makes the
// correction on the COPY through the real ledger, measures again, and
// discards the copy. The figures are the app's own, so the review shows
// exactly what Sonus would show after confirming.

import '../../../../../core/database/app_database.dart';
import '../../../../analytics/application/models/analytics_period.dart';
import '../../../../analytics/application/models/analytics_ranked_entity.dart';
import '../../../../analytics/application/services/analytics_entity_ranking_service.dart';
import '../../../../analytics/application/services/listening_artist_attribution.dart';
import '../../../../analytics/data/daos/playback_session_dao.dart';
import '../../../../analytics/data/daos/qualified_play_dao.dart';
import '../../../../analytics/data/repositories/sqlite_playback_session_repository.dart';
import '../../../../analytics/data/repositories/sqlite_qualified_play_repository.dart';
import '../../../../../core/events/library_change_signal.dart';
import '../../../../library/application/services/library_organization_service.dart';
import '../../../../library/data/daos/library_query_dao.dart';
import '../../../../library/data/repositories/sqlite_library_organization_repository.dart';
import '../../../../library/data/repositories/sqlite_library_query_repository.dart';
import '../../../data/repositories/sqlite_chart_correction_store.dart';
import '../../../data/repositories/sqlite_chart_moment_repository.dart';
import '../../../data/repositories/sqlite_sonus100_history_store.dart';
import '../../../domain/entities/chart_entry.dart';
import '../../../domain/models/chart_correction.dart';
import '../../../domain/models/chart_correction_request.dart';
import '../../../domain/models/chart_type.dart';
import '../../../domain/models/chart_view_size.dart';
import '../../../domain/models/sonus100_week.dart';
import '../../../domain/moments/chart_moment_event.dart';
import '../../../domain/moments/chart_moment_rules.dart';
import '../../../domain/moments/correction_moment_guard.dart';
import '../../../domain/services/chart_week_resolver.dart';
import '../all_time_chart_service.dart';
import '../all_time_moment_service.dart';
import '../library_release_chart_eligibility.dart';
import '../moment_chart_journey_service.dart';
import '../sonus100_history_service.dart';
import 'chart_correction_impact.dart';

/// A disposable copy of the listening database. [dispose] closes and
/// deletes it.
class CorrectionPreviewCopy {
  CorrectionPreviewCopy(this.database, this._dispose);

  final AppDatabase database;
  final Future<void> Function() _dispose;

  Future<void> dispose() => _dispose();
}

/// Makes disposable copies of the listening database, never writing to it.
abstract interface class CorrectionPreviewCopies {
  Future<CorrectionPreviewCopy> open();
}

/// Computes [ChartCorrectionImpact] for a request.
class ChartCorrectionImpactPreviewer {
  ChartCorrectionImpactPreviewer({
    required this._copies,
    this._rules,
    DateTime Function()? nowLocal,
    DateTime? momentsActivationUtc,
  }) : _nowLocal = nowLocal ?? DateTime.now,
       _activationUtc =
           momentsActivationUtc ?? DateTime(2026, 10, 25).toUtc();

  final CorrectionPreviewCopies _copies;
  final Future<ChartMomentRules> Function()? _rules;
  final DateTime Function() _nowLocal;

  /// SN-45 activation, as ChartsScope gives the all-time Moments.
  final DateTime _activationUtc;

  static const _weeks = ChartWeekResolver();

  /// Throws [ChartCorrectionRejected] when [request] cannot be made.
  Future<ChartCorrectionImpact> preview(ChartCorrectionRequest request) async {
    final now = _nowLocal();
    final rules = await _readRules();
    final copy = await _copies.open();
    try {
      final app = copy.database;
      final store = SqliteChartCorrectionStore(app, nowUtc: () => now.toUtc());
      final plan = await store.preview(request);
      final songId = plan.songId;
      final window = await _window(store, request, songId, now);

      final before = await _Surfaces.measure(
        app,
        store: store,
        songId: songId,
        window: window,
        asOfLocal: now,
        rules: rules,
        activationUtc: _activationUtc,
      );
      await store.apply(request);
      final after = await _Surfaces.measure(
        app,
        store: store,
        songId: songId,
        window: window,
        asOfLocal: now,
        rules: rules,
        activationUtc: _activationUtc,
      );

      final guard = CorrectionMomentGuard(await store.stamps());
      final told = await _toldAllTime(app);
      final classified = guard.classify(
        published: told.values,
        baseline: [for (final e in before.moments.values) _fact(e)],
        recalculated: [for (final e in after.moments.values) _fact(e)],
      );
      final moments = SqliteChartMomentRepository(app);
      final affected = <ImpactMoment>[];
      var kept = 0;
      for (final moment in classified) {
        if (moment.momentClass == CorrectionMomentClass.observedKept) {
          kept++;
          continue;
        }
        if (moment.momentClass == CorrectionMomentClass.earnedLater) continue;
        affected.add(
          ImpactMoment(
            classified: moment,
            told: moment.published == null
                ? null
                : await moments.getById(moment.key),
            corrected: after.moments[moment.key],
          ),
        );
      }

      return ChartCorrectionImpact(
        songId: songId,
        songTitle: before.songTitle,
        artistId: before.artistId,
        artistName: before.artistName,
        albumId: before.albumId,
        albumTitle: before.albumTitle,
        lifetimeStreams: ImpactFigure(before.lifetime, after.lifetime),
        sonus100: _place(before.songs, after.songs, songId),
        otherSongsMoved: _moved(before.songs, after.songs, songId),
        album: _placeOrNull(before.albums, after.albums, before.albumId),
        otherAlbumsMoved: _moved(before.albums, after.albums, before.albumId),
        artistLifetime: ImpactFigure(
          _rankIn(before.artistsLifetime, before.artistId),
          _rankIn(after.artistsLifetime, before.artistId),
        ),
        artistLifetimeStreams: ImpactFigure(
          _countIn(before.artistsLifetime, before.artistId),
          _countIn(after.artistsLifetime, before.artistId),
        ),
        artistMonth: ImpactFigure(
          _rankIn(before.artistsMonth, before.artistId),
          _rankIn(after.artistsMonth, before.artistId),
        ),
        artistWeek: ImpactFigure(
          _rankIn(before.artistsWeek, before.artistId),
          _rankIn(after.artistsWeek, before.artistId),
        ),
        otherArtistsMoved: _rankedMoved(
          before.artistsLifetime,
          after.artistsLifetime,
          before.artistId,
        ),
        albumStreams: ImpactFigure(
          _countIn(before.albumsLifetime, before.albumId),
          _countIn(after.albumsLifetime, before.albumId),
        ),
        journeyPeak: ImpactFigure(
          before.journey?.peakRank,
          after.journey?.peakRank,
        ),
        journeyChartDays: ImpactFigure(
          before.journey?.totals.chartDays,
          after.journey?.totals.chartDays,
        ),
        journeyNumberOneDays: ImpactFigure(
          before.journey?.totals.numberOneDays,
          after.journey?.totals.numberOneDays,
        ),
        journeyDaysChanged: _daysChanged(before.journey, after.journey),
        weeks: _weeksChanged(before, after, songId),
        songWeeksChanged: _countsChanged(before.byWeek, after.byWeek),
        songMonthsChanged: _countsChanged(before.byMonth, after.byMonth),
        moments: affected,
        momentsKept: kept,
        weeklyMomentsKept: await _weeklyMomentsIn(
          app,
          fromWeekStartUtc: window.firstWeekStartUtc,
          entityIds: {songId, before.albumId, before.artistId},
        ),
        computedAtUtc: now.toUtc(),
      );
    } finally {
      await copy.dispose();
    }
  }

  Future<ChartMomentRules> _readRules() async {
    final read = _rules;
    if (read == null) return ChartMomentRules.legacy;
    try {
      return await read();
    } on Object {
      return ChartMomentRules.legacy;
    }
  }

  /// When the listening the request changes was heard: the earliest
  /// instant (weekly history changes from its week) and the latest (the
  /// month and week the artist rankings are read for).
  static Future<_Window> _window(
    SqliteChartCorrectionStore store,
    ChartCorrectionRequest request,
    String songId,
    DateTime now,
  ) async {
    Future<_Window> ofPlays(Set<String> ids) async {
      final times = [
        for (final play in await store.songPlays(songId))
          if (ids.contains(play.playId)) play.qualifiedAtUtc,
      ]..sort();
      if (times.isEmpty) return _Window.at(now.toUtc());
      return _Window(times.first, times.last);
    }

    switch (request) {
      case RemoveSessionsRequest(:final playIds):
        return ofPlays(playIds);
      case UndoCorrectionRequest(:final correctionId):
        for (final correction in await store.history()) {
          if (correction.id != correctionId) continue;
          if (correction.kind == ChartCorrectionKind.removeSessions) {
            return ofPlays(correction.playIds.toSet());
          }
          return _Window(correction.createdAtUtc, now.toUtc());
        }
        return _Window.at(now.toUtc());
      case AdjustStreamsRequest() || ResetSongRequest():
        return _Window.at(now.toUtc());
    }
  }

  static Future<Map<String, MomentFact>> _toldAllTime(AppDatabase app) async {
    final db = await app.database;
    return {
      for (final row in await db.rawQuery(
        'SELECT deduplication_key, occurred_at, source_id, current_rank, '
        'previous_rank, qualified_stream_count, milestone_value, '
        "related_entity_id FROM chart_moment_events WHERE scope = 'allTime'",
      ))
        row['deduplication_key']! as String: MomentFact(
          key: row['deduplication_key']! as String,
          occurredAtUtc: DateTime.parse(row['occurred_at']! as String).toUtc(),
          sourceId: row['source_id'] as String?,
          details: MomentFact.detailsOf(
            currentRank: row['current_rank'] as int?,
            previousRank: row['previous_rank'] as int?,
            streams: row['qualified_stream_count'] as int?,
            milestone: row['milestone_value'] as int?,
            relatedEntityId: row['related_entity_id'] as String?,
          ),
        ),
    };
  }

  static Future<int> _weeklyMomentsIn(
    AppDatabase app, {
    required DateTime fromWeekStartUtc,
    required Set<String> entityIds,
  }) async {
    final db = await app.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM chart_moment_events '
      "WHERE scope = 'finalized' AND week_start_utc >= ? "
      'AND entity_id IN (${List.filled(entityIds.length, '?').join(', ')})',
      [fromWeekStartUtc.toUtc().toIso8601String(), ...entityIds],
    );
    return (rows.single['n'] as int?) ?? 0;
  }

  static MomentFact _fact(ChartMomentEvent event) => MomentFact.ofEvent(event);

  static ChartEntry? _find(List<ChartEntry> list, String id) {
    for (final entry in list) {
      if (entry.entity.entityId == id) return entry;
    }
    return null;
  }

  static ImpactChartPlace _place(
    List<ChartEntry> before,
    List<ChartEntry> after,
    String id,
  ) {
    final b = _find(before, id);
    final a = _find(after, id);
    return ImpactChartPlace(
      rank: ImpactFigure(b?.rank, a?.rank),
      peak: ImpactFigure(b?.peakRank, a?.peakRank),
      streams: ImpactFigure(b?.qualifiedStreamCount, a?.qualifiedStreamCount),
    );
  }

  static ImpactChartPlace? _placeOrNull(
    List<ChartEntry> before,
    List<ChartEntry> after,
    String id,
  ) {
    if (_find(before, id) == null && _find(after, id) == null) return null;
    return _place(before, after, id);
  }

  static int _moved(List<ChartEntry> before, List<ChartEntry> after, String id) {
    final b = {for (final e in before) e.entity.entityId: e.rank};
    final a = {for (final e in after) e.entity.entityId: e.rank};
    return {...b.keys, ...a.keys}
        .where((key) => key != id && b[key] != a[key])
        .length;
  }

  static int? _rankIn(List<AnalyticsRankedEntity> list, String id) {
    final i = list.indexWhere((e) => e.entityId == id);
    return i < 0 ? null : i + 1;
  }

  static int? _countIn(List<AnalyticsRankedEntity> list, String id) {
    for (final e in list) {
      if (e.entityId == id) return e.qualifiedStreamCount;
    }
    return null;
  }

  static int _rankedMoved(
    List<AnalyticsRankedEntity> before,
    List<AnalyticsRankedEntity> after,
    String id,
  ) {
    final ids = {for (final e in before) e.entityId, for (final e in after) e.entityId};
    return ids
        .where((key) => key != id && _rankIn(before, key) != _rankIn(after, key))
        .length;
  }

  static int _daysChanged(MomentChartJourney? before, MomentChartJourney? after) {
    final b = {for (final d in before?.days ?? const []) d.dayStartLocal: d.rank};
    final a = {for (final d in after?.days ?? const []) d.dayStartLocal: d.rank};
    return {...b.keys, ...a.keys}.where((day) => b[day] != a[day]).length;
  }

  static int _countsChanged(Map<String, int> before, Map<String, int> after) =>
      {...before.keys, ...after.keys}
          .where((key) => before[key] != after[key])
          .length;

  static List<ImpactWeek> _weeksChanged(
    _Surfaces before,
    _Surfaces after,
    String songId,
  ) {
    final out = <ImpactWeek>[];
    for (final MapEntry(key: start, value: b) in before.weeks.entries) {
      final a = after.weeks[start] ?? const _Week({}, false);
      final focusB = b.entries[songId];
      final focusA = a.entries[songId];
      final others = {...b.entries.keys, ...a.entries.keys}
          .where(
            (id) =>
                id != songId &&
                (b.entries[id]?.$1 != a.entries[id]?.$1 ||
                    b.entries[id]?.$2 != a.entries[id]?.$2),
          )
          .length;
      if (focusB?.$1 == focusA?.$1 && focusB?.$2 == focusA?.$2 && others == 0) {
        continue;
      }
      out.add(
        ImpactWeek(
          weekStartUtc: start,
          rank: ImpactFigure(focusB?.$1, focusA?.$1),
          lifetime: ImpactFigure(focusB?.$2, focusA?.$2),
          recorded: b.recorded,
          othersChanged: others,
        ),
      );
    }
    out.sort((x, y) => y.weekStartUtc.compareTo(x.weekStartUtc));
    return out;
  }
}

class _Window {
  const _Window(this.earliestUtc, this.latestUtc);

  _Window.at(DateTime instant) : earliestUtc = instant, latestUtc = instant;

  final DateTime earliestUtc;
  final DateTime latestUtc;

  DateTime get firstWeekStartUtc =>
      ChartCorrectionImpactPreviewer._weeks
          .resolve(earliestUtc.toLocal())
          .startUtc;
}

class _Week {
  const _Week(this.entries, this.recorded);

  /// (rank, lifetime streams) by entity.
  final Map<String, (int, int)> entries;
  final bool recorded;
}

/// Every surface the review shows, read from one database the way the
/// app's screens read it (as ChartsScope builds the services).
class _Surfaces {
  _Surfaces._();

  late String songTitle;
  late String artistId;
  late String artistName;
  late String albumId;
  late String albumTitle;
  late int lifetime;
  late List<ChartEntry> songs;
  late List<ChartEntry> albums;
  late List<AnalyticsRankedEntity> artistsLifetime;
  late List<AnalyticsRankedEntity> artistsMonth;
  late List<AnalyticsRankedEntity> artistsWeek;
  late List<AnalyticsRankedEntity> albumsLifetime;
  MomentChartJourney? journey;
  late Map<String, int> byWeek;
  late Map<String, int> byMonth;
  late Map<DateTime, _Week> weeks;
  late Map<String, ChartMomentEvent> moments;

  static Future<_Surfaces> measure(
    AppDatabase app, {
    required SqliteChartCorrectionStore store,
    required String songId,
    required _Window window,
    required DateTime asOfLocal,
    required ChartMomentRules rules,
    required DateTime activationUtc,
  }) async {
    final s = _Surfaces._();
    final db = await app.database;
    final plays = SqliteQualifiedPlayRepository(QualifiedPlayDao(db));
    final library = SqliteLibraryQueryRepository(LibraryQueryDao(db));
    final sessions = SqlitePlaybackSessionRepository(
      PlaybackSessionDao(db),
      appDatabase: app,
    );
    final organization = LibraryOrganizationService(
      library: library,
      collaborators: library,
      organization: SqliteLibraryOrganizationRepository(
        app,
        // The copy's own signal: nothing listens to it.
        changes: LibraryChangeSignal(),
      ),
    );
    final eligibility = LibraryReleaseChartEligibility(organization);
    final attribution = OrganizationArtistAttribution(organization);
    final attributor = await ArtistAttributor.of(attribution);

    // The song, its release and the artist it counts for.
    final all = await plays.getAll();
    final mine = [
      for (final play in all)
        if (play.songId == songId) play,
    ]..sort((a, b) => a.qualifiedAt.compareTo(b.qualifiedAt));
    final tracks = await library.getTracks();
    final track = tracks.where((t) => t.songId == songId).firstOrNull;
    final session = await db.rawQuery(
      'SELECT song_title, artist_id, artist_name, album_id, album_title '
      'FROM playback_sessions WHERE song_id = ? ORDER BY started_at DESC '
      'LIMIT 1',
      [songId],
    );
    final heard = session.firstOrNull;
    s.albumId = track?.albumId ?? (heard?['album_id'] as String?) ?? '';
    final storedArtist =
        track?.artistId ?? (heard?['artist_id'] as String?) ?? '';
    s.artistId = attributor.artistFor(
      artistId: storedArtist,
      albumId: s.albumId,
    );
    s.songTitle = track?.title ?? (heard?['song_title'] as String?) ?? songId;
    s.albumTitle =
        track?.albumTitle ?? (heard?['album_title'] as String?) ?? '';
    final artists = await library.getArtists();
    s.artistName =
        artists.where((a) => a.artistId == s.artistId).firstOrNull?.name ??
        track?.artistName ??
        (heard?['artist_name'] as String?) ??
        '';

    // Sonus 100 + Bubbling Under (#1-200) and Albums & EPs.
    final charts = AllTimeChartService(
      qualifiedPlays: plays,
      library: library,
      playbackSessions: sessions,
      releaseEligibility: eligibility,
      corrections: store,
    );
    s.songs = (await charts.load(
      chartType: ChartType.songs,
      referenceLocal: asOfLocal,
      viewSize: ChartViewSize.top200,
      includeStats: false,
    )).entries;
    s.albums = (await charts.load(
      chartType: ChartType.albums,
      referenceLocal: asOfLocal,
      viewSize: ChartViewSize.top200,
      includeStats: false,
    )).entries;
    s.lifetime = await store.effectiveTotal(songId);

    // Song Stats: streams by chart week and by month.
    s.byWeek = {};
    s.byMonth = {};
    for (final play in mine) {
      final local = play.qualifiedAt.toLocal();
      final week = _weeks
          .resolve(local)
          .startUtc
          .toIso8601String();
      s.byWeek[week] = (s.byWeek[week] ?? 0) + 1;
      final month = '${local.year}-${local.month}';
      s.byMonth[month] = (s.byMonth[month] ?? 0) + 1;
    }

    // Insights, Artist and Release Profiles.
    final rankings = AnalyticsEntityRankingService(
      qualifiedPlays: plays,
      artistAttribution: attribution,
    );
    final lifetime = await rankings.load(
      period: AnalyticsPeriod.lifetime,
      referenceLocal: asOfLocal,
    );
    s.artistsLifetime = lifetime.artists;
    s.albumsLifetime = lifetime.albums;
    final heardLocal = window.latestUtc.toLocal();
    s.artistsMonth = (await rankings.load(
      period: AnalyticsPeriod.month,
      referenceLocal: heardLocal,
    )).artists;
    s.artistsWeek = (await rankings.load(
      period: AnalyticsPeriod.week,
      referenceLocal: heardLocal,
    )).artists;

    // Chart Journey.
    s.journey = await MomentChartJourneyService(
      qualifiedPlays: plays,
      releaseEligibility: eligibility,
      blockedSongIds: () async => {
        for (final t in tracks)
          if (t.isBlocked) t.songId,
      },
      now: () => asOfLocal,
    ).load(chartType: ChartType.songs, entityId: songId);

    // Weekly history: completed weeks from the first one the changed
    // listening touches, with every correction in force.
    final history = Sonus100HistoryService(
      inputs: charts.inputs,
      store: SqliteSonus100HistoryStore(app),
      nowLocal: () => asOfLocal,
      correctedSince: store.correctedSince,
    );
    s.weeks = {};
    for (final week in (await history.calendar(ChartType.songs)).weeks) {
      if (!week.weekEndUtc.isAfter(window.earliestUtc)) continue;
      final standings = await history.week(
        ChartType.songs,
        week.weekStartUtc,
        corrected: true,
      );
      if (standings == null) continue;
      s.weeks[week.weekStartUtc] = _Week({
        for (final e in standings.entries)
          e.entity.entityId: (e.rank, e.lifetimeStreams),
      }, week.source == Sonus100WeekSource.recorded);
    }

    // All-time Moments, as the recorder replays them (no cutoffs).
    final recalculated = await AllTimeMomentService(
      qualifiedPlays: plays,
      library: library,
      moments: SqliteChartMomentRepository(app),
      playbackSessions: sessions,
      activationUtc: activationUtc,
      now: () => asOfLocal,
      releaseEligibility: eligibility,
      artistAttribution: attribution,
      corrections: store,
    ).recalculate(
      referenceLocal: asOfLocal,
      fromUtc: activationUtc,
      rules: rules,
    );
    s.moments = {
      for (final event in recalculated) event.deduplicationKey: event,
    };
    return s;
  }

  static const _weeks = ChartWeekResolver();
}

// ignore_for_file: prefer_initializing_formals

import 'dart:math' as math;

import '../../../analytics/application/models/analytics_entity_rankings.dart';
import '../../../analytics/application/models/analytics_period.dart';
import '../../../analytics/application/models/analytics_ranked_entity.dart';
import '../../../analytics/application/services/analytics_artist_listening_duration_service.dart';
import '../../../analytics/application/services/analytics_entity_ranking_service.dart';
import '../../../analytics/application/services/listening_artist_attribution.dart';
import '../../../analytics/domain/repositories/playback_listening_segment_repository.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/services/release_chart_eligibility.dart';
import '../../../library/application/models/library_album.dart';
import '../../../library/application/models/library_artist.dart';
import '../../../library/application/models/library_track.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../library/domain/entities/library_organization.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../models/magazine_cover.dart';
import '../models/magazine_month.dart';
import '../sources/live_chart_standings.dart';

/// Finalized chart history the cover may cite. Supplied by the caller from
/// the existing chart source; the service never finalizes or writes charts.
class MagazineChartHistory {
  const MagazineChartHistory({this.hot100 = const [], this.albums = const []});

  /// Sonus Hot 100 snapshots ([ChartType.songs]).
  final List<ChartSnapshot> hot100;

  /// Albums & EPs chart snapshots ([ChartType.albums]).
  final List<ChartSnapshot> albums;
}

/// The thresholds of decision D1, in one place.
abstract final class MagazineCoverRules {
  /// A cover's leader needs at least this many qualified streams in the
  /// featured month.
  static const int minimumLeaderStreams = 3;

  /// A removed artist with no stored name: the original Home's fallback
  /// (`HomeDataService.unknownArtistName`), never an invented name.
  static const String unknownArtistName = 'Unknown artist';

  /// Entries at which the current month is ready to replace the previous
  /// month's ranking.
  static const int readyEntries = 3;

  /// Fewest entries that ever replace a previous month's ranking.
  static const int minimumEntriesToReplace = 2;

  /// need(P): eligible current-month entries required, given the previous
  /// month's eligible entries. With nothing last month, one is enough.
  static int requiredCurrentEntries(int previousEntries) {
    if (previousEntries <= 0) return 1;
    return math.max(
      minimumEntriesToReplace,
      math.min(readyEntries, previousEntries),
    );
  }
}

/// Chooses the issue's covers (decisions D1-D4). Read only: it reads
/// qualified plays, listening time, the library, release eligibility and
/// the supplied finalized chart history, and writes nothing.
///
/// For each template (Artist, Song, Album), independently:
/// 1. Rank the current month and the previous month with the existing
///    analytics ranking (qualified streams, then most recent qualified
///    play, then id). Artists follow the existing listening attribution.
/// 2. Apply the template's filters, keeping the order: Song skips blocked
///    songs and songs no longer in the library (the original Home rule);
///    Album keeps Albums & EPs only (D2) and skips releases no longer in the
///    library; Artist keeps every artist, a removed one as historical.
/// 3. The current month features the template when it has at least
///    need(P) eligible entries and its leader has at least 3 streams.
///    Otherwise the previous month does, if its leader has at least 3.
///    Otherwise the template has no cover. Nothing older is ever used.
///
/// A ranked artist with no reliable name (only the fallback) is never a
/// cover star: the Artist template then has no cover, and neither a
/// lower-ranked artist nor the previous month is used in its place (C14).
///
/// With no ranked cover at all, the issue shows one fallback cover: the
/// library cover when the library has playable songs, else the welcome
/// cover.
class MagazineCoverService {
  MagazineCoverService({
    required LibraryQueryRepository library,
    required QualifiedPlayRepository qualifiedPlays,
    required PlaybackSessionRepository playbackSessions,
    required PlaybackListeningSegmentRepository listeningSegments,
    required ReleaseChartEligibility releaseEligibility,
    ListeningArtistAttribution? artistAttribution,
    Future<Map<String, ReleaseFormat?>> Function()? releaseFormats,
    LiveChartStandingsReader? standings,
  }) : _library = library,
       _standings = standings,
       _loadReleaseFormats = releaseFormats,
       _qualifiedPlays = qualifiedPlays,
       _playbackSessions = playbackSessions,
       _releaseEligibility = releaseEligibility,
       _artistAttribution = artistAttribution == null
           ? null
           : _AttributionPerLoad(artistAttribution) {
    _rankings = AnalyticsEntityRankingService(
      qualifiedPlays: qualifiedPlays,
      artistAttribution: _artistAttribution,
    );
    _durations = AnalyticsArtistListeningDurationService(
      playbackSessions: playbackSessions,
      listeningSegments: listeningSegments,
      artistAttribution: _artistAttribution,
    );
  }

  final LibraryQueryRepository _library;

  /// The current chart standings covers cite (App Update 1.4 final
  /// release); without it covers cite no position.
  final LiveChartStandingsReader? _standings;
  final QualifiedPlayRepository _qualifiedPlays;
  final PlaybackSessionRepository _playbackSessions;
  final ReleaseChartEligibility _releaseEligibility;

  /// The artist attribution, read once per [load] and shared by every
  /// ranking and fact of that load.
  final _AttributionPerLoad? _artistAttribution;

  /// The existing verified formats for naming releases
  /// (`LibraryOrganizationService.releaseFormatsForDisplay`): stated formats,
  /// with releases missing from the map being Albums. Read only.
  final Future<Map<String, ReleaseFormat?>> Function()? _loadReleaseFormats;
  Map<String, ReleaseFormat?>? _releaseFormats;
  late final AnalyticsEntityRankingService _rankings;
  late final AnalyticsArtistListeningDurationService _durations;

  /// Library rows read during the current [load], by id: a candidate seen
  /// in both months, or again for a fact, is read once.
  final Map<String, Future<LibraryTrack?>> _tracks = {};
  final Map<String, Future<LibraryAlbum?>> _albums = {};
  final Map<String, Future<LibraryArtist?>> _artists = {};

  Future<LibraryTrack?> _trackById(String id) =>
      _tracks.putIfAbsent(id, () => _library.getTrackById(id));
  Future<LibraryAlbum?> _albumById(String id) =>
      _albums.putIfAbsent(id, () => _library.getAlbumById(id));
  Future<LibraryArtist?> _artistById(String id) =>
      _artists.putIfAbsent(id, () => _library.getArtistById(id));

  Future<MagazineIssueSnapshot> load({
    required DateTime referenceLocal,
    MagazineChartHistory charts = const MagazineChartHistory(),
  }) => loadWhileChartsLoad(
    referenceLocal: referenceLocal,
    charts: Future<MagazineChartHistory>.value(charts),
  );

  /// [load], begun before the finalized chart history is known (startup
  /// performance, App Update 1.4): everything the rules read is read at
  /// once, alongside [charts], which is awaited only where a cover cites a
  /// chart. The issue is the one [load] returns for the same history.
  ///
  /// Reads that do not depend on each other run together: on a busy
  /// database (the app's other startup work queues there too) each read
  /// waits its turn, so the fewer reads that wait for another, the sooner
  /// the cover is ready.
  Future<MagazineIssueSnapshot> loadWhileChartsLoad({
    required DateTime referenceLocal,
    required Future<MagazineChartHistory> charts,
  }) async {
    _historicalArtistNames = null;
    _tracks.clear();
    _albums.clear();
    _artists.clear();
    _artistAttribution?.reset();
    final current = MagazineMonth.containing(referenceLocal);
    final previous = current.previous;
    // Read alongside everything else; awaited only where a cover cites a
    // position. A failed read cites none.
    final standings = _readStandings(referenceLocal);

    final reads = await Future.wait<Object?>([
      _loadReleaseFormats?.call() ?? Future<Object?>.value(),
      _rankings.load(
        period: AnalyticsPeriod.month,
        referenceLocal: referenceLocal,
      ),
      _rankings.load(
        period: AnalyticsPeriod.month,
        referenceLocal: previous.startLocal,
      ),
      excludedReleaseIds(_releaseEligibility),
    ]);
    _releaseFormats = reads[0] as Map<String, ReleaseFormat?>?;
    final currentRankings = reads[1]! as AnalyticsEntityRankings;
    final previousRankings = reads[2]! as AnalyticsEntityRankings;
    final excludedReleases = reads[3]! as Set<String>;

    final context = _LoadContext(
      current: current,
      previous: previous,
      charts: charts,
      standings: standings,
    );

    // The templates are chosen independently (D1), so together; the
    // issue keeps their order.
    final outcomes = await Future.wait([
      _choose(
        context,
        MagazineCoverTemplate.artist,
        current: _ArtistCandidates(this, currentRankings.artists),
        previous: _ArtistCandidates(this, previousRankings.artists),
      ),
      _choose(
        context,
        MagazineCoverTemplate.song,
        current: _SongCandidates(this, currentRankings.songs),
        previous: _SongCandidates(this, previousRankings.songs),
      ),
      _choose(
        context,
        MagazineCoverTemplate.album,
        current: _AlbumCandidates(
          this,
          currentRankings.albums,
          excludedReleases,
        ),
        previous: _AlbumCandidates(
          this,
          previousRankings.albums,
          excludedReleases,
        ),
      ),
    ]);

    final ranked = [for (final outcome in outcomes) ?outcome.cover];

    return MagazineIssueSnapshot(
      issue: MagazineIssue(month: current),
      covers: List.unmodifiable(
        ranked.isNotEmpty ? ranked : [await _fallbackCover()],
      ),
      outcomes: List.unmodifiable(outcomes),
      referenceLocal: referenceLocal,
    );
  }

  Future<MagazineTemplateOutcome> _choose(
    _LoadContext context,
    MagazineCoverTemplate template, {
    required _Candidates current,
    required _Candidates previous,
  }) async {
    // The rule never needs more than [readyEntries] eligible entries.
    final (previousEntries, currentEntries) = await _both(
      previous.eligible(MagazineCoverRules.readyEntries),
      current.eligible(MagazineCoverRules.readyEntries),
    );
    final needed = MagazineCoverRules.requiredCurrentEntries(
      previousEntries.length,
    );

    _Candidate? leader;
    MagazineMonth? month;
    MagazineCoverEligibility? eligibility;

    if (currentEntries.length >= needed &&
        currentEntries.first.ranking.qualifiedStreamCount >=
            MagazineCoverRules.minimumLeaderStreams) {
      leader = currentEntries.first;
      month = context.current;
      eligibility = MagazineCoverEligibility.currentMonth;
    } else if (previousEntries.isNotEmpty &&
        previousEntries.first.ranking.qualifiedStreamCount >=
            MagazineCoverRules.minimumLeaderStreams) {
      leader = previousEntries.first;
      month = context.previous;
      eligibility = MagazineCoverEligibility.previousMonthFallback;
    }

    RankedMagazineCover? cover;
    var omittedForMissingName = false;
    final subject = leader == null ? null : await leader.subject();
    if (subject != null && subject.hasFallbackTitle) {
      // C14: no cover star without a reliable name.
      omittedForMissingName = true;
    } else if (leader != null &&
        subject != null &&
        month != null &&
        eligibility != null) {
      final ranking = month == context.current ? current : previous;
      final status = month == context.current
          ? MagazinePeriodStatus.monthToDate
          : MagazinePeriodStatus.completedMonth;
      final chart = _chartFacts(
        template: template,
        entityId: leader.ranking.entityId,
        month: month,
        status: status,
        // Artist covers cite no chart, so never wait for one.
        charts: template == MagazineCoverTemplate.artist
            ? const MagazineChartHistory()
            : await context.charts,
      );
      cover = RankedMagazineCover(
        template: template,
        featuredMonth: month,
        status: status,
        eligibility: eligibility,
        subject: subject,
        qualifiedStreams: leader.ranking.qualifiedStreamCount,
        isOutrightLeader: ranking.isOutright(leader),
        facts: List.unmodifiable([
          MagazineCoverFact(
            kind: MagazineFactKind.periodStreams,
            source: MagazineFactSource.qualifiedPlays,
            month: month,
            status: status,
            count: leader.ranking.qualifiedStreamCount,
          ),
          if (template == MagazineCoverTemplate.artist)
            ...await _artistFacts(leader.ranking.entityId, month, status),
          ...chart.facts,
          ..._standingFacts(
            template: template,
            entityId: leader.ranking.entityId,
            month: month,
            status: status,
            standings: await context.standings,
          ),
        ]),
        chartFactsWithheld: chart.withheld,
      );
    }

    return MagazineTemplateOutcome(
      template: template,
      currentEntries: currentEntries.length,
      currentLeaderStreams:
          currentEntries.firstOrNull?.ranking.qualifiedStreamCount,
      previousEntries: previousEntries.length,
      previousLeaderStreams:
          previousEntries.firstOrNull?.ranking.qualifiedStreamCount,
      requiredCurrentEntries: needed,
      omittedForMissingName: omittedForMissingName,
      cover: cover,
    );
  }

  /// Listening time and the most-streamed song, both for [month], with the
  /// same artist attribution as the ranking.
  Future<List<MagazineCoverFact>> _artistFacts(
    String artistId,
    MagazineMonth month,
    MagazinePeriodStatus status,
  ) async {
    final facts = <MagazineCoverFact>[];

    final window = month.window;
    final (durations, plays) = await _both(
      _durations.load(
        period: AnalyticsPeriod.month,
        referenceLocal: month.startLocal,
      ),
      _qualifiedPlays.getAll(
        qualifiedAtOrAfter: window.startUtc,
        qualifiedBefore: window.endUtc,
      ),
    );
    final listened = durations[artistId] ?? Duration.zero;
    if (listened > Duration.zero) {
      facts.add(
        MagazineCoverFact(
          kind: MagazineFactKind.periodListeningTime,
          source: MagazineFactSource.listeningSegments,
          month: month,
          status: status,
          duration: listened,
        ),
      );
    }

    final attributor = await ArtistAttributor.of(_artistAttribution);
    final songs = <String, _SongTally>{};
    for (final play in plays) {
      final owner = attributor.artistFor(
        artistId: play.artistId,
        albumId: play.albumId,
      );
      if (owner != artistId) continue;
      final tally = songs.putIfAbsent(play.songId, () => _SongTally());
      tally.streams++;
      final at = play.qualifiedAt.toUtc();
      final last = tally.lastQualifiedAt;
      if (last == null || at.isAfter(last)) tally.lastQualifiedAt = at;
    }

    final ordered = songs.entries.toList()
      ..sort((a, b) {
        final byStreams = b.value.streams.compareTo(a.value.streams);
        if (byStreams != 0) return byStreams;
        final byRecent = b.value.lastQualifiedAt!.compareTo(
          a.value.lastQualifiedAt!,
        );
        if (byRecent != 0) return byRecent;
        return a.key.compareTo(b.key);
      });

    for (final entry in ordered) {
      final track = await _trackById(entry.key);
      if (track == null || track.isBlocked) continue;
      facts.add(
        MagazineCoverFact(
          kind: MagazineFactKind.artistTopSong,
          source: MagazineFactSource.qualifiedPlays,
          month: month,
          status: status,
          count: entry.value.streams,
          subject: _songSubject(track),
        ),
      );
      break;
    }

    return facts;
  }

  Future<LiveChartStandings?> _readStandings(DateTime referenceLocal) async {
    final reader = _standings;
    if (reader == null) return null;
    try {
      return await reader.read(referenceLocal: referenceLocal);
    } catch (_) {
      return null;
    }
  }

  /// Positions on the current charts (career standings) now: the Song on
  /// the Hot 100, the release on Albums & EPs, and for the Artist their
  /// highest-placed song on the Hot 100. Nothing when off the chart or
  /// unavailable.
  List<MagazineCoverFact> _standingFacts({
    required MagazineCoverTemplate template,
    required String entityId,
    required MagazineMonth month,
    required MagazinePeriodStatus status,
    required LiveChartStandings? standings,
  }) {
    if (standings == null) return const [];
    switch (template) {
      case MagazineCoverTemplate.song:
        final rank = standings.hot100Rank(entityId);
        if (rank == null) return const [];
        return [
          MagazineCoverFact(
            kind: MagazineFactKind.hot100Standing,
            source: MagazineFactSource.currentHot100,
            month: month,
            status: status,
            count: rank,
          ),
        ];
      case MagazineCoverTemplate.album:
        final rank = standings.albumsRank(entityId);
        if (rank == null) return const [];
        return [
          MagazineCoverFact(
            kind: MagazineFactKind.albumsStanding,
            source: MagazineFactSource.currentAlbumsChart,
            month: month,
            status: status,
            count: rank,
          ),
        ];
      case MagazineCoverTemplate.artist:
        final entry = standings.bestHot100SongBy(entityId);
        if (entry == null) return const [];
        return [
          MagazineCoverFact(
            kind: MagazineFactKind.artistHot100Standing,
            source: MagazineFactSource.currentHot100,
            month: month,
            status: status,
            count: entry.rank,
            subject: MagazineCoverSubject(
              entityId: entry.entity.entityId,
              title: entry.entity.title,
              artistId: entry.entity.artistId,
              artistName: entry.entity.artistName,
            ),
          ),
        ];
    }
  }

  /// Chart facts from finalized weeks that ended in [month]. A claim is
  /// made only when every such week is of `original` provenance.
  ({List<MagazineCoverFact> facts, bool withheld}) _chartFacts({
    required MagazineCoverTemplate template,
    required String entityId,
    required MagazineMonth month,
    required MagazinePeriodStatus status,
    required MagazineChartHistory charts,
  }) {
    // Artist covers make no chart claim: chart rows carry the performer,
    // not the attributed artist the ranking uses.
    if (template == MagazineCoverTemplate.artist) {
      return (facts: const [], withheld: false);
    }

    final (
      history,
      chartType,
      source,
      peakKind,
      numberOneKind,
    ) = switch (template) {
      MagazineCoverTemplate.song => (
        charts.hot100,
        ChartType.songs,
        MagazineFactSource.finalizedHot100,
        MagazineFactKind.hot100Peak,
        MagazineFactKind.hot100WeeksAtNumberOne,
      ),
      MagazineCoverTemplate.album => (
        charts.albums,
        ChartType.albums,
        MagazineFactSource.finalizedAlbumsChart,
        MagazineFactKind.albumsChartPeak,
        MagazineFactKind.albumsChartWeeksAtNumberOne,
      ),
      MagazineCoverTemplate.artist => throw StateError('unreachable'),
    };

    final weeks = <DateTime, ChartSnapshot>{};
    for (final snapshot in history) {
      if (!snapshot.isFinalized || snapshot.chartType != chartType) continue;
      if (!month.containsWeekEnding(snapshot.weekEndUtc)) continue;
      weeks[snapshot.weekStartUtc.toUtc()] = snapshot;
    }
    if (weeks.isEmpty) return (facts: const [], withheld: false);

    if (weeks.values.any(
      (week) => week.provenance != ChartSnapshotProvenance.original,
    )) {
      return (facts: const [], withheld: true);
    }

    int? peak;
    var weeksAtNumberOne = 0;
    for (final week in weeks.values) {
      for (final entry in week.officialEntries) {
        if (entry.entity.entityId != entityId) continue;
        peak = peak == null ? entry.rank : math.min(peak, entry.rank);
        if (entry.rank == 1) weeksAtNumberOne++;
      }
    }
    if (peak == null) return (facts: const [], withheld: false);

    return (
      facts: List<MagazineCoverFact>.unmodifiable([
        MagazineCoverFact(
          kind: peakKind,
          source: source,
          month: month,
          status: status,
          count: peak,
          chartWeeks: weeks.length,
        ),
        if (weeksAtNumberOne > 0)
          MagazineCoverFact(
            kind: numberOneKind,
            source: source,
            month: month,
            status: status,
            count: weeksAtNumberOne,
            chartWeeks: weeks.length,
          ),
      ]),
      withheld: false,
    );
  }

  Future<MagazineCover> _fallbackCover() async {
    final tracks = await _library.getTracks();
    final playable = tracks.where(PlaybackCoordinator.isPlayable).toList();
    if (playable.isEmpty) return const WelcomeMagazineCover();

    final releaseIds = {for (final track in playable) track.albumId};
    final albums =
        (await _library.getAlbums())
            .where((album) => releaseIds.contains(album.albumId))
            .toList()
          ..sort(_newestAddedFirst);

    return LibraryMagazineCover(
      songCount: playable.length,
      artistCount: {for (final track in playable) track.artistId}.length,
      releaseCount: releaseIds.length,
      newestRelease: albums.isEmpty
          ? null
          : _albumSubject(albums.first, isAvailable: true),
    );
  }

  /// The original Home's New Releases order.
  static int _newestAddedFirst(LibraryAlbum a, LibraryAlbum b) {
    final byDate = b.dateAdded.compareTo(a.dateAdded);
    if (byDate != 0) return byDate;
    final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (byTitle != 0) return byTitle;
    return a.albumId.compareTo(b.albumId);
  }

  MagazineCoverSubject _songSubject(LibraryTrack track) => MagazineCoverSubject(
    entityId: track.songId,
    title: track.displayTitle,
    artistId: track.artistId,
    artistName: track.creditLine,
    artworkPath: track.artworkPath,
    isAvailable: PlaybackCoordinator.isPlayable(track),
    duration: track.durationSeconds > 0
        ? Duration(seconds: track.durationSeconds)
        : null,
  );

  MagazineCoverSubject _albumSubject(
    LibraryAlbum album, {
    required bool isAvailable,
    List<LibraryTrack>? tracks,
  }) {
    final genre = album.genre?.trim();
    final formats = _releaseFormats;
    return MagazineCoverSubject(
      entityId: album.albumId,
      title: album.displayTitle,
      artistId: album.artistId,
      artistName: album.artistName,
      artworkPath: album.artworkPath,
      isAvailable: isAvailable,
      releaseFormat: formats == null
          ? null
          : formats[album.albumId] == ReleaseFormat.ep
          ? ReleaseFormat.ep
          : ReleaseFormat.album,
      trackCount: album.trackCount > 0 ? album.trackCount : null,
      duration: tracks == null ? null : _shownEditionLength(album, tracks),
      genre: genre == null || genre.isEmpty ? null : genre,
    );
  }

  /// The total length of the tracks [LibraryAlbum.trackCount] counts (the
  /// shown edition, or every track without one), or null when any length is
  /// unknown or the tracks don't match the stored count.
  static Duration? _shownEditionLength(
    LibraryAlbum album,
    List<LibraryTrack> tracks,
  ) {
    final edition = album.primaryEditionId;
    final shown = edition == null
        ? tracks
        : tracks.where((t) => t.albumEditionId == edition).toList();
    if (shown.isEmpty || shown.length != album.trackCount) return null;
    if (shown.any((t) => t.durationSeconds <= 0)) return null;
    return Duration(
      seconds: shown.fold(0, (total, t) => total + t.durationSeconds),
    );
  }

  Future<Map<String, String>>? _historicalArtistNames;

  /// The most recent stored artist name per artist id in listening
  /// history, read only when a ranked artist is missing (as on the
  /// original Home), and at most once per [load].
  Future<String?> _historicalArtistName(String artistId) async {
    final names = await (_historicalArtistNames ??= _readHistoricalNames());
    return names[artistId];
  }

  Future<Map<String, String>> _readHistoricalNames() async {
    final latest = <String, (DateTime, String)>{};
    for (final session in await _playbackSessions.getAll()) {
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

class _LoadContext {
  const _LoadContext({
    required this.current,
    required this.previous,
    required this.charts,
    required this.standings,
  });

  final MagazineMonth current;
  final MagazineMonth previous;

  /// The finalized chart history, possibly still being read.
  final Future<MagazineChartHistory> charts;

  /// The current chart standings, possibly still being read; null when
  /// unavailable.
  final Future<LiveChartStandings?> standings;
}

/// [a] and [b], run together. Like [Future.wait], it waits for both and
/// then throws the first error, so neither error goes unhandled.
Future<(A, B)> _both<A, B>(Future<A> a, Future<B> b) async {
  final results = await Future.wait<Object?>([a, b]);
  return (results[0] as A, results[1] as B);
}

class _SongTally {
  int streams = 0;
  DateTime? lastQualifiedAt;
}

/// A ranked entry that passed its template's filters.
class _Candidate {
  const _Candidate(this.ranking, this.subject);

  final AnalyticsRankedEntity ranking;
  final Future<MagazineCoverSubject> Function() subject;
}

/// One month's ranking for one template, filtered in order.
abstract class _Candidates {
  _Candidates(this.service, this.rankings);

  final MagazineCoverService service;
  final List<AnalyticsRankedEntity> rankings;

  /// Up to [limit] eligible entries, in ranking order.
  ///
  /// The first [limit] entries are always examined, so they are read
  /// together; any after them only while entries are still missing, one at
  /// a time, as before.
  Future<List<_Candidate>> eligible(int limit) async {
    final first = rankings.take(limit).toList();
    final result = [
      for (final candidate in await Future.wait(first.map(admit))) ?candidate,
    ];
    for (final ranking in rankings.skip(first.length)) {
      if (result.length >= limit) break;
      final candidate = await admit(ranking);
      if (candidate != null) result.add(candidate);
    }
    return result;
  }

  Future<_Candidate?> admit(AnalyticsRankedEntity ranking);

  /// Ranked entries the template never features in any case.
  bool ignored(AnalyticsRankedEntity ranking) => false;

  /// Whether [leader] has strictly more streams than every other entry.
  bool isOutright(_Candidate leader) => rankings.every(
    (r) =>
        r.entityId == leader.ranking.entityId ||
        ignored(r) ||
        r.qualifiedStreamCount < leader.ranking.qualifiedStreamCount,
  );
}

class _ArtistCandidates extends _Candidates {
  _ArtistCandidates(super.service, super.rankings);

  @override
  Future<_Candidate?> admit(AnalyticsRankedEntity ranking) async {
    final id = ranking.entityId;
    final artist = await service._artistById(id);
    if (artist == null) {
      // Keeps its place, named from listening history (S2).
      return _Candidate(ranking, () async {
        final stored = await service._historicalArtistName(id);
        return MagazineCoverSubject(
          entityId: id,
          title: stored ?? MagazineCoverRules.unknownArtistName,
          artistId: id,
          isHistorical: true,
          isAvailable: false,
          hasFallbackTitle: stored == null,
        );
      });
    }
    return _Candidate(ranking, () async {
      final tracks = await service._library.getTracksByArtistId(id);
      final topArtists = artist.topArtistsArtworkPath?.trim();
      final header = artist.headerArtworkPath?.trim();
      return MagazineCoverSubject(
        entityId: id,
        title: artist.name,
        artistId: id,
        artistName: artist.name,
        artworkPath: topArtists != null && topArtists.isNotEmpty
            ? topArtists
            : header != null && header.isNotEmpty
            ? header
            : null,
        isAvailable: tracks.any(PlaybackCoordinator.isPlayable),
      );
    });
  }
}

class _SongCandidates extends _Candidates {
  _SongCandidates(super.service, super.rankings);

  @override
  Future<_Candidate?> admit(AnalyticsRankedEntity ranking) async {
    final track = await service._trackById(ranking.entityId);
    if (track == null || track.isBlocked) return null;
    return _Candidate(ranking, () async => service._songSubject(track));
  }
}

class _AlbumCandidates extends _Candidates {
  _AlbumCandidates(super.service, super.rankings, this.excluded);

  /// Singles (D2), from the shared release chart eligibility.
  final Set<String> excluded;

  @override
  bool ignored(AnalyticsRankedEntity ranking) =>
      excluded.contains(ranking.entityId);

  @override
  Future<_Candidate?> admit(AnalyticsRankedEntity ranking) async {
    if (excluded.contains(ranking.entityId)) return null;
    final album = await service._albumById(ranking.entityId);
    if (album == null) return null;
    return _Candidate(ranking, () async {
      final tracks = await service._library.getTracksByAlbumId(album.albumId);
      return service._albumSubject(
        album,
        isAvailable: tracks.any(PlaybackCoordinator.isPlayable),
        tracks: tracks,
      );
    });
  }
}

/// Reads the wrapped attribution at most once between [reset]s: one cover
/// load ranks two months, totals listening time and tallies an artist's
/// songs, all with the same attribution.
class _AttributionPerLoad implements ListeningArtistAttribution {
  _AttributionPerLoad(this._attribution);

  final ListeningArtistAttribution _attribution;
  Future<ArtistAttributor>? _loaded;

  void reset() => _loaded = null;

  @override
  Future<ArtistAttributor> load() => _loaded ??= _attribution.load();
}

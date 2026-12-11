// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';

import '../../analytics/application/services/listening_artist_attribution.dart';
import '../../charts/domain/models/chart_type.dart';
import '../../library/application/models/library_track.dart';
import '../../library/application/repositories/library_query_repository.dart';
import '../data/sqlite_listening_facts_reader.dart';
import '../domain/listening_facts.dart';

typedef IntelligenceClock = DateTime Function();

/// The Sonus 100's completed weeks of a chart, oldest first: the lifetime
/// standings at each week's close, as its chart history shows them.
typedef IntelligenceChartWeeks =
    Future<List<FinalizedChartWeek>> Function(ChartType chartType);

/// Everything Living Playlists, Discovery, Listening Intelligence and the
/// Records Ledger read, worked out once per change of library or listening.
class LibraryIntelligenceSnapshot {
  LibraryIntelligenceSnapshot({
    required this.generatedAtUtc,
    required List<LibraryTrack> tracks,
    required this.songFacts,
    required this.songWeeks,
    required this.albumWeeks,
    required this.artistOfSong,
    this.mainArtistsBySong = const {},
  }) : tracks = List.unmodifiable(tracks),
       tracksById = {for (final t in tracks) t.songId: t},
       songCareers = chartCareersOf(songWeeks),
       albumCareers = chartCareersOf(albumWeeks) {
    final streams = <String, int>{};
    final charting = <String, int>{};
    for (final track in tracks) {
      final artist = artistOfSong[track.songId] ?? track.artistId;
      streams[artist] =
          (streams[artist] ?? 0) + factsFor(track.songId).lifetimeStreams;
      if (songCareers.containsKey(track.songId)) {
        charting[artist] = (charting[artist] ?? 0) + 1;
      }
    }
    final ranked = streams.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) {
        final byStreams = b.value.compareTo(a.value);
        return byStreams != 0 ? byStreams : a.key.compareTo(b.key);
      });
    artistLifetimeStreams = Map.unmodifiable(streams);
    artistLifetimeRank = Map.unmodifiable({
      for (final (i, e) in ranked.indexed) e.key: i + 1,
    });
    artistChartingSongs = Map.unmodifiable(charting);
  }

  final DateTime generatedAtUtc;

  /// Every song in the library (blacklisted and unavailable ones included;
  /// each consumer decides what to do with them).
  final List<LibraryTrack> tracks;
  final Map<String, LibraryTrack> tracksById;
  final Map<String, SongListeningFacts> songFacts;

  /// The Sonus 100 at each completed week's close, oldest first.
  final List<FinalizedChartWeek> songWeeks;
  final List<FinalizedChartWeek> albumWeeks;
  final Map<String, ChartCareerFacts> songCareers;
  final Map<String, ChartCareerFacts> albumCareers;

  /// The artist each song's plays count for (listening attribution).
  final Map<String, String> artistOfSong;

  /// Each song's primary and co-primary artists from its credits.
  final Map<String, Set<String>> mainArtistsBySong;

  late final Map<String, int> artistLifetimeStreams;

  /// 1 = the artist with the most lifetime streams. Artists with none are
  /// not ranked.
  late final Map<String, int> artistLifetimeRank;

  /// How many of each artist's songs have charted (the Sonus 100).
  late final Map<String, int> artistChartingSongs;

  SongListeningFacts factsFor(String songId) =>
      songFacts[songId] ?? SongListeningFacts.empty(songId);

  String artistOf(LibraryTrack track) =>
      artistOfSong[track.songId] ?? track.artistId;

  /// Records Ledger attribution for the song chart: the song's attributed
  /// primary artist plus any co-primary artists; never featured or guest
  /// artists. Songs no longer in the library keep their recorded artist.
  Set<String> songChartCredits(FinalizedChartEntry entry) {
    final track = tracksById[entry.entityId];
    if (track == null) {
      final recorded = entry.artistId;
      return recorded == null || recorded.isEmpty ? const {} : {recorded};
    }
    return {
      artistOf(track),
      for (final artist
          in mainArtistsBySong[entry.entityId] ?? const <String>{})
        if (artist != track.artistId) artist,
    };
  }

  /// Album chart attribution: the album's owner as recorded.
  Set<String> albumChartCredits(FinalizedChartEntry entry) {
    final recorded = entry.artistId;
    return recorded == null || recorded.isEmpty ? const {} : {recorded};
  }

  /// The current library name of an artist, if it is in the library.
  String? artistName(String artistId) => _artistNames[artistId];

  late final Map<String, String> _artistNames = {
    for (final t in tracks) t.artistId: t.artistName,
  };
}

/// Builds and caches the [LibraryIntelligenceSnapshot]. Reads are grouped
/// (one query for all plays, one for each chart's whole history), and the
/// result is kept until [invalidate] (library or listening changed) or
/// until it is older than [maxAge] (the day windows move with time).
class LibraryIntelligenceService extends ChangeNotifier {
  LibraryIntelligenceService({
    required ListeningFactsReader reader,
    required LibraryQueryRepository library,
    required IntelligenceChartWeeks chartWeeks,
    Future<Map<String, int>> Function()? lifetimeAdjustments,
    ListeningArtistAttribution? attribution,
    IntelligenceClock? now,
    this.maxAge = const Duration(minutes: 30),
  }) : _reader = reader,
       _library = library,
       _chartWeeks = chartWeeks,
       _adjustments = lifetimeAdjustments,
       _attribution = attribution,
       _now = now ?? DateTime.now;

  final ListeningFactsReader _reader;
  final LibraryQueryRepository _library;
  final IntelligenceChartWeeks _chartWeeks;
  final Future<Map<String, int>> Function()? _adjustments;
  final ListeningArtistAttribution? _attribution;
  final IntelligenceClock _now;
  final Duration maxAge;

  Future<LibraryIntelligenceSnapshot>? _pending;
  LibraryIntelligenceSnapshot? _latest;
  int _generation = 0;

  /// Increments whenever the data behind the snapshot changed.
  int get generation => _generation;

  LibraryIntelligenceSnapshot? get latest => _latest;

  DateTime now() => _now();

  Future<LibraryIntelligenceSnapshot> snapshot() {
    final latest = _latest;
    if (latest != null &&
        _now().toUtc().difference(latest.generatedAtUtc) < maxAge) {
      return Future.value(latest);
    }
    return _pending ??= _build().whenComplete(() => _pending = null);
  }

  /// The library or listening changed: the next [snapshot] reads again.
  void invalidate() {
    _latest = null;
    _generation++;
    notifyListeners();
  }

  Future<LibraryIntelligenceSnapshot> _build() async {
    final generation = _generation;
    final nowUtc = _now().toUtc();
    final tracks = await _library.getTracks();
    final facts = await _reader.songFacts(nowUtc: nowUtc);
    final adjustments = await _adjustments?.call() ?? const <String, int>{};
    final adjusted = <String, SongListeningFacts>{...facts};
    for (final MapEntry(key: songId, value: delta) in adjustments.entries) {
      if (delta == 0) continue;
      final base = facts[songId] ?? SongListeningFacts.empty(songId);
      adjusted[songId] = SongListeningFacts(
        songId: songId,
        lifetimeStreams: (base.lifetimeStreams + delta).clamp(0, 1 << 31),
        firstQualifiedAt: base.firstQualifiedAt,
        lastQualifiedAt: base.lastQualifiedAt,
        windowStreams: base.windowStreams,
        lastBeforeRecentAt: base.lastBeforeRecentAt,
        firstRecentAt: base.firstRecentAt,
      );
    }
    final attributor = await ArtistAttributor.of(_attribution);
    final songWeeks = await _chartWeeks(ChartType.songs);
    final albumWeeks = await _chartWeeks(ChartType.albums);
    final credits = await _reader.mainArtistCredits();
    final snapshot = LibraryIntelligenceSnapshot(
      generatedAtUtc: nowUtc,
      tracks: tracks,
      songFacts: adjusted,
      songWeeks: songWeeks,
      albumWeeks: albumWeeks,
      artistOfSong: {
        for (final t in tracks)
          t.songId: attributor.artistFor(
            artistId: t.artistId,
            albumId: t.albumId,
          ),
      },
      mainArtistsBySong: credits,
    );
    if (generation == _generation) _latest = snapshot;
    return snapshot;
  }
}

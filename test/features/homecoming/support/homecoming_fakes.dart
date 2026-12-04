// Read-only fakes for Homecoming Phase 1 tests. Every write method throws
// and is counted, so a test can prove a service never writes.
import 'package:sonus_next/features/analytics/application/services/listening_artist_attribution.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_listening_segment.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/models/listening_history_cursor.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_session_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/domain/services/release_chart_eligibility.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

/// Counts every write any fake was asked to do.
class WriteLog {
  final List<String> attempts = [];

  Never write(String what) {
    attempts.add(what);
    throw StateError('Read-only violation: $what');
  }
}

class FakeQualifiedPlays implements QualifiedPlayRepository {
  FakeQualifiedPlays(this.writes, [Iterable<QualifiedPlay> plays = const []])
    : plays = List.of(plays);

  final WriteLog writes;
  final List<QualifiedPlay> plays;
  int reads = 0;

  @override
  Future<void> create(QualifiedPlay play) async => writes.write('plays.create');

  @override
  Future<void> save(QualifiedPlay play) async => writes.write('plays.save');

  @override
  Future<QualifiedPlay?> getById(String id) async =>
      plays.where((p) => p.id == id).firstOrNull;

  @override
  Future<QualifiedPlay?> getByPlaybackSessionId(String id) async =>
      plays.where((p) => p.playbackSessionId == id).firstOrNull;

  @override
  Future<List<QualifiedPlay>> getByPlaybackSessionIds(
    Iterable<String> ids,
  ) async {
    final set = ids.toSet();
    return plays.where((p) => set.contains(p.playbackSessionId)).toList();
  }

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async {
    reads++;
    return plays.where((p) {
      final at = p.qualifiedAt.toUtc();
      if (qualifiedAtOrAfter != null && at.isBefore(qualifiedAtOrAfter)) {
        return false;
      }
      if (qualifiedBefore != null && !at.isBefore(qualifiedBefore)) {
        return false;
      }
      return true;
    }).toList()..sort((a, b) => a.qualifiedAt.compareTo(b.qualifiedAt));
  }
}

class FakeSessions implements PlaybackSessionRepository {
  FakeSessions(this.writes, [Iterable<PlaybackSession> sessions = const []])
    : sessions = List.of(sessions);

  final WriteLog writes;
  final List<PlaybackSession> sessions;
  int pagesRead = 0;

  @override
  Future<void> create(PlaybackSession session) async =>
      writes.write('sessions.create');

  @override
  Future<void> save(PlaybackSession session) async =>
      writes.write('sessions.save');

  @override
  Future<PlaybackSession?> getById(String id) async =>
      sessions.where((s) => s.id == id).firstOrNull;

  @override
  Future<List<PlaybackSession>> getByIds(Iterable<String> ids) async {
    final set = ids.toSet();
    return sessions.where((s) => set.contains(s.id)).toList();
  }

  @override
  Future<List<PlaybackSession>> getOpen() async =>
      sessions.where((s) => s.endedAt == null).toList();

  @override
  Future<List<PlaybackSession>> getAll({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
  }) async {
    return _inRange(startedAtOrAfter, startedBefore)
      ..sort((a, b) => _byStart(a, b));
  }

  /// Mirrors `PlaybackSessionDao.findHistoryPage`: newest first, cursor
  /// strictly before (startedAt, id).
  @override
  Future<List<PlaybackSession>> getHistoryPage({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
    ListeningHistoryCursor? before,
    required int limit,
  }) async {
    pagesRead++;
    final rows = _inRange(startedAtOrAfter, startedBefore).where((s) {
      if (before == null) return true;
      final at = s.startedAt.toUtc();
      final cursor = before.startedAt.toUtc();
      return at.isBefore(cursor) ||
          (at.isAtSameMomentAs(cursor) && s.id.compareTo(before.sessionId) < 0);
    }).toList()..sort((a, b) => -_byStart(a, b));
    return rows.take(limit).toList();
  }

  List<PlaybackSession> _inRange(DateTime? from, DateTime? to) =>
      sessions.where((s) {
        final at = s.startedAt.toUtc();
        if (from != null && at.isBefore(from)) return false;
        if (to != null && !at.isBefore(to)) return false;
        return true;
      }).toList();

  static int _byStart(PlaybackSession a, PlaybackSession b) {
    final byTime = a.startedAt.compareTo(b.startedAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }
}

class FakeSegments implements PlaybackListeningSegmentRepository {
  FakeSegments(this.writes, [Iterable<PlaybackListeningSegment> s = const []])
    : segments = List.of(s);

  final WriteLog writes;
  final List<PlaybackListeningSegment> segments;

  @override
  Future<void> create(PlaybackListeningSegment segment) async =>
      writes.write('segments.create');

  @override
  Future<void> save(PlaybackListeningSegment segment) async =>
      writes.write('segments.save');

  @override
  Future<PlaybackListeningSegment?> getById(String id) async =>
      segments.where((s) => s.id == id).firstOrNull;

  @override
  Future<PlaybackListeningSegment?> getOpenForSession(String id) async =>
      segments
          .where((s) => s.playbackSessionId == id && s.endedAt == null)
          .firstOrNull;

  @override
  Future<List<PlaybackListeningSegment>> getForSession(String id) async =>
      segments.where((s) => s.playbackSessionId == id).toList();

  @override
  Future<List<PlaybackListeningSegment>> getAll({
    DateTime? startedBefore,
  }) async => segments
      .where(
        (s) =>
            startedBefore == null ||
            s.startedAt.toUtc().isBefore(startedBefore),
      )
      .toList();
}

/// The library query interface has no write methods; the fake records
/// reads only.
class FakeLibrary implements LibraryQueryRepository {
  FakeLibrary({
    Iterable<LibraryTrack> tracks = const [],
    Iterable<LibraryAlbum> albums = const [],
    Iterable<LibraryArtist> artists = const [],
  }) : tracks = List.of(tracks),
       albums = List.of(albums),
       artists = List.of(artists);

  final List<LibraryTrack> tracks;
  final List<LibraryAlbum> albums;
  final List<LibraryArtist> artists;

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => List.of(tracks);

  @override
  Future<List<LibraryTrack>> getRecentlyAddedTracks(int limit) async =>
      tracks.take(limit).toList();

  @override
  Future<LibraryTrack?> getTrackById(String songId) async =>
      tracks.where((t) => t.songId == songId).firstOrNull;

  @override
  Future<List<LibraryTrack>> getTracksByArtistId(
    String artistId, {
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => tracks.where((t) => t.artistId == artistId).toList();

  @override
  Future<List<LibraryTrack>> getTracksByAlbumId(String albumId) async =>
      tracks.where((t) => t.albumId == albumId).toList();

  @override
  Future<List<LibraryAlbum>> getAlbums() async => List.of(albums);

  @override
  Future<List<LibraryAlbum>> getRecentlyAddedAlbums(int limit) async =>
      albums.take(limit).toList();

  @override
  Future<LibraryAlbum?> getAlbumById(String albumId) async =>
      albums.where((a) => a.albumId == albumId).firstOrNull;

  @override
  Future<List<LibraryAlbum>> getAlbumsByArtistId(String artistId) async =>
      albums.where((a) => a.artistId == artistId).toList();

  @override
  Future<List<LibraryArtist>> getArtists() async => List.of(artists);

  @override
  Future<LibraryArtist?> getArtistById(String artistId) async =>
      artists.where((a) => a.artistId == artistId).firstOrNull;
}

class FakeReleaseEligibility implements ReleaseChartEligibility {
  FakeReleaseEligibility([this.singles = const {}]);

  final Set<String> singles;

  @override
  Future<Set<String>> excludedAlbumIds() async => singles;
}

/// Maps listed performers to an owner, like the organization attribution.
class FakeAttribution implements ListeningArtistAttribution {
  FakeAttribution(this.ownerOf);

  final Map<String, String> ownerOf;

  @override
  Future<ArtistAttributor> load() async =>
      ArtistAttributor((artistId, albumId) => ownerOf[artistId] ?? artistId);
}

// ---------------------------------------------------------------- builders

LibraryTrack track(
  String songId, {
  String? artistId,
  String? albumId,
  String? title,
  bool blocked = false,
  bool available = true,
  String? filePath,
  String? artworkPath,
  int durationSeconds = 200,
}) {
  final resolvedArtist = artistId ?? 'artist-$songId';
  final resolvedAlbum = albumId ?? 'album-$songId';
  return LibraryTrack(
    songId: songId,
    title: title ?? 'Title $songId',
    artistId: resolvedArtist,
    artistName: 'Name $resolvedArtist',
    albumId: resolvedAlbum,
    albumTitle: 'Release $resolvedAlbum',
    albumEditionId: 'edition-$resolvedAlbum',
    albumEditionTitle: 'Standard',
    albumEditionType: AlbumEditionType.standard,
    trackNumber: 1,
    durationSeconds: durationSeconds,
    isSingle: false,
    featuredArtists: const [],
    dateAdded: DateTime.utc(2026, 1, 1),
    isAvailable: available,
    isSongBlocked: blocked,
    filePath: filePath ?? 'C:/Music/$songId.mp3',
    artworkPath: artworkPath,
  );
}

LibraryAlbum album(
  String albumId, {
  String? artistId,
  String? title,
  DateTime? dateAdded,
  String? artworkPath,
}) => LibraryAlbum(
  albumId: albumId,
  title: title ?? 'Release $albumId',
  artistId: artistId ?? 'artist-$albumId',
  artistName: 'Name ${artistId ?? 'artist-$albumId'}',
  trackCount: 1,
  dateAdded: dateAdded ?? DateTime.utc(2026, 1, 1),
  artworkPath: artworkPath,
);

LibraryArtist artist(
  String artistId, {
  String? name,
  String? topArtistsArtworkPath,
  String? headerArtworkPath,
}) => LibraryArtist(
  artistId: artistId,
  name: name ?? 'Name $artistId',
  albumCount: 1,
  songCount: 1,
  dateAdded: DateTime.utc(2026, 1, 1),
  topArtistsArtworkPath: topArtistsArtworkPath,
  headerArtworkPath: headerArtworkPath,
);

int _playIds = 0;

/// A qualified play at a local wall-clock time.
QualifiedPlay play(
  String songId,
  DateTime atLocal, {
  String? artistId,
  String? albumId,
}) {
  final id = 'play-${_playIds++}';
  return QualifiedPlay(
    id: id,
    playbackSessionId: 'session-$id',
    songId: songId,
    artistId: artistId ?? 'artist-$songId',
    albumId: albumId ?? 'album-$songId',
    albumEditionId: 'edition-${albumId ?? 'album-$songId'}',
    qualifiedAt: atLocal.toUtc(),
    listenedDuration: const Duration(seconds: 60),
    trackDuration: const Duration(seconds: 200),
    createdAt: atLocal.toUtc(),
  );
}

/// [count] qualified plays of [songId], one minute apart from [atLocal].
List<QualifiedPlay> plays(
  String songId,
  int count,
  DateTime atLocal, {
  String? artistId,
  String? albumId,
}) => [
  for (var i = 0; i < count; i++)
    play(
      songId,
      atLocal.add(Duration(minutes: i)),
      artistId: artistId,
      albumId: albumId,
    ),
];

PlaybackSession session(
  String id,
  String songId, {
  required DateTime startedLocal,
  Duration finalPosition = Duration.zero,
  Duration trackDuration = const Duration(seconds: 200),
  PlaybackSessionEndReason? endReason,
  bool open = false,
  String? artistId,
  String artistName = 'Stored name',
}) => PlaybackSession(
  id: id,
  songId: songId,
  artistId: artistId ?? 'artist-$songId',
  albumId: 'album-$songId',
  albumEditionId: 'edition-album-$songId',
  songTitle: 'Stored $songId',
  artistName: artistName,
  albumTitle: 'Stored release',
  albumEditionTitle: 'Standard',
  startedAt: startedLocal.toUtc(),
  endedAt: open ? null : startedLocal.toUtc().add(finalPosition),
  listenedDuration: finalPosition,
  trackDuration: trackDuration,
  finalPosition: finalPosition,
  endReason: open ? null : endReason,
  createdAt: startedLocal.toUtc(),
  updatedAt: startedLocal.toUtc(),
);

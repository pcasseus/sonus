// Sonus App Update 1.6: Listening Intelligence trends, told by Sonus Base
// from the user's own counted listening only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/intelligence/application/library_intelligence_service.dart';
import 'package:sonus_next/features/intelligence/domain/listening_facts.dart';
import 'package:sonus_next/features/intelligence/domain/sonus_base/sonus_base_desk.dart';
import 'package:sonus_next/features/intelligence/domain/sonus_base/sonus_base_post.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

final _now = DateTime.utc(2026, 12, 11, 12);

LibraryTrack _track(
  String id, {
  required String artist,
  required String album,
}) => LibraryTrack(
  songId: id,
  title: 'Song $id',
  artistId: artist,
  artistName: 'Artist $artist',
  albumId: album,
  albumTitle: 'Album $album',
  albumEditionId: 'edition-$album',
  albumEditionTitle: 'Album $album',
  albumEditionType: AlbumEditionType.standard,
  trackNumber: 1,
  durationSeconds: 200,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime.utc(2026),
  filePath: '/music/$id.mp3',
  isAvailable: true,
);

SongListeningFacts _facts(String id, {required int w7, int w30 = 0}) =>
    SongListeningFacts(
      songId: id,
      lifetimeStreams: w30 > w7 ? w30 : w7,
      firstQualifiedAt: _now.subtract(const Duration(days: 200)),
      lastQualifiedAt: _now.subtract(const Duration(days: 1)),
      windowStreams: {7: w7, 14: w7, 30: w30 > w7 ? w30 : w7},
    );

List<SonusBasePost> _detect(
  List<LibraryTrack> tracks,
  List<SongListeningFacts> facts,
) => ListeningIntelligence.detect(
  LibraryIntelligenceSnapshot(
    generatedAtUtc: _now,
    tracks: tracks,
    songFacts: {for (final f in facts) f.songId: f},
    songWeeks: const [],
    albumWeeks: const [],
    artistOfSong: {for (final t in tracks) t.songId: t.artistId},
  ),
  weekKey: 'w',
).where((p) => p.kind == SonusBaseKind.listeningSurge).toList();

void main() {
  // Device QA (App Update 1.6): an artist's surge that came entirely from
  // one album was told twice, once for the artist and once for the album,
  // with the same number.
  test('one surge is one story: the album is not told again when it is '
      'the artist\'s whole surge', () {
    final posts = _detect(
      [
        _track('a1', artist: 'x', album: 'ego'),
        _track('a2', artist: 'x', album: 'ego'),
      ],
      [_facts('a1', w7: 21), _facts('a2', w7: 20)],
    );
    expect(posts, hasLength(1));
    expect(posts.single.subjects.single.kind, SonusBaseSubjectKind.artist);
    expect(
      posts.single.headline,
      'Artist x surge: 41 streams in the last 7 days',
    );
  });

  test('an album surge says it is an album, and counts the last 7 days', () {
    final posts = _detect(
      [
        // The artist is steady overall: no artist surge.
        _track('old', artist: 'y', album: 'hits'),
        _track('n1', artist: 'y', album: 'ego'),
      ],
      [_facts('old', w7: 10, w30: 200), _facts('n1', w7: 15)],
    );
    expect(posts, hasLength(1));
    final album = posts.single;
    expect(album.subjects.single.kind, SonusBaseSubjectKind.album);
    expect(
      album.headline,
      'Artist y’s album Album ego is surging: 15 streams in the last 7 days',
    );
    expect(album.headline, isNot(contains('this week')));
  });

  test('another album of the surging artist is still its own story', () {
    final posts = _detect(
      [
        _track('a1', artist: 'x', album: 'one'),
        _track('a2', artist: 'x', album: 'two'),
      ],
      [_facts('a1', w7: 20), _facts('a2', w7: 15)],
    );
    expect(posts.map((p) => p.subjects.single.kind), [
      SonusBaseSubjectKind.artist,
      SonusBaseSubjectKind.album,
    ]);
  });
}

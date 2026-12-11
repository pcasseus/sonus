// Sonus App Update 1.6: Personal Music Discovery reads only the user's own
// library and counted listening, deterministically, with a reason for
// every pick, and never suggests a blacklisted or unavailable song.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/intelligence/application/library_intelligence_service.dart';
import 'package:sonus_next/features/intelligence/domain/discovery/library_discovery.dart';
import 'package:sonus_next/features/intelligence/domain/listening_facts.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

final _now = DateTime.utc(2026, 12, 11, 12);

LibraryTrack _track(
  String id, {
  String artist = 'artist-1',
  String album = 'album-1',
  int number = 1,
  bool blocked = false,
  bool available = true,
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
  trackNumber: number,
  durationSeconds: 200,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime.utc(2026),
  filePath: available ? '/music/$id.mp3' : null,
  isAvailable: available,
  isSongBlocked: blocked,
);

SongListeningFacts _facts(
  String id, {
  int lifetime = 0,
  int? lastDaysAgo,
  int? firstDaysAgo,
  int? beforeRecentDaysAgo,
  int? firstRecentDaysAgo,
  Map<int, int> windows = const {},
}) {
  DateTime? ago(int? days) =>
      days == null ? null : _now.subtract(Duration(days: days));
  return SongListeningFacts(
    songId: id,
    lifetimeStreams: lifetime,
    firstQualifiedAt: ago(firstDaysAgo),
    lastQualifiedAt: ago(lastDaysAgo),
    windowStreams: windows,
    lastBeforeRecentAt: ago(beforeRecentDaysAgo),
    firstRecentAt: ago(firstRecentDaysAgo),
  );
}

LibraryIntelligenceSnapshot _snapshot(
  List<LibraryTrack> tracks,
  List<SongListeningFacts> facts,
) => LibraryIntelligenceSnapshot(
  generatedAtUtc: _now,
  tracks: tracks,
  songFacts: {for (final f in facts) f.songId: f},
  songWeeks: const [],
  albumWeeks: const [],
  artistOfSong: {for (final t in tracks) t.songId: t.artistId},
);

List<String> _ids(List<DiscoveryItem> items) => [for (final i in items) i.id];

List<String> _songIds(List<LibraryTrack> tracks) => [
  for (final t in tracks) t.songId,
];

void main() {
  test('forgotten tracks: played often, not for 90 days, most played first, '
      'with a reason', () {
    final shelves = LibraryDiscovery.build(
      _snapshot(
        [_track('a'), _track('b'), _track('c'), _track('d')],
        [
          _facts('a', lifetime: 12, lastDaysAgo: 120, firstDaysAgo: 400),
          _facts('b', lifetime: 30, lastDaysAgo: 95, firstDaysAgo: 400),
          // Played lately: not forgotten.
          _facts('c', lifetime: 50, lastDaysAgo: 4, firstDaysAgo: 400),
          // Too few plays to call it a favourite.
          _facts('d', lifetime: 3, lastDaysAgo: 300, firstDaysAgo: 400),
        ],
      ),
    );
    final forgotten = shelves[DiscoveryShelf.forgottenTracks]!;
    expect(_ids(forgotten), ['b', 'a']);
    expect(forgotten.first.reason, '30 plays · last played 3 months ago');
  });

  test('blacklisted and unavailable songs are never suggested', () {
    final shelves = LibraryDiscovery.build(
      _snapshot(
        [
          _track('kept'),
          _track('blocked', blocked: true),
          _track('missing', available: false),
        ],
        [
          for (final id in ['kept', 'blocked', 'missing'])
            _facts(id, lifetime: 20, lastDaysAgo: 200, firstDaysAgo: 500),
        ],
      ),
    );
    for (final MapEntry(key: shelf, value: items) in shelves.entries) {
      for (final item in items) {
        for (final track in item.tracks) {
          expect(track.isBlocked, isFalse, reason: shelf.name);
          expect(track.hasAvailableFile, isTrue, reason: shelf.name);
        }
      }
    }
    expect(_ids(shelves[DiscoveryShelf.forgottenTracks]!), ['kept']);
  });

  // Device QA: a song first played at 3 PM yesterday, 17 hours before,
  // read "First played today".
  test('days are calendar days: an hour before midnight was yesterday', () {
    final local = _now.toLocal();
    final lateYesterday = DateTime(
      local.year,
      local.month,
      local.day,
    ).subtract(const Duration(hours: 1));
    expect(_now.difference(lateYesterday).inHours, lessThan(24));
    final shelves = LibraryDiscovery.build(
      _snapshot(
        [_track('late')],
        [
          SongListeningFacts(
            songId: 'late',
            lifetimeStreams: 5,
            firstQualifiedAt: lateYesterday.toUtc(),
            lastQualifiedAt: _now.subtract(const Duration(hours: 1)),
            windowStreams: const {},
          ),
        ],
      ),
    );
    expect(
      shelves[DiscoveryShelf.recentlyDiscovered]!.single.reason,
      'First played yesterday · 5 plays since',
    );
  });

  test('recently discovered and back in rotation read the play dates', () {
    final shelves = LibraryDiscovery.build(
      _snapshot(
        [_track('new'), _track('back'), _track('old')],
        [
          _facts('new', lifetime: 5, firstDaysAgo: 3, lastDaysAgo: 1),
          _facts(
            'back',
            lifetime: 40,
            firstDaysAgo: 300,
            lastDaysAgo: 2,
            beforeRecentDaysAgo: 80,
            firstRecentDaysAgo: 10,
            windows: const {30: 6},
          ),
          _facts('old', lifetime: 5, firstDaysAgo: 40, lastDaysAgo: 1),
        ],
      ),
    );
    final recent = shelves[DiscoveryShelf.recentlyDiscovered]!;
    expect(_ids(recent), ['new']);
    expect(recent.single.reason, 'First played 3 days ago · 5 plays since');
    final renewed = shelves[DiscoveryShelf.renewedActivity]!;
    expect(_ids(renewed), ['back']);
    expect(
      renewed.single.reason,
      'Back after 70 days away · 6 plays in the last 30 days',
    );
  });

  test('an album by a played artist: never started, or barely heard', () {
    final tracks = [
      // The artist's hits, on a single album, played a lot.
      for (var i = 1; i <= 4; i++) _track('hit$i', album: 'hits', number: i),
      // Never started.
      for (var i = 1; i <= 4; i++) _track('new$i', album: 'fresh', number: i),
      // One song of six heard.
      for (var i = 1; i <= 6; i++) _track('deep$i', album: 'deep', number: i),
    ];
    final shelves = LibraryDiscovery.build(
      _snapshot(tracks, [
        for (var i = 1; i <= 4; i++)
          _facts('hit$i', lifetime: 10, firstDaysAgo: 100, lastDaysAgo: 1),
        _facts('deep3', lifetime: 2, firstDaysAgo: 50, lastDaysAgo: 40),
      ]),
    );
    final unexplored = shelves[DiscoveryShelf.underexploredReleases]!;
    expect(_ids(unexplored), ['fresh']);
    expect(_songIds(unexplored.single.tracks), [
      'new1',
      'new2',
      'new3',
      'new4',
    ]);
    final neglected = shelves[DiscoveryShelf.neglectedAlbums]!;
    expect(_ids(neglected), ['deep']);
    expect(
      neglected.single.reason,
      'You have played 1 of its 6 songs · 5 still to hear',
    );
    // Unplayed songs first, in album order.
    expect(_songIds(neglected.single.tracks).first, 'deep1');
    expect(_songIds(neglected.single.tracks).last, 'deep3');
  });

  test('the same snapshot always gives the same shelves', () {
    LibraryIntelligenceSnapshot build() => _snapshot(
      [for (var i = 0; i < 30; i++) _track('s$i', artist: 'a${i % 3}')],
      [
        for (var i = 0; i < 30; i++)
          _facts('s$i', lifetime: 10 + i % 4, lastDaysAgo: 100 + i % 5),
      ],
    );
    final first = LibraryDiscovery.build(build());
    final second = LibraryDiscovery.build(build());
    for (final shelf in DiscoveryShelf.values) {
      expect(_ids(first[shelf]!), _ids(second[shelf]!), reason: shelf.name);
    }
    expect(
      first[DiscoveryShelf.forgottenTracks],
      hasLength(LibraryDiscovery.shelfSize),
    );
  });
}

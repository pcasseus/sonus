// Sonus App Update 1.6: Living Playlist rules are worked out from real
// listening facts, deterministically, with reasons and exclusions.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/intelligence/application/library_intelligence_service.dart';
import 'package:sonus_next/features/intelligence/domain/listening_facts.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/playlists/domain/living/living_playlist_evaluator.dart';
import 'package:sonus_next/features/playlists/domain/living/living_playlist_rules.dart';
import 'package:sonus_next/features/playlists/domain/living/sonus_collections.dart';

final _now = DateTime.utc(2026, 12, 11, 12);

LibraryTrack track(
  String id, {
  String artist = 'artist-1',
  String album = 'album-1',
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
  trackNumber: 1,
  durationSeconds: 200,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime.utc(2026),
  filePath: available ? '/music/$id.mp3' : null,
  isAvailable: available,
  isSongBlocked: blocked,
);

SongListeningFacts facts(
  String id, {
  int lifetime = 0,
  int? lastDaysAgo,
  int? firstDaysAgo,
  Map<int, int> windows = const {},
}) => SongListeningFacts(
  songId: id,
  lifetimeStreams: lifetime,
  firstQualifiedAt: firstDaysAgo == null
      ? null
      : _now.subtract(Duration(days: firstDaysAgo)),
  lastQualifiedAt: lastDaysAgo == null
      ? null
      : _now.subtract(Duration(days: lastDaysAgo)),
  windowStreams: windows,
);

LibraryIntelligenceSnapshot snapshot(
  List<LibraryTrack> tracks,
  List<SongListeningFacts> songFacts, {
  List<FinalizedChartWeek> weeks = const [],
}) => LibraryIntelligenceSnapshot(
  generatedAtUtc: _now,
  tracks: tracks,
  songFacts: {for (final f in songFacts) f.songId: f},
  songWeeks: weeks,
  albumWeeks: const [],
  artistOfSong: {for (final t in tracks) t.songId: t.artistId},
);

FinalizedChartWeek week(DateTime start, List<String> ids) =>
    FinalizedChartWeek(
      weekStartUtc: start,
      weekEndUtc: start.add(const Duration(days: 7)),
      entries: [
        for (final (i, id) in ids.indexed)
          FinalizedChartEntry(entityId: id, rank: i + 1, title: id),
      ],
    );

void main() {
  test('forgotten favorites: played a lot, not lately, with reasons', () {
    final snap = snapshot(
      [track('a'), track('b'), track('c')],
      [
        facts('a', lifetime: 40, lastDaysAgo: 90, firstDaysAgo: 400),
        facts('b', lifetime: 40, lastDaysAgo: 3, firstDaysAgo: 400),
        facts('c', lifetime: 5, lastDaysAgo: 200, firstDaysAgo: 400),
      ],
    );
    final result = LivingPlaylistEvaluator.evaluate(
      rules: SonusCollection.forgottenFavorites.rules,
      snapshot: snap,
    );
    expect(result.members.map((m) => m.track.songId), ['a']);
    expect(result.members.single.reasons, [
      '40 lifetime streams',
      'Last played 90 days ago',
    ]);
  });

  test('blacklisted and unavailable songs never qualify', () {
    final snap = snapshot(
      [
        track('a', blocked: true),
        track('b', available: false),
        track('c'),
      ],
      [
        facts('a', lifetime: 9),
        facts('b', lifetime: 9),
        facts('c', lifetime: 9),
      ],
    );
    final result = LivingPlaylistEvaluator.evaluate(
      rules: const LivingPlaylistRules(),
      snapshot: snap,
    );
    expect(result.members.map((m) => m.track.songId), ['c']);
  });

  test('hand exclusions leave and are counted; the limit applies after', () {
    final snap = snapshot(
      [track('a'), track('b'), track('c')],
      [
        facts('a', lifetime: 30),
        facts('b', lifetime: 20),
        facts('c', lifetime: 10),
      ],
    );
    final result = LivingPlaylistEvaluator.evaluate(
      rules: const LivingPlaylistRules(limit: 1),
      snapshot: snap,
      exclusions: {'a'},
    );
    expect(result.members.map((m) => m.track.songId), ['b']);
    expect(result.qualifyingCount, 2);
    expect(result.excludedCount, 1);
  });

  test('former number ones peaked at No. 1 and are no longer there', () {
    final weeks = [
      week(DateTime.utc(2026, 11, 1), ['a', 'b']),
      week(DateTime.utc(2026, 11, 8), ['b', 'a']),
    ];
    final snap = snapshot(
      [track('a'), track('b'), track('c')],
      [facts('a', lifetime: 5), facts('b', lifetime: 5)],
      weeks: weeks,
    );
    final result = LivingPlaylistEvaluator.evaluate(
      rules: SonusCollection.formerNumberOnes.rules,
      snapshot: snap,
    );
    expect(result.members.map((m) => m.track.songId), ['a']);
    expect(result.members.single.reasons, [
      'Peaked at No. 1',
      'No. 2 on the latest chart',
    ]);
  });

  test('artist and album filters narrow the songs', () {
    final snap = snapshot(
      [
        track('a', artist: 'x'),
        track('b', artist: 'y'),
        track('c', artist: 'y', album: 'other'),
      ],
      [facts('a'), facts('b'), facts('c')],
    );
    final result = LivingPlaylistEvaluator.evaluate(
      rules: const LivingPlaylistRules(
        artistIds: {'y'},
        albumIds: {'album-1'},
        sort: LivingSort.title,
      ),
      snapshot: snap,
    );
    expect(result.members.map((m) => m.track.songId), ['b']);
  });

  test('the same inputs always give the same order (ties on song id)', () {
    final tracks = [for (final id in ['d', 'b', 'c', 'a']) track(id)];
    final snap = snapshot(tracks, [
      for (final t in tracks) facts(t.songId, lifetime: 3),
    ]);
    List<String> run() => LivingPlaylistEvaluator.evaluate(
      rules: const LivingPlaylistRules(),
      snapshot: snap,
    ).members.map((m) => m.track.songId).toList();
    expect(run(), ['a', 'b', 'c', 'd']);
    expect(run(), run());
  });

  test('rules survive a JSON round trip; unknown conditions are dropped', () {
    const rules = LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.periodStreams,
          comparator: LivingComparator.atLeast,
          value: 4,
          periodDays: 90,
        ),
      ],
      artistIds: {'x'},
      sort: LivingSort.periodStreams,
      sortPeriodDays: 7,
      limit: 25,
    );
    expect(LivingPlaylistRules.decode(rules.encode()), rules);
    final future = LivingPlaylistRules.decode(
      '{"conditions":[{"field":"moonPhase","comparator":"atLeast",'
      '"value":1}],"limit":9999}',
    );
    expect(future.conditions, isEmpty);
    expect(future.limit, LivingPlaylistRules.maxLimit);
    expect(LivingPlaylistRules.decode('not json'), const LivingPlaylistRules());
  });

  test('every Made by Sonus collection has a unique, stable key', () {
    final keys = SonusCollection.values.map((c) => c.key).toSet();
    expect(keys, hasLength(SonusCollection.values.length));
    expect(keys.every((k) => k.startsWith('sonus:')), isTrue);
    expect(
      SonusCollection.byKey('sonus:deep_cuts'),
      SonusCollection.deepCuts,
    );
  });
}

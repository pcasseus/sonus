// Cover navigation and Home's playback calls go through existing contracts
// only (Phase 3): artist / album profiles, Song Stats and PlaybackCoordinator.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';

import '../../support/homecoming_cover_fixtures.dart';
import '../../support/homecoming_fakes.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';

void main() {
  group('cover destinations', () {
    test('Artist opens the artist, Song its stats, Album the release', () {
      final artist = CoverDestination.of(artistCover())! as ArtistDestination;
      expect(artist.artistId, 'artist-mira');
      expect(artist.hint, 'Opens Mira Solenne');

      final song = CoverDestination.of(songCover())! as SongDestination;
      expect(song.songId, 'song-glass');
      expect(song.hint, 'Opens the stats for Glass Hour');

      final album = CoverDestination.of(albumCover())! as AlbumDestination;
      expect(album.albumId, 'album-nightglass');
    });

    test('an artist no longer in the library opens nothing', () {
      expect(CoverDestination.of(artistCover(historical: true)), isNull);
    });

    test('Library opens its newest release; Welcome opens nothing', () {
      final library = LibraryMagazineCover(
        songCount: 10,
        artistCount: 2,
        releaseCount: 3,
        newestRelease: releaseSubject(),
      );
      expect(
        (CoverDestination.of(library)! as AlbumDestination).albumId,
        'album-nightglass',
      );
      expect(
        CoverDestination.of(
          const LibraryMagazineCover(
            songCount: 1,
            artistCount: 1,
            releaseCount: 1,
          ),
        ),
        isNull,
      );
      expect(CoverDestination.of(const WelcomeMagazineCover()), isNull);
    });
  });

  group('playback through PlaybackCoordinator', () {
    late RecordingEngine engine;
    late PlaybackCoordinator playback;

    setUp(() {
      engine = RecordingEngine();
      playback = PlaybackCoordinator(engine: engine);
    });
    tearDown(() => engine.dispose());

    Future<BuildContext> pumpContext(
      WidgetTester tester, {
      LibraryQueryRepository? library,
      bool withPlayback = true,
    }) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<PlaybackCoordinator?>.value(
              value: withPlayback ? playback : null,
            ),
            Provider<LibraryQueryRepository?>.value(value: library),
          ],
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      return captured;
    }

    testWidgets('resume: load paused, seek to the position, play (D10)', (
      tester,
    ) async {
      final context = await pumpContext(tester);
      final item = resumeItem(
        homeTrack('song-glass', 'Glass Hour'),
        position: const Duration(minutes: 1, seconds: 42),
      );
      await const HomecomingActions().resume(context, item);
      expect(engine.calls, [
        'loadQueue(song-glass, start: 0, autoPlay: false)',
        'seek(102s)',
        'play',
      ]);
    });

    testWidgets('from the start: plays the song from its beginning', (
      tester,
    ) async {
      final context = await pumpContext(tester);
      await const HomecomingActions().resume(
        context,
        fromStartItem(homeTrack('song-overpass', 'Overpass')),
      );
      expect(engine.calls, [
        'loadQueue(song-overpass, start: 0, autoPlay: true)',
      ]);
    });

    testWidgets('an unplayable song, or no player: nothing happens', (
      tester,
    ) async {
      final context = await pumpContext(tester);
      await const HomecomingActions().resume(
        context,
        resumeItem(homeTrack('song-gone', 'Gone', available: false)),
      );
      expect(engine.calls, isEmpty);

      final none = await pumpContext(tester, withPlayback: false);
      expect(const HomecomingActions().canPlay(none), isFalse);
      await const HomecomingActions().resume(
        none,
        resumeItem(homeTrack('song-glass', 'Glass Hour')),
      );
      expect(engine.calls, isEmpty);
    });

    testWidgets('a list song plays with the list as its queue', (tester) async {
      final context = await pumpContext(tester);
      final list = [
        homeTrack('song-a', 'A'),
        homeTrack('song-b', 'B'),
        homeTrack('song-c', 'C'),
      ];
      await const HomecomingActions().playInContext(context, list[1], list);
      expect(engine.calls, [
        'loadQueue(song-a,song-b,song-c, start: 1, autoPlay: true)',
      ]);
    });

    testWidgets('Shuffle library: shuffle on, every playable song', (
      tester,
    ) async {
      final library = FakeLibrary(
        tracks: [
          track('song-1'),
          track('song-2', blocked: true),
          track('song-3', available: false),
          track('song-4'),
        ],
      );
      final context = await pumpContext(tester, library: library);
      final played = await const HomecomingActions().shuffleLibrary(context);
      expect(played, isTrue);
      expect(engine.calls.first, 'setShuffleEnabled(true)');
      expect(engine.calls.last, startsWith('loadQueue(song-1,song-4, start: '));
      expect(engine.calls.last, endsWith('autoPlay: true)'));
    });

    testWidgets('Shuffle library with nothing playable changes nothing', (
      tester,
    ) async {
      final context = await pumpContext(
        tester,
        library: FakeLibrary(tracks: [track('song-1', available: false)]),
      );
      expect(await const HomecomingActions().shuffleLibrary(context), isFalse);
      expect(engine.calls, isEmpty);
    });
  });
}

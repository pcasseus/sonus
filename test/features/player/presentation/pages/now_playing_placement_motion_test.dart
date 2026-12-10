import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_now_playing_view.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/player/presentation/pages/now_playing_page.dart';
import 'package:sonus_next/features/player/presentation/widgets/now_playing_artwork_tones.dart';

import '../../../../support/device_layout.dart';
import '../../../../visual_baselines/support/baseline_app.dart'
    show settleArtwork;
import '../../../../visual_evidence/support/now_playing_photo_art.dart';
import '../../../shell/presentation/widgets/shell_playback_slot_test.dart'
    as shell;

// EXPR-1.5-ACCEPTANCE-CLOSURE (Now Playing r5b): a cover's placement
// (below Close and More when its top holds content, otherwise behind the
// status bar) is known before Now Playing shows it, so nothing moves; when
// it arrives late, the picture moves there smoothly (eased), or crossfades
// with reduced motion or low effects; until then a cover of the same shape
// before it lends its placement.
void main() {
  final sampler = NowPlayingArtworkToneSampler.shared;
  final art = NowPlayingPhotoArt.ensure();
  final copies = Directory.systemTemp.createTempSync('sonus_np_placement');
  var copied = 0;

  /// A copy of [path] at a new path: a cover nobody has read yet.
  String fresh(String path) =>
      File(path).copySync('${copies.path}/cover_${copied++}.png').path;

  PlaybackTrack trackWith(String artwork, int n) => PlaybackTrack(
    songId: 'song-$n',
    title: 'Song $n',
    artistId: 'artist-1',
    artistName: 'Ayo Nova',
    albumId: 'album-$n',
    albumTitle: 'Album $n',
    filePath: '/music/$n.mp3',
    duration: const Duration(minutes: 3),
    artworkPath: artwork,
  );

  PlaybackState stateAt(List<PlaybackTrack> tracks, int index) => PlaybackState(
    queue: PlaybackQueue(tracks: tracks, currentIndex: index),
    status: PlaybackStatus.paused,
    duration: const Duration(minutes: 3),
    position: const Duration(minutes: 1),
  );

  Future<
    ({shell.FakePlaybackEngine engine, PlaybackStateController controller})
  >
  setUpPlayback(WidgetTester tester, List<PlaybackTrack> tracks) async {
    final engine = shell.FakePlaybackEngine(initialState: stateAt(tracks, 0));
    addTearDown(engine.dispose);
    final controller = PlaybackStateController(
      coordinator: PlaybackCoordinator(engine: engine),
    );
    addTearDown(controller.dispose);
    return (engine: engine, controller: controller);
  }

  Future<void> pumpPage(
    WidgetTester tester,
    shell.FakePlaybackEngine engine,
    PlaybackStateController controller, {
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  }) async {
    setDevice(tester, size: s26UltraSize, ratio: s26UltraRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PlaybackCoordinator>.value(
            value: PlaybackCoordinator(engine: engine),
          ),
          ChangeNotifierProvider<PlaybackStateController>.value(
            value: controller,
          ),
          ChangeNotifierProvider<LyricsController?>.value(value: null),
        ],
        child: MaterialApp(
          theme: SonusThemeFactory.build(spec),
          home: const NowPlayingPage(),
        ),
      ),
    );
  }

  RenderNowPlayingStage stage(WidgetTester tester) =>
      tester.allRenderObjects.whereType<RenderNowPlayingStage>().toSet().single;

  Rect picture(WidgetTester tester) =>
      tester.getRect(find.byKey(const ValueKey<String>('now-playing-artwork')));

  /// Plays song [index] and pumps to the first frame that shows it.
  Future<void> showSong(
    WidgetTester tester,
    shell.FakePlaybackEngine engine,
    List<PlaybackTrack> tracks,
    int index,
  ) async {
    engine.emit(stateAt(tracks, index));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      if (find.text(tracks[index].title).evaluate().isNotEmpty) return;
    }
    fail('song $index never shown');
  }

  /// Waits (in real time) until [paths] have all been read.
  Future<void> readAll(WidgetTester tester, List<String> paths) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 500; i++) {
        if (paths.every(sampler.hasResult)) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(paths.every(sampler.hasResult), isTrue, reason: 'read');
  }

  setUp(sampler.clear);

  test('the covers wanted are the current song and the next two, wrapping '
      'only with repeat all', () {
    final tracks = [for (var i = 0; i < 4; i++) trackWith('/art/$i.png', i)];
    expect(NowPlayingArtworkPrefetcher.coversAround(stateAt(tracks, 1)), [
      '/art/1.png',
      '/art/2.png',
      '/art/3.png',
    ]);
    expect(NowPlayingArtworkPrefetcher.coversAround(stateAt(tracks, 3)), [
      '/art/3.png',
    ]);
  });

  testWidgets('read ahead: the current and next covers are known before '
      'Now Playing opens, so it opens and changes song with every picture '
      'already in place', (tester) async {
    final crown = fresh(art.markedSquare);
    final photo = fresh(art.photoSquare);
    final poster = fresh(art.markedPoster);
    final tracks = [
      trackWith(crown, 1),
      trackWith(photo, 2),
      trackWith(poster, 3),
    ];
    final (:engine, :controller) = await setUpPlayback(tester, tracks);
    // As the player does: reading starts as soon as playback knows the
    // queue, with no page open.
    final prefetcher = NowPlayingArtworkPrefetcher(state: controller);
    addTearDown(prefetcher.dispose);
    await readAll(tester, [crown, photo, poster]);

    await pumpPage(tester, engine, controller);
    // The first frame: the crown starts below Close and More, settled.
    final first = picture(tester);
    expect(first.top, greaterThan(0));
    expect(stage(tester).moving, isFalse);
    await tester.pumpAndSettle();
    expect(picture(tester), first, reason: 'nothing moved');

    // The next song (a plain top): in place on its first frame.
    await showSong(tester, engine, tracks, 1);
    expect(stage(tester).moving, isFalse);
    final next = picture(tester);
    expect(next.top, 0, reason: 'a plain top, behind the status bar');
    await tester.pumpAndSettle();
    expect(picture(tester), next);

    // And the one after (a tall poster with lettering at its top).
    await showSong(tester, engine, tracks, 2);
    expect(stage(tester).moving, isFalse);
    expect(picture(tester).top, first.top);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await settleArtwork(tester);
  });

  Future<(double, double)> lateResult(
    WidgetTester tester, {
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    required void Function(WidgetTester tester, double from, double to) midway,
  }) async {
    final photo = fresh(art.photoSquare);
    final (:engine, :controller) = await setUpPlayback(tester, [
      trackWith(photo, 1),
    ]);
    await pumpPage(tester, engine, controller, spec: spec);
    // Not read yet, nothing before it: the safe placement.
    final from = picture(tester).top;
    expect(from, greaterThan(0));
    expect(stage(tester).moving, isFalse);

    await readAll(tester, [photo]);
    await tester.pump();
    await tester.pump();
    expect(stage(tester).moving, isTrue, reason: 'a move began');
    await tester.pump(SonusNowPlayingView.placementMotion ~/ 2);
    expect(stage(tester).moving, isTrue);
    midway(tester, from, 0);
    await tester.pumpAndSettle();
    expect(stage(tester).moving, isFalse);
    final to = picture(tester).top;
    expect(to, 0, reason: 'a plain top: behind the status bar');
    expect(tester.takeException(), isNull);
    await settleArtwork(tester);
    return (from, to);
  }

  testWidgets('a late result moves the picture, eased, through the frames '
      'between', (tester) async {
    await lateResult(
      tester,
      midway: (tester, from, to) {
        expect(stage(tester).crossfading, isFalse);
        final top = picture(tester).top;
        expect(top, lessThan(from - 1));
        expect(top, greaterThan(to + 1));
      },
    );
  });

  for (final (name, spec) in const [
    ('reduced motion', SonusAppearanceSpec(reduceMotion: true)),
    ('low effects', SonusAppearanceSpec(lowEffects: true)),
  ]) {
    testWidgets('with $name a late result crossfades: nothing slides', (
      tester,
    ) async {
      await lateResult(
        tester,
        spec: spec,
        midway: (tester, from, to) {
          expect(stage(tester).crossfading, isTrue);
          // Laid out where it ends; the old placement only fades out.
          expect(picture(tester).top, to);
        },
      );
    });
  }

  testWidgets('until a cover is read, one of the same shape before it lends '
      'its placement; another shape starts in the safe placement', (
    tester,
  ) async {
    final photo = fresh(art.photoSquare);
    final otherPhoto = fresh(art.photoSquare);
    final poster = fresh(art.markedPoster);
    final tracks = [
      trackWith(photo, 1),
      trackWith(otherPhoto, 2),
      trackWith(poster, 3),
    ];
    await tester.runAsync(() => sampler.tonesFor(photo));
    final (:engine, :controller) = await setUpPlayback(tester, tracks);
    await pumpPage(tester, engine, controller);
    expect(picture(tester).top, 0);

    // A square not yet read, after a square with a plain top: kept there.
    await showSong(tester, engine, tracks, 1);
    expect(sampler.hasResult(otherPhoto), isFalse);
    expect(picture(tester).top, 0, reason: 'the square before it');
    expect(stage(tester).moving, isFalse);

    // Read: the same placement, so nothing visible moves.
    await readAll(tester, [otherPhoto]);
    await tester.pump();
    await tester.pump();
    expect(picture(tester).top, 0);
    await tester.pumpAndSettle();
    expect(picture(tester).top, 0);

    // A tall cover not yet read whose shape is already known (its picture
    // decoded): the safe placement, below Close and More.
    await tester.runAsync(
      () => precacheImage(
        ResizeImage(
          FileImage(File(poster)),
          width: 96, // The stage's continuation decode.
        ),
        tester.element(find.byType(NowPlayingPage)),
      ),
    );
    await showSong(tester, engine, tracks, 2);
    expect(sampler.hasResult(poster), isFalse);
    expect(picture(tester).top, greaterThan(0));
    await readAll(tester, [poster]);
    await tester.pumpAndSettle();
    expect(picture(tester).top, greaterThan(0));
    expect(tester.takeException(), isNull);
    await settleArtwork(tester);
  });
}

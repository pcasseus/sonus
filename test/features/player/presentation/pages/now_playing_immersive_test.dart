import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/presentation/pages/now_playing_page.dart';

import '../../../shell/presentation/widgets/shell_playback_slot_test.dart'
    as shell;

// App Update 1.5 Expression, B6: the immersive Now Playing and its
// connected gestures (spec 12.5, 12.6). Playback is never touched by them.
void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  Future<shell.FakePlaybackEngine> openPlayer(
    WidgetTester tester, {
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = const Size(411, 900),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = shell.FakePlaybackEngine(
      initialState: const PlaybackState(
        queue: PlaybackQueue(tracks: [shell.track1], currentIndex: 0),
        status: PlaybackStatus.paused,
        duration: Duration(minutes: 3),
        position: Duration(minutes: 1),
      ),
    );
    addTearDown(engine.dispose);
    await tester.pumpWidget(
      shell.buildSubject(engine, theme: SonusThemeFactory.build(spec)),
    );
    await tester.tap(key('mini-player-open'));
    await tester.pumpAndSettle();
    expect(key('now-playing-page'), findsOneWidget);
    return engine;
  }

  void expectPlaybackUntouched(shell.FakePlaybackEngine engine) {
    expect(engine.playCalls, 0);
    expect(engine.pauseCalls, 0);
    expect(engine.previousCalls, 0);
    expect(engine.nextCalls, 0);
    expect(engine.stopCalls, 0);
    expect(engine.seekCount, 0);
  }

  group('swipe down to collapse', () {
    testWidgets('a long pull closes the player; playback is untouched', (
      tester,
    ) async {
      final engine = await openPlayer(tester);

      await tester.drag(key('now-playing-artwork'), const Offset(0, 260));
      await tester.pumpAndSettle();

      expect(key('now-playing-page'), findsNothing);
      expect(key('mini-player'), findsOneWidget);
      expectPlaybackUntouched(engine);
    });

    testWidgets('a fast flick closes it too', (tester) async {
      await openPlayer(tester);

      await tester.fling(key('now-playing-title'), const Offset(0, 90), 1500);
      await tester.pumpAndSettle();

      expect(key('now-playing-page'), findsNothing);
    });

    testWidgets('the player follows the finger, and a short pull springs '
        'back', (tester) async {
      final engine = await openPlayer(tester);
      final top = tester.getTopLeft(key('now-playing-artwork')).dy;

      final gesture = await tester.startGesture(
        tester.getCenter(key('now-playing-artwork')),
      );
      await gesture.moveBy(const Offset(0, 30));
      await gesture.moveBy(const Offset(0, 50));
      await tester.pump();
      expect(
        tester.getTopLeft(key('now-playing-artwork')).dy,
        greaterThan(top + 40),
        reason: 'moves with the finger',
      );

      await gesture.up();
      await tester.pumpAndSettle();

      expect(key('now-playing-page'), findsOneWidget);
      expect(tester.getTopLeft(key('now-playing-artwork')).dy, top);
      expectPlaybackUntouched(engine);
    });

    testWidgets('seeking sideways never collapses the player', (tester) async {
      final engine = await openPlayer(tester);

      await tester.drag(key('now-playing-seek'), const Offset(-80, 0));
      await tester.pumpAndSettle();

      expect(key('now-playing-page'), findsOneWidget);
      expect(engine.seekCount, 1, reason: 'the seek still happens, once');
    });

    testWidgets('a pull from the system gesture area is left to the system', (
      tester,
    ) async {
      tester.view.systemGestureInsets = FakeViewPadding(
        bottom: 48 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetSystemGestureInsets);
      await openPlayer(tester);

      final gesture = await tester.startGesture(const Offset(200, 880));
      await gesture.moveBy(const Offset(0, -20));
      await gesture.moveBy(const Offset(0, 300));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(key('now-playing-page'), findsOneWidget);
    });

    testWidgets('reduced motion: the release closes at once', (tester) async {
      await openPlayer(
        tester,
        spec: const SonusAppearanceSpec(reduceMotion: true),
      );

      await tester.drag(key('now-playing-artwork'), const Offset(0, 260));
      await tester.pump();
      await tester.pump();

      expect(key('now-playing-page'), findsNothing);
    });

    testWidgets('where the page scrolls, it scrolls first and pulls only '
        'from the top', (tester) async {
      // V2's tighter layout fits 320x480 without scrolling; a shorter
      // screen still scrolls.
      await openPlayer(tester, size: const Size(320, 400));
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: key('now-playing-page'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      // Scrolled down, a downward drag scrolls back up and stays open.
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      await tester.drag(key('now-playing-title'), const Offset(0, 60));
      await tester.pumpAndSettle();
      expect(key('now-playing-page'), findsOneWidget);
      expect(scrollable.position.pixels, greaterThan(0));

      // From the top, pulling further collapses it.
      scrollable.position.jumpTo(0);
      await tester.pump();
      await tester.drag(key('now-playing-title'), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(key('now-playing-page'), findsNothing);
    });

    testWidgets('Close stays the accessible way out', (tester) async {
      await openPlayer(tester);

      expect(find.byTooltip('Close'), findsOneWidget);
      await tester.tap(key('now-playing-close'));
      await tester.pumpAndSettle();
      expect(key('now-playing-page'), findsNothing);
    });
  });

  group('swipe up on the mini-player', () {
    testWidgets('a slow, deliberate pull opens Now Playing', (tester) async {
      await tester.binding.setSurfaceSize(const Size(411, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final engine = shell.FakePlaybackEngine(
        initialState: const PlaybackState(
          queue: PlaybackQueue(tracks: [shell.track1], currentIndex: 0),
          status: PlaybackStatus.paused,
          duration: Duration(minutes: 3),
        ),
      );
      addTearDown(engine.dispose);
      await tester.pumpWidget(
        shell.buildSubject(
          engine,
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        ),
      );

      await tester.timedDrag(
        key('mini-player'),
        const Offset(0, -60),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();

      expect(key('now-playing-page'), findsOneWidget);
      expectPlaybackUntouched(engine);
    });

    testWidgets('a small vertical nudge does not', (tester) async {
      await tester.binding.setSurfaceSize(const Size(411, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final engine = shell.FakePlaybackEngine(
        initialState: const PlaybackState(
          queue: PlaybackQueue(tracks: [shell.track1], currentIndex: 0),
          status: PlaybackStatus.paused,
          duration: Duration(minutes: 3),
        ),
      );
      addTearDown(engine.dispose);
      await tester.pumpWidget(
        shell.buildSubject(
          engine,
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        ),
      );

      await tester.timedDrag(
        key('mini-player'),
        const Offset(0, -24),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();

      expect(key('now-playing-page'), findsNothing);
    });
  });

  group('immersive presentation', () {
    testWidgets('no redundant title; the route is still named for screen '
        'readers', (tester) async {
      final handle = tester.ensureSemantics();
      await openPlayer(tester);

      expect(find.text('Now Playing'), findsNothing);
      expect(find.bySemanticsLabel('Now Playing'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Now Playing')),
        matchesSemantics(
          label: 'Now Playing',
          scopesRoute: true,
          namesRoute: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('Queue and Lyrics are named buttons of at least 48dp', (
      tester,
    ) async {
      await openPlayer(tester);

      for (final name in ['queue', 'lyrics']) {
        final size = tester.getSize(key('now-playing-$name'));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      expect(find.text('Queue'), findsOneWidget);
      expect(find.text('Lyrics'), findsOneWidget);
    });

    testWidgets('the collapse surface is the whole page', (tester) async {
      await openPlayer(tester);
      expect(key('now-playing-collapse'), findsOneWidget);
      expect(
        find.ancestor(
          of: key('now-playing-page'),
          matching: find.byType(NowPlayingCollapse),
        ),
        findsOneWidget,
      );
    });
  });
}

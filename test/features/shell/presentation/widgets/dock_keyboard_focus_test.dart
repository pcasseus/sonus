// EXPR-1.5-ACCEPTANCE-CLOSURE (owner request): the dock is reachable by
// keyboard. The playback host draws the dock outside the navigator, so Tab
// used to cycle only through the current page; it now continues from the
// page into the mini-player and the dock and back round to the page
// (Shift+Tab the other way), a focused dock tab shows a ring in every
// contrast, Enter and Space choose it, and Now Playing and pushed pages
// keep their own focus.
//
// App Update 1.7 (N1, D1): the top controls are Search, Audio Lab, Imports
// and Settings, and Settings left the dock, which holds six tabs.
import 'dart:async';

import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/data/engines/just_audio_playback_engine.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import '../../../player/data/engines/simulated_just_audio_player.dart';

const _track = PlaybackTrack(
  songId: 'song-1',
  title: 'Song One',
  artistId: 'artist',
  artistName: 'Artist',
  albumId: 'album',
  albumTitle: 'Album',
  filePath: '/music/one.mp3',
  duration: Duration(minutes: 3),
);

Finder _key(String value) => find.byKey(ValueKey<String>(value));

/// Each destination: its name and one control of its own.
Widget _page(AppDestination destination) => Center(
  child: TextButton(
    key: ValueKey<String>('page-action-${destination.name}'),
    onPressed: () {},
    child: Text('${destination.label} action'),
  ),
);

/// The key of the nearest keyed control around the primary focus: a dock
/// tab, a mini-player control, a page control or a top control.
String? _focused() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? name;
  bool visit(Element element) {
    final key = element.widget.key;
    if (key is ValueKey<String> &&
        (key.value.startsWith('dock-destination-') ||
            key.value.startsWith('mini-player-') ||
            key.value.startsWith('page-action-') ||
            key.value.startsWith('shell-') ||
            key.value.startsWith('now-playing-') ||
            key.value.startsWith('pushed-action'))) {
      name = key.value;
      return false;
    }
    return true;
  }

  if (visit(context as Element)) context.visitAncestorElements(visit);
  return name;
}

void main() {
  late JustAudioPlaybackEngine engine;
  late PlaybackCoordinator coordinator;
  late PlaybackStateController stateController;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    engine = JustAudioPlaybackEngine(
      audioPlayer: SimulatedJustAudioPlayer(),
      configureAudioSession: () async {},
    );
    coordinator = PlaybackCoordinator(engine: engine);
    stateController = PlaybackStateController(coordinator: coordinator);
    navigatorKey = GlobalKey<NavigatorState>();
  });

  tearDown(() async {
    stateController.dispose();
    await engine.dispose();
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    bool highContrast = false,
    bool playing = true,
    Size size = const Size(412, 900),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final routes = PlaybackHostRouteObserver();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<PlaybackStateController>.value(
            value: stateController,
          ),
          ChangeNotifierProvider<LyricsController?>.value(value: null),
        ],
        child: MaterialApp(
          theme: SonusThemeFactory.build(
            SonusAppearanceSpec(highContrast: highContrast),
          ),
          navigatorKey: navigatorKey,
          navigatorObservers: [routes],
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: PlaybackHost(
              navigatorKey: navigatorKey,
              routes: routes,
              child: navigator!,
            ),
          ),
          home: const AppShellPage(pageBuilder: _page, homeFullBleed: false),
        ),
      ),
    );
    await tester.pump();
    if (playing) {
      await tester.runAsync(() async {
        await engine.loadQueue([_track], autoPlay: false);
        await Future<void>.delayed(Duration.zero);
      });
    }
    await tester.pumpAndSettle();
  }

  Future<String?> tab(WidgetTester tester, {bool shift = false}) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    return _focused();
  }

  const dockTabs = [
    'dock-destination-home',
    'dock-destination-hot100',
    'dock-destination-library',
    'dock-destination-insights',
    'dock-destination-tracks',
    'dock-destination-playlists',
  ];
  const top = [
    'shell-search-button',
    'shell-audio-lab-button',
    'shell-import-button',
    'shell-settings-button',
  ];
  // Previous and Next are disabled with one song queued, so they are not
  // stops.
  const miniPlayer = [
    'mini-player-open',
    'mini-player-play-pause',
    'mini-player-queue',
  ];

  testWidgets('the default dock is the compact seven-destination row '
      '(EXPR-1.5-REFINEMENT), six since N1', (tester) async {
    await pumpApp(tester);
    for (final key in dockTabs) {
      expect(_key(key), findsOneWidget, reason: key);
    }
    expect(_key('dock-destination-settings'), findsNothing);
    expect(_key('dock-more'), findsNothing);
    expect(
      tester.widget<AppShellPage>(find.byType(AppShellPage)).chrome.name,
      'sevenCompactLabels',
    );
  });

  testWidgets('Tab goes top, page, mini-player, dock, and round to the top '
      'again; Shift+Tab goes back the same way', (tester) async {
    await pumpApp(tester);
    final order = <String?>[];
    for (var i = 0; i < 19; i++) {
      order.add(await tab(tester));
    }
    expect(order.take(4), top, reason: '$order');
    expect(order[4], 'page-action-home', reason: '$order');
    expect(order.sublist(5, 8), miniPlayer, reason: '$order');
    expect(order.sublist(8, 14), dockTabs, reason: '$order');
    // No trap: after the last tab, back to the top of the page.
    expect(order.sublist(14, 18), top, reason: '$order');

    // Focus is on the page's control again. Shift+Tab goes back up to the
    // top, then from the top round into the dock's last tab.
    expect(order.last, 'page-action-home');
    final back = <String?>[];
    for (var i = 0; i < 6; i++) {
      back.add(await tab(tester, shift: true));
    }
    expect(back, [
      'shell-settings-button',
      'shell-import-button',
      'shell-audio-lab-button',
      'shell-search-button',
      'dock-destination-playlists',
      'dock-destination-tracks',
    ]);
    // And Shift+Tab from the dock's first tab goes back into the
    // mini-player.
    for (var i = 0; i < 4; i++) {
      await tab(tester, shift: true);
    }
    expect(_focused(), 'dock-destination-home');
    expect(await tab(tester, shift: true), 'mini-player-queue');
  });

  testWidgets('without a song the dock follows the page directly', (
    tester,
  ) async {
    await pumpApp(tester, playing: false);
    final order = <String?>[];
    for (var i = 0; i < 6; i++) {
      order.add(await tab(tester));
    }
    expect(order, [...top, 'page-action-home', 'dock-destination-home']);
  });

  for (final (name, key) in [
    ('Enter', LogicalKeyboardKey.enter),
    ('Space', LogicalKeyboardKey.space),
  ]) {
    testWidgets('$name chooses the focused dock tab', (tester) async {
      await pumpApp(tester);
      String? focused;
      for (var i = 0; i < 12 && focused != 'dock-destination-library'; i++) {
        focused = await tab(tester);
      }
      expect(focused, 'dock-destination-library');
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(_key('dock-destination-library'))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(_key('page-action-library'), findsOneWidget);
    });
  }

  for (final highContrast in [false, true]) {
    testWidgets('a focused dock tab shows its ring '
        '(${highContrast ? 'High contrast' : 'normal'})', (tester) async {
      await pumpApp(tester, highContrast: highContrast);
      Finder ringOn(String key) => find.descendant(
        of: _key(key),
        matching: find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.foregroundPainter is SonusDockFocusRingPainter,
        ),
      );
      expect(
        ringOn('dock-destination-hot100'),
        findsNothing,
        reason: 'no ring without keyboard focus',
      );
      String? focused;
      for (var i = 0; i < 12 && focused != 'dock-destination-hot100'; i++) {
        focused = await tab(tester);
      }
      expect(focused, 'dock-destination-hot100');
      expect(ringOn('dock-destination-hot100'), findsOneWidget);
      final context = tester.element(ringOn('dock-destination-hot100'));
      final expected = SonusDockFocusRing.colourOf(context);
      expect(
        tester.renderObject(ringOn('dock-destination-hot100')),
        paints..rrect(color: expected, style: PaintingStyle.stroke),
      );
      expect(SonusDockFocusRing.widthOf(context), highContrast ? 3 : 2);
      // Moving on takes the ring with it.
      await tab(tester);
      expect(ringOn('dock-destination-hot100'), findsNothing);
      expect(ringOn('dock-destination-library'), findsOneWidget);
    });
  }

  // A focused tab beside the selected one rings its pill only, so the
  // ring never cuts through the selected label the row draws across the
  // neighbours' label lanes (the 2x text defect in the first focus board),
  // and keeps to its own slot, clear of the selected pill.
  // The test font's square glyphs make that label far wider than Roboto
  // does, which makes this the harder case.
  for (final width in const [320.0, 360.0, 384.0, 412.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('${width.toInt()} dp at ${scale}x: a focused neighbour ring '
          'stays clear of the selected label and marks its tab', (
        tester,
      ) async {
        await pumpApp(tester, size: Size(width, 900), textScale: scale);
        await tester.tap(_key('dock-destination-hot100'));
        await tester.pumpAndSettle();
        final label = _key('dock-destination-hot100-label');
        expect(label, findsOneWidget);
        final labelRect = tester.getRect(label);
        final navigation = tester.getRect(_key('shell-dock-navigation'));
        for (final neighbour in const [
          'dock-destination-home',
          'dock-destination-library',
        ]) {
          String? focused;
          for (var i = 0; i < 20 && focused != neighbour; i++) {
            focused = await tab(tester);
          }
          expect(focused, neighbour);
          await tester.pumpAndSettle();
          final ring = find.descendant(
            of: _key(neighbour),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is CustomPaint &&
                  w.foregroundPainter is SonusDockFocusRingPainter,
            ),
          );
          expect(ring, findsOneWidget);
          final painter =
              tester.widget<CustomPaint>(ring).foregroundPainter!
                  as SonusDockFocusRingPainter;
          final box = tester.getRect(ring);
          final ringRect = painter.outerRect(box.size).shift(box.topLeft);
          expect(
            ringRect.overlaps(labelRect),
            isFalse,
            reason: '$neighbour ring $ringRect, label $labelRect',
          );
          // Nor does it run into the selected tab's pill.
          final selectedPill = tester.getRect(
            find.descendant(
              of: _key('dock-destination-hot100'),
              matching: find.byType(AnimatedContainer),
            ),
          );
          expect(
            ringRect.overlaps(selectedPill),
            isFalse,
            reason: '$neighbour ring $ringRect, selected pill $selectedPill',
          );
          // It marks its own tab: round its icon, inside the row's height.
          final icon = tester.getRect(
            find.descendant(of: _key(neighbour), matching: find.byType(Icon)),
          );
          expect(ringRect.contains(icon.center), isTrue);
          expect(ringRect.left, lessThanOrEqualTo(icon.left));
          expect(ringRect.right, greaterThanOrEqualTo(icon.right));
          expect(ringRect.top, greaterThanOrEqualTo(navigation.top - 0.5));
          expect(ringRect.bottom, lessThanOrEqualTo(navigation.bottom + 0.5));
          expect(painter.width, 2);
        }
      });
    }
  }

  testWidgets('a pushed page: Tab goes from it to the mini-player and back, '
      'never into the folded navigation row', (tester) async {
    await pumpApp(tester);
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey<String>('pushed-action'),
              onPressed: () {},
              child: const Text('Pushed'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final order = <String?>[];
    for (var i = 0; i < 12; i++) {
      order.add(await tab(tester));
    }
    expect(order.where((k) => k?.startsWith('dock-') ?? false), isEmpty);
    expect(order, contains('pushed-action'));
    expect(order, containsAll(miniPlayer));
    // Back closes it; the dock is reachable again.
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    final again = <String?>[];
    for (var i = 0; i < 16; i++) {
      again.add(await tab(tester));
    }
    expect(again, containsAll(dockTabs));
  });

  testWidgets('a dialog keeps Tab to itself: focus never escapes to the '
      'page, the mini-player or the dock', (tester) async {
    await pumpApp(tester);
    unawaited(
      showDialog<void>(
        context: navigatorKey.currentContext!,
        builder: (_) => AlertDialog(
          actions: [
            TextButton(
              key: const ValueKey<String>('pushed-action-cancel'),
              onPressed: () {},
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const ValueKey<String>('pushed-action-ok'),
              onPressed: () {},
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final order = <String?>[];
    for (var i = 0; i < 10; i++) {
      order.add(await tab(tester));
    }
    for (var i = 0; i < 10; i++) {
      order.add(await tab(tester, shift: true));
    }
    expect(order.toSet(), {
      'pushed-action-cancel',
      'pushed-action-ok',
    }, reason: '$order');
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('Now Playing opened by keyboard keeps focus to itself, and the '
      'dock is reachable again once it closes', (tester) async {
    await pumpApp(tester);
    String? focused;
    for (var i = 0; i < 6 && focused != 'mini-player-open'; i++) {
      focused = await tab(tester);
    }
    expect(focused, 'mini-player-open');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_key('now-playing-seek'), findsOneWidget);

    final inside = <String?>[];
    for (var i = 0; i < 30; i++) {
      inside.add(await tab(tester));
    }
    expect(
      inside.where(
        (k) =>
            (k?.startsWith('dock-') ?? false) ||
            (k?.startsWith('mini-player-') ?? false),
      ),
      isEmpty,
      reason: 'the dock is folded away under Now Playing',
    );

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    final after = <String?>[];
    for (var i = 0; i < 16; i++) {
      after.add(await tab(tester));
    }
    expect(after, containsAll(dockTabs));
  });
}

// App Update 1.5 Expression, B4 (EXPR-B4-SHELL): the floating dock.
//
// The navigation row tucks away while a page is scrolled forward and
// returns on a scroll back, at the end, and on a destination change; the
// mini-player row never tucks. No tuck on the Library, for screen readers,
// under Reduce motion or with animations disabled. Labels follow the text
// size with no cap (only the selected one stays when they no longer fit),
// every entry keeps a 48 dp target, every theme draws the dock, and the
// dock never covers the page above it.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_mini_player_colors.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/data/engines/just_audio_playback_engine.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import '../../../../support/device_layout.dart';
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

/// A long list on every primary destination, so each one scrolls.
Widget _page(AppDestination destination) => ListView.builder(
  key: ValueKey<String>('list-${destination.name}'),
  itemCount: 60,
  itemBuilder: (context, index) => SizedBox(
    key: ValueKey<String>('item-${destination.name}-$index'),
    height: 56,
    child: Text('${destination.name} $index'),
  ),
);

void main() {
  // The real face, so label widths are as on a phone.
  setUpAll(loadRealRoboto);

  late JustAudioPlaybackEngine engine;
  late PlaybackCoordinator coordinator;
  late PlaybackStateController stateController;

  setUp(() {
    engine = JustAudioPlaybackEngine(
      audioPlayer: SimulatedJustAudioPlayer(),
      configureAudioSession: () async {},
    );
    coordinator = PlaybackCoordinator(engine: engine);
    stateController = PlaybackStateController(coordinator: coordinator);
  });

  tearDown(() async {
    stateController.dispose();
    await engine.dispose();
  });

  Future<void> pumpShell(
    WidgetTester tester, {
    Size size = const Size(384, 832),
    double textScale = 1,
    bool playing = true,
    bool accessibleNavigation = false,
    bool disableAnimations = false,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final navigatorKey = GlobalKey<NavigatorState>();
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
          theme: withRealRoboto(SonusThemeFactory.build(spec)),
          navigatorKey: navigatorKey,
          navigatorObservers: [routes],
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              accessibleNavigation: accessibleNavigation,
              disableAnimations: disableAnimations,
            ),
            child: PlaybackHost(
              navigatorKey: navigatorKey,
              routes: routes,
              child: navigator!,
            ),
          ),
          // The four primary destinations and More (overlayTray), still
          // available; the seven-destination default (compact labels,
          // EXPR-1.5-REFINEMENT) has its own tests in
          // app_shell_seven_dock_test.dart and
          // sonus_dock_default_layout_test.dart.
          home: const AppShellPage(
            pageBuilder: _page,
            chrome: ShellChrome.overlayTray,
          ),
        ),
      ),
    );
    if (playing) {
      await tester.runAsync(() async {
        await engine.loadQueue([_track], autoPlay: false);
        await Future<void>.delayed(Duration.zero);
      });
    }
    await tester.pump();
    await tester.pumpAndSettle();
  }

  bool navigationShown(WidgetTester tester) =>
      _key('dock-destination-home').evaluate().isNotEmpty;

  AppShellController shell(WidgetTester tester) =>
      tester.element(find.byType(PageView).first).read<AppShellController>();

  Future<void> scrollForward(WidgetTester tester, String list) async {
    await tester.drag(_key(list), const Offset(0, -300));
    await tester.pumpAndSettle();
  }

  group('auto-hide (NV-01, NV-03)', () {
    testWidgets('scrolling forward tucks the navigation row; the mini-player '
        'stays and the page grows into the room', (tester) async {
      await pumpShell(tester);
      expect(navigationShown(tester), isTrue);
      final pageBottom = tester.getBottomLeft(_key('list-home')).dy;

      await scrollForward(tester, 'list-home');

      expect(navigationShown(tester), isFalse);
      expect(_key('playback-host-bar'), findsOneWidget, reason: 'never tucks');
      expect(_key('mini-player'), findsOneWidget);
      expect(
        tester.getBottomLeft(_key('list-home')).dy,
        greaterThan(pageBottom + SonusDockMetrics.rowHeight - 1),
      );
    });

    testWidgets('scrolling back brings the navigation row back', (
      tester,
    ) async {
      await pumpShell(tester);
      await scrollForward(tester, 'list-home');
      expect(navigationShown(tester), isFalse);

      await tester.drag(_key('list-home'), const Offset(0, 120));
      await tester.pumpAndSettle();

      expect(navigationShown(tester), isTrue);
    });

    testWidgets('reaching the end brings it back, and the last item stays '
        'clear of the dock', (tester) async {
      await pumpShell(tester);

      await tester.drag(_key('list-home'), const Offset(0, -20000));
      await tester.pumpAndSettle();

      expect(navigationShown(tester), isTrue);
      final last = tester.getRect(_key('item-home-59'));
      expect(
        last.bottom,
        lessThanOrEqualTo(tester.getTopLeft(_key('playback-host-dock')).dy),
      );
    });

    testWidgets('a destination change brings it back', (tester) async {
      await pumpShell(tester);
      await scrollForward(tester, 'list-home');
      expect(navigationShown(tester), isFalse);

      shell(tester).requestDestination(AppDestination.hot100);
      await tester.pumpAndSettle();

      expect(navigationShown(tester), isTrue);
      expect(shell(tester).currentDestination, AppDestination.hot100);
    });

    testWidgets('without a song the whole dock tucks and returns', (
      tester,
    ) async {
      await pumpShell(tester, playing: false);
      expect(_key('playback-host-bar'), findsNothing);
      expect(navigationShown(tester), isTrue);

      await scrollForward(tester, 'list-home');
      expect(navigationShown(tester), isFalse);

      await tester.drag(_key('list-home'), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(navigationShown(tester), isTrue);
    });

    testWidgets('the Library never tucks it (its roster sizes itself from '
        'the height left, NV-05)', (tester) async {
      await pumpShell(tester);
      await tester.tap(_key('dock-destination-library'));
      await tester.pumpAndSettle();

      await scrollForward(tester, 'list-library');

      expect(navigationShown(tester), isTrue);
    });

    for (final (label, accessible, disabled, reduce) in const [
      ('a screen reader', true, false, false),
      ('animations disabled', false, true, false),
      ('Reduce motion', false, false, true),
    ]) {
      testWidgets('no tuck with $label (NV-04)', (tester) async {
        await pumpShell(
          tester,
          accessibleNavigation: accessible,
          disableAnimations: disabled,
          spec: SonusAppearanceSpec(reduceMotion: reduce),
        );

        await scrollForward(tester, 'list-home');

        expect(navigationShown(tester), isTrue);
      });
    }

    testWidgets('a pushed page shows only the mini-player; back brings the '
        'navigation row back', (tester) async {
      await pumpShell(tester);
      await tester.tap(_key('dock-more'));
      await tester.pumpAndSettle();
      // More unfolds the dock's second row (EXPR-1.5-ACCEPTANCE).
      await tester.tap(_key('dock-tray-tracks'));
      await tester.pumpAndSettle();

      expect(navigationShown(tester), isFalse);
      expect(_key('playback-host-bar'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(navigationShown(tester), isTrue);
    });
  });

  group('text size, no cap (NV-07 superseded)', () {
    const entries = [
      'dock-destination-home',
      'dock-destination-hot100',
      'dock-destination-library',
      'dock-destination-insights',
      'dock-more',
    ];

    void expectTargets(WidgetTester tester) {
      for (final entry in entries) {
        final size = tester.getSize(_key(entry));
        expect(size.width, greaterThanOrEqualTo(48), reason: entry);
        expect(size.height, greaterThanOrEqualTo(48), reason: entry);
      }
    }

    testWidgets('normal text: every label shows', (tester) async {
      await pumpShell(tester);

      for (final entry in entries) {
        expect(_key('$entry-label'), findsOneWidget, reason: entry);
      }
      expect(
        tester.getSize(_key('shell-dock-navigation')).height,
        greaterThanOrEqualTo(SonusDockMetrics.rowHeight),
      );
      expectTargets(tester);
    });

    for (final (size, scale) in const [
      (Size(384, 832), 1.3),
      (Size(384, 832), 2.0),
      (Size(320, 690), 2.0),
      (Size(320, 690), 3.0),
    ]) {
      testWidgets('${size.width.toInt()}dp at ${scale}x: no overflow, every '
          'target 48dp, the selected label always shown', (tester) async {
        await pumpShell(tester, size: size, textScale: scale);

        expect(tester.takeException(), isNull);
        expect(_key('dock-destination-home-label'), findsOneWidget);
        final label = tester.widget<Text>(_key('dock-destination-home-label'));
        // Full text size: the system scale reaches the label unchanged.
        expect(
          MediaQuery.textScalerOf(tester.element(find.byWidget(label))),
          TextScaler.linear(scale),
        );
        expectTargets(tester);
        // The mini-player and the navigation row both stay on screen.
        final dock = tester.getRect(_key('shell-dock-surface'));
        expect(dock.bottom, lessThanOrEqualTo(size.height));
        expect(_key('mini-player'), findsOneWidget);
      });
    }

    testWidgets('when labels no longer fit, the others keep their name in '
        'tooltips and for screen readers', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester, size: const Size(320, 690), textScale: 2);

      expect(_key('dock-destination-hot100-label'), findsNothing);
      final node = tester.getSemantics(_key('dock-destination-hot100'));
      expect(node.label, 'Sonus 100');
      expect(
        find.descendant(
          of: _key('dock-destination-hot100'),
          matching: find.byType(Tooltip),
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    // EXPR-1.5-ACCEPTANCE-CLOSURE (shell): More's open state is not a
    // destination. At large text it shows only its chevron, so the current
    // destination is the one labelled entry and More never crowds the
    // dock's rounded edge.
    for (final (size, scale) in const [
      (Size(384, 832), 2.0),
      (Size(360, 780), 2.0),
      (Size(320, 690), 2.0),
      (Size(320, 690), 3.0),
    ]) {
      testWidgets('${size.width.toInt()}dp at ${scale}x with More open: one '
          'labelled entry; More keeps its name, chevron and 48dp target', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(tester, size: size, textScale: scale);
        await tester.tap(_key('dock-more'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(_key('dock-tray'), findsOneWidget);
        expect(_key('dock-more-label'), findsNothing);
        expect(_key('dock-destination-home-label'), findsOneWidget);
        for (final entry in entries.skip(1).take(3)) {
          expect(_key('$entry-label'), findsNothing, reason: entry);
        }
        expect(
          find.descendant(
            of: _key('dock-more'),
            matching: find.byIcon(Icons.expand_more_rounded),
          ),
          findsOneWidget,
        );
        final node = tester.getSemantics(_key('dock-more'));
        expect(node.label, 'More');
        expect(
          find.descendant(
            of: _key('dock-more'),
            matching: find.byType(Tooltip),
          ),
          findsOneWidget,
        );
        expectTargets(tester);
        // The chevron sits clear of the dock's rounded edge.
        final dock = tester.getRect(_key('shell-dock-surface'));
        final chevron = tester.getRect(
          find.descendant(
            of: _key('dock-more'),
            matching: find.byIcon(Icons.expand_more_rounded),
          ),
        );
        expect(dock.right - chevron.right, greaterThanOrEqualTo(16));
        semantics.dispose();
      });
    }

    testWidgets('normal text with More open: every label still shows', (
      tester,
    ) async {
      await pumpShell(tester);
      await tester.tap(_key('dock-more'));
      await tester.pumpAndSettle();
      for (final entry in entries) {
        expect(_key('$entry-label'), findsOneWidget, reason: entry);
      }
    });

    // More's unfolded row: icon and label at every text size; a label that
    // no longer fits its share wraps to a second line, never shrinks and
    // is never hidden.
    for (final (size, scale) in const [
      (Size(384, 832), 1.0),
      (Size(384, 832), 2.0),
      (Size(360, 780), 2.0),
      (Size(320, 690), 2.0),
      (Size(320, 690), 3.0),
    ]) {
      testWidgets('${size.width.toInt()}dp at ${scale}x: the unfolded row '
          'labels every entry at full text size, inside its target', (
        tester,
      ) async {
        await pumpShell(tester, size: size, textScale: scale);
        await tester.tap(_key('dock-more'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        for (final name in const ['tracks', 'playlists', 'settings']) {
          final entry = _key('dock-tray-$name');
          final label = _key('dock-tray-$name-label');
          expect(label, findsOneWidget, reason: name);
          expect(
            MediaQuery.textScalerOf(tester.element(label)),
            TextScaler.linear(scale),
            reason: name,
          );
          final entryRect = tester.getRect(entry);
          final labelRect = tester.getRect(label);
          expect(entryRect.width, greaterThanOrEqualTo(48), reason: name);
          expect(entryRect.height, greaterThanOrEqualTo(48), reason: name);
          expect(labelRect.left, greaterThanOrEqualTo(entryRect.left));
          expect(labelRect.right, lessThanOrEqualTo(entryRect.right));
          expect(labelRect.bottom, lessThanOrEqualTo(entryRect.bottom));
          // From 360 dp at up to 2x, each label fits on one line.
          if (size.width >= 360 && scale <= 2) {
            expect(labelRect.height, lessThanOrEqualTo(16 * scale + 0.5));
          }
        }
      });
    }
  });

  // EXPR-1.5-ACCEPTANCE-CLOSURE: a page's content no longer ends on a hard
  // edge under the overlay. EXPR-1.5-REFINEMENT: instead of being covered
  // by the page colour, it dissolves (an alpha mask over the page's top
  // 48 dp) into what is behind the page. At rest the page is painted
  // directly, with no mask layer.
  group('top edge', () {
    /// The page's mask layer, or null while the page is painted directly.
    ShaderMaskLayer? mask(WidgetTester tester, String destination) {
      final page = _key('shell-top-dissolve-$destination');
      if (page.evaluate().isEmpty) return null;
      final layer = tester.renderObject(page).debugLayer;
      return layer is ShaderMaskLayer ? layer : null;
    }

    for (final destination in const [
      AppDestination.hot100,
      AppDestination.insights,
    ]) {
      testWidgets('${destination.name}: content scrolled under the overlay '
          'dissolves at the page top; nothing at rest', (tester) async {
        await pumpShell(tester);
        await tester.tap(_key('dock-destination-${destination.name}'));
        await tester.pumpAndSettle();
        final list = _key('list-${destination.name}');
        final dissolve = _key('shell-top-dissolve-${destination.name}');
        expect(dissolve, findsOneWidget);
        expect(mask(tester, destination.name), isNull);
        // Nothing is painted over the page: no colour, no edge.
        expect(_key('shell-top-edge-${destination.name}'), findsNothing);

        await tester.drag(list, const Offset(0, -200));
        await tester.pumpAndSettle();
        final layer = mask(tester, destination.name)!;
        expect(layer.blendMode, BlendMode.dstIn);
        // It covers the page from where the page starts, below the overlay.
        expect(tester.getRect(dissolve).top, tester.getRect(list).top);
        expect(layer.maskRect!.size, tester.getSize(dissolve));

        await tester.drag(list, const Offset(0, 400));
        await tester.pumpAndSettle();
        expect(mask(tester, destination.name), isNull);
      });
    }

    testWidgets('a sideways swipe between destinations does not mask', (
      tester,
    ) async {
      await pumpShell(tester);
      await tester.drag(_key('list-home'), const Offset(-60, 0));
      await tester.pumpAndSettle();
      expect(mask(tester, 'home'), isNull);
      expect(mask(tester, 'hot100'), isNull);
    });
  });

  group('accessibility', () {
    testWidgets('each entry is a named button; only the current one is '
        'selected', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester);

      for (final (key, label) in const [
        ('dock-destination-home', 'Home'),
        ('dock-destination-hot100', 'Sonus 100'),
        ('dock-destination-library', 'Library'),
        ('dock-destination-insights', 'Insights'),
        ('dock-more', 'More'),
      ]) {
        final node = tester.getSemantics(_key(key));
        expect(node.label, label);
        expect(node.flagsCollection.isButton, isTrue, reason: key);
        expect(
          node.flagsCollection.isSelected,
          key == 'dock-destination-home' ? Tristate.isTrue : Tristate.isFalse,
          reason: key,
        );
      }
      semantics.dispose();
    });
  });

  group('themes', () {
    testWidgets('every theme draws the dock without overflow', (tester) async {
      for (final id in SonusThemeId.values) {
        await pumpShell(tester, spec: SonusAppearanceSpec(themeId: id));
        expect(tester.takeException(), isNull, reason: id.label);
        expect(_key('shell-dock-surface'), findsOneWidget, reason: id.label);
        expect(_key('playback-host-bar'), findsOneWidget, reason: id.label);
      }
    });

    BoxDecoration surface(WidgetTester tester) =>
        tester.widget<DecoratedBox>(_key('shell-dock-surface')).decoration
            as BoxDecoration;

    testWidgets('translucent with depth normally; opaque with a stronger '
        'border in High contrast; no shadow with Low effects', (tester) async {
      await pumpShell(tester);
      final normal = surface(tester);
      expect(normal.boxShadow, isNotEmpty);

      await pumpShell(
        tester,
        spec: const SonusAppearanceSpec(highContrast: true),
      );
      final high = surface(tester);
      expect(high.color!.a, 1.0);
      expect((high.border! as Border).top.width, 1.5);

      await pumpShell(
        tester,
        spec: const SonusAppearanceSpec(lowEffects: true),
      );
      final low = surface(tester);
      expect(low.boxShadow, anyOf(isNull, isEmpty));
      expect(low.color!.a, 1.0);
    });
  });

  // EXPR-1.5-ACCEPTANCE-CLOSURE: the mini-player's tint is checked against
  // the dock's own fill, so the two must agree.
  group('the mini-player tint ground', () {
    for (final (name, spec) in const [
      ('default', SonusAppearanceSpec()),
      ('High contrast', SonusAppearanceSpec(highContrast: true)),
      ('Low effects', SonusAppearanceSpec(lowEffects: true)),
      ('Daylight', SonusAppearanceSpec(themeId: SonusThemeId.daylight)),
    ]) {
      testWidgets('$name: matches the dock surface fill', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: SonusThemeFactory.build(spec),
            home: const Scaffold(
              body: SonusDockSurface(child: SizedBox(height: 40)),
            ),
          ),
        );
        final box = tester.widget<DecoratedBox>(_key('shell-dock-surface'));
        final tokens = SonusTheme.of(
          tester.element(_key('shell-dock-surface')),
        );
        expect(
          (box.decoration as BoxDecoration).color,
          SonusMiniPlayerColors.dockGround(tokens),
        );
      });
    }
  });
}

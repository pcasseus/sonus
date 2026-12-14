import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/widgets/sonus_brand_mark.dart';

import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';

/// The top controls, in their required order (App Update 1.7, N1, D1).
const List<String> _headerControls = [
  'shell-search-button',
  'shell-audio-lab-button',
  'shell-import-button',
  'shell-settings-button',
];

void main() {
  /// The shell as the app hosts it: the playback slot is the app-level
  /// playback host's, below every route, with a song queued.
  Widget buildSubject({
    ThemeData? theme,
    ShellChrome chrome = ShellChrome.overlay,
  }) {
    final engine = _FakePlaybackEngine();
    final coordinator = PlaybackCoordinator(engine: engine);
    final stateController = PlaybackStateController(coordinator: coordinator);
    final navigatorKey = GlobalKey<NavigatorState>();
    final routes = PlaybackHostRouteObserver();

    return MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(
          value: stateController,
        ),
      ],
      child: MaterialApp(
        theme: theme,
        navigatorKey: navigatorKey,
        navigatorObservers: [routes],
        builder: (context, navigator) => PlaybackHost(
          navigatorKey: navigatorKey,
          routes: routes,
          child: navigator!,
        ),
        home: AppShellPage(chrome: chrome),
      ),
    );
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  /// Opens a destination More holds (B4).
  Future<void> openFromMore(WidgetTester tester, String name) async {
    await tester.tap(key('dock-more'));
    await tester.pumpAndSettle();
    await tester.tap(key('more-destination-$name'));
    await tester.pumpAndSettle();
  }

  testWidgets('the dock shows the four primary destinations and More; no '
      'tab strip (B4)', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();
    await tester.pump();

    for (final name in ['home', 'hot100', 'library', 'insights']) {
      expect(key('dock-destination-$name'), findsOneWidget, reason: name);
    }
    expect(key('dock-more'), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    // App Update 1.7 (N1, D1): Settings is a header action now (More
    // keeps it too, for the chromes without top controls).
    expect(key('shell-settings-button'), findsOneWidget, reason: 'N1 header');
    expect(key('shell-search-button'), findsOneWidget);
    expect(key('shell-audio-lab-button'), findsOneWidget);
    expect(key('shell-import-button'), findsOneWidget);
    for (final label in ['Home', 'Sonus 100', 'Library', 'Insights', 'More']) {
      expect(
        find.descendant(
          of: key('shell-dock-surface'),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: label,
      );
    }
    // One navigation control per destination: nothing duplicated.
    expect(key('shell-dock-navigation'), findsOneWidget);
  });

  testWidgets('More opens Tracks, Playlists and Settings', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();
    await tester.tap(key('dock-more'));
    await tester.pumpAndSettle();

    expect(key('shell-more-sheet'), findsOneWidget);
    for (final name in ['tracks', 'playlists', 'settings']) {
      expect(key('more-destination-$name'), findsOneWidget, reason: name);
    }
  });

  SonusBrandMarkPainter markPainter(WidgetTester tester) {
    return tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byKey(const ValueKey<String>('sonus-app-mark')),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!
        as SonusBrandMarkPainter;
  }

  testWidgets('with the header: shows the Waveform S brand mark beside '
      'the wordmark', (tester) async {
    await tester.pumpWidget(
      buildSubject(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        chrome: ShellChrome.header,
      ),
    );
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    final mark = tester.widget<SonusBrandMark>(
      find.byKey(const ValueKey<String>('sonus-app-mark')),
    );
    expect(mark.concept, SonusBrandConcept.waveformS);
    expect(SonusBrandConcept.selected, SonusBrandConcept.waveformS);
    expect(
      find.byKey(const ValueKey<String>('sonus-app-title')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.graphic_eq_rounded), findsNothing);
  });

  testWidgets('the brand mark takes its colours from the active theme', (
    tester,
  ) async {
    for (final themeId in [
      SonusThemeId.concreteSpray,
      SonusThemeId.monochrome,
      SonusThemeId.evergreen,
    ]) {
      final theme = SonusThemeFactory.build(
        SonusAppearanceSpec(themeId: themeId),
      );
      final colors = theme.extension<SonusColors>()!;

      await tester.pumpWidget(buildSubject(theme: theme));
      // The dock shows the shell's navigation from the next frame.
      await tester.pump();
      // Let the theme transition finish before reading the colours.
      await tester.pumpAndSettle();

      expect(markPainter(tester).primary, colors.accentPrimary);
      expect(markPainter(tester).secondary, colors.accentSecondary);
    }
  });

  testWidgets('the header announces "Sonus" only once', (tester) async {
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      buildSubject(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        chrome: ShellChrome.header,
      ),
    );
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    final appBar = find.byType(AppBar);
    expect(
      find.descendant(of: appBar, matching: find.bySemanticsLabel('Sonus')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the brand mark fits the header at 320px with 2x text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 640),
          textScaler: TextScaler.linear(2),
        ),
        child: buildSubject(
          chrome: ShellChrome.header,
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        ),
      ),
    );
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final mark = tester.getRect(
      find.byKey(const ValueKey<String>('sonus-app-mark')),
    );
    expect(mark.size, const Size(30, 30));
    expect(mark.left, greaterThanOrEqualTo(0));
    expect(
      mark.right,
      lessThanOrEqualTo(
        tester
            .getRect(find.byKey(const ValueKey<String>('shell-search-button')))
            .left,
      ),
    );
  });

  testWidgets(
    'the overlay (FP-10): the waveform S and all four controls fit at 320px with 2x text, 48dp targets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: buildSubject(
            theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          ),
        ),
      );
      // The dock shows the shell's navigation from the next frame.
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final mark = tester.getRect(
        find.byKey(const ValueKey<String>('sonus-app-mark')),
      );
      expect(mark.size, const Size(28, 28));
      for (final control in _headerControls) {
        final size = tester.getSize(find.byKey(ValueKey<String>(control)));
        expect(size.width, greaterThanOrEqualTo(48), reason: control);
        expect(size.height, greaterThanOrEqualTo(48), reason: control);
      }
      expect(mark.left, greaterThanOrEqualTo(0));
      expect(
        mark.right,
        lessThanOrEqualTo(
          tester
              .getRect(
                find.byKey(const ValueKey<String>('shell-search-button')),
              )
              .left,
        ),
      );
    },
  );

  // EXPR-1.5-ACCEPTANCE-CLOSURE: the waveform S sits on the same disc as
  // Search and Imports (size, colour, opacity), dark enough over Home's
  // artwork for the S's coloured strokes; opaque and bordered in High
  // Contrast.
  for (final highContrast in [false, true]) {
    testWidgets('the overlay: the waveform S, Search, Audio Lab, Imports and '
        'Settings share one '
        '48dp disc${highContrast ? ' (High contrast)' : ''}', (tester) async {
      await tester.pumpWidget(
        buildSubject(
          theme: SonusThemeFactory.build(
            SonusAppearanceSpec(highContrast: highContrast),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      (Size, BoxDecoration) disc(String control) {
        final box = find
            .ancestor(of: key(control), matching: find.byType(DecoratedBox))
            .first;
        return (
          tester.getSize(box),
          tester.widget<DecoratedBox>(box).decoration as BoxDecoration,
        );
      }

      final (markSize, mark) = disc('sonus-app-mark');
      for (final control in _headerControls) {
        final (size, decoration) = disc(control);
        expect(markSize, size, reason: control);
        expect(mark, decoration, reason: control);
      }
      expect(markSize, const Size(48, 48));
      expect(mark.shape, BoxShape.circle);
      if (highContrast) {
        expect(mark.color!.a, 1);
        expect(mark.border, isNotNull);
      } else {
        // Over Home's cover.
        expect(mark.color!.a, closeTo(0.8, 0.01));
        expect(mark.border, isNull);
      }
    });
  }

  testWidgets('the overlay (FP-10): the waveform S without the wordmark, '
      'announced once, no strip', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      buildSubject(theme: SonusThemeFactory.build(const SonusAppearanceSpec())),
    );
    await tester.pump();
    final mark = tester.widget<SonusBrandMark>(
      find.byKey(const ValueKey<String>('sonus-app-mark')),
    );
    expect(mark.concept, SonusBrandConcept.waveformS);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byKey(const ValueKey<String>('sonus-app-title')), findsNothing);
    expect(find.bySemanticsLabel('Sonus'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the dock fits and keeps 48dp targets in every theme at '
      '320px (B4)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final themeId in SonusThemeId.values) {
      await tester.pumpWidget(
        buildSubject(
          theme: SonusThemeFactory.build(SonusAppearanceSpec(themeId: themeId)),
        ),
      );
      // The dock shows the shell's navigation from the next frame.
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: themeId.label);
      for (final name in [
        'dock-destination-home',
        'dock-destination-hot100',
        'dock-destination-library',
        'dock-destination-insights',
        'dock-more',
      ]) {
        final size = tester.getSize(key(name));
        expect(size.width, greaterThanOrEqualTo(48), reason: name);
        expect(size.height, greaterThanOrEqualTo(48), reason: name);
      }
    }
  });

  testWidgets('reduced motion switches destinations without sliding', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildSubject(
        theme: SonusThemeFactory.build(
          const SonusAppearanceSpec(reduceMotion: true),
        ),
      ),
    );
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.tap(key('dock-destination-library'));
    await tester.pump();

    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.controller!.page, 2);
    expect(
      find.byKey(const ValueKey<String>('app-destination-library')),
      findsOneWidget,
    );
  });

  testWidgets('normal motion still animates between destinations', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildSubject(theme: SonusThemeFactory.build(const SonusAppearanceSpec())),
    );
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.tap(key('dock-destination-library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller;
    expect(controller!.page, greaterThan(0));
    expect(controller.page, lessThan(2));

    await tester.pumpAndSettle();
  });

  testWidgets('opens search from the global top bar', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('shell-search-button')));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey<String>('search-page')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('shell-playback-slot')),
      findsOneWidget,
    );
  });

  testWidgets('opens imports from the global top bar', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('shell-import-button')));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey<String>('imports-page')), findsOneWidget);
  });

  testWidgets('Settings opens from More as a page with a back control; the '
      'dock keeps only the mini-player there, and Back returns', (
    tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();
    await tester.tap(key('dock-destination-library'));
    await tester.pumpAndSettle();

    await openFromMore(tester, 'settings');

    expect(key('settings-account-cloud'), findsOneWidget);
    expect(key('shell-secondary-settings'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(key('playback-host-bar'), findsOneWidget, reason: 'mini-player');
    expect(key('dock-destination-library'), findsNothing, reason: 'folded');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(key('app-destination-library'), findsOneWidget);
    expect(key('dock-destination-library'), findsOneWidget);
  });

  testWidgets('More opens Tracks', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await openFromMore(tester, 'tracks');

    expect(key('app-destination-tracks'), findsOneWidget);
  });

  testWidgets('More opens Playlists', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await openFromMore(tester, 'playlists');

    expect(key('app-destination-playlists'), findsOneWidget);
  });

  testWidgets('a dock tap changes the visible destination', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.tap(key('dock-destination-library'));
    await tester.pumpAndSettle();

    expect(key('app-destination-library'), findsOneWidget);
    final selected = tester.getSemantics(key('dock-destination-library'));
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
  });

  testWidgets('swiping changes the visible destination', (tester) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.drag(find.byType(PageView), const Offset(-500, 0));

    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('charts-initializing')),
      findsOneWidget,
    );
  });

  testWidgets('keeps the playback slot mounted across destinations', (
    tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('shell-playback-slot')),
      findsOneWidget,
    );

    await tester.tap(key('dock-destination-library'));

    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('shell-playback-slot')),
      findsOneWidget,
    );
  });

  testWidgets('returns to the selected destination after closing search', (
    tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.tap(key('dock-destination-insights'));

    await tester.pumpAndSettle();

    final page = tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(page.page, 3);

    await tester.tap(find.byKey(const ValueKey<String>('shell-search-button')));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey<String>('search-page')), findsOneWidget);

    Navigator.of(
      tester.element(find.byKey(const ValueKey<String>('search-page'))),
    ).pop();

    await tester.pumpAndSettle();

    expect(page.page, 3);
    final selected = tester.getSemantics(key('dock-destination-insights'));
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
  });

  testWidgets('returns to the selected destination after closing imports', (
    tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();

    await tester.tap(key('dock-destination-library'));

    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('shell-import-button')));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey<String>('imports-page')), findsOneWidget);

    Navigator.of(
      tester.element(find.byKey(const ValueKey<String>('imports-page'))),
    ).pop();

    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('app-destination-library')),
      findsOneWidget,
    );
  });
}

class _FakePlaybackEngine implements PlaybackEngine {
  final StreamController<PlaybackState> _states =
      StreamController<PlaybackState>.broadcast();

  final PlaybackState _state = const PlaybackState(
    queue: PlaybackQueue(
      tracks: [
        PlaybackTrack(
          songId: 'song-1',
          title: 'Song',
          artistId: 'artist',
          artistName: 'Artist',
          albumId: 'album',
          albumTitle: 'Album',
          filePath: '/music/song.mp3',
          duration: Duration(minutes: 3),
        ),
      ],
      currentIndex: 0,
    ),
  );

  @override
  Stream<PlaybackState> get states => _states.stream;

  @override
  PlaybackState get currentState => _state;

  @override
  Future<void> loadQueue(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
    bool autoPlay = false,
  }) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> skipNext() async {}

  @override
  Future<void> skipPrevious() async {}

  @override
  Future<void> skipToIndex(int index) async {}

  @override
  Future<void> insertTrack(PlaybackTrack track, {required int index}) async {}

  @override
  Future<void> appendTrack(PlaybackTrack track) async {}

  @override
  Future<void> removeTrackAt(int index) async {}

  @override
  Future<void> moveTrack({
    required int oldIndex,
    required int newIndex,
  }) async {}

  @override
  Future<void> setShuffleEnabled(bool enabled) async {}

  @override
  Future<void> setRepeatMode(PlaybackRepeatMode mode) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _states.close();
  }
}

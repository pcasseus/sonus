// App Update 1.5 Expression (EXPR-1.5-FINAL-POLISH): the shell never stacks
// copies of a route. The dock is drawn above every route, More's sheet
// included, so More could be tapped again while its sheet was open, and
// rapid taps pushed a destination, Search or Imports twice.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';

void main() {
  late List<String?> pushed;

  Widget buildSubject({ShellChrome chrome = ShellChrome.overlayTray}) {
    final engine = _FakePlaybackEngine();
    final coordinator = PlaybackCoordinator(engine: engine);
    final stateController = PlaybackStateController(coordinator: coordinator);
    final navigatorKey = GlobalKey<NavigatorState>();
    final routes = PlaybackHostRouteObserver();
    pushed = [];

    return MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(
          value: stateController,
        ),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [routes, _PushLog(pushed)],
        builder: (context, navigator) => PlaybackHost(
          navigatorKey: navigatorKey,
          routes: routes,
          child: navigator!,
        ),
        home: AppShellPage(
          chrome: chrome,
          pageBuilder: (destination) => Center(
            child: Text(
              'page ${destination.name}',
              key: ValueKey<String>('page-${destination.name}'),
            ),
          ),
        ),
      ),
    );
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  int sheets() => key('shell-more-sheet').evaluate().length;

  int copies(String name) => pushed.where((n) => n == name).length;

  /// The Search page keeps animating; a fixed wait stands in for settling.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
  }

  Future<void> start(
    WidgetTester tester, {
    ShellChrome chrome = ShellChrome.overlayTray,
  }) async {
    await tester.pumpWidget(buildSubject(chrome: chrome));
    // The dock shows the shell's navigation from the next frame.
    await tester.pump();
    await tester.pump();
  }

  testWidgets('C with the sheet: tapping More again while its sheet is open '
      'opens no second sheet', (tester) async {
    await start(tester, chrome: ShellChrome.overlay);

    await tester.tap(key('dock-more'));
    await tester.pump();
    // Rapid taps while the sheet slides up, and after it settled.
    await tester.tap(key('dock-more'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(key('dock-more'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(key('dock-more'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(sheets(), 1);

    // Closing it and opening it again still works.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(sheets(), 0);
    await tester.tap(key('dock-more'));
    await tester.pumpAndSettle();
    expect(sheets(), 1);
  });

  testWidgets('C with the sheet: a double tap on a More entry opens one '
      'page', (tester) async {
    await start(tester, chrome: ShellChrome.overlay);

    await tester.tap(key('dock-more'));
    await tester.pumpAndSettle();
    await tester.tap(key('more-destination-settings'));
    await tester.pump();
    await tester.tap(key('more-destination-settings'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(copies(AppShellPage.routeNameOf(AppDestination.settings)), 1);
    expect(key('page-settings'), findsOneWidget);
    expect(sheets(), 0);

    // Back returns to the shell, not to a second Settings.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(key('page-settings'), findsNothing);
  });

  testWidgets('C with the sheet: choosing a primary destination while the '
      'sheet is open closes it and moves there', (tester) async {
    await start(tester, chrome: ShellChrome.overlay);

    await tester.tap(key('dock-more'));
    await tester.pumpAndSettle();
    await tester.tap(key('dock-destination-library'));
    await tester.pumpAndSettle();

    expect(sheets(), 0);
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 2);
  });

  testWidgets('rapid taps on Search or Imports push one page each', (
    tester,
  ) async {
    await start(tester);

    await tester.tap(key('shell-search-button'));
    await tester.tap(key('shell-search-button'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(key('shell-search-button'), warnIfMissed: false);
    await settle(tester);
    expect(copies(AppShellPage.searchRouteName), 1);
    expect(key('search-page'), findsOneWidget);

    await tester.pageBack();
    await settle(tester);

    await tester.tap(key('shell-import-button'));
    await tester.tap(key('shell-import-button'), warnIfMissed: false);
    await settle(tester);
    expect(copies(AppShellPage.importsRouteName), 1);
    expect(key('imports-page'), findsOneWidget);

    // Once closed, it opens again.
    await tester.pageBack();
    await settle(tester);
    await tester.tap(key('shell-import-button'));
    await settle(tester);
    expect(copies(AppShellPage.importsRouteName), 2);
    expect(key('imports-page'), findsOneWidget);
  });

  group('the expanded dock (EXPR-1.5-ACCEPTANCE, the default)', () {
    testWidgets('More unfolds the second row and opens no sheet; rapid taps '
        'toggle it, never stack anything', (tester) async {
      await start(tester);
      expect(key('dock-tray'), findsNothing);
      await tester.tap(key('dock-more'));
      await tester.pumpAndSettle();
      expect(key('dock-tray'), findsOneWidget);
      expect(sheets(), 0);
      for (final name in ['tracks', 'playlists', 'settings']) {
        final size = tester.getSize(key('dock-tray-$name'));
        expect(size.width, greaterThanOrEqualTo(48), reason: name);
        expect(size.height, greaterThanOrEqualTo(48), reason: name);
      }
      // With the overlay, Search and Imports stay at the top, not here.
      expect(key('dock-tray-search'), findsNothing);
      expect(key('dock-tray-imports'), findsNothing);

      await tester.tap(key('dock-more'));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(key('dock-more'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(key('dock-tray'), findsOneWidget);
      expect(sheets(), 0);
      expect(pushed.whereType<String>().where((n) => n != '/'), isEmpty);
    });

    testWidgets('a double tap on a tray entry opens one page and folds the '
        'tray', (tester) async {
      await start(tester);
      await tester.tap(key('dock-more'));
      await tester.pumpAndSettle();
      // Both taps land before the next frame folds the tray.
      final target = tester.getCenter(key('dock-tray-settings'));
      await tester.tapAt(target);
      await tester.tapAt(target);
      await tester.pumpAndSettle();

      expect(copies(AppShellPage.routeNameOf(AppDestination.settings)), 1);
      expect(key('page-settings'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(key('page-settings'), findsNothing);
      expect(key('dock-tray'), findsNothing);
    });

    testWidgets('Back folds the tray before anything else; a destination '
        'folds it and moves there', (tester) async {
      await start(tester);
      await tester.tap(key('dock-more'));
      await tester.pumpAndSettle();
      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(handled, isTrue);
      expect(key('dock-tray'), findsNothing);
      expect(find.byType(AppShellPage), findsOneWidget);

      await tester.tap(key('dock-more'));
      await tester.pumpAndSettle();
      await tester.tap(key('dock-destination-library'));
      await tester.pumpAndSettle();
      expect(key('dock-tray'), findsNothing);
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        2,
      );
    });

    testWidgets('the expanded dock (B) holds Search and Imports too', (
      tester,
    ) async {
      await start(tester, chrome: ShellChrome.expandedDock);
      await tester.tap(key('dock-more'));
      await tester.pumpAndSettle();
      // Both taps land before the next frame folds the tray.
      final target = tester.getCenter(key('dock-tray-search'));
      await tester.tapAt(target);
      await tester.tapAt(target);
      // Search's field keeps a blinking cursor: it never settles.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(copies(AppShellPage.searchRouteName), 1);
    });
  });
}

class _PushLog extends NavigatorObserver {
  _PushLog(this.names);
  final List<String?> names;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    names.add(route.settings.name);
  }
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

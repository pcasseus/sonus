// EXPR-1.5-ACCEPTANCE-CLOSURE navigation amendment: the seven-destination
// dock candidates (no More). Every destination is directly in the dock with
// a 48 dp target, a tab role, its full name and "Tab n of N"; nothing
// overflows at 320 to 412 dp with 1x, 1.3x and 2x text; High contrast
// keeps the dock's own treatment; destination state and Back hold.
//
// App Update 1.7 (N1, D1): Settings left the dock for the header, so the
// candidates hold six destinations (Playlists is now the last) and a page
// asking for Settings gets a pushed page (app_shell_header_actions_test).
import 'dart:async';
import 'dart:ui' show SemanticsRole, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

const _candidates = [
  // The default since EXPR-1.5-REFINEMENT.
  ShellChrome.sevenCompactLabels,
  ShellChrome.sevenSelectedLabel,
  ShellChrome.sevenScroll,
  ShellChrome.sevenTwoTier,
];

Finder _key(String value) => find.byKey(ValueKey<String>(value));

/// A page per destination: its name, and a long list whose scroll offset
/// is kept per destination.
Widget _page(AppDestination destination) => ListView(
  key: ValueKey<String>('page-${destination.name}'),
  children: [
    for (var i = 0; i < 60; i++)
      SizedBox(height: 40, child: Text('${destination.label} row $i')),
  ],
);

Widget _subject({
  required ShellChrome chrome,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
  bool withTrack = true,
}) {
  final engine = _FakePlaybackEngine(withTrack: withTrack);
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
      theme: SonusThemeFactory.build(spec),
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
      home: AppShellPage(
        chrome: chrome,
        pageBuilder: _page,
        homeFullBleed: false,
      ),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required ShellChrome chrome,
  double width = 384,
  double height = 832,
  double textScale = 1,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
}) async {
  await tester.binding.setSurfaceSize(Size(width, height));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    _subject(chrome: chrome, spec: spec, textScale: textScale),
  );
  await tester.pump();
  await tester.pumpAndSettle();
}

Future<void> _tapDock(WidgetTester tester, AppDestination destination) async {
  final target = _key('dock-destination-${destination.name}');
  final scroll = _key('dock-seven-scroll');
  if (scroll.evaluate().isNotEmpty) {
    unawaited(Scrollable.ensureVisible(tester.element(target), alignment: 0.5));
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test('the controller: with the dock destinations as pages, each can be '
      'current, never Settings; by default only the four primary ones', () {
    final seven = AppShellController(pages: SonusDockSeven.destinations);
    addTearDown(seven.dispose);
    seven.selectDestination(AppDestination.playlists);
    expect(seven.currentDestination, AppDestination.playlists);
    expect(seven.currentIndex, 5);
    seven.selectIndex(4);
    expect(seven.currentDestination, AppDestination.tracks);
    // N1: Settings is not a page of the shell.
    seven.selectDestination(AppDestination.settings);
    expect(seven.currentDestination, AppDestination.tracks);
    expect(() => seven.selectIndex(6), throwsRangeError);

    final four = AppShellController();
    addTearDown(four.dispose);
    four.selectDestination(AppDestination.settings);
    expect(four.currentDestination, AppDestination.home);
    expect(() => four.selectIndex(4), throwsRangeError);
  });

  // NV-05: the Library roster sizes itself from the height between the
  // top and the dock, so a one-row candidate must not make the dock
  // taller than today's (four destinations and More).
  for (final chrome in [
    ShellChrome.sevenCompactLabels,
    ShellChrome.sevenSelectedLabel,
    ShellChrome.sevenScroll,
  ]) {
    testWidgets(
      '${chrome.name}: the dock is no taller than the current dock at any '
      'width or text size',
      (tester) async {
        for (final width in [320.0, 360.0, 384.0, 412.0]) {
          for (final scale in [1.0, 1.3, 2.0]) {
            double dockHeight(ShellChrome c) =>
                tester.getSize(_key('shell-dock-surface')).height;
            await _pump(
              tester,
              chrome: ShellChrome.overlayTray,
              width: width,
              textScale: scale,
            );
            await _tapDock(tester, AppDestination.library);
            final today = dockHeight(ShellChrome.overlayTray);
            await _pump(tester, chrome: chrome, width: width, textScale: scale);
            await _tapDock(tester, AppDestination.library);
            expect(
              dockHeight(chrome),
              lessThanOrEqualTo(today + 0.01),
              reason: '${width.toInt()} dp at ${scale}x',
            );
          }
        }
      },
    );
  }

  for (final chrome in _candidates) {
    group(chrome.name, () {
      testWidgets('all six destinations, no Settings, no More, no tray', (
        tester,
      ) async {
        await _pump(tester, chrome: chrome);
        for (final destination in SonusDockSeven.destinations) {
          expect(
            _key('dock-destination-${destination.name}'),
            findsOneWidget,
            reason: destination.name,
          );
        }
        expect(SonusDockSeven.destinations, hasLength(6));
        expect(_key('dock-destination-settings'), findsNothing);
        expect(_key('dock-more'), findsNothing);
        expect(_key('dock-tray'), findsNothing);
        expect(_key('shell-more-sheet'), findsNothing);
        // Search, Audio Lab, Imports and Settings are at the top (N1).
        expect(_key('shell-search-button'), findsOneWidget);
        expect(_key('shell-audio-lab-button'), findsOneWidget);
        expect(_key('shell-import-button'), findsOneWidget);
        expect(_key('shell-settings-button'), findsOneWidget);
      });

      for (final width in [320.0, 360.0, 384.0, 412.0]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          testWidgets('${width.toInt()} dp at ${scale}x: no overflow, every '
              'target at least 48 x 48 dp, the current one labelled', (
            tester,
          ) async {
            await _pump(tester, chrome: chrome, width: width, textScale: scale);
            // Sonus 100 and the dock's last destination.
            for (final destination in [
              AppDestination.hot100,
              AppDestination.playlists,
            ]) {
              await _tapDock(tester, destination);
              expect(tester.takeException(), isNull);
              for (final d in SonusDockSeven.destinations) {
                final size = tester.getSize(_key('dock-destination-${d.name}'));
                expect(size.width, greaterThanOrEqualTo(48), reason: d.name);
                expect(size.height, greaterThanOrEqualTo(48), reason: d.name);
              }
              final label = _key('dock-destination-${destination.name}-label');
              expect(label, findsOneWidget, reason: destination.name);
              // The label is inside the dock, whole.
              final dock = tester.getRect(_key('shell-dock-surface'));
              final rect = tester.getRect(label);
              expect(rect.left, greaterThanOrEqualTo(dock.left));
              expect(rect.right, lessThanOrEqualTo(dock.right));
              final text = tester.widget<Text>(label);
              final painter = tester.renderObject<RenderParagraph>(
                find.descendant(of: label, matching: find.byType(RichText)),
              );
              // A and B never wrap or shorten the label. C's rows wrap a
              // label that does not fit its share (the dock's existing
              // rule); with the test font's square glyphs "Sonus 100"
              // can then still be cut, so C is judged in the real-font
              // renders instead.
              if (chrome != ShellChrome.sevenTwoTier) {
                expect(text.maxLines, 1);
                expect(
                  painter.didExceedMaxLines,
                  isFalse,
                  reason: '${destination.label} at ${rect.width} dp',
                );
              }
              // Selected and shown.
              expect(
                tester.getRect(_key('page-${destination.name}')).height,
                greaterThan(0),
              );
            }
          });
        }
      }

      testWidgets('screen readers: a tab bar of six tabs, each with its '
          'name, its place and its selected state', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, chrome: chrome);
        for (final (i, destination) in SonusDockSeven.destinations.indexed) {
          final node = tester.getSemantics(
            _key('dock-destination-${destination.name}'),
          );
          final data = node.getSemanticsData();
          expect(data.role, SemanticsRole.tab, reason: destination.name);
          expect(data.label, '${destination.label}\nTab ${i + 1} of 6');
          expect(
            data.flagsCollection.isSelected,
            destination == AppDestination.home
                ? Tristate.isTrue
                : Tristate.isFalse,
          );
          expect(data.hasAction(SemanticsAction.tap), isTrue);
          final tooltip = find.descendant(
            of: _key('dock-destination-${destination.name}'),
            matching: find.byType(Tooltip),
          );
          expect(tester.widget<Tooltip>(tooltip).message, destination.label);
        }
        // Tapping by the screen reader selects.
        tester.semantics.tap(find.semantics.byLabel(RegExp(r'^Playlists\n')));
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(_key('dock-destination-playlists'))
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        handle.dispose();
      });

      testWidgets('keyboard: from the first entry, Tab moves through the '
          'dock in order', (tester) async {
        await _pump(tester, chrome: chrome, width: 412);
        String? focusedEntry() {
          final focused = FocusManager.instance.primaryFocus?.context;
          if (focused == null) return null;
          String? name;
          focused.visitAncestorElements((ancestor) {
            final key = ancestor.widget.key;
            if (key is ValueKey<String> &&
                key.value.startsWith('dock-destination-')) {
              name = key.value.substring('dock-destination-'.length);
            }
            return name == null;
          });
          return name;
        }

        final expected = [for (final d in SonusDockSeven.destinations) d.name];
        final first = chrome == ShellChrome.sevenTwoTier ? 'tracks' : 'home';
        Focus.of(
          tester.element(
            find
                .descendant(
                  of: _key('dock-destination-$first'),
                  matching: find.byType(Icon),
                )
                .first,
          ),
        ).requestFocus();
        await tester.pump();
        final order = [focusedEntry()];
        for (var i = 1; i < expected.length; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          order.add(focusedEntry());
        }
        if (chrome == ShellChrome.sevenTwoTier) {
          // The upper row (Tracks, Playlists) reads first.
          expect(order, [...expected.sublist(4), ...expected.sublist(0, 4)]);
        } else {
          expect(order, expected);
        }
      });

      testWidgets('each destination keeps its place; Back from Tracks or '
          'Playlists returns to where it was opened from', (tester) async {
        await _pump(tester, chrome: chrome);
        await _tapDock(tester, AppDestination.library);
        await tester.drag(_key('page-library'), const Offset(0, -600));
        await tester.pumpAndSettle();
        final offset = tester
            .state<ScrollableState>(
              find.descendant(
                of: _key('page-library'),
                matching: find.byType(Scrollable),
              ),
            )
            .position
            .pixels;
        expect(offset, greaterThan(0));

        await _tapDock(tester, AppDestination.playlists);
        expect(_key('page-playlists'), findsOneWidget);
        // Not a pushed page: no back control, the dock stays.
        expect(find.byType(BackButton), findsNothing);
        expect(_key('dock-destination-library'), findsOneWidget);

        // Back returns to the Library, where it was.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(_key('dock-destination-library'))
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        expect(
          tester
              .state<ScrollableState>(
                find.descendant(
                  of: _key('page-library'),
                  matching: find.byType(Scrollable),
                ),
              )
              .position
              .pixels,
          offset,
        );
      });

      testWidgets('pages pushed over the shell still fold the navigation '
          'row away and Back closes them', (tester) async {
        await _pump(tester, chrome: chrome);
        unawaited(
          Navigator.of(tester.element(_key('page-home'))).push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Pushed')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pushed'), findsOneWidget);
        expect(_key('dock-destination-home'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_key('dock-destination-home'), findsOneWidget);
      });

      testWidgets('a page asking for Settings gets a pushed page with a '
          'back control, not a dock destination (N1)', (tester) async {
        await _pump(tester, chrome: chrome);
        tester
            .element(_key('page-home'))
            .read<AppShellController>()
            .requestDestination(AppDestination.settings);
        await tester.pumpAndSettle();
        expect(_key('page-settings'), findsOneWidget);
        expect(_key('shell-secondary-settings'), findsOneWidget);
        expect(find.byType(BackButton), findsOneWidget);
        expect(_key('dock-destination-settings'), findsNothing);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_key('page-settings'), findsNothing);
        expect(
          tester
              .getSemantics(_key('dock-destination-home'))
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
      });

      testWidgets('High contrast: the same entries and pill, no overflow', (
        tester,
      ) async {
        await _pump(
          tester,
          chrome: chrome,
          width: 360,
          textScale: 2,
          spec: const SonusAppearanceSpec(highContrast: true),
        );
        await _tapDock(tester, AppDestination.playlists);
        expect(tester.takeException(), isNull);
        expect(_key('dock-destination-playlists-label'), findsOneWidget);
      });
    });
  }
}

class _FakePlaybackEngine implements PlaybackEngine {
  _FakePlaybackEngine({required this.withTrack});

  final bool withTrack;
  final StreamController<PlaybackState> _states =
      StreamController<PlaybackState>.broadcast();

  PlaybackState get _state => withTrack
      ? const PlaybackState(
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
        )
      : const PlaybackState();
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

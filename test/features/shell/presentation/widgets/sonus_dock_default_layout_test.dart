// EXPR-1.5-REFINEMENT (owner-approved direction, 2026-12-09): the default
// dock is the compact seven-label row where every label fits whole, and
// the refined selected-label row where they do not. Which one shows, how
// tall the row is and where every icon sits depend only on the available
// width and the text size, never on the current destination, so the dock
// never changes layout while switching destinations. Drawn in the real
// Roboto, so labels fit as they do on a phone.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import '../../../../support/device_layout.dart';

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Widget _page(AppDestination destination) => ListView(
  key: ValueKey<String>('page-${destination.name}'),
  children: [
    for (var i = 0; i < 40; i++)
      SizedBox(height: 40, child: Text('${destination.label} row $i')),
  ],
);

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  required double textScale,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
}) async {
  setDevice(tester, size: Size(width, 800), ratio: 3);
  final engine = QueuedSongEngine();
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
      ],
      child: MaterialApp(
        theme: withRealRoboto(SonusThemeFactory.build(spec)),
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
        // The default chrome.
        home: const AppShellPage(pageBuilder: _page, homeFullBleed: false),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, AppDestination destination) async {
  final target = _key('dock-destination-${destination.name}');
  if (_key('dock-seven-scroll').evaluate().isNotEmpty) {
    unawaited(Scrollable.ensureVisible(tester.element(target), alignment: 0.5));
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// The dock as laid out with [selected] current: whether every entry is
/// labelled, the row's and the dock's heights, and each icon's centre
/// across the row (from the row's own start, so a scrolling row's offset
/// does not count).
({bool allLabelled, double row, double dock, List<double> icons}) _layout(
  WidgetTester tester,
  AppDestination selected,
) {
  final labelled = [
    for (final d in SonusDockSeven.destinations)
      if (_key('dock-destination-${d.name}-label').evaluate().isNotEmpty) d,
  ];
  final allLabelled = labelled.length == SonusDockSeven.destinations.length;
  if (!allLabelled) {
    // Otherwise only the current destination is labelled.
    expect(labelled, [selected]);
  }
  final row = tester.getRect(_key('shell-dock-navigation'));
  return (
    allLabelled: allLabelled,
    row: row.height,
    dock: tester.getSize(_key('shell-dock-surface')).height,
    icons: [
      for (final d in SonusDockSeven.destinations)
        tester
                .getCenter(
                  find
                      .descendant(
                        of: _key('dock-destination-${d.name}'),
                        matching: find.byType(Icon),
                      )
                      .first,
                )
                .dx -
            row.left,
    ],
  );
}

void main() {
  setUpAll(loadRealRoboto);

  test('the shell defaults to the compact seven-label dock', () {
    expect(const AppShellPage().chrome, ShellChrome.sevenCompactLabels);
    expect(ShellChrome.sevenCompactLabels.hasSevenDestinations, isTrue);
    expect(ShellChrome.sevenCompactLabels.hasOverlay, isTrue);
  });

  for (final width in const [320.0, 340.0, 360.0, 384.0, 412.0]) {
    for (final scale in const [1.0, 1.15, 1.3, 2.0]) {
      final name = '${width.toInt()} dp at ${scale}x';
      testWidgets('$name: the same layout for every destination', (
        tester,
      ) async {
        await _pump(tester, width: width, textScale: scale);
        final first = _layout(tester, AppDestination.home);
        for (final destination in SonusDockSeven.destinations.skip(1)) {
          await _select(tester, destination);
          final layout = _layout(tester, destination);
          expect(
            layout.allLabelled,
            first.allLabelled,
            reason: '${destination.name}: labelled entries',
          );
          expect(layout.row, closeTo(first.row, 0.01), reason: 'row height');
          expect(layout.dock, closeTo(first.dock, 0.01), reason: 'dock');
          for (final (i, x) in layout.icons.indexed) {
            expect(
              x,
              closeTo(first.icons[i], 0.01),
              reason:
                  '${SonusDockSeven.destinations[i].name} icon with '
                  '${destination.name} selected',
            );
          }
          // Every target stays at least 48 x 48 dp.
          for (final d in SonusDockSeven.destinations) {
            final size = tester.getSize(_key('dock-destination-${d.name}'));
            expect(size.width, greaterThanOrEqualTo(48 - 0.01));
            expect(size.height, greaterThanOrEqualTo(48 - 0.01));
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('wide enough, every label shows; narrow or with large text, '
      'the refined selected-label row takes over', (tester) async {
    for (final (width, scale, allLabelled) in const [
      (412.0, 1.0, true),
      (384.0, 1.0, true),
      (384.0, 2.0, false),
      (360.0, 2.0, false),
      // N1: with six destinations every label fits 320 dp at 1x (seven
      // did not); larger text still takes the fallback there.
      (320.0, 1.0, true),
      (320.0, 1.3, false),
    ]) {
      await _pump(tester, width: width, textScale: scale);
      expect(
        _layout(tester, AppDestination.home).allLabelled,
        allLabelled,
        reason: '${width.toInt()} dp at ${scale}x',
      );
    }
  });

  testWidgets('High contrast: the same choice as the default appearance', (
    tester,
  ) async {
    for (final (width, scale) in const [(384.0, 1.0), (360.0, 2.0)]) {
      await _pump(tester, width: width, textScale: scale);
      final plain = _layout(tester, AppDestination.home);
      await _pump(
        tester,
        width: width,
        textScale: scale,
        spec: const SonusAppearanceSpec(highContrast: true),
      );
      final contrast = _layout(tester, AppDestination.home);
      expect(contrast.allLabelled, plain.allLabelled);
      expect(contrast.row, closeTo(plain.row, 0.01));
    }
  });
}

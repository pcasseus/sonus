// Protected baseline: navigation (the slim Sonus header and, since App
// Update 1.5 Expression B4 / EXPR-B4-SHELL, the floating dock with its
// navigation row) and the mini-player, shown over a plain placeholder page
// (Insights) so nothing else is in the picture. Owned files and shared dependencies: see
// protected_manifest.json ("navigation").
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_mini_player.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import 'support/baseline_app.dart';
import 'support/geometry_baseline.dart';

Map<String, Finder> navigationParts() => {
  'appMark': byKey('sonus-app-mark'),
  'appTitle': byKey('sonus-app-title'),
  'searchButton': byKey('shell-search-button'),
  'importButton': byKey('shell-import-button'),
  'pages': find.byType(PageView),
  'dock': byKey('playback-host-dock'),
  'dockSurface': byKey('shell-dock-surface'),
  'navigationRow': byKey('shell-dock-navigation'),
  'homeEntry': byKey('dock-destination-home'),
  'insightsEntry': byKey('dock-destination-insights'),
  'moreEntry': byKey('dock-more'),
  'miniPlayer': byKey('playback-host-bar'),
  'miniPlayerArtwork': byKey('mini-player-artwork'),
  'miniPlayerTitle': byKey('mini-player-title'),
  'miniPlayerPlayPause': byKey('mini-player-play-pause'),
  'miniPlayerNext': byKey('mini-player-next'),
  'miniPlayerPrevious': byKey('mini-player-previous'),
  'miniPlayerQueue': byKey('mini-player-queue'),
  'miniPlayerProgress': byKey('mini-player-progress'),
};

const List<BaselineScenario> navigationScenarios = [
  ...standardScenarios,
  BaselineScenario('s26_text_2_0', textScale: 2),
  BaselineScenario(
    's26_monochrome_no_track',
    withTrack: false,
    spec: SonusAppearanceSpec(themeId: SonusThemeId.monochrome),
  ),
];

void main() {
  final geometry = GeometryBaseline(
    'test/visual_baselines/goldens/navigation/geometry.json',
  )..register();

  group('Navigation and mini-player golden baselines', () {
    for (final scenario in navigationScenarios) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(
          tester,
          scenario,
          destination: AppDestination.insights,
        );
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/navigation/${scenario.name}.png'),
        );
      });
    }
  });

  group('Navigation and mini-player pinned geometry', () {
    for (final scenario in [
      ...geometryScenarios(),
      const BaselineScenario(
        '384x832_track_text_2.0',
        ratio: 2.8125,
        textScale: 2,
      ),
    ]) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(
          tester,
          scenario,
          destination: AppDestination.insights,
        );
        expect(tester.takeException(), isNull);
        geometry.check(tester, scenario.name, navigationParts());
      });
    }
  });

  group('Mini-player placement rules', () {
    for (final scenario in geometryScenarios()) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(
          tester,
          scenario,
          destination: AppDestination.insights,
        );
        final bar = byKey('playback-host-bar');
        final dock = tester.getRect(byKey('playback-host-dock'));
        // The page ends where the dock begins: nothing is covered.
        expect(
          tester.getRect(find.byType(PageView)).bottom,
          lessThanOrEqualTo(dock.top + 0.5),
        );
        // The dock sits on the bottom of the screen, above the system's
        // three-button bar.
        expect(dock.bottom, closeTo(scenario.size.height, 0.5));
        const systemBottom = 48.0; // the S26 Ultra's three-button bar
        final row = tester.getSize(byKey('shell-dock-navigation')).height;
        expect(row, greaterThanOrEqualTo(SonusDockMetrics.rowHeight));
        if (!scenario.withTrack) {
          expect(bar, findsNothing, reason: 'no bar while nothing is queued');
          expect(
            dock.height,
            closeTo(SonusDockMetrics.topMargin + row + systemBottom, 0.5),
          );
          return;
        }
        expect(bar, findsOneWidget);
        // B4: the mini-player is the dock's top row, above the navigation
        // row, within the dock's margins; it is as tall as it says.
        final barRect = tester.getRect(bar);
        expect(
          barRect.height,
          closeTo(SonusMiniPlayer.barHeight(tester.element(bar)), 0.5),
        );
        expect(
          barRect.top,
          closeTo(dock.top + SonusDockMetrics.topMargin, 0.5),
        );
        expect(
          dock.height,
          closeTo(
            SonusDockMetrics.topMargin + barRect.height + row + systemBottom,
            0.5,
          ),
        );
      });
    }
  });
}

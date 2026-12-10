// EXPR-1.5-REFINEMENT (owner-approved, 2026-12-09): the area around the
// floating dock continues the Library's own atmosphere, so there is no dark
// band between the roster and the dock. Only that area changes colour: the
// dock surface, the mini-player and the roster keep their look and place.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/widgets/sonus_artwork_backdrop.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import '../../../../support/device_layout.dart';
import '../../../../support/root_shell_harness.dart';

Finder _byKey(String key) => find.byKey(ValueKey<String>(key));

Color _dockArea(WidgetTester tester) =>
    tester.widget<ColoredBox>(_byKey('playback-host-dock')).color;

Color _rosterBottom(WidgetTester tester) => tester
    .widget<SonusArtworkBackdrop>(
      find.descendant(
        of: _byKey('artist-roster'),
        matching: find.byType(SonusArtworkBackdrop),
      ),
    )
    .bottom;

Color _pageBackground(WidgetTester tester) =>
    SonusTheme.pageBackgroundOf(tester.element(find.byType(AppShellPage)));

void main() {
  for (final scale in const [1.0, 2.0]) {
    testWidgets('text $scale: the dock area takes the Library\'s bottom '
        'colour, at rest and scrolled, and the page background elsewhere', (
      tester,
    ) async {
      await pumpRootShell(
        tester,
        theme: SonusThemeFactory.build,
        size: s26UltraSize,
        ratio: s26UltraRatio,
        textScale: scale,
      );

      // Home: the page background, as before.
      await tester.pump();
      expect(_dockArea(tester), _pageBackground(tester));

      await goToRootDestination(tester, AppDestination.library);
      await tester.pump();
      final roster = tester.getRect(_byKey('artist-roster'));
      final dock = tester.getRect(find.byType(SonusDockSurface).first);
      final bottom = _rosterBottom(tester);
      expect(bottom, isNot(_pageBackground(tester)));
      expect(_dockArea(tester), bottom);

      // Scrolled (the compact roster at large text scrolls; at 1.0 the
      // drag does nothing): the colour stays, and nothing moved.
      await dragRootPage(tester, _byKey('artist-roster'), 300);
      await tester.pump();
      expect(_dockArea(tester), _rosterBottom(tester));
      expect(tester.getRect(_byKey('artist-roster')), roster);
      expect(tester.getRect(find.byType(SonusDockSurface).first), dock);

      // Another destination: back to the page background.
      await goToRootDestination(tester, AppDestination.tracks);
      await tester.pump();
      expect(_dockArea(tester), _pageBackground(tester));
    });
  }
}

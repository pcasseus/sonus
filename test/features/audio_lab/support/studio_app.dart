// App Update 1.7 Audio Lab: a themed app around one page, with a text
// scale, for the S2-S4 widget tests.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';

Finder byKey(String value) => find.byKey(ValueKey<String>(value));

Widget studioApp(
  Widget home, {
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
}) => MaterialApp(
  theme: SonusThemeFactory.build(spec),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: home,
);

/// Sets the test surface to [size] for the rest of the test.
Future<void> useSurface(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// Scrolls [list]'s scrollable until [target] is visible.
Future<void> scrollTo(WidgetTester tester, Finder target, String list) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find
        .descendant(of: byKey(list), matching: find.byType(Scrollable))
        .first,
  );
  await tester.pumpAndSettle();
}

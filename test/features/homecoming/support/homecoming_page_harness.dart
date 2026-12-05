// Pumps Homecoming sections and the page with the real Sonus theme and the
// real fonts (Roboto, Fraunces), at a phone size and text scale.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';

import '../../../support/device_layout.dart' show withRealRoboto;

ThemeData homecomingTheme({
  SonusThemeId themeId = SonusThemeId.defaultTheme,
  bool reduceMotion = false,
  bool highContrast = false,
}) => withRealRoboto(
  SonusThemeFactory.build(
    SonusAppearanceSpec(
      themeId: themeId,
      reduceMotion: reduceMotion,
      highContrast: highContrast,
    ),
  ),
);

void setPhone(
  WidgetTester tester, {
  Size size = const Size(393, 852),
  double ratio = 2,
}) {
  tester.view.physicalSize = size * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
}

/// [child] in a scrolling page, as Home lays sections out.
Future<void> pumpSection(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(393, 852),
  double textScale = 1,
  ThemeData? theme,
  bool accessibleNavigation = false,
}) async {
  setPhone(tester, size: size);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? homecomingTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            accessibleNavigation: accessibleNavigation,
          ),
          child: Scaffold(
            body: ListView(
              padding: const EdgeInsets.symmetric(vertical: 24),
              children: [child],
            ),
          ),
        ),
      ),
    ),
  );
}

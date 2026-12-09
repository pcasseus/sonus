// A theme drawn in real faces for device-faithful renders and layout
// checks: the bundled role fonts where the theme names them, the real
// Roboto (the device's system face) everywhere else.
import 'package:flutter/material.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';

import 'device_layout.dart';

/// [spec]'s theme with every style that names no loaded family drawn in
/// the real Roboto (the device's system face); role fonts are kept. Call
/// loadRealRoboto and loadBundledSonusFonts from setUpAll first.
ThemeData deviceFaithfulTheme(SonusAppearanceSpec spec) {
  final base = SonusThemeFactory.build(spec);
  TextStyle? real(TextStyle? style) {
    if (style == null) return null;
    final family = style.fontFamily;
    if (family == null || family == 'Roboto' || family == 'serif') {
      return style.copyWith(fontFamily: realRobotoFamily);
    }
    return style;
  }

  TextTheme apply(TextTheme t) => TextTheme(
    displayLarge: real(t.displayLarge),
    displayMedium: real(t.displayMedium),
    displaySmall: real(t.displaySmall),
    headlineLarge: real(t.headlineLarge),
    headlineMedium: real(t.headlineMedium),
    headlineSmall: real(t.headlineSmall),
    titleLarge: real(t.titleLarge),
    titleMedium: real(t.titleMedium),
    titleSmall: real(t.titleSmall),
    bodyLarge: real(t.bodyLarge),
    bodyMedium: real(t.bodyMedium),
    bodySmall: real(t.bodySmall),
    labelLarge: real(t.labelLarge),
    labelMedium: real(t.labelMedium),
    labelSmall: real(t.labelSmall),
  );

  return base.copyWith(
    textTheme: apply(base.textTheme),
    primaryTextTheme: apply(base.primaryTextTheme),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: real(base.appBarTheme.titleTextStyle),
    ),
  );
}

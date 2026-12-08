// Shared by the Expression labs (B5 profiles, B6 player and Studios).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';

import '../../support/device_layout.dart';
import '../../visual_baselines/support/generated_artwork.dart';

/// Generated covers the shared lab set lacks: other shapes and kinds
/// (App Update 1.5 Expression, spec 11.1 and 12). Generated only: the
/// repository is public.
class LabShapedArtwork {
  LabShapedArtwork._(this.tall, this.white, this.typographic, this.wide);

  static LabShapedArtwork? _instance;

  static LabShapedArtwork ensure() {
    final existing = _instance;
    if (existing != null) return existing;
    final dir = Directory.systemTemp.createTempSync('sonus_lab_shaped_art');
    String write(
      String name,
      int w,
      int h,
      (int, int, int) Function(double, double) at,
    ) {
      final rgb = Uint8List(w * h * 3);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final (r, g, b) = at(x / (w - 1), y / (h - 1));
          final i = (y * w + x) * 3;
          rgb[i] = r;
          rgb[i + 1] = g;
          rgb[i + 2] = b;
        }
      }
      final file = File('${dir.path}${Platform.pathSeparator}$name.png')
        ..writeAsBytesSync(encodePngRgb(w, h, rgb), flush: true);
      return file.path;
    }

    int c(double v) => (v.clamp(0.0, 1.0) * 255).round();
    return _instance = LabShapedArtwork._(
      // A portrait-shaped promotional image: a figure on a dusk gradient.
      write('tall', 240, 360, (x, y) {
        final d = math.sqrt(
          math.pow(x - 0.5, 2) + math.pow((y - 0.42) * 0.8, 2),
        );
        final figure = d < 0.2 ? 1.0 : 0.0;
        return (
          c(0.12 + 0.7 * y * (1 - figure) + 0.85 * figure),
          c(0.08 + 0.25 * y * (1 - figure) + 0.62 * figure),
          c(0.30 + 0.2 * (1 - y) * (1 - figure) + 0.5 * figure),
        );
      }),
      // A minimalist, almost white cover with one small mark.
      write('white', 300, 300, (x, y) {
        final mark = (x - 0.5).abs() < 0.06 && (y - 0.62).abs() < 0.06;
        return mark
            ? (24, 24, 28)
            : (c(0.97 - 0.03 * y), c(0.96 - 0.03 * y), c(0.94));
      }),
      // A dark cover with its title set in the artwork.
      write('typographic', 300, 300, (x, y) {
        final band = y > 0.12 && y < 0.3 && x > 0.1 && x < 0.9;
        final letters = band && ((x * 14).floor().isEven || y > 0.24);
        return letters
            ? (238, 214, 120)
            : (c(0.06 + 0.1 * y), c(0.05), c(0.08 + 0.05 * x));
      }),
      // A wide, cinematic banner-shaped image.
      write('wide', 480, 270, (x, y) {
        final sun =
            math.sqrt(math.pow(x - 0.7, 2) + math.pow(y - 0.45, 2)) < 0.14;
        return sun
            ? (250, 220, 160)
            : (c(0.1 + 0.5 * (1 - y)), c(0.25 * (1 - y)), c(0.3 + 0.3 * y));
      }),
    );
  }

  final String tall;
  final String white;
  final String typographic;
  final String wide;
}

/// The theme with the bundled Expression faces; only roles left on the
/// platform face (Roboto, square in the test runner) take real Roboto.
ThemeData labExpressionTheme(SonusAppearanceSpec spec) {
  final base = SonusThemeFactory.build(spec);
  TextStyle? fix(TextStyle? s) =>
      s == null || (s.fontFamily != null && s.fontFamily != 'Roboto')
      ? s
      : s.copyWith(fontFamily: realRobotoFamily);
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: fix(t.displayLarge),
      displayMedium: fix(t.displayMedium),
      displaySmall: fix(t.displaySmall),
      headlineLarge: fix(t.headlineLarge),
      headlineMedium: fix(t.headlineMedium),
      headlineSmall: fix(t.headlineSmall),
      titleLarge: fix(t.titleLarge),
      titleMedium: fix(t.titleMedium),
      titleSmall: fix(t.titleSmall),
      bodyLarge: fix(t.bodyLarge),
      bodyMedium: fix(t.bodyMedium),
      bodySmall: fix(t.bodySmall),
      labelLarge: fix(t.labelLarge),
      labelMedium: fix(t.labelMedium),
      labelSmall: fix(t.labelSmall),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: fix(base.appBarTheme.titleTextStyle),
    ),
  );
}

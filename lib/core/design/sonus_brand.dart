import 'package:flutter/material.dart';

import 'sonus_contrast.dart';

/// The permanent Sonus brand (App Update 1.5 Expression, decisions BR-01 to
/// BR-04). Unlike themes, these values never change with the user's theme:
/// the Waveform S logo and the editorial category inks look the same
/// everywhere.
abstract final class SonusBrand {
  /// The Waveform S logo's two strokes. The same colours the logo has
  /// always used; kept here so the logo no longer depends on any theme
  /// (the historical themes are being modernized).
  static const Color markPrimary = Color(0xFF398BFF);
  static const Color markSecondary = Color(0xFFFF4F91);

  /// Sonus Signal, the core identity (palette Direction A, BR-01).
  static const Color signalBackground = Color(0xFF111318);
  static const Color signalSurface = Color(0xFF1A1D24);
  static const Color signalRaised = Color(0xFF242833);
  static const Color signalNeutral = Color(0xFF4A505C);
  static const Color signalText = Color(0xFFF2EFE8);
  static const Color signalSecondaryText = Color(0xFFA9AFBC);
  static const Color signalDivider = Color(0xFF2C313C);
  static const Color signalBlue = Color(0xFF4D8DFF);
  static const Color signalRose = Color(0xFFFF5C98);
  static const Color signalTertiary = Color(0xFF9DBEFF);

  /// The ink for labels on Signal blue fills: white fails AA on the logo
  /// blue, so filled controls use a dark label (BR-04).
  static const Color onSignalBlue = Color(0xFF07101F);
}

/// The fixed editorial category inks (BR-02). Themes never recolour them.
///
/// Locked design values; App Update 1.5 B2 defines them but applies them
/// nowhere yet (decision B2-D2: the Homecoming covers move to them in a
/// later named visual checkpoint).
abstract final class SonusEditorialInks {
  static const Color artist = Color(0xFFE8333C);
  static const Color song = Color(0xFF3D7BFF);
  static const Color album = Color(0xFFE9B949);

  /// The dark field behind cover text and around artwork.
  static const Color coverInk = Color(0xFF0B0B0F);

  static const Color _white = Color(0xFFFFFFFF);

  /// WCAG AA: 4.5:1 for normal text, 3:1 for large text (24sp regular or
  /// 18.5sp bold and above).
  static double minimumRatio({bool large = false}) => large ? 3 : 4.5;

  /// A contrast-safe foreground for text drawn on [ink]: white when it
  /// passes, otherwise the cover ink (which, for these inks, always does).
  static Color onInk(Color ink, {bool large = false}) {
    return SonusContrast.ratio(_white, ink) >= minimumRatio(large: large)
        ? _white
        : coverInk;
  }
}

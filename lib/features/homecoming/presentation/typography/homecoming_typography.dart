import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'fraunces_coverage.dart';

/// Magazine cover display type (user decision 2026-12-04): Fraunces for the
/// SONUS masthead and the cover names, consistently across the Artist, Song
/// and Album templates. Small factual labels and controls use the app's
/// existing font.
abstract final class HomecomingType {
  /// The bundled family (`pubspec.yaml`).
  static const String fraunces = 'Fraunces';

  /// The SONUS masthead: weight 900 at optical size 144, as reviewed.
  static const List<ui.FontVariation> mastheadAxes = [
    ui.FontVariation('wght', 900),
    ui.FontVariation('opsz', 144),
    ui.FontVariation('SOFT', 0),
    ui.FontVariation('WONK', 0),
  ];

  /// Cover names: weight 800 italic at optical size 72, as reviewed.
  static const List<ui.FontVariation> nameAxes = [
    ui.FontVariation('wght', 800),
    ui.FontVariation('opsz', 72),
    ui.FontVariation('SOFT', 0),
    ui.FontVariation('WONK', 0),
  ];

  static const TextStyle masthead = TextStyle(
    fontFamily: fraunces,
    fontWeight: FontWeight.w900,
    fontVariations: mastheadAxes,
    height: 1,
    letterSpacing: -1,
  );

  /// The cover name in Fraunces. Use [nameStyleFor], which falls back to
  /// the app font when Fraunces lacks a character of the name.
  static const TextStyle _name = TextStyle(
    fontFamily: fraunces,
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w800,
    fontVariations: nameAxes,
    height: 1.02,
    letterSpacing: -0.5,
  );

  /// The same weight and slant in the app's existing font, for a whole name
  /// Fraunces can't fully draw. A name is never set in two fonts.
  static const TextStyle _fallbackName = TextStyle(
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w800,
    height: 1.08,
    letterSpacing: -0.3,
  );

  /// The display style for [text]: Fraunces when it has every character,
  /// otherwise the app font for the whole of it.
  static TextStyle nameStyleFor(String text) =>
      frauncesCovers(text) ? _name : _fallbackName;
}

/// Whether the bundled Fraunces files draw every character of [text].
bool frauncesCovers(String text) {
  for (final rune in text.runes) {
    if (!_covered(rune)) return false;
  }
  return true;
}

bool _covered(int codePoint) {
  const ranges = frauncesCodePointRanges;
  var low = 0;
  var high = ranges.length ~/ 2 - 1;
  while (low <= high) {
    final mid = (low + high) >> 1;
    final start = ranges[mid * 2];
    final end = ranges[mid * 2 + 1];
    if (codePoint < start) {
      high = mid - 1;
    } else if (codePoint > end) {
      low = mid + 1;
    } else {
      return true;
    }
  }
  return false;
}

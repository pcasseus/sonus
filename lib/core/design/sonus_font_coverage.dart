import 'package:flutter/foundation.dart';

part 'sonus_font_coverage_data.dart';

/// Which characters the bundled families can draw, read from their own
/// files (generated; see tool/font_coverage). Used where a name must be set
/// entirely in one face or not at all, never glyph by glyph.
abstract final class SonusFontCoverage {
  /// The bundled families the table holds.
  static Iterable<String> get families => _coverage.keys;

  /// The ranges held for [family], for the test that checks them against
  /// the font files.
  @visibleForTesting
  static List<int>? rangesOf(String family) => _coverage[family];

  /// Whether bundled [family] draws every character of [text]. False for a
  /// family the table does not hold (catalog-only, imported or unknown),
  /// so a name is never set in a face that might not draw it.
  static bool covers(String family, String text) {
    final ranges = _coverage[family];
    if (ranges == null) return false;
    for (final rune in text.runes) {
      if (!_inRanges(ranges, rune)) return false;
    }
    return true;
  }

  /// The characters of [text] that bundled [family] cannot draw, each once,
  /// in order of appearance (all of them for a family the table lacks).
  static List<String> missing(String family, String text) {
    final ranges = _coverage[family];
    final seen = <int>{};
    return [
      for (final rune in text.runes)
        if ((ranges == null || !_inRanges(ranges, rune)) && seen.add(rune))
          String.fromCharCode(rune),
    ];
  }

  static bool _inRanges(List<int> ranges, int codePoint) {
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
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_font_catalog.dart';
import 'package:sonus_next/core/design/sonus_font_coverage.dart';

import '../../../tool/font_coverage/generate_font_coverage.dart' as generator;
import '../../../tool/font_coverage/sfnt_cmap.dart';

void main() {
  final files = pubspecFontFiles(File('pubspec.yaml').readAsStringSync());

  test('the table holds exactly the bundled catalog families', () {
    expect(
      SonusFontCoverage.families.toSet(),
      SonusFontCatalog.bundledFamilies,
    );
    expect(files.keys.toSet(), SonusFontCatalog.bundledFamilies);
  });

  test('the table matches the bundled font files', () {
    for (final family in files.keys) {
      expect(
        SonusFontCoverage.rangesOf(family),
        codePointRanges(generator.familyCodePoints(files[family]!)),
        reason:
            '$family changed: run dart run '
            'tool/font_coverage/generate_font_coverage.dart',
      );
    }
  });

  test('covers whole names, never part of one', () {
    expect(SonusFontCoverage.covers('Playfair Display', 'Madison Beer'), true);
    // Playfair Display has Cyrillic; Bebas Neue does not.
    expect(SonusFontCoverage.covers('Playfair Display', 'Земфира'), true);
    expect(SonusFontCoverage.covers('Bebas Neue', 'Земфира'), false);
    expect(SonusFontCoverage.missing('Bebas Neue', 'Ок ok'), ['О', 'к']);
    // No bundled face draws Japanese.
    for (final family in SonusFontCoverage.families) {
      expect(SonusFontCoverage.covers(family, '宇多田ヒカル'), false);
    }
    expect(SonusFontCoverage.covers('Not a family', 'A'), false);
  });
}

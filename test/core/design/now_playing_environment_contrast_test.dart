import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_now_playing_view.dart';

// EXPR-1.5-ACCEPTANCE item 12 (Now Playing V2): where text sits over the
// artwork extension, its opacity is limited so the title, artist and times
// keep 4.5:1 whatever the cover.
void main() {
  double worstContrast(
    List<Color> texts,
    Color ground,
    Iterable<Color> shown,
    double opacity,
  ) {
    var worst = double.infinity;
    for (final colour in shown) {
      final blend = Color.lerp(ground, colour, opacity)!;
      for (final text in texts) {
        worst = math.min(worst, SonusContrast.ratio(text, blend));
      }
    }
    return worst;
  }

  /// Random cover colours as the extension shows them, and blends of
  /// pairs of them (the blur mixes neighbouring colours).
  List<Color> sampleCovers(int seed) {
    final random = math.Random(seed);
    Color any() => Color.from(
      alpha: 1,
      red: random.nextDouble(),
      green: random.nextDouble(),
      blue: random.nextDouble(),
    );
    final mapped = [
      for (var i = 0; i < 600; i++)
        NowPlayingEnvironmentContrast.mappedColour(any()),
      // Pure and near-pure colours, the hardest cases.
      for (final r in const [0.0, 1.0])
        for (final g in const [0.0, 1.0])
          for (final b in const [0.0, 1.0])
            NowPlayingEnvironmentContrast.mappedColour(
              Color.from(alpha: 1, red: r, green: g, blue: b),
            ),
    ];
    return [
      ...mapped,
      for (var i = 0; i < 600; i++)
        Color.lerp(
          mapped[random.nextInt(mapped.length)],
          mapped[random.nextInt(mapped.length)],
          random.nextDouble(),
        )!,
    ];
  }

  for (final id in SonusThemeId.values) {
    test('${id.label}: text keeps 4.5:1 over any cover at the safe opacity, '
        'and the limit is tight', () {
      final colors = SonusThemeFactory.build(
        SonusAppearanceSpec(themeId: id),
      ).extension<SonusColors>()!;
      final texts = [colors.textPrimary, colors.textSecondary];
      final grounds = [colors.background, colors.surface];

      final opacity = NowPlayingEnvironmentContrast.safeOpacity(
        texts: texts,
        grounds: grounds,
      );
      expect(opacity, inInclusiveRange(0.0, 1.0));

      final covers = sampleCovers(id.index);
      for (final ground in grounds) {
        // The bare ground is the theme's own promise; skip themes that
        // do not keep it (the opacity is then zero).
        if (worstContrast(texts, ground, [ground], 0) < 4.5) {
          expect(opacity, 0);
          continue;
        }
        expect(
          worstContrast(texts, ground, covers, opacity),
          greaterThanOrEqualTo(4.5),
          reason: 'ground $ground at opacity $opacity',
        );
      }

      if (opacity > 0 && opacity < 1) {
        // A little more opacity would let some cover fall short.
        final over = math.min(1.0, opacity + 0.02);
        final worst = [
          for (final ground in grounds)
            worstContrast(
              texts,
              ground,
              NowPlayingEnvironmentContrast.extremes,
              over,
            ),
        ].reduce(math.min);
        expect(worst, lessThan(4.5));
      }
    });
  }

  test('no ground, no extension: a ground that already falls short gives '
      'zero', () {
    expect(
      NowPlayingEnvironmentContrast.safeOpacity(
        texts: const [Color(0xFF777777)],
        grounds: const [Color(0xFF666666)],
      ),
      0,
    );
  });
}

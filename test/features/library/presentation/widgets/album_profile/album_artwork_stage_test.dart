// Album Profile V2 (App Update 1.5 Expression, acceptance item 11): the
// cover's geometry, the adaptive scrim and the cover's measured light.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/features/library/presentation/widgets/album_profile/album_artwork_stage.dart';

void main() {
  group('AlbumCoverLayout', () {
    AlbumCoverLayout layout(
      double? aspect, {
      bool immersive = true,
      bool wide = false,
      double width = 384,
      double height = 832,
    }) => AlbumCoverLayout.resolve(
      width: width,
      height: height,
      toolbarBottom: 96,
      aspect: aspect,
      immersive: immersive,
      wide: wide,
      gutter: 20,
    );

    test('every composition keeps the artwork\'s own aspect, never more '
        'than the page holds', () {
      for (final aspect in <double>[
        0.3,
        0.5,
        2 / 3,
        0.89,
        0.9,
        1,
        1.2,
        16 / 9,
        3,
      ]) {
        for (final immersive in [true, false]) {
          for (final wide in [true, false]) {
            final result = layout(
              aspect,
              immersive: immersive,
              wide: wide,
              width: wide ? 800 : 384,
              height: wide ? 400 : 832,
            );
            final rect = result.rect;
            final reason = 'aspect $aspect immersive $immersive wide $wide';
            expect(
              rect.width / rect.height,
              closeTo(aspect, 1e-9),
              reason: reason,
            );
            expect(rect.left, greaterThanOrEqualTo(0), reason: reason);
            expect(
              rect.right,
              lessThanOrEqualTo(wide ? 800 : 384),
              reason: reason,
            );
          }
        }
      }
    });

    // Closure: square art starts at the very top of the screen, as in the
    // owner's references (status bar and glass controls over it); wider
    // art keeps its place just under the toolbar.
    test('portrait and square art start at the top of the screen; '
        'landscape runs edge to edge under the controls', () {
      final poster = layout(2 / 3);
      expect(poster.composition, AlbumCoverComposition.poster);
      expect(poster.rect.top, 0);
      expect(poster.rect.width, 384);

      for (final aspect in [1.0, AlbumCoverLayout.squareUpTo]) {
        final square = layout(aspect);
        expect(square.composition, AlbumCoverComposition.edgeToEdge);
        expect(square.rect.top, 0);
        expect(square.rect.width, 384);
      }

      final landscape = layout(16 / 9);
      expect(landscape.composition, AlbumCoverComposition.edgeToEdge);
      expect(landscape.rect.top, 96 - AlbumCoverLayout.toolbarTuck);
      expect(landscape.rect.width, 384);
    });

    test('a very tall poster is narrowed and centred within its share', () {
      final result = layout(0.3);
      expect(result.rect.height, closeTo(832 * 0.7, 1e-9));
      expect(result.rect.center.dx, closeTo(192, 1e-9));
    });

    test('no artwork, the flat appearances and wide screens are framed '
        'under the toolbar', () {
      expect(layout(null).composition, AlbumCoverComposition.framed);
      expect(layout(null).rect.width, 384 - 40);
      expect(
        layout(2 / 3, immersive: false).composition,
        AlbumCoverComposition.framed,
      );
      expect(layout(2 / 3, immersive: false).rect.top, greaterThan(96));
      final wide = layout(1, wide: true, width: 800, height: 400);
      expect(wide.composition, AlbumCoverComposition.framed);
      expect(wide.rect.left, 20);
    });
  });

  group('albumScrimAlpha', () {
    // A dark theme's text over its artwork-tinted ground.
    const ground = Color(0xFF3A1A22);
    const primary = Color(0xFFF2EEE8);
    const secondary = Color(0xFFCFC6C8);

    double worstRatio(double alpha, List<Color> artwork, AlbumToneMap tone) {
      var worst = double.infinity;
      for (final colour in artwork) {
        final mixed = Color.alphaBlend(
          ground.withValues(alpha: alpha),
          tone.apply(colour),
        );
        for (final text in [primary, secondary]) {
          final ratio = SonusContrast.ratio(text, mixed);
          if (ratio < worst) worst = ratio;
        }
      }
      return worst;
    }

    test('text keeps 4.5:1 over any artwork the tone map can give', () {
      final alpha = albumScrimAlpha(
        ground: ground,
        texts: const [primary, secondary],
        tone: AlbumToneMap.dark,
      );
      const levels = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0];
      final everything = [
        for (final r in levels)
          for (final g in levels)
            for (final b in levels)
              Color.from(alpha: 1, red: r, green: g, blue: b),
      ];
      expect(
        worstRatio(alpha, everything, AlbumToneMap.dark),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('adapts to the cover: a dark cover needs less scrim than a '
        'near-white one, and each keeps 4.5:1', () {
      const dark = [Color(0xFF0A0A0C), Color(0xFF5C0D0F)];
      const bright = [Color(0xFFF8F6F0), Color(0xFFFFEE9E)];
      final forDark = albumScrimAlpha(
        ground: ground,
        texts: const [primary, secondary],
        tone: AlbumToneMap.dark,
        artwork: dark,
      );
      final forBright = albumScrimAlpha(
        ground: ground,
        texts: const [primary, secondary],
        tone: AlbumToneMap.dark,
        artwork: bright,
      );
      expect(forDark, lessThan(forBright));
      expect(forDark, lessThan(0.3));
      expect(
        worstRatio(forDark, dark, AlbumToneMap.dark),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        worstRatio(forBright, bright, AlbumToneMap.dark),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('never asks for more than a solid ground gives', () {
      // Text the theme itself sets at under 4.5:1 on its ground.
      final alpha = albumScrimAlpha(
        ground: const Color(0xFF777777),
        texts: const [Color(0xFF999999)],
        tone: AlbumToneMap.identity,
      );
      expect(alpha, 1);
    });
  });

  group('AlbumArtworkLight', () {
    test('finds the brightest and darkest blocks, and the top\'s', () {
      const width = 24, height = 24;
      final pixels = Uint8List(width * height * 4);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          // A white top third over black.
          final v = y < 8 ? 255 : 0;
          pixels
            ..[i] = v
            ..[i + 1] = v
            ..[i + 2] = v
            ..[i + 3] = 255;
        }
      }
      final light = AlbumArtworkLight.fromRgba(pixels, width, height);
      expect(light.extremes.first, const Color(0xFF000000));
      expect(light.extremes.last, const Color(0xFFFFFFFF));
      expect(
        light.topExtremes.every((c) => c == const Color(0xFFFFFFFF)),
        isTrue,
      );
    });
  });
}

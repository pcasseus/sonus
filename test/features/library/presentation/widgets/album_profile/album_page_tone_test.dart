// Album Profile V2 closure (EXPR-1.5-ACCEPTANCE-CLOSURE): the page colour
// read from the cover's lower edge, its toning for the text, and where the
// cover dissolves into it.
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_profile_colors.dart';
import 'package:sonus_next/features/library/presentation/widgets/album_profile/album_artwork_stage.dart';
import 'package:sonus_next/features/library/presentation/widgets/album_profile/album_page_tone.dart';

/// RGBA pixels of a [width] x [height] image painted by [at] (x, y in px).
Uint8List _pixels(int width, int height, Color Function(int x, int y) at) {
  final out = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final c = at(x, y);
      final i = (y * width + x) * 4;
      out[i] = (c.r * 255).round();
      out[i + 1] = (c.g * 255).round();
      out[i + 2] = (c.b * 255).round();
      out[i + 3] = 255;
    }
  }
  return out;
}

double _distance(Color a, Color b) {
  final dr = (a.r - b.r) * 255, dg = (a.g - b.g) * 255, db = (a.b - b.b) * 255;
  return (dr * dr + dg * dg + db * db) / 3;
}

void main() {
  const lightText = Color(0xFFF4F1EC);
  const darkText = Color(0xFF17181B);

  group('AlbumArtworkSample', () {
    test('the lower edge is the colour most of it has, not a vivid speck '
        'or the rest of the cover', () {
      const sky = Color(0xFF7FB2DC);
      const brown = Color(0xFF4A3828);
      const red = Color(0xFFE81010);
      final pixels = _pixels(50, 100, (x, y) {
        if (y < 82) return sky;
        // A small vivid patch within the lower edge.
        if (x < 4 && y < 88) return red;
        // Noise around the brown.
        return Color.fromARGB(255, 0x4A + (x % 3), 0x38 - (y % 2), 0x28);
      });
      final sample = AlbumArtworkSample.fromRgba(pixels, 50, 100);
      expect(_distance(sample.lowerEdge, brown), lessThan(9));
    });

    test('the accent is a colour with character from the lower half, '
        'covering a real part of it', () {
      const gold = Color(0xFFF2A81A);
      final pixels = _pixels(60, 60, (x, y) {
        if (y < 30) return const Color(0xFF2050F0); // vivid, but on top
        if (y > 44 && y < 50 && x > 10 && x < 50) return gold;
        return const Color(0xFF2A221B);
      });
      final sample = AlbumArtworkSample.fromRgba(pixels, 60, 60);
      expect(sample.accent, isNotNull);
      expect(_distance(sample.accent!, gold), lessThan(16));
    });

    test('a colourless lower half (stone, skin, greys) has no accent', () {
      final pixels = _pixels(60, 60, (x, y) {
        if (y > 40 && x > 20 && x < 40) return const Color(0xFFDBA885);
        return y.isEven ? const Color(0xFF8E8A87) : const Color(0xFF6C6866);
      });
      expect(AlbumArtworkSample.fromRgba(pixels, 60, 60).accent, isNull);
    });
  });

  group('AlbumPageTone', () {
    const edges = [
      Color(0xFFFFFFFF),
      Color(0xFFF5F1E8),
      Color(0xFF8E8A87),
      Color(0xFFF2D21A),
      Color(0xFFC0201A),
      Color(0xFF1A3AC0),
      Color(0xFF3A2C20),
      Color(0xFF000000),
    ];
    const accents = <Color?>[
      null,
      Color(0xFFF2A81A),
      Color(0xFF2050F0),
      Color(0xFF30C060),
    ];

    for (final text in [lightText, darkText]) {
      test('every text colour keeps 4.5:1 on the page '
          '(${text == lightText ? 'dark' : 'light'} theme)', () {
        for (final edge in edges) {
          for (final accent in accents) {
            final tone = AlbumPageTone.resolve(
              sample: AlbumArtworkSample(lowerEdge: edge, accent: accent),
              textPrimary: text,
            );
            final reason = '$edge / $accent';
            double on(Color a, Color b) => SonusContrast.ratio(a, b);
            expect(on(tone.textPrimary, tone.page), greaterThan(4.5));
            expect(
              on(tone.textSecondary, tone.page),
              greaterThan(4.5),
              reason: reason,
            );
            expect(
              on(tone.accent, tone.page),
              greaterThan(4.5),
              reason: reason,
            );
            expect(on(tone.textPrimary, tone.glass), greaterThan(4.5));
            if (tone.accentFill) {
              expect(
                on(tone.onAccent, tone.accent),
                greaterThan(4.5),
                reason: reason,
              );
            }
            expect(tone.accentFill, accent != null);
          }
        }
      });
    }

    test('a lower edge the text already reads on is kept as it is', () {
      const brown = Color(0xFF3A2C20);
      final tone = AlbumPageTone.resolve(
        sample: const AlbumArtworkSample(lowerEdge: brown),
        textPrimary: lightText,
      );
      expect(tone.page, brown);
    });

    test('a bright lower edge becomes a mid tone of its own hue, not black '
        'or a generic grey', () {
      const sand = Color(0xFFE6C9A0);
      final tone = AlbumPageTone.resolve(
        sample: const AlbumArtworkSample(lowerEdge: sand),
        textPrimary: lightText,
      );
      final hsl = HSLColor.fromColor(tone.page);
      expect(hsl.hue, closeTo(HSLColor.fromColor(sand).hue, 6));
      expect(hsl.saturation, greaterThan(0.2));
      expect(tone.page.computeLuminance(), greaterThan(0.05));
    });

    test('a near-white lower edge becomes a near-neutral mid tone: no '
        'colour is invented', () {
      final tone = AlbumPageTone.resolve(
        sample: const AlbumArtworkSample(lowerEdge: Color(0xFFF8F6F0)),
        textPrimary: lightText,
      );
      final page = tone.page;
      final spread =
          [page.r, page.g, page.b].reduce((a, b) => a > b ? a : b) -
          [page.r, page.g, page.b].reduce((a, b) => a < b ? a : b);
      expect(spread, lessThan(0.04));
      expect(page.computeLuminance(), greaterThan(0.05));
    });

    test('applied to the profile, the whole page takes it', () {
      final tone = AlbumPageTone.resolve(
        sample: const AlbumArtworkSample(
          lowerEdge: Color(0xFF3A2C20),
          accent: Color(0xFFF2A81A),
        ),
        textPrimary: lightText,
      );
      const base = SonusProfileColors(
        background: Color(0xFF101010),
        backgroundDeep: Color(0xFF101010),
        surface: Color(0xFF202020),
        edge: Color(0xFF404040),
        glow: Color(0x00000000),
        light: Color(0x00000000),
        accent: Color(0xFF3D7BFF),
        onAccent: Color(0xFFFFFFFF),
        textPrimary: lightText,
        textSecondary: Color(0xFFB0B0B0),
        strength: 0,
      );
      final profile = tone.applyTo(base);
      expect(profile.background, tone.page);
      expect(profile.accent, tone.accent);
      expect(profile.onAccent, tone.onAccent);
      expect(profile.textSecondary, tone.textSecondary);
      expect(profile.isTinted, isTrue);
    });
  });

  group('AlbumHeroFade', () {
    const layout = AlbumCoverLayout(
      rect: Rect.fromLTWH(0, 0, 412, 412),
      composition: AlbumCoverComposition.edgeToEdge,
      aspect: 1,
      toolbarBottom: 96,
    );

    test('the page colour under the title is at least what the text '
        'needs, and rises without steps', () {
      for (var step = 0; step <= 20; step++) {
        final c = step / 20;
        final fade = AlbumHeroFade.resolve(layout, c);
        expect(
          fade.coverageAt(fade.textTop),
          greaterThanOrEqualTo(c - 1e-9),
          reason: '$c',
        );
        expect(fade.fadeStart, lessThan(layout.rect.bottom));
        var last = 0.0;
        for (var y = fade.fadeStart - 10; y < fade.fadeEnd + 10; y += 2) {
          final now = fade.coverageAt(y);
          expect(now, greaterThanOrEqualTo(last));
          last = now;
        }
        expect(fade.coverageAt(fade.fadeEnd), 1);
      }
    });

    test('a dark lower edge keeps the title in the dissolve; a bright one '
        'moves it below the cover', () {
      expect(
        AlbumHeroFade.resolve(layout, 0).textTop,
        lessThan(layout.rect.bottom),
      );
      expect(
        AlbumHeroFade.resolve(layout, 1).textTop,
        greaterThan(layout.rect.bottom),
      );
    });

    test('the measured lower edge is part of the cover\'s light', () {
      final pixels = _pixels(120, 120, (x, y) {
        return y > 100 ? const Color(0xFFFFFFFF) : const Color(0xFF101010);
      });
      final light = AlbumArtworkLight.fromRgba(pixels, 120, 120);
      expect(
        light.bottomExtremes.every((c) => c.computeLuminance() > 0.5),
        isTrue,
      );
      expect(light.sample, isNotNull);
      expect(light.sample!.lowerEdge, const Color(0xFFFFFFFF));
    });
  });
}

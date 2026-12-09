// Album Profile V2 closure (EXPR-1.5-ACCEPTANCE-CLOSURE): the page colour
// read from the cover's lower edge, its toning for the text, and where the
// cover dissolves into it.
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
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

    test('a lower edge too dim for a light page becomes a mid tone of its '
        'own hue, not black or a generic grey', () {
      const sand = Color(0xFFB89A70);
      final tone = AlbumPageTone.resolve(
        sample: const AlbumArtworkSample(lowerEdge: sand),
        textPrimary: lightText,
      );
      expect(tone.lightPage, isFalse);
      final hsl = HSLColor.fromColor(tone.page);
      expect(hsl.hue, closeTo(HSLColor.fromColor(sand).hue, 6));
      expect(hsl.saturation, greaterThan(0.2));
      expect(tone.page.computeLuminance(), greaterThan(0.05));
    });

    for (final text in [lightText, darkText]) {
      test('a near-white lower edge stays a near-neutral light page: no '
          'colour is invented (${text == lightText ? 'dark' : 'light'} '
          'theme)', () {
        final tone = AlbumPageTone.resolve(
          sample: const AlbumArtworkSample(lowerEdge: Color(0xFFF8F6F0)),
          textPrimary: text,
        );
        final page = tone.page;
        final spread =
            [page.r, page.g, page.b].reduce((a, b) => a > b ? a : b) -
            [page.r, page.g, page.b].reduce((a, b) => a < b ? a : b);
        expect(spread, lessThan(0.04));
        expect(tone.lightPage, isTrue);
        expect(page.computeLuminance(), greaterThan(0.7));
      });
    }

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

  // EXPR-1.5-ACCEPTANCE-CLOSURE, owner decision 2: a very bright cover
  // keeps a light page of its own hue under dark ink, also in a dark
  // theme, wherever every text role keeps 4.5:1; otherwise the mid or dark
  // toned page. No universal grey.
  group('very bright covers keep a light page', () {
    const bright = <String, Color>{
      'near-white': Color(0xFFF8F6F0),
      'pale sand': Color(0xFFEBDCC0),
      'pale sky': Color(0xFFCFE2F2),
      'bright yellow': Color(0xFFF5D020),
    };
    const accents = <Color?>[
      null,
      Color(0xFF2050F0),
      Color(0xFFE03A20),
      Color(0xFFF2A81A),
    ];

    for (final MapEntry(key: name, value: edge) in bright.entries) {
      test('$name: a light page with dark ink, every role at 4.5:1', () {
        for (final accent in accents) {
          final tone = AlbumPageTone.resolve(
            sample: AlbumArtworkSample(lowerEdge: edge, accent: accent),
            textPrimary: lightText,
          );
          final reason = '$name / $accent';
          double on(Color a, Color b) => SonusContrast.ratio(a, b);
          expect(tone.lightPage, isTrue, reason: reason);
          expect(tone.page.computeLuminance(), greaterThan(0.45));
          expect(tone.textPrimary.computeLuminance(), lessThan(0.05));
          // Title, artist and track titles; metadata, durations and
          // numbers; the accent (Play, the playing song); controls on
          // glass; the label on a filled Play.
          expect(on(tone.textPrimary, tone.page), greaterThan(4.5));
          expect(on(tone.textSecondary, tone.page), greaterThan(4.5));
          expect(on(tone.accent, tone.page), greaterThan(4.5), reason: reason);
          expect(on(tone.textPrimary, tone.glass), greaterThan(4.5));
          expect(on(tone.textPrimary, tone.surface), greaterThan(4.5));
          if (tone.accentFill) {
            expect(
              on(tone.onAccent, tone.accent),
              greaterThan(4.5),
              reason: reason,
            );
          }
          // The secondary text stays quieter than the primary.
          expect(tone.textSecondary, isNot(tone.textPrimary));
        }
      });
    }

    test('each keeps its own hue: no universal grey', () {
      final pages = {
        for (final MapEntry(key: name, value: edge) in bright.entries)
          name: AlbumPageTone.resolve(
            sample: AlbumArtworkSample(lowerEdge: edge),
            textPrimary: lightText,
          ).page,
      };
      final names = pages.keys.toList();
      for (var i = 0; i < names.length; i++) {
        for (var j = i + 1; j < names.length; j++) {
          expect(
            _distance(pages[names[i]]!, pages[names[j]]!),
            greaterThan(20),
            reason: '${names[i]} vs ${names[j]}',
          );
        }
      }
      for (final name in ['pale sand', 'pale sky', 'bright yellow']) {
        final page = HSLColor.fromColor(pages[name]!);
        final edge = HSLColor.fromColor(bright[name]!);
        expect(page.hue, closeTo(edge.hue, 6), reason: name);
        expect(page.saturation, greaterThan(0.15), reason: name);
      }
      // The ink takes the page's hue, almost black.
      final sandInk = AlbumPageTone.resolve(
        sample: AlbumArtworkSample(lowerEdge: bright['pale sand']!),
        textPrimary: lightText,
      ).textPrimary;
      expect(
        HSLColor.fromColor(sandInk).hue,
        closeTo(HSLColor.fromColor(bright['pale sand']!).hue, 8),
      );
    });

    test('a bright yellow keeps its character, calmed (not neon)', () {
      final tone = AlbumPageTone.resolve(
        sample: AlbumArtworkSample(lowerEdge: bright['bright yellow']!),
        textPrimary: lightText,
      );
      final hsl = HSLColor.fromColor(tone.page);
      expect(hsl.saturation, lessThanOrEqualTo(0.61));
      expect(hsl.saturation, greaterThan(0.4));
    });

    test('a mid or dark edge keeps the toned page with light text', () {
      for (final edge in const [
        Color(0xFF8E8A87),
        Color(0xFFB89A70),
        Color(0xFF3A2C20),
        Color(0xFF1A3AC0),
      ]) {
        final tone = AlbumPageTone.resolve(
          sample: AlbumArtworkSample(lowerEdge: edge),
          textPrimary: lightText,
        );
        expect(tone.lightPage, isFalse, reason: '$edge');
        expect(tone.textPrimary, lightText);
      }
    });

    test('the light page begins at a clear brightness', () {
      // Just below the threshold: toned; just above: light.
      final below = AlbumPageTone.resolve(
        sample: const AlbumArtworkSample(lowerEdge: Color(0xFFA8A8A8)),
        textPrimary: lightText,
      );
      final above = AlbumPageTone.resolve(
        sample: const AlbumArtworkSample(lowerEdge: Color(0xFFBDBDBD)),
        textPrimary: lightText,
      );
      expect(
        const Color(0xFFA8A8A8).computeLuminance(),
        lessThan(AlbumPageTone.lightPageFrom),
      );
      expect(
        const Color(0xFFBDBDBD).computeLuminance(),
        greaterThan(AlbumPageTone.lightPageFrom),
      );
      expect(below.lightPage, isFalse);
      expect(above.lightPage, isTrue);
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

    // EXPR-1.5-REFINEMENT (2026-12-09): the organic transition.
    test('a dark lower edge dissolves exactly as before; a light one starts '
        'up to organicReach higher', () {
      for (final c in const [0.0, 0.1, 0.25]) {
        final fade = AlbumHeroFade.resolve(layout, c);
        expect(fade.organicStrength, 0, reason: '$c');
        expect(fade.dissolveTop, fade.fadeStart, reason: '$c');
      }
      final light = AlbumHeroFade.resolve(layout, 1);
      expect(light.organicStrength, 1);
      expect(light.dissolveTop, light.fadeStart - AlbumHeroFade.organicReach);
      var last = 0.0;
      for (var step = 0; step <= 20; step++) {
        final now = AlbumHeroFade.resolve(layout, step / 20).organicStrength;
        expect(now, greaterThanOrEqualTo(last));
        last = now;
      }
    });

    testWidgets('the dissolve rises without steps, and from the title down '
        'keeps the coverage the text needs', (tester) async {
      const ground = Color(0xFF862D2F);
      for (final c in const [0.0, 0.6, 1.0]) {
        final fade = AlbumHeroFade.resolve(layout, c);
        await tester.pumpWidget(AlbumCoverDissolve(fade: fade, ground: ground));
        final box = tester.widget<DecoratedBox>(find.byType(DecoratedBox));
        final gradient =
            (box.decoration as BoxDecoration).gradient! as LinearGradient;
        final top = fade.dissolveTop;
        final total = fade.fadeEnd - top + AlbumCoverDissolve.overrun;
        double alphaAt(double y) {
          final t = (y - top) / total;
          final stops = gradient.stops!;
          for (var i = 1; i < stops.length; i++) {
            if (t <= stops[i]) {
              final span = stops[i] - stops[i - 1];
              final f = span == 0 ? 1.0 : (t - stops[i - 1]) / span;
              return gradient.colors[i - 1].a +
                  (gradient.colors[i].a - gradient.colors[i - 1].a) * f;
            }
          }
          return gradient.colors.last.a;
        }

        expect(gradient.colors.first.a, 0, reason: '$c');
        var last = 0.0;
        for (var y = top; y <= fade.fadeEnd; y += 1) {
          final now = alphaAt(y);
          expect(now, greaterThanOrEqualTo(last - 1e-9), reason: '$c at $y');
          last = now;
        }
        for (var y = fade.textTop; y <= fade.fadeEnd; y += 4) {
          expect(
            alphaAt(y),
            closeTo(fade.coverageAt(y), 0.02),
            reason: '$c at $y',
          );
        }
        expect(alphaAt(fade.fadeEnd), closeTo(1, 1e-9), reason: '$c');
      }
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

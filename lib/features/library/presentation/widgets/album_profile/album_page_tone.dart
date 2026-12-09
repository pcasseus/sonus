// Album Profile V2 closure (EXPR-1.5-ACCEPTANCE-CLOSURE): the page's
// colour taken from the cover itself. The page continues the bottom of the
// artwork, so the colour is read from the cover's lower edge (what the
// artwork dissolves into), weighted by how much of that edge each colour
// covers, never the most saturated speck. It is then toned only as far as
// the text needs: the theme's text keeps 4.5:1 or better on it.
//
// Album-local on purpose: the shared artwork palette
// (sonus_artwork_palette.dart) is used by other screens and is not
// changed by this page.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_contrast.dart';
import '../../../../../core/design/sonus_profile_colors.dart';

/// What the cover's pixels say about the page around it: the colour of
/// its lower edge and, where there is one, the accent of its lower half.
@immutable
class AlbumArtworkSample {
  const AlbumArtworkSample({required this.lowerEdge, this.accent});

  /// Reads RGBA [pixels] of a [width] x [height] image.
  factory AlbumArtworkSample.fromRgba(Uint8List pixels, int width, int height) {
    if (width <= 0 || height <= 0 || pixels.length < width * height * 4) {
      return const AlbumArtworkSample(lowerEdge: Color(0xFF000000));
    }
    final edgeFrom = (height * (1 - lowerEdgeShare)).floor();
    final halfFrom = (height * (1 - accentShare)).floor();
    return AlbumArtworkSample(
      lowerEdge: _dominant(pixels, width, height, edgeFrom),
      accent: _accent(pixels, width, height, halfFrom),
    );
  }

  /// The share of the cover's height read as its lower edge.
  static const double lowerEdgeShare = 0.18;

  /// The share of the cover's height the accent is looked for in: the
  /// half next to the title and controls.
  static const double accentShare = 0.5;

  /// The colour most of the cover's lower edge has: the most populous
  /// region of colour (4 bits a channel), with its close neighbours,
  /// averaged.
  final Color lowerEdge;

  /// A colour of the lower half with character (saturated, neither near
  /// black nor near white) that covers a real part of it; null when the
  /// lower half is colourless.
  final Color? accent;

  static Color _dominant(Uint8List px, int w, int h, int fromRow) {
    final counts = Int32List(4096);
    final sums = Int32List(4096 * 3);
    for (var y = fromRow; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final r = px[i], g = px[i + 1], b = px[i + 2];
        final bucket = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4);
        counts[bucket]++;
        sums[bucket * 3] += r;
        sums[bucket * 3 + 1] += g;
        sums[bucket * 3 + 2] += b;
      }
    }
    // The bucket whose neighbourhood (one step in each channel) holds the
    // most pixels: a broad area of one colour, not noise.
    var best = 0, bestCount = -1;
    for (var bucket = 0; bucket < 4096; bucket++) {
      if (counts[bucket] == 0) continue;
      final total = _neighbourhood(counts, bucket, (n) => counts[n]);
      if (total > bestCount) {
        bestCount = total;
        best = bucket;
      }
    }
    var r = 0, g = 0, b = 0, n = 0;
    _neighbourhood(counts, best, (bucket) {
      r += sums[bucket * 3];
      g += sums[bucket * 3 + 1];
      b += sums[bucket * 3 + 2];
      n += counts[bucket];
      return 0;
    });
    if (n == 0) return const Color(0xFF000000);
    return Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
  }

  static int _neighbourhood(
    Int32List counts,
    int bucket,
    int Function(int bucket) visit,
  ) {
    final r = bucket >> 8, g = (bucket >> 4) & 15, b = bucket & 15;
    var total = 0;
    for (var dr = -1; dr <= 1; dr++) {
      for (var dg = -1; dg <= 1; dg++) {
        for (var db = -1; db <= 1; db++) {
          final nr = r + dr, ng = g + dg, nb = b + db;
          if (nr < 0 || ng < 0 || nb < 0 || nr > 15 || ng > 15 || nb > 15) {
            continue;
          }
          total += visit(nr << 8 | ng << 4 | nb);
        }
      }
    }
    return total;
  }

  static Color? _accent(Uint8List px, int w, int h, int fromRow) {
    final counts = Int32List(512);
    final sums = Int32List(512 * 3);
    var total = 0;
    for (var y = fromRow; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final r = px[i], g = px[i + 1], b = px[i + 2];
        final bucket = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5);
        counts[bucket]++;
        sums[bucket * 3] += r;
        sums[bucket * 3 + 1] += g;
        sums[bucket * 3 + 2] += b;
        total++;
      }
    }
    if (total == 0) return null;
    Color? best;
    var bestScore = 0.0;
    for (var bucket = 0; bucket < 512; bucket++) {
      final count = counts[bucket];
      final share = count / total;
      if (share < minAccentShare) continue;
      final colour = Color.fromARGB(
        255,
        sums[bucket * 3] ~/ count,
        sums[bucket * 3 + 1] ~/ count,
        sums[bucket * 3 + 2] ~/ count,
      );
      final hsl = HSLColor.fromColor(colour);
      if (hsl.saturation < minAccentSaturation) continue;
      if (hsl.lightness < 0.22 || hsl.lightness > 0.86) continue;
      // Chroma (saturation where it shows: away from black and white),
      // and a modest weight for how much of the lower half it covers.
      final chroma = hsl.saturation * (1 - (2 * hsl.lightness - 1).abs());
      if (chroma < minAccentChroma) continue;
      final score = chroma * math.pow(share, 0.3);
      if (score > bestScore) {
        bestScore = score;
        best = colour;
      }
    }
    return best;
  }

  /// A colour must cover at least this share of the lower half to be its
  /// accent.
  static const double minAccentShare = 0.006;

  /// Below this saturation a colour is not an accent.
  static const double minAccentSaturation = 0.38;

  /// Below this chroma (saturation where it shows, away from black and
  /// white) a colour is not an accent: skin, sand and stone are not.
  static const double minAccentChroma = 0.4;

  @override
  bool operator ==(Object other) =>
      other is AlbumArtworkSample &&
      other.lowerEdge == lowerEdge &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(lowerEdge, accent);
}

/// The page's colours from a cover's [AlbumArtworkSample]: the ground (the
/// cover's lower edge, toned for the text), the text on it, the accent and
/// how Play is filled.
@immutable
class AlbumPageTone {
  const AlbumPageTone({
    required this.page,
    required this.pageDeep,
    required this.surface,
    required this.edge,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.accentFill,
    required this.glass,
  });

  /// Tones [sample] for the theme's [textPrimary] (light text on a dark
  /// theme, dark text on a light one).
  ///
  /// A very bright lower edge (pale sand, pale sky, warm white, bright
  /// yellow) keeps a light page of its own hue with dark ink, also in a
  /// dark theme, wherever that ink keeps 4.5:1 for every text role
  /// ([lightPageFrom], [maxLightLift]). Otherwise the edge is toned
  /// towards the text's opposite, only as far as the text needs.
  factory AlbumPageTone.resolve({
    required AlbumArtworkSample sample,
    required Color textPrimary,
  }) {
    final text = textPrimary.withValues(alpha: 1);
    if (text.computeLuminance() > 0.5) {
      final light = _lightPage(sample);
      if (light != null) return light;
    }

    // The lower edge's own colour, kept from turning neon.
    var hsl = HSLColor.fromColor(sample.lowerEdge);
    if (hsl.saturation > maxPageSaturation) {
      hsl = hsl.withSaturation(maxPageSaturation);
    }
    final page = _towardsReadable(
      hsl.toColor(),
      text,
      text.computeLuminance() > 0.5 ? -0.01 : 0.01,
      100,
    );
    return _finish(page ?? hsl.toColor(), text, sample.accent);
  }

  /// A light page of the lower edge's own hue under dark ink, or null
  /// where the edge is not bright enough for it.
  static AlbumPageTone? _lightPage(AlbumArtworkSample sample) {
    final edge = sample.lowerEdge.withValues(alpha: 1);
    if (edge.computeLuminance() < lightPageFrom) return null;
    var hsl = HSLColor.fromColor(edge);
    if (hsl.saturation > maxLightSaturation) {
      hsl = hsl.withSaturation(maxLightSaturation);
    }
    final start = hsl.toColor();
    // The ink: the page's own hue, almost black.
    final pageHsl = HSLColor.fromColor(start);
    final ink = HSLColor.fromAHSL(
      1,
      pageHsl.hue,
      math.min(pageHsl.saturation, 0.3),
      0.09,
    ).toColor();
    final page = _towardsReadable(start, ink, 0.01, maxLightLift);
    if (page == null) return null;
    return _finish(page, ink, sample.accent);
  }

  /// [page] moved by [step] on every channel (at most [steps] times)
  /// until text at [secondaryShare] of [text] reads on it; null if it
  /// never does.
  static Color? _towardsReadable(
    Color page,
    Color text,
    double step,
    int steps,
  ) {
    // The same amount on every channel, so the colour's hue and strength
    // (how far it is from grey) stay the cover's own: a near-white edge
    // stays near-neutral, a sand one turns a rich brown.
    var current = page;
    for (var i = 0; i <= steps; i++) {
      if (SonusContrast.ratio(
            _secondary(current, text, secondaryShare),
            current,
          ) >=
          minimum) {
        return current;
      }
      current = Color.from(
        alpha: 1,
        red: (current.r + step).clamp(0.0, 1.0),
        green: (current.g + step).clamp(0.0, 1.0),
        blue: (current.b + step).clamp(0.0, 1.0),
      );
    }
    return null;
  }

  static AlbumPageTone _finish(Color page, Color text, Color? source) {
    final darkText = text.computeLuminance() <= 0.5;
    final towards = darkText
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF000000);
    // Secondary text: the least share of the primary text that reads, so
    // it stays a step quieter than the primary.
    var share = 0.62;
    while (share < 1 &&
        SonusContrast.ratio(_secondary(page, text, share), page) < minimum) {
      share += 0.02;
    }
    final secondary = _secondary(page, text, math.min(share, 1));

    // The accent: the lower half's own, as light (or dark) as it must be
    // to read as text on the page; filling Play only where it has colour.
    final accentFill = source != null;
    var accent = source ?? Color.lerp(page, text, 0.86)!;
    var accentHsl = HSLColor.fromColor(accent);
    for (var step = 0; step < 60; step++) {
      if (SonusContrast.ratio(accent, page) >= minimum) break;
      accentHsl = accentHsl.withLightness(
        (accentHsl.lightness + (darkText ? -0.02 : 0.02)).clamp(0.0, 1.0),
      );
      accent = accentHsl.toColor();
    }
    if (SonusContrast.ratio(accent, page) < minimum) accent = secondary;
    // On a filled accent: the page's own colour, which the accent was
    // toned against, or the text if that reads better.
    final onAccent =
        SonusContrast.ratio(page, accent) >= SonusContrast.ratio(text, accent)
        ? page
        : text;

    // A glass ground for controls (Play without an accent, Shuffle): the
    // text's colour faintly over the page, as faint as needed for the
    // text to keep 4.5:1 on it.
    var glassAlpha = 0.16;
    var glass = Color.alphaBlend(text.withValues(alpha: glassAlpha), page);
    while (glassAlpha > 0.04 && SonusContrast.ratio(text, glass) < minimum) {
      glassAlpha -= 0.02;
      glass = Color.alphaBlend(text.withValues(alpha: glassAlpha), page);
    }

    return AlbumPageTone(
      page: page,
      pageDeep: Color.lerp(page, towards, darkText ? 0.0 : 0.06)!,
      surface: Color.alphaBlend(text.withValues(alpha: 0.07), page),
      edge: Color.lerp(page, text, 0.5)!,
      textPrimary: text,
      textSecondary: secondary,
      accent: accent,
      onAccent: onAccent,
      accentFill: accentFill,
      glass: glass,
    );
  }

  /// A lower edge at least this bright (relative luminance) may keep a
  /// light page with dark ink.
  static const double lightPageFrom = 0.45;

  /// A light page is never more saturated than this: the cover's hue,
  /// calmed (a bright yellow edge gives a warm straw page, not a neon
  /// one).
  static const double maxLightSaturation = 0.6;

  /// How far (in 1% steps on every channel) a light page may be lifted
  /// for its ink to read; beyond that the edge is toned darker instead.
  static const int maxLightLift = 12;

  /// Whether the page is light, under dark ink.
  bool get lightPage => textPrimary.computeLuminance() <= 0.5;

  /// Every text colour on the page keeps this contrast (a little over
  /// 4.5:1, for rounding).
  static const double minimum = 4.6;

  /// The page is never more saturated than this.
  static const double maxPageSaturation = 0.5;

  /// The page is toned until text at this share of the primary text over
  /// the page reads: secondary text can then stay quieter than primary.
  static const double secondaryShare = 0.8;

  static Color _secondary(Color page, Color text, double share) =>
      Color.lerp(page, text, share)!;

  /// The page's ground: the cover's lower edge, toned for the text.
  final Color page;

  /// The ground at the bottom of the page: a touch deeper.
  final Color pageDeep;

  /// Rows, menus and glass sections.
  final Color surface;

  /// Dividers and rims (shown faint).
  final Color edge;
  final Color textPrimary;
  final Color textSecondary;

  /// The cover's accent, readable as text on [page] (4.5:1 or better).
  final Color accent;
  final Color onAccent;

  /// Whether Play is filled with [accent] (the cover has colour near its
  /// text); otherwise Play is [glass], like Shuffle.
  final bool accentFill;

  /// A translucent-looking ground for round controls, opaque, on which
  /// [textPrimary] keeps 4.5:1.
  final Color glass;

  /// [base] with this page's colours: the whole page, its menus, sheets
  /// and toolbar take them.
  SonusProfileColors applyTo(SonusProfileColors base) => SonusProfileColors(
    background: page,
    backgroundDeep: pageDeep,
    surface: surface,
    edge: edge,
    glow: base.hasGlow ? accent.withValues(alpha: 0.3) : base.glow,
    light: const Color(0x00000000),
    accent: accent,
    onAccent: onAccent,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    strength: math.max(base.strength, 1),
  );

  @override
  bool operator ==(Object other) =>
      other is AlbumPageTone &&
      other.page == page &&
      other.pageDeep == pageDeep &&
      other.surface == surface &&
      other.edge == edge &&
      other.textPrimary == textPrimary &&
      other.textSecondary == textSecondary &&
      other.accent == accent &&
      other.onAccent == onAccent &&
      other.accentFill == accentFill &&
      other.glass == glass;

  @override
  int get hashCode => Object.hash(
    page,
    pageDeep,
    surface,
    edge,
    textPrimary,
    textSecondary,
    accent,
    onAccent,
    accentFill,
    glass,
  );
}

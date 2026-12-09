import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// How the SONUS masthead meets a cover's artwork (user decision
/// 2026-12-04: adaptive, blended where readable, overlaid otherwise).
enum MastheadTreatment {
  /// Screen-blended into dark, calm artwork.
  blended,

  /// Solid, over a dark top scrim: bright, busy or low-contrast artwork,
  /// no artwork, or artwork not yet measured.
  overlaid,
}

/// Brightness and detail of a region of artwork, 0 to 1.
class ArtworkRegion {
  const ArtworkRegion({
    required this.luminance,
    required this.spread,
    required this.detail,
  });

  /// Mean relative luminance (WCAG).
  final double luminance;

  /// Standard deviation of luminance.
  final double spread;

  /// Mean luminance change between neighbouring pixels: busyness.
  final double detail;

  @override
  String toString() =>
      'L ${luminance.toStringAsFixed(3)} sd ${spread.toStringAsFixed(3)} '
      'detail ${detail.toStringAsFixed(3)}';
}

/// Where a release's artwork can be framed (App Update 1.4 adaptive
/// framing): read from the same small copy as the rest of the analysis,
/// once per artwork, and never used to crop or alter the artwork - only to
/// size and place it whole.
///
/// All values are shares of the artwork (0 = top or left, 1 = bottom or
/// right). When [confident] is false the layout must ignore the rest and
/// use its safe, centred, uncropped framing.
class ArtworkFraming {
  const ArtworkFraming({
    required this.quietTop,
    required this.focusX,
    required this.focusY,
    required this.confident,
  });

  /// Nothing measured: frame safely.
  static const ArtworkFraming unknown = ArtworkFraming(
    quietTop: 0,
    focusX: 0.5,
    focusY: 0.5,
    confident: false,
  );

  /// How much of the artwork's height, from the top, is quiet enough
  /// (plain, low detail, no subject) to sit under the SONUS masthead.
  final double quietTop;

  /// The artwork's visual centre: where its subject is.
  final double focusX;
  final double focusY;

  /// Whether the measurement can be trusted.
  final bool confident;

  @override
  String toString() =>
      'quietTop ${quietTop.toStringAsFixed(2)} focus '
      '${focusX.toStringAsFixed(2)},${focusY.toStringAsFixed(2)}'
      '${confident ? '' : ' (not confident)'}';
}

/// A cover's artwork measured in [count] equal horizontal bands, top to
/// bottom, over the width the cover shows (device-QA refinement,
/// EXPR-1.5-REFINEMENT 2026-12-09): what the hero needs to decide whether
/// the picture may start at the cover's top edge, under the issue line and
/// the SONUS masthead, and how much scrim the letters need over it. Read
/// in the same 48 px pass as [ArtworkFraming]; the artwork is only
/// measured, never changed.
@immutable
class ArtworkRows {
  const ArtworkRows({
    required this.luminance,
    required this.detail,
    required this.skin,
    required this.subject,
    required this.aspect,
  });

  /// How many bands each list holds.
  static const int count = 16;

  /// Mean relative luminance (WCAG) of each band.
  final List<double> luminance;

  /// The edge energy of each band's busiest row, over its busiest stretch
  /// (an eighth of the width): the measure
  /// [CoverArtworkAnalysis.quietMaxPeak] judges. Type, a face's features
  /// and a subject's outline all raise it; sky, studio paper and soft
  /// gradients do not.
  final List<double> detail;

  /// The largest share of skin-like pixels in any of each band's rows (a
  /// smooth forehead or cheek is quiet by [detail], but it is the subject).
  final List<double> skin;

  /// Each band's share of the artwork's subject: the coarse cells that
  /// stand out by detail and by colour from the artwork's border, as
  /// [ArtworkFraming]'s focus. Sums to 1, or all 0 when nothing stands out.
  final List<double> subject;

  /// The artwork's height over its width.
  final double aspect;

  /// The bands that rows [from] to [to] (shares of the height, 0 top)
  /// touch, whole: a band partly inside counts.
  Iterable<int> _bands(double from, double to) sync* {
    if (to <= from) return;
    final first = (from.clamp(0.0, 1.0) * count).floor().clamp(0, count - 1);
    final last = (to.clamp(0.0, 1.0) * count).ceil().clamp(1, count);
    for (var i = first; i < last; i++) {
      yield i;
    }
  }

  double _max(List<double> values, double from, double to) =>
      _bands(from, to).fold(0.0, (m, i) => math.max(m, values[i]));

  /// The busiest [detail] between [from] and [to].
  double detailIn(double from, double to) => _max(detail, from, to);

  /// The largest [skin] share between [from] and [to].
  double skinIn(double from, double to) => _max(skin, from, to);

  /// The brightest band between [from] and [to].
  double luminanceIn(double from, double to) => _max(luminance, from, to);

  /// The share of the subject between [from] and [to] (bands partly inside
  /// count by the share of them that is).
  double subjectIn(double from, double to) {
    var sum = 0.0;
    for (final i in _bands(from, to)) {
      final lo = math.max(from, i / count), hi = math.min(to, (i + 1) / count);
      sum += subject[i] * ((hi - lo) * count).clamp(0.0, 1.0);
    }
    return sum;
  }

  /// The luminance of the band at [share] of the height (0 top, 1 bottom).
  double luminanceAt(double share) =>
      luminance[(share.clamp(0.0, 0.9999) * count).floor()];
}

/// Measurements of a cover's artwork, read once per file. The artwork is
/// only measured, never changed.
class CoverArtworkAnalysis {
  const CoverArtworkAnalysis({
    required this.mastheadBand,
    required this.leftSide,
    required this.rightSide,
    required this.baseColor,
    this.framing = ArtworkFraming.unknown,
    this.rows,
  });

  /// The artwork in horizontal bands (null when not measured: a hero then
  /// keeps its safe placement and a scrim for unknown artwork).
  final ArtworkRows? rows;

  /// Where the artwork can be framed (adaptive framing).
  final ArtworkFraming framing;

  /// Where the masthead sits: the top of the artwork.
  final ArtworkRegion mastheadBand;

  /// Where the side cover lines sit.
  final ArtworkRegion leftSide;
  final ArtworkRegion rightSide;

  /// The average colour along the bottom edge, for a release's
  /// atmosphere below its artwork.
  final ui.Color baseColor;

  /// Blend only over a dark, calm band (thresholds from the review boards:
  /// the near-white and busy boards fail, the dark calm ones pass).
  static const double blendMaxLuminance = 0.2;
  static const double blendMaxSpread = 0.12;
  static const double blendMaxDetail = 0.035;

  /// Side lines are white type with a soft shadow: they need dark,
  /// reasonably quiet artwork behind them.
  static const double sideMaxLuminance = 0.18;
  static const double sideMaxDetail = 0.05;

  MastheadTreatment get masthead =>
      mastheadBand.luminance <= blendMaxLuminance &&
          mastheadBand.spread <= blendMaxSpread &&
          mastheadBand.detail <= blendMaxDetail
      ? MastheadTreatment.blended
      : MastheadTreatment.overlaid;

  bool get leftSideReadable => _readable(leftSide);
  bool get rightSideReadable => _readable(rightSide);

  static bool _readable(ArtworkRegion r) =>
      r.luminance <= sideMaxLuminance && r.detail <= sideMaxDetail;

  /// Measures RGBA pixels. [visibleWidth] is the share of the artwork's
  /// width the cover shows (a square cropped to a portrait cover shows its
  /// middle), so the regions match what is on screen.
  static CoverArtworkAnalysis fromRgba(
    Uint8List rgba,
    int width,
    int height, {
    double visibleWidth = 1,
  }) {
    final visible = visibleWidth.clamp(0.05, 1.0);
    final x0 = ((1 - visible) / 2 * width).floor();
    final x1 = math.max(x0 + 1, ((1 + visible) / 2 * width).ceil());
    final span = x1 - x0;

    ArtworkRegion region(double left, double top, double right, double bottom) {
      return _measure(
        rgba,
        width,
        height,
        x0 + (left * span).floor(),
        (top * height).floor(),
        x0 + math.max((left * span).floor() + 1, (right * span).ceil()),
        math.max((top * height).floor() + 1, (bottom * height).ceil()),
      );
    }

    var r = 0, g = 0, b = 0, n = 0;
    final baseTop = (height * 0.9).floor();
    for (var y = baseTop; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 4;
        r += rgba[i];
        g += rgba[i + 1];
        b += rgba[i + 2];
        n++;
      }
    }
    n = math.max(n, 1);

    final pixels = _Pixels.read(rgba, width, height);
    return CoverArtworkAnalysis(
      mastheadBand: region(0, 0, 1, 0.24),
      leftSide: region(0, 0.3, 0.38, 0.55),
      rightSide: region(0.62, 0.42, 1, 0.66),
      baseColor: ui.Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n),
      framing: pixels == null ? ArtworkFraming.unknown : _frame(pixels),
      rows: pixels == null ? null : _rows(pixels, x0, x1),
    );
  }

  /// [ArtworkRows] over the columns [x0] to [x1] of [p] (the width a cover
  /// shows): per band, its luminance, its busiest row's peak energy and
  /// skin share (as the quiet-top rule reads them), and its share of the
  /// subject, scored as [ArtworkFraming]'s focus on a grid of the bands and
  /// eight columns.
  static ArtworkRows _rows(_Pixels p, int x0, int x1) {
    const count = ArtworkRows.count;
    final width = p.width, height = p.height;
    final span = x1 - x0;
    final window = math.max(2, (span / 8).round());
    final rowPeak = Float64List(height);
    final rowSkin = Float64List(height);
    for (var y = 0; y < height; y++) {
      var run = 0.0, best = 0.0;
      var skins = 0;
      for (var x = x0; x < x1; x++) {
        final q = y * width + x;
        run += p.energy[q];
        if (x - x0 >= window) run -= p.energy[q - window];
        if (x - x0 >= window - 1) best = math.max(best, run / window);
        skins += p.skin[q];
      }
      rowPeak[y] = span < window ? run / span : best;
      rowSkin[y] = skins / span;
    }

    // The span's border colour: usually background.
    var bl = 0.0, ba = 0.0, bb = 0.0, bn = 0;
    for (var y = 0; y < height; y++) {
      for (var x = x0; x < x1; x++) {
        if (x != x0 && y != 0 && x != x1 - 1 && y != height - 1) continue;
        final q = y * width + x;
        bl += p.luma[q];
        ba += p.rg[q];
        bb += p.by[q];
        bn++;
      }
    }
    bl /= bn;
    ba /= bn;
    bb /= bn;

    final luminance = Float64List(count);
    final detail = Float64List(count);
    final skin = Float64List(count);
    const columns = 8;
    final score = Float64List(count * columns);
    for (var band = 0; band < count; band++) {
      final y0 = (band * height / count).floor();
      final y1 = math.max(y0 + 1, ((band + 1) * height / count).ceil());
      var lum = 0.0;
      var k = 0;
      for (var y = y0; y < math.min(y1, height); y++) {
        detail[band] = math.max(detail[band], rowPeak[y]);
        skin[band] = math.max(skin[band], rowSkin[y]);
        for (var x = x0; x < x1; x++) {
          lum += p.linear[y * width + x];
          k++;
        }
      }
      luminance[band] = k == 0 ? 0 : lum / k;
      for (var c = 0; c < columns; c++) {
        final cx0 = x0 + (c * span / columns).floor();
        final cx1 = math.max(cx0 + 1, x0 + ((c + 1) * span / columns).ceil());
        var e = 0.0, l = 0.0, a = 0.0, b = 0.0, m = 0;
        for (var y = y0; y < math.min(y1, height); y++) {
          for (var x = cx0; x < math.min(cx1, x1); x++) {
            final q = y * width + x;
            e += p.energy[q];
            l += p.luma[q];
            a += p.rg[q];
            b += p.by[q];
            m++;
          }
        }
        if (m == 0) continue;
        final dl = l / m - bl, da = a / m - ba, db = b / m - bb;
        score[band * columns + c] =
            e / m + 0.5 * math.sqrt(dl * dl + da * da + db * db);
      }
    }
    final floor = _median(score);
    final subject = Float64List(count);
    var mass = 0.0;
    for (var i = 0; i < score.length; i++) {
      final d = math.max(0.0, score[i] - floor);
      subject[i ~/ columns] += d * d;
      mass += d * d;
    }
    for (var band = 0; band < count; band++) {
      subject[band] = mass <= 1e-6 ? 0 : subject[band] / mass;
    }
    return ArtworkRows(
      luminance: List.unmodifiable(luminance),
      detail: List.unmodifiable(detail),
      skin: List.unmodifiable(skin),
      subject: List.unmodifiable(subject),
      aspect: height / width,
    );
  }

  // Adaptive framing thresholds, calibrated on the owner's real covers
  // (agent_s boards, 2026-12-05). Energies are perceptual (gamma-encoded)
  // luma plus half the opponent-colour change between neighbours, 0 to ~3.

  /// A row is quiet when its busiest stretch (an eighth of the width) stays
  /// under this energy...
  static const double quietMaxPeak = 0.13;

  /// ...its colour barely varies across the width...
  static const double quietMaxSpread = 0.13;

  /// ...it is clearly calmer than the artwork's typical row...
  static const double quietMaxShareOfTypical = 0.45;

  /// ...and little of it looks like skin (a forehead filling the width is
  /// smooth, but it is the subject).
  static const double quietMaxSkin = 0.25;

  /// The most of the artwork that may ever be called quiet.
  static const double quietTopCap = 0.5;

  /// Kept back from the quiet band, above the first busy row.
  static const double quietMargin = 0.03;

  /// Confidence: a quiet band at least this tall...
  static const double confidentMinQuiet = 0.06;

  /// ...whose typical row is at most this share of the rest's busy rows
  /// (which must themselves be busier than a quiet row)...
  static const double confidentMaxBandRatio = 0.4;

  /// ...and a subject whose mass is gathered: its spread around the focus
  /// at most this share of an evenly busy artwork's.
  static const double confidentMaxFocusSpread = 0.8;

  /// Where [rgba] can be framed: the quiet share of its top, the centre of
  /// its subject, and whether both can be trusted. Always the whole
  /// artwork (the layout sizes and places it whole), whatever share a cover
  /// shows. Deterministic and O(pixels): a pass for colour, one for edge
  /// energy, one for rows and one for an 8x8 grid of cells.
  ///
  /// - Quiet top: rows from the top while each row's busiest stretch, its
  ///   colour spread and its share of skin-like pixels stay low, absolutely
  ///   and against the artwork's busy rows; less a small margin.
  /// - Focus: the centre of the cells that stand out, by detail and by how
  ///   far their colour is from the artwork's border.
  /// - Confident: a quiet band of some height that is clearly calmer than
  ///   the rest, and a focus that is gathered, not spread all over.
  @visibleForTesting
  static ArtworkFraming frame(Uint8List rgba, int width, int height) {
    final pixels = _Pixels.read(rgba, width, height);
    return pixels == null ? ArtworkFraming.unknown : _frame(pixels);
  }

  static ArtworkFraming _frame(_Pixels pixels) {
    final width = pixels.width, height = pixels.height;
    final luma = pixels.luma, rg = pixels.rg, by = pixels.by;
    final skin = pixels.skin, energy = pixels.energy;

    // Rows: busiest stretch, colour spread, skin share.
    final window = math.max(2, (width / 8).round());
    final peak = Float64List(height);
    final spread = Float64List(height);
    final skinShare = Float64List(height);
    for (var y = 0; y < height; y++) {
      final row = y * width;
      var run = 0.0;
      var best = 0.0;
      var sl = 0.0, slSq = 0.0, sa = 0.0, saSq = 0.0, sb = 0.0, sbSq = 0.0;
      var skins = 0;
      for (var x = 0; x < width; x++) {
        final p = row + x;
        run += energy[p];
        if (x >= window) run -= energy[p - window];
        if (x >= window - 1) best = math.max(best, run / window);
        sl += luma[p];
        slSq += luma[p] * luma[p];
        sa += rg[p];
        saSq += rg[p] * rg[p];
        sb += by[p];
        sbSq += by[p] * by[p];
        skins += skin[p];
      }
      double variance(double s, double sq) =>
          math.max(0.0, sq / width - (s / width) * (s / width));
      peak[y] = best;
      spread[y] = math.sqrt(
        variance(sl, slSq) + variance(sa, saSq) + variance(sb, sbSq),
      );
      skinShare[y] = skins / width;
    }
    final typicalPeak = _quantile(peak, 0.9);

    final cap = (height * quietTopCap).floor();
    var quietRows = 0;
    while (quietRows < cap) {
      final y = quietRows;
      final quiet =
          peak[y] <= quietMaxPeak &&
          spread[y] <= quietMaxSpread &&
          skinShare[y] <= quietMaxSkin &&
          peak[y] <= typicalPeak * quietMaxShareOfTypical;
      if (!quiet) break;
      quietRows++;
    }
    // The first busy row's edge reaches back into the rows above it, and a
    // soft hairline fades in over them: keep a margin in hand.
    final safeRows = math.max(
      0,
      quietRows - math.max(1, (height * quietMargin).ceil()),
    );
    final quietTop = (safeRows / height).clamp(0.0, quietTopCap);

    // Subject: coarse cells, scored by detail and by how far their colour
    // stands from the artwork's border (usually background).
    final cell = math.max(1, (math.min(width, height) / 8).round());
    final gw = (width / cell).ceil(), gh = (height / cell).ceil();
    var bl = 0.0, ba = 0.0, bb = 0.0, bn = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (x != 0 && y != 0 && x != width - 1 && y != height - 1) continue;
        final p = y * width + x;
        bl += luma[p];
        ba += rg[p];
        bb += by[p];
        bn++;
      }
    }
    bl /= bn;
    ba /= bn;
    bb /= bn;
    final score = Float64List(gw * gh);
    final cellX = Float64List(gw * gh);
    final cellY = Float64List(gw * gh);
    for (var cy = 0; cy < gh; cy++) {
      for (var cx = 0; cx < gw; cx++) {
        final x0 = cx * cell, y0 = cy * cell;
        final x1 = math.min(width, x0 + cell), y1 = math.min(height, y0 + cell);
        var e = 0.0, l = 0.0, a = 0.0, b = 0.0, k = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final p = y * width + x;
            e += energy[p];
            l += luma[p];
            a += rg[p];
            b += by[p];
            k++;
          }
        }
        final c = cy * gw + cx;
        final dl = l / k - bl, da = a / k - ba, db = b / k - bb;
        final distinct = math.sqrt(dl * dl + da * da + db * db);
        score[c] = e / k + 0.5 * distinct;
        cellX[c] = (x0 + x1) / 2 / width;
        cellY[c] = (y0 + y1) / 2 / height;
      }
    }
    final floor = _median(score);
    var mass = 0.0, fx = 0.0, fy = 0.0;
    for (var c = 0; c < score.length; c++) {
      // Squared, so the strongest cells lead and a wide wash of mild
      // texture does not drag the centre about.
      final d = math.max(0.0, score[c] - floor);
      final w = d * d;
      mass += w;
      fx += w * cellX[c];
      fy += w * cellY[c];
    }
    if (mass <= 1e-6) {
      return ArtworkFraming(
        quietTop: quietTop,
        focusX: 0.5,
        focusY: 0.5,
        confident: false,
      );
    }
    fx /= mass;
    fy /= mass;
    var moment = 0.0;
    for (var c = 0; c < score.length; c++) {
      final d = math.max(0.0, score[c] - floor);
      final dx = cellX[c] - fx, dy = cellY[c] - fy;
      moment += d * d * (dx * dx + dy * dy);
    }
    // An evenly busy square spreads sqrt(1/6) around its centre.
    final focusSpread = math.sqrt(moment / mass) / math.sqrt(1 / 6);

    // Separation: the quiet band against the rest of the artwork.
    var separated = false;
    if (quietRows > 0 && quietRows < height) {
      final band = _median(Float64List.sublistView(peak, 0, quietRows));
      final rest = _quantile(Float64List.sublistView(peak, quietRows), 0.75);
      separated = rest > quietMaxPeak && band <= rest * confidentMaxBandRatio;
    }
    final confident =
        quietTop >= confidentMinQuiet &&
        separated &&
        focusSpread <= confidentMaxFocusSpread;
    return ArtworkFraming(
      quietTop: quietTop,
      focusX: fx.clamp(0.0, 1.0),
      focusY: fy.clamp(0.0, 1.0),
      confident: confident,
    );
  }

  static double _median(List<double> values) => _quantile(values, 0.5);

  /// The [q] quantile of [values] (linear between neighbours); 0 if empty.
  static double _quantile(List<double> values, double q) {
    if (values.isEmpty) return 0;
    final sorted = List<double>.of(values)..sort();
    final at = q.clamp(0.0, 1.0) * (sorted.length - 1);
    final lo = at.floor();
    final hi = math.min(sorted.length - 1, lo + 1);
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (at - lo);
  }

  static ArtworkRegion _measure(
    Uint8List rgba,
    int width,
    int height,
    int left,
    int top,
    int right,
    int bottom,
  ) {
    left = left.clamp(0, width - 1);
    right = right.clamp(left + 1, width);
    top = top.clamp(0, height - 1);
    bottom = bottom.clamp(top + 1, height);

    double lum(int x, int y) {
      final i = (y * width + x) * 4;
      return 0.2126 * _linear(rgba[i]) +
          0.7152 * _linear(rgba[i + 1]) +
          0.0722 * _linear(rgba[i + 2]);
    }

    var sum = 0.0, sumSq = 0.0, detail = 0.0;
    var count = 0, pairs = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final l = lum(x, y);
        sum += l;
        sumSq += l * l;
        count++;
        if (x + 1 < right) {
          detail += (lum(x + 1, y) - l).abs();
          pairs++;
        }
        if (y + 1 < bottom) {
          detail += (lum(x, y + 1) - l).abs();
          pairs++;
        }
      }
    }
    final mean = sum / count;
    final variance = math.max(0.0, sumSq / count - mean * mean);
    return ArtworkRegion(
      luminance: mean,
      spread: math.sqrt(variance),
      detail: pairs == 0 ? 0 : detail / pairs,
    );
  }

  static final List<double> _linearTable = List.unmodifiable([
    for (var v = 0; v < 256; v++)
      v / 255 <= 0.04045
          ? v / 255 / 12.92
          : math.pow((v / 255 + 0.055) / 1.055, 2.4).toDouble(),
  ]);

  static double _linear(int channel) => _linearTable[channel];
}

/// One pass over a small copy of the artwork, shared by [ArtworkFraming]
/// and [ArtworkRows]: perceptual (gamma-encoded) luma, two opponent-colour
/// channels, relative luminance (WCAG), a broad skin rule and the edge
/// energy towards each pixel's right and lower neighbours.
class _Pixels {
  _Pixels._(this.width, this.height)
    : luma = Float64List(width * height),
      rg = Float64List(width * height),
      by = Float64List(width * height),
      linear = Float64List(width * height),
      skin = Uint8List(width * height),
      energy = Float64List(width * height);

  final int width;
  final int height;

  /// Perceptual luma and two opponent-colour channels, 0..1 / -1..1.
  final Float64List luma;
  final Float64List rg;
  final Float64List by;

  /// Relative luminance (WCAG).
  final Float64List linear;
  final Uint8List skin;
  final Float64List energy;

  /// Null when [rgba] is too small to measure.
  static _Pixels? read(Uint8List rgba, int width, int height) {
    if (width < 4 || height < 4 || rgba.length < width * height * 4) {
      return null;
    }
    final p = _Pixels._(width, height);
    final n = width * height;
    for (var q = 0; q < n; q++) {
      final i = q * 4;
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      p.luma[q] = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
      p.rg[q] = (r - g) / 255;
      p.by[q] = ((r + g) / 2 - b) / 255;
      p.linear[q] =
          0.2126 * CoverArtworkAnalysis._linear(r) +
          0.7152 * CoverArtworkAnalysis._linear(g) +
          0.0722 * CoverArtworkAnalysis._linear(b);
      final hi = math.max(r, math.max(g, b));
      final lo = math.min(r, math.min(g, b));
      // A broad skin rule (light to deep tones); pinks and oranges also
      // pass, which only makes the quiet band smaller.
      if (r > 60 &&
          g > 30 &&
          b > 15 &&
          r > g &&
          r > b &&
          r - g > 10 &&
          hi - lo > 15 &&
          g > b * 0.7 &&
          r < 250) {
        p.skin[q] = 1;
      }
    }
    // Edge energy: change towards the right and lower neighbours.
    final luma = p.luma, rg = p.rg, by = p.by;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final q = y * width + x;
        final px = x + 1 < width ? q + 1 : q - 1;
        final py = y + 1 < height ? q + width : q - width;
        p.energy[q] =
            (luma[px] - luma[q]).abs() +
            (luma[py] - luma[q]).abs() +
            0.5 *
                ((rg[px] - rg[q]).abs() +
                    (rg[py] - rg[q]).abs() +
                    (by[px] - by[q]).abs() +
                    (by[py] - by[q]).abs());
      }
    }
    return p;
  }
}

/// Reads and caches [CoverArtworkAnalysis] per artwork file.
class CoverArtworkInsights {
  CoverArtworkInsights({this.capacity = 24, this.decodeWidth = 48});

  static final CoverArtworkInsights shared = CoverArtworkInsights();

  final int capacity;
  final int decodeWidth;

  final _entries = <String, Future<CoverArtworkAnalysis?>>{};
  final _done = <String, CoverArtworkAnalysis?>{};

  /// Completes when every requested analysis has finished (tests).
  @visibleForTesting
  Future<void> pending() => Future.wait(_entries.values.toList());

  /// A finished analysis for [key] (from [keyFor]), if there is one.
  CoverArtworkAnalysis? cached(String key) => _done[key];

  /// The cache key for [path] and the share of its width a cover shows.
  static String keyFor(String path, double visibleWidth) =>
      '$path@${visibleWidth.toStringAsFixed(2)}';

  /// Measures the artwork at [path] (once; later calls share the result).
  /// Null when the file can't be read or decoded: the cover then overlays
  /// its masthead and hides its side lines.
  Future<CoverArtworkAnalysis?> analyse(
    String path, {
    double visibleWidth = 1,
  }) {
    final key = keyFor(path, visibleWidth);
    final known = _entries.remove(key);
    if (known != null) {
      _entries[key] = known;
      return known;
    }
    final future = _read(path, visibleWidth).then((value) {
      _done[key] = value;
      return value;
    });
    _entries[key] = future;
    while (_entries.length > capacity) {
      final oldest = _entries.keys.first;
      _entries.remove(oldest);
      _done.remove(oldest);
    }
    return future;
  }

  Future<CoverArtworkAnalysis?> _read(String path, double visibleWidth) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final image = await _decode(
        ResizeImage(FileImage(file), width: decodeWidth),
      );
      try {
        final bytes = await image.toByteData();
        if (bytes == null) return null;
        return CoverArtworkAnalysis.fromRgba(
          bytes.buffer.asUint8List(),
          image.width,
          image.height,
          visibleWidth: visibleWidth,
        );
      } finally {
        image.dispose();
      }
    } on Object catch (error, stackTrace) {
      developer.log(
        'Cover artwork could not be measured (${error.runtimeType})',
        name: 'sonus.homecoming',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  static Future<ui.Image> _decode(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(info.image.clone());
        info.dispose();
      },
      onError: (error, stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        stream.removeListener(listener);
        throw TimeoutException('Artwork did not decode in time');
      },
    );
  }
}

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

/// Measurements of a cover's artwork, read once per file. The artwork is
/// only measured, never changed.
class CoverArtworkAnalysis {
  const CoverArtworkAnalysis({
    required this.mastheadBand,
    required this.leftSide,
    required this.rightSide,
    required this.baseColor,
    this.framing = ArtworkFraming.unknown,
  });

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

    return CoverArtworkAnalysis(
      mastheadBand: region(0, 0, 1, 0.24),
      leftSide: region(0, 0.3, 0.38, 0.55),
      rightSide: region(0.62, 0.42, 1, 0.66),
      baseColor: ui.Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n),
    );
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

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';

/// A [w]x[h] RGBA image painted pixel by pixel.
Uint8List _image(int w, int h, List<int> Function(int x, int y) rgb) {
  final bytes = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = rgb(x, y);
      final i = (y * w + x) * 4;
      bytes[i] = c[0];
      bytes[i + 1] = c[1];
      bytes[i + 2] = c[2];
      bytes[i + 3] = 255;
    }
  }
  return bytes;
}

CoverArtworkAnalysis _analyse(
  List<int> Function(int x, int y) rgb, {
  double visibleWidth = 1,
}) => CoverArtworkAnalysis.fromRgba(
  _image(48, 48, rgb),
  48,
  48,
  visibleWidth: visibleWidth,
);

void main() {
  group('adaptive masthead (user decision 2026-12-04)', () {
    test('blends into dark, calm artwork', () {
      final a = _analyse((x, y) => [18, 16, 30]);
      expect(a.masthead, MastheadTreatment.blended);
    });

    test('overlays on bright artwork', () {
      final a = _analyse((x, y) => [238, 236, 230]);
      expect(a.masthead, MastheadTreatment.overlaid);
      expect(a.mastheadBand.luminance, greaterThan(0.7));
    });

    test('overlays on busy artwork, even when dark on average', () {
      final a = _analyse(
        (x, y) => (x ~/ 3 + y ~/ 3).isEven ? [0, 0, 0] : [110, 110, 110],
      );
      expect(a.mastheadBand.luminance, lessThan(0.2));
      expect(a.masthead, MastheadTreatment.overlaid);
    });

    test('only the top of the artwork decides', () {
      final a = _analyse((x, y) => y < 12 ? [12, 12, 16] : [250, 250, 250]);
      expect(a.masthead, MastheadTreatment.blended);
      final b = _analyse((x, y) => y < 12 ? [250, 250, 250] : [12, 12, 16]);
      expect(b.masthead, MastheadTreatment.overlaid);
    });

    test('measures only the part a portrait cover shows', () {
      // Bright edges, dark middle: a square artwork cropped to a portrait
      // cover shows its middle.
      List<int> rgb(int x, int y) =>
          (x - 24).abs() < 12 ? [14, 14, 18] : [250, 250, 250];
      expect(_analyse(rgb).masthead, MastheadTreatment.overlaid);
      expect(
        _analyse(rgb, visibleWidth: 0.4).masthead,
        MastheadTreatment.blended,
      );
    });
  });

  group('side lines need quiet dark artwork behind them', () {
    test('dark and calm: readable', () {
      final a = _analyse((x, y) => [10, 12, 20]);
      expect(a.leftSideReadable, isTrue);
      expect(a.rightSideReadable, isTrue);
    });

    test('bright on one side only', () {
      final a = _analyse((x, y) => x < 20 ? [240, 200, 220] : [10, 10, 14]);
      expect(a.leftSideReadable, isFalse);
      expect(a.rightSideReadable, isTrue);
    });

    test('busy: not readable', () {
      final random = math.Random(4);
      final a = _analyse(
        (x, y) => [
          random.nextInt(140),
          random.nextInt(140),
          random.nextInt(140),
        ],
      );
      expect(a.leftSideReadable, isFalse);
      expect(a.rightSideReadable, isFalse);
    });
  });

  test('base colour from the bottom edge, for a release atmosphere', () {
    final a = _analyse((x, y) => y >= 40 ? [120, 60, 20] : [0, 0, 0]);
    expect(a.baseColor.r * 255, closeTo(120, 1));
    expect(a.baseColor.g * 255, closeTo(60, 1));
    expect(a.baseColor.b * 255, closeTo(20, 1));
  });

  test(
    'unreadable artwork gives no analysis (overlaid, no side lines)',
    () async {
      final insights = CoverArtworkInsights();
      expect(await insights.analyse('Z:/no/such/artwork.png'), isNull);
    },
  );
}

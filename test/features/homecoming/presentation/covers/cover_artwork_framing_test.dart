// App Update 1.4 adaptive framing: what the cover analysis reads about
// where a release's artwork can be placed (quiet top, focus, confidence),
// on synthetic artwork at the analysis' own 48 px.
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

ArtworkFraming _frame(
  List<int> Function(int x, int y) rgb, {
  int w = 48,
  int h = 48,
}) => CoverArtworkAnalysis.fromRgba(_image(w, h, rgb), w, h).framing;

/// Busy, detailed pixels: a fine, high-contrast, colourful pattern.
List<int> _busy(int x, int y, [int seed = 0]) {
  final v = ((x * 7 + y * 13 + seed) * 2654435761) & 0xFF;
  return (x + y).isEven ? [v, 255 - v, (v * 3) & 0xFF] : [20, 20, 30];
}

void _expectSane(ArtworkFraming f) {
  for (final v in [f.quietTop, f.focusX, f.focusY]) {
    expect(v.isFinite, isTrue, reason: '$f');
    expect(v, inInclusiveRange(0, 1), reason: '$f');
  }
}

void main() {
  group('quiet top', () {
    test('a plain band over a busy subject: about the band, confident', () {
      // Sky for the top third, a subject below it on a darker ground.
      final f = _frame(
        (x, y) => y < 16
            ? [70, 110, 170]
            : (x >= 10 && x < 38 && y >= 20 ? _busy(x, y) : [30, 34, 44]),
      );
      _expectSane(f);
      expect(f.quietTop, greaterThan(0.25));
      expect(f.quietTop, lessThanOrEqualTo(16 / 48), reason: 'never past it');
      expect(f.confident, isTrue, reason: '$f');
    });

    test('a smooth vertical gradient counts as quiet', () {
      final f = _frame(
        (x, y) => y < 20
            ? [40 + y * 4, 60 + y * 4, 140 + y * 3]
            : (x >= 12 && x < 36 && y >= 24 ? _busy(x, y) : [24, 24, 30]),
      );
      expect(f.quietTop, greaterThan(0.3));
      expect(f.quietTop, lessThanOrEqualTo(20 / 48));
      expect(f.confident, isTrue, reason: '$f');
    });

    test('a subject touching the top (a head, hair) leaves nothing quiet', () {
      final f = _frame(
        (x, y) => x >= 14 && x < 34 && y < 30 ? _busy(x, y) : [200, 200, 205],
      );
      expect(f.quietTop, lessThan(0.05));
      expect(f.confident, isFalse);
    });

    test('a smooth skin-toned top (a forehead filling the width) is not '
        'quiet', () {
      final f = _frame(
        (x, y) => y < 16
            ? [196, 142, 112]
            : (x >= 10 && x < 38 ? _busy(x, y) : [60, 40, 34]),
      );
      expect(f.quietTop, lessThan(0.08));
      expect(f.confident, isFalse);
    });

    test('a line of type near the top ends the quiet band above it', () {
      final f = _frame((x, y) {
        if (y == 6 && x > 8 && x < 40 && x % 3 != 0) return [240, 240, 240];
        if (x >= 10 && x < 38 && y >= 22) return _busy(x, y);
        return [16, 18, 26];
      });
      expect(f.quietTop, lessThan(6 / 48));
    });

    test('busy all over: nothing quiet, not confident', () {
      final random = math.Random(7);
      final f = _frame(
        (x, y) => [
          random.nextInt(256),
          random.nextInt(256),
          random.nextInt(256),
        ],
      );
      _expectSane(f);
      expect(f.quietTop, 0);
      expect(f.confident, isFalse);
    });

    test('never more than half the artwork', () {
      final f = _frame(
        (x, y) => x >= 16 && x < 32 && y >= 44 ? _busy(x, y) : [10, 10, 14],
      );
      expect(f.quietTop, lessThanOrEqualTo(0.5));
    });
  });

  group('focus', () {
    List<int> Function(int, int) subjectAt(int x0, int y0, int x1, int y1) =>
        (x, y) =>
            x >= x0 && x < x1 && y >= y0 && y < y1 ? _busy(x, y) : [36, 40, 52];

    test('a subject on the left', () {
      final f = _frame(subjectAt(3, 16, 17, 34));
      expect(f.focusX, lessThan(0.4));
      expect(f.focusY, closeTo(0.52, 0.12));
    });

    test('a subject on the right', () {
      final f = _frame(subjectAt(31, 16, 45, 34));
      expect(f.focusX, greaterThan(0.6));
    });

    test('a subject low in the frame', () {
      final f = _frame(subjectAt(16, 32, 32, 46));
      expect(f.focusY, greaterThan(0.6));
      expect(f.focusX, closeTo(0.5, 0.1));
    });

    test('a smooth subject that stands out in colour still draws it', () {
      final f = _frame(
        (x, y) => x >= 30 && x < 44 && y >= 20 && y < 40
            ? [230, 120, 160]
            : [24, 26, 32],
      );
      expect(f.focusX, greaterThan(0.6));
    });
  });

  group('always safe', () {
    test('all black, all white, flat grey: finite, unsure', () {
      for (final c in [
        [0, 0, 0],
        [255, 255, 255],
        [128, 128, 128],
      ]) {
        final f = _frame((x, y) => c);
        _expectSane(f);
        expect(f.confident, isFalse, reason: '$c');
        expect(f.focusX, 0.5);
        expect(f.focusY, 0.5);
      }
    });

    test('tiny, odd-sized and short buffers never throw', () {
      for (final (w, h) in [(1, 1), (2, 2), (3, 7), (4, 4), (5, 3), (64, 4)]) {
        final f = CoverArtworkAnalysis.frame(
          _image(w, h, (x, y) => _busy(x, y)),
          w,
          h,
        );
        _expectSane(f);
      }
      expect(
        CoverArtworkAnalysis.frame(Uint8List(10), 48, 48),
        same(ArtworkFraming.unknown),
      );
      expect(
        CoverArtworkAnalysis.frame(Uint8List(0), 0, 0),
        same(ArtworkFraming.unknown),
      );
    });

    test('random artwork of any size: finite and within 0..1', () {
      final random = math.Random(11);
      for (var i = 0; i < 40; i++) {
        final w = 4 + random.nextInt(60), h = 4 + random.nextInt(60);
        final split = random.nextInt(h);
        final tone = [
          random.nextInt(256),
          random.nextInt(256),
          random.nextInt(256),
        ];
        _expectSane(
          _frame(
            (x, y) => y < split
                ? tone
                : [
                    random.nextInt(256),
                    random.nextInt(256),
                    random.nextInt(256),
                  ],
            w: w,
            h: h,
          ),
        );
      }
    });

    test('deterministic, the whole artwork whatever share a cover shows', () {
      List<int> rgb(int x, int y) =>
          y < 14 ? [60, 90, 150] : (x < 20 ? _busy(x, y) : [30, 30, 40]);
      final bytes = _image(48, 48, rgb);
      final a = CoverArtworkAnalysis.fromRgba(bytes, 48, 48).framing;
      final b = CoverArtworkAnalysis.fromRgba(
        bytes,
        48,
        48,
        visibleWidth: 0.4,
      ).framing;
      final c = CoverArtworkAnalysis.frame(bytes, 48, 48);
      for (final other in [b, c]) {
        expect(other.quietTop, a.quietTop);
        expect(other.focusX, a.focusX);
        expect(other.focusY, a.focusY);
        expect(other.confident, a.confident);
      }
    });
  });
}

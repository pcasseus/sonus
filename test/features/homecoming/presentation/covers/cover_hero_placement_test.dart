// The Home hero's adaptive placement (EXPR-1.5-REFINEMENT, owner-approved
// direction 2026-12-09: adaptive A/C, Option A the default): what the
// top-anchor rule reads on generated artwork at the analysis' own 48 px,
// and where the hero then draws the Song's and the Album's square.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';

/// A 48x48 RGBA image painted pixel by pixel.
Uint8List _image(
  List<int> Function(int x, int y) rgb, {
  int w = 48,
  int h = 48,
}) {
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

CoverArtworkAnalysis _analyse(List<int> Function(int x, int y) rgb) =>
    CoverArtworkAnalysis.fromRgba(_image(rgb), 48, 48);

/// Busy, detailed, colourful pixels (no skin tones): a subject's outline,
/// fabric, type.
List<int> _busy(int x, int y) {
  final v = ((x * 7 + y * 13) * 2654435761) & 0xFF;
  return (x + y).isEven ? [v ~/ 3, 255 - v, 200] : [20, 30, 60];
}

const _night = [14, 16, 22];

// An S26 Ultra Home cover (2026-12-09 renders): the masthead letters' ink
// ends at 204 dp, the text starts at 330 dp, a 384 dp square.
const double _width = 384;
const double _clearLine = 204;
const double _textTop = 330;
const double _unit = 384 / 393;

TopAnchorCheck _check(CoverArtworkAnalysis analysis) => checkTopAnchor(
  rows: analysis.rows,
  pictureHeight: _width,
  clearLine: _clearLine,
  textTop: _textTop,
  unit: _unit,
);

/// A plain night sky down to row 28 (58 % of the square: below the covered
/// band), the subject in the rows below it, the ground dark again.
List<int> _quietTop(int x, int y) =>
    y >= 29 && y < 40 && x >= 12 && x < 36 ? _busy(x, y) : _night;

void main() {
  group('the top-anchor rule (checkTopAnchor)', () {
    test('a quiet, dark top over a subject in the clear zone chooses C', () {
      final check = _check(_analyse(_quietTop));
      expect(check.permitted, isTrue, reason: '$check');
    });

    test('busy top (type or detail under the masthead) chooses A', () {
      // A title in fine type across the top, the same subject below.
      final check = _check(
        _analyse(
          (x, y) => y >= 4 && y < 9 && x >= 6 && x < 42
              ? _busy(x, y)
              : _quietTop(x, y),
        ),
      );
      expect(check.permitted, isFalse, reason: '$check');
      expect(check.reason, contains('detail'));
    });

    test('a face high in the frame chooses A', () {
      // A smooth skin-toned face with dark eyes at 0.25-0.5 of the height,
      // under the masthead.
      List<int> face(int x, int y) {
        final inFace = (x - 24) * (x - 24) / 100 + (y - 18) * (y - 18) / 64 < 1;
        if (!inFace) return _quietTop(x, y);
        if (y == 16 && (x == 20 || x == 21 || x == 27 || x == 28)) {
          return const [30, 20, 18];
        }
        return const [205, 150, 120];
      }

      final check = _check(_analyse(face));
      expect(check.permitted, isFalse, reason: '$check');
    });

    test('a face, smooth and featureless, still chooses A (skin)', () {
      final check = _check(
        _analyse(
          (x, y) => y >= 8 && y < 26 && x >= 10 && x < 38
              ? const [200, 140, 110]
              : _quietTop(x, y),
        ),
      );
      expect(check.permitted, isFalse, reason: '$check');
    });

    test('a bright plain top (studio paper, sky) chooses A: the masthead '
        'would need a heavy scrim over the picture', () {
      final check = _check(
        _analyse((x, y) => y < 29 ? const [235, 235, 238] : _quietTop(x, y)),
      );
      expect(check.permitted, isFalse, reason: '$check');
      expect(check.reason, contains('bright'));
    });

    test('a subject sitting low, under the text, chooses A', () {
      final check = _check(
        _analyse((x, y) => y >= 42 && x >= 12 && x < 36 ? _busy(x, y) : _night),
      );
      expect(check.permitted, isFalse, reason: '$check');
    });

    test('an even wash with nothing standing out chooses A', () {
      final check = _check(_analyse((x, y) => [20 + y, 24 + y, 40 + y]));
      expect(check.permitted, isFalse, reason: '$check');
    });

    test('unmeasured artwork chooses A', () {
      final check = checkTopAnchor(
        rows: null,
        pictureHeight: _width,
        clearLine: _clearLine,
        textTop: _textTop,
        unit: _unit,
      );
      expect(check.permitted, isFalse);
      expect(check.reason, 'unmeasured');
    });

    test('deterministic', () {
      final a = _analyse(_quietTop).rows!;
      final b = _analyse(_quietTop).rows!;
      expect(a.detail, b.detail);
      expect(a.subject, b.subject);
      expect(a.luminance, b.luminance);
      expect(a.subject.fold(0.0, (s, v) => s + v), closeTo(1, 1e-9));
    });
  });

  group('placeCoverHero (Song and Album)', () {
    ArtworkFrame base() => frameCoverArtwork(
      width: _width,
      band: 538,
      clearLine: _clearLine,
      textTop: _textTop,
      framing: ArtworkFraming.unknown,
      composition: ArtworkComposition.adaptive,
      stacked: false,
      unit: _unit,
    );

    test('C: from the top edge, at the cover width (enlarged only to reach '
        'the text, never past the Option A level)', () {
      final analysis = _analyse(_quietTop);
      final placed = placeCoverHero(
        base: base(),
        width: _width,
        band: 538,
        clearLine: _clearLine,
        textTop: _textTop,
        framing: analysis.framing,
        rows: analysis.rows,
        stacked: false,
        unit: _unit,
      );
      expect(placed.placement, CoverHeroPlacement.topAnchored);
      final art = placed.frame.art;
      expect(art.top, 0);
      expect(art.width, art.height);
      expect(art.width, inInclusiveRange(_width, _width * 1.1 + 1e-9));
      expect(_width / art.width, greaterThanOrEqualTo(0.9));
      expect(placed.frame.fadeTop, 0, reason: 'nothing above it to fade into');
    });

    test('A (the default): enlarged 1.1x, raised so the letters stand on at '
        'most the unmeasured top fifth, centred', () {
      final placed = placeCoverHero(
        base: base(),
        width: _width,
        band: 538,
        clearLine: _clearLine,
        textTop: _textTop,
        framing: ArtworkFraming.unknown,
        rows: null,
        stacked: false,
        unit: _unit,
      );
      expect(placed.placement, CoverHeroPlacement.enlargedFill);
      final art = placed.frame.art;
      expect(
        art.width,
        closeTo(_width * MagazineCoverView.heroFillScale, 1e-9),
      );
      expect(art.width, art.height);
      expect(art.left + art.right, closeTo(_width, 1e-9), reason: 'centred');
      expect(
        _clearLine - art.top,
        closeTo(MagazineCoverView.fallbackInkShare * art.width, 1e-6),
      );
      expect(art.top, greaterThan(0));
      expect(placed.frame.fadeTop, greaterThan(0), reason: 'dissolves');
    });

    test('A never sits lower than the 1.4 frame, never above the top', () {
      final analysis = _analyse(
        (x, y) => y >= 4 && y < 9 ? _busy(x, y) : _quietTop(x, y),
      );
      for (final textTop in [260.0, 330.0, 420.0]) {
        final b = base();
        final placed = placeCoverHero(
          base: b,
          width: _width,
          band: 538,
          clearLine: _clearLine,
          textTop: textTop,
          framing: analysis.framing,
          rows: analysis.rows,
          stacked: false,
          unit: _unit,
        );
        expect(placed.placement, CoverHeroPlacement.enlargedFill);
        expect(placed.frame.art.top, lessThanOrEqualTo(b.art.top + 1e-9));
        expect(placed.frame.art.top, greaterThanOrEqualTo(0));
      }
    });
  });

  test('ArtworkRows: band ranges are inclusive of partly covered bands', () {
    final rows = _analyse(_quietTop).rows!;
    expect(rows.subjectIn(0, 1), closeTo(1, 1e-9));
    expect(rows.subjectIn(0, 28 / 48), lessThan(0.05));
    expect(rows.detailIn(0, 0.5), lessThanOrEqualTo(0.01));
    expect(rows.detailIn(0.6, 0.8), greaterThan(0.13));
    expect(rows.aspect, 1);
    expect(rows.luminanceAt(0.1), lessThan(0.02));
  });
}

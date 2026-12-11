import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'trophy_catalog.dart';

/// The Trophy Case's award objects and shelves, drawn in layers (2.5D):
/// metal gradients for curvature, a few highlights for light, shadows for
/// depth. Nothing here holds a name, number or picture: artwork is a
/// widget placed in [TrophyGeometry.artworkRect], text is on the shelf's
/// nameplates.

/// The fixed metals. Trophies keep their materials in every theme; the
/// case around them follows the theme.
abstract final class TrophyMetals {
  static const gold = [
    Color(0xFF6E4F0E),
    Color(0xFFC8962B),
    Color(0xFFFFF0B0),
    Color(0xFFE2B84E),
    Color(0xFF7A5A12),
  ];
  static const silver = [
    Color(0xFF4C535B),
    Color(0xFFA9B1BA),
    Color(0xFFFFFFFF),
    Color(0xFFCDD3DA),
    Color(0xFF5E6670),
  ];
  static const bronze = [
    Color(0xFF4A2A12),
    Color(0xFF9A5F2E),
    Color(0xFFF0C08A),
    Color(0xFFC2834A),
    Color(0xFF5A3418),
  ];
  static const lacquer = [Color(0xFF34343A), Color(0xFF0E0E10)];
  static const walnut = [Color(0xFF5A3C24), Color(0xFF2B1B0E)];

  /// The brass of a shelf nameplate and the ink engraved on it
  /// (contrast above 7:1).
  static const plate = [Color(0xFFE4C98A), Color(0xFFC9A45C)];
  static const plateInk = Color(0xFF2A1E0A);
  static const plateInkSoft = Color(0xFF4A3816);
}

/// Where an object's artwork sits, as fractions of its box.
class TrophyGeometry {
  const TrophyGeometry._(this.center, this.extent, {this.circular = true});

  /// The artwork's centre.
  final Offset center;

  /// Its width (and height), as a fraction of the box's width.
  final double extent;
  final bool circular;

  /// The objects are a little taller than wide.
  static const double aspect = 1.1;

  static TrophyGeometry of(TrophyForm form) => switch (form) {
    TrophyForm.cup => const TrophyGeometry._(Offset(0.5, 0.31), 0.30),
    TrophyForm.goldRecord => const TrophyGeometry._(Offset(0.5, 0.44), 0.24),
    TrophyForm.statuette => const TrophyGeometry._(Offset(0.5, 0.66), 0.24),
    TrophyForm.crystal => const TrophyGeometry._(
      Offset(0.5, 0.53),
      0.34,
      circular: false,
    ),
    TrophyForm.medallion => const TrophyGeometry._(Offset(0.5, 0.40), 0.40),
    TrophyForm.plaque => const TrophyGeometry._(
      Offset(0.5, 0.38),
      0.36,
      circular: false,
    ),
  };

  Rect artworkRect(Size size) {
    final side = size.width * extent;
    return Rect.fromCenter(
      center: Offset(size.width * center.dx, size.height * center.dy),
      width: side,
      height: side,
    );
  }
}

Shader _metal(List<Color> colors, Rect rect, {bool vertical = false}) =>
    LinearGradient(
      begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
      end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
      colors: colors,
      // Five-tone metals have their light at fixed places.
      stops: colors.length == 5 ? const [0, 0.28, 0.42, 0.62, 1] : null,
    ).createShader(rect);

Paint _fill(Shader shader) => Paint()
  ..shader = shader
  ..isAntiAlias = true;

/// The object behind its artwork.
class TrophyBackPainter extends CustomPainter {
  const TrophyBackPainter({required this.form, required this.crystalTint});

  final TrophyForm form;

  /// The theme's accent, for the crystal's tint.
  final Color crystalTint;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    _contactShadow(canvas, w, h);
    switch (form) {
      case TrophyForm.cup:
        _cup(canvas, w, h);
      case TrophyForm.goldRecord:
        _goldRecord(canvas, w, h);
      case TrophyForm.statuette:
        _statuette(canvas, w, h);
      case TrophyForm.crystal:
        _crystal(canvas, w, h);
      case TrophyForm.medallion:
        _medallion(canvas, w, h);
      case TrophyForm.plaque:
        _plaque(canvas, w, h);
    }
  }

  /// The soft shadow where the object meets the shelf.
  void _contactShadow(Canvas canvas, double w, double h) {
    final rect = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.985),
      width: w * 0.86,
      height: h * 0.06,
    );
    canvas.drawOval(
      rect,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
  }

  void _plinth(Canvas canvas, Rect rect, {List<Color>? band}) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height * 0.12)),
      _fill(_metal(TrophyMetals.lacquer, rect, vertical: true)),
    );
    // Top edge catching the light.
    canvas.drawLine(
      rect.topLeft + Offset(rect.height * 0.12, 1),
      rect.topRight + Offset(-rect.height * 0.12, 1),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = 1,
    );
    if (band != null) {
      final bandRect = Rect.fromLTWH(
        rect.left,
        rect.top + rect.height * 0.30,
        rect.width,
        rect.height * 0.14,
      );
      canvas.drawRect(bandRect, _fill(_metal(band, bandRect)));
    }
  }

  void _cup(Canvas canvas, double w, double h) {
    final gold = TrophyMetals.gold;
    _plinth(
      canvas,
      Rect.fromLTRB(w * 0.22, h * 0.82, w * 0.78, h * 0.98),
      band: gold,
    );
    final step = Rect.fromLTRB(w * 0.31, h * 0.76, w * 0.69, h * 0.82);
    canvas.drawRect(step, _fill(_metal(gold, step)));
    final stem = Path()
      ..moveTo(w * 0.45, h * 0.58)
      ..lineTo(w * 0.55, h * 0.58)
      ..quadraticBezierTo(w * 0.52, h * 0.68, w * 0.60, h * 0.76)
      ..lineTo(w * 0.40, h * 0.76)
      ..quadraticBezierTo(w * 0.48, h * 0.68, w * 0.45, h * 0.58)
      ..close();
    canvas.drawPath(stem, _fill(_metal(gold, stem.getBounds())));
    final knob = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.64),
      width: w * 0.15,
      height: h * 0.045,
    );
    canvas.drawOval(knob, _fill(_metal(gold, knob)));

    // Handles, behind the bowl's edge.
    final handle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.035
      ..strokeCap = StrokeCap.round
      ..shader = _metal(gold, Rect.fromLTWH(0, 0, w, h));
    for (final mirror in [false, true]) {
      double x(double f) => mirror ? w * (1 - f) : w * f;
      canvas.drawPath(
        Path()
          ..moveTo(x(0.21), h * 0.15)
          ..cubicTo(x(0.02), h * 0.13, x(0.02), h * 0.38, x(0.27), h * 0.44),
        handle,
      );
    }

    final bowl = Path()
      ..moveTo(w * 0.17, h * 0.10)
      ..cubicTo(w * 0.15, h * 0.40, w * 0.30, h * 0.58, w * 0.45, h * 0.59)
      ..lineTo(w * 0.55, h * 0.59)
      ..cubicTo(w * 0.70, h * 0.58, w * 0.85, h * 0.40, w * 0.83, h * 0.10)
      ..close();
    canvas.drawPath(bowl, _fill(_metal(gold, bowl.getBounds())));
    // A long vertical gleam on the bowl's lit side.
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.25, h * 0.14)
        ..quadraticBezierTo(w * 0.24, h * 0.36, w * 0.33, h * 0.50)
        ..lineTo(w * 0.36, h * 0.48)
        ..quadraticBezierTo(w * 0.29, h * 0.34, w * 0.29, h * 0.14)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
    final rim = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.10),
      width: w * 0.66,
      height: h * 0.07,
    );
    canvas.drawOval(rim, Paint()..color = const Color(0xFF4A3608));
    canvas.drawOval(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02
        ..shader = _metal(gold, rim),
    );
    _bezel(canvas, w, h, TrophyForm.cup, gold);
  }

  void _goldRecord(Canvas canvas, double w, double h) {
    final frame = Rect.fromLTRB(w * 0.08, h * 0.04, w * 0.92, h * 0.97);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, Radius.circular(w * 0.02)),
      _fill(_metal(TrophyMetals.walnut, frame, vertical: true)),
    );
    final bevel = frame.deflate(w * 0.035);
    canvas.drawRect(bevel, _fill(_metal(TrophyMetals.gold, bevel)));
    final mat = bevel.deflate(w * 0.018);
    canvas.drawRect(
      mat,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF26262A), Color(0xFF111113)],
        ).createShader(mat),
    );
    final center = Offset(w * 0.5, h * 0.44);
    final radius = w * 0.31;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = SweepGradient(
          center: Alignment.center,
          colors: const [
            Color(0xFFB8892A),
            Color(0xFFFFF0B0),
            Color(0xFFC8962B),
            Color(0xFF8C6618),
            Color(0xFFFFE9A0),
            Color(0xFFB8892A),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = const Color(0xFF6E4F0E).withValues(alpha: 0.55);
    for (var r = radius * 0.46; r < radius * 0.97; r += radius * 0.06) {
      canvas.drawCircle(center, r, groove);
    }
    // A small engraved plate under the disc.
    final tag = Rect.fromLTRB(w * 0.32, h * 0.82, w * 0.68, h * 0.87);
    canvas.drawRect(tag, _fill(_metal(TrophyMetals.gold, tag)));
    _bezel(canvas, w, h, TrophyForm.goldRecord, TrophyMetals.gold);
  }

  void _statuette(Canvas canvas, double w, double h) {
    final silver = TrophyMetals.silver;
    _plinth(
      canvas,
      Rect.fromLTRB(w * 0.20, h * 0.86, w * 0.80, h * 0.98),
      band: silver,
    );
    final collar = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.86),
      width: w * 0.46,
      height: h * 0.05,
    );
    canvas.drawOval(collar, _fill(_metal(silver, collar)));
    final pole = Rect.fromLTRB(w * 0.475, h * 0.38, w * 0.525, h * 0.86);
    canvas.drawRect(pole, _fill(_metal(silver, pole)));
    final yoke = Path()
      ..moveTo(w * 0.36, h * 0.30)
      ..quadraticBezierTo(w * 0.36, h * 0.42, w * 0.5, h * 0.42)
      ..quadraticBezierTo(w * 0.64, h * 0.42, w * 0.64, h * 0.30);
    canvas.drawPath(
      yoke,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.025
        ..shader = _metal(silver, Rect.fromLTWH(0, 0, w, h)),
    );
    final head = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.37, h * 0.05, w * 0.63, h * 0.36),
      Radius.circular(w * 0.13),
    );
    canvas.drawRRect(head, _fill(_metal(silver, head.outerRect)));
    final grille = Paint()
      ..color = const Color(0xFF3A4048).withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    for (var y = h * 0.09; y < h * 0.25; y += h * 0.022) {
      canvas.drawLine(Offset(w * 0.39, y), Offset(w * 0.61, y), grille);
    }
    final band = Rect.fromLTRB(w * 0.37, h * 0.26, w * 0.63, h * 0.29);
    canvas.drawRect(band, _fill(_metal(TrophyMetals.gold, band)));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.41, h * 0.07, w * 0.445, h * 0.33),
        Radius.circular(w * 0.02),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.4),
    );
    _bezel(canvas, w, h, TrophyForm.statuette, silver);
  }

  Path _crystalPath(double w, double h) => Path()
    ..moveTo(w * 0.5, h * 0.02)
    ..lineTo(w * 0.80, h * 0.20)
    ..lineTo(w * 0.76, h * 0.86)
    ..lineTo(w * 0.24, h * 0.86)
    ..lineTo(w * 0.20, h * 0.20)
    ..close();

  void _crystal(Canvas canvas, double w, double h) {
    _plinth(
      canvas,
      Rect.fromLTRB(w * 0.17, h * 0.86, w * 0.83, h * 0.98),
      band: TrophyMetals.silver,
    );
    final glass = _crystalPath(w, h);
    canvas.drawPath(
      glass,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Color.lerp(
              Colors.white,
              crystalTint,
              0.55,
            )!.withValues(alpha: 0.26),
            Colors.white.withValues(alpha: 0.12),
            Color.lerp(
              Colors.white,
              crystalTint,
              0.35,
            )!.withValues(alpha: 0.30),
          ],
        ).createShader(glass.getBounds()),
    );
  }

  void _medallion(Canvas canvas, double w, double h) {
    final pedestal = Path()
      ..moveTo(w * 0.32, h * 0.78)
      ..lineTo(w * 0.68, h * 0.78)
      ..lineTo(w * 0.76, h * 0.98)
      ..lineTo(w * 0.24, h * 0.98)
      ..close();
    canvas.drawPath(
      pedestal,
      _fill(_metal(TrophyMetals.lacquer, pedestal.getBounds(), vertical: true)),
    );
    final cap = Rect.fromLTRB(w * 0.30, h * 0.76, w * 0.70, h * 0.80);
    canvas.drawRect(cap, _fill(_metal(TrophyMetals.gold, cap)));
    // Two struts hold the medal above the pedestal.
    final strut = Paint()
      ..strokeWidth = w * 0.03
      ..strokeCap = StrokeCap.round
      ..shader = _metal(TrophyMetals.gold, Rect.fromLTWH(0, 0, w, h));
    canvas.drawLine(
      Offset(w * 0.40, h * 0.62),
      Offset(w * 0.38, h * 0.77),
      strut,
    );
    canvas.drawLine(
      Offset(w * 0.60, h * 0.62),
      Offset(w * 0.62, h * 0.77),
      strut,
    );

    final center = Offset(w * 0.5, h * 0.40);
    final outer = w * 0.34;
    final medal = Rect.fromCircle(center: center, radius: outer);
    canvas.drawCircle(
      center,
      outer,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          colors: const [
            Color(0xFFFFF2C0),
            Color(0xFFE2B84E),
            Color(0xFF9C7418),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(medal),
    );
    final ridge = Paint()
      ..color = const Color(0xFF6E4F0E).withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var i = 0; i < 48; i++) {
      final a = i * math.pi * 2 / 48;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        center + dir * (outer * 0.88),
        center + dir * (outer * 0.98),
        ridge,
      );
    }
    canvas.drawCircle(
      center,
      outer * 0.82,
      Paint()
        ..shader = _metal(
          TrophyMetals.gold,
          Rect.fromCircle(center: center, radius: outer * 0.82),
        ),
    );
    _bezel(canvas, w, h, TrophyForm.medallion, TrophyMetals.gold);
  }

  void _plaque(Canvas canvas, double w, double h) {
    final board = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.10, h * 0.04, w * 0.90, h * 0.97),
      Radius.circular(w * 0.05),
    );
    canvas.drawRRect(
      board,
      _fill(_metal(TrophyMetals.walnut, board.outerRect, vertical: true)),
    );
    canvas.drawRRect(
      board.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.18),
    );
    final plate = Rect.fromLTRB(w * 0.18, h * 0.12, w * 0.82, h * 0.89);
    canvas.drawRect(plate, _fill(_metal(TrophyMetals.bronze, plate)));
    canvas.drawRect(
      plate,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF3A200C),
    );
    // Engraved lines: a dark cut with a lit lower lip.
    for (final (y, f) in [(0.66, 0.46), (0.73, 0.36), (0.80, 0.26)]) {
      final half = w * f / 2;
      final a = Offset(w * 0.5 - half, h * y);
      final b = Offset(w * 0.5 + half, h * y);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = const Color(0xFF3A200C)
          ..strokeWidth = 2,
      );
      canvas.drawLine(
        a + const Offset(0, 1.5),
        b + const Offset(0, 1.5),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.30)
          ..strokeWidth = 0.8,
      );
    }
    for (final (x, y) in [
      (0.22, 0.16),
      (0.78, 0.16),
      (0.22, 0.85),
      (0.78, 0.85),
    ]) {
      final c = Offset(w * x, h * y);
      canvas.drawCircle(c, w * 0.018, Paint()..color = const Color(0xFF3A200C));
      canvas.drawCircle(
        c - Offset(w * 0.004, w * 0.004),
        w * 0.009,
        Paint()..color = const Color(0xFFF0C08A),
      );
    }
    final art = TrophyGeometry.of(TrophyForm.plaque).artworkRect(Size(w, h));
    canvas.drawRect(
      art.inflate(w * 0.02),
      Paint()..color = const Color(0xFF3A200C),
    );
  }

  /// A metal ring the artwork is set into.
  void _bezel(
    Canvas canvas,
    double w,
    double h,
    TrophyForm form,
    List<Color> metal,
  ) {
    final art = TrophyGeometry.of(form).artworkRect(Size(w, h));
    final ring = art.inflate(w * 0.03);
    canvas.drawOval(ring, _fill(_metal(metal, ring)));
    canvas.drawOval(
      art.inflate(w * 0.006),
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(TrophyBackPainter old) =>
      old.form != form || old.crystalTint != crystalTint;
}

/// What lies over the artwork: the glass of the crystal, the shine on a
/// framed record, a ring's edge.
class TrophyFrontPainter extends CustomPainter {
  const TrophyFrontPainter({required this.form});

  final TrophyForm form;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final geometry = TrophyGeometry.of(form);
    final art = geometry.artworkRect(size);
    switch (form) {
      case TrophyForm.crystal:
        final glass = Path()
          ..moveTo(w * 0.5, h * 0.02)
          ..lineTo(w * 0.80, h * 0.20)
          ..lineTo(w * 0.76, h * 0.86)
          ..lineTo(w * 0.24, h * 0.86)
          ..lineTo(w * 0.20, h * 0.20)
          ..close();
        canvas.drawPath(
          glass,
          Paint()..color = Colors.white.withValues(alpha: 0.10),
        );
        // Facets and edges.
        final edge = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = Colors.white.withValues(alpha: 0.65);
        canvas.drawPath(glass, edge);
        final facet = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = Colors.white.withValues(alpha: 0.35);
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.20, h * 0.20)
            ..lineTo(w * 0.5, h * 0.27)
            ..lineTo(w * 0.80, h * 0.20)
            ..moveTo(w * 0.5, h * 0.02)
            ..lineTo(w * 0.5, h * 0.27)
            ..moveTo(w * 0.5, h * 0.27)
            ..lineTo(w * 0.5, h * 0.86),
          facet,
        );
        // A diagonal flash across the glass.
        canvas.save();
        canvas.clipPath(glass);
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.18, h * 0.46)
            ..lineTo(w * 0.62, h * 0.10)
            ..lineTo(w * 0.70, h * 0.16)
            ..lineTo(w * 0.24, h * 0.56)
            ..close(),
          Paint()..color = Colors.white.withValues(alpha: 0.22),
        );
        canvas.restore();
      case TrophyForm.goldRecord:
        final frame = Rect.fromLTRB(w * 0.14, h * 0.10, w * 0.86, h * 0.91);
        canvas.save();
        canvas.clipRect(frame);
        canvas.drawPath(
          Path()
            ..moveTo(frame.left, frame.top + frame.height * 0.30)
            ..lineTo(frame.left + frame.width * 0.45, frame.top)
            ..lineTo(frame.left + frame.width * 0.62, frame.top)
            ..lineTo(frame.left, frame.top + frame.height * 0.48)
            ..close(),
          Paint()..color = Colors.white.withValues(alpha: 0.08),
        );
        canvas.restore();
        _ring(canvas, art, w, const Color(0xFFE2B84E));
      case TrophyForm.plaque:
        canvas.drawRect(
          art,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = const Color(0xFFF0C08A).withValues(alpha: 0.7),
        );
      case TrophyForm.cup:
      case TrophyForm.medallion:
        _ring(canvas, art, w, const Color(0xFFFFE9A0));
      case TrophyForm.statuette:
        _ring(canvas, art, w, const Color(0xFFFFFFFF));
    }
  }

  void _ring(Canvas canvas, Rect art, double w, Color light) {
    canvas.drawOval(
      art,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..color = light.withValues(alpha: 0.85),
    );
    // A short specular arc, upper left.
    canvas.drawArc(
      art.deflate(w * 0.02),
      math.pi * 1.05,
      math.pi * 0.35,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(TrophyFrontPainter old) => old.form != form;
}

/// One shelf of the case: a recessed niche of the back wall, the shelf's
/// top surface (where the objects stand, at [standY]) and its front face,
/// which carries the nameplates, then the shadow it casts.
class TrophyShelfPainter extends CustomPainter {
  const TrophyShelfPainter({
    required this.standY,
    required this.wall,
    required this.lip,
  });

  /// Where the objects' bases meet the shelf.
  final double standY;

  /// The case's back wall (from the theme's background).
  final Color wall;

  /// A thin line of the theme's accent along the shelf's lit edge.
  final Color lip;

  static const double topDepth = 12;
  static const double shadowHeight = 14;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final niche = Rect.fromLTWH(0, 0, w, standY);
    canvas.drawRect(
      niche,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(wall, Colors.black, 0.42)!,
            Color.lerp(wall, Colors.black, 0.18)!,
          ],
        ).createShader(niche),
    );
    // The niche's ceiling throws a shadow onto the wall.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, 18),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.45),
            Colors.black.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, 18)),
    );

    // Top surface, seen from slightly above: lighter at the front.
    final top = Path()
      ..moveTo(6, standY - topDepth * 0.35)
      ..lineTo(w - 6, standY - topDepth * 0.35)
      ..lineTo(w, standY + topDepth * 0.65)
      ..lineTo(0, standY + topDepth * 0.65)
      ..close();
    canvas.drawPath(
      top,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4A321E), Color(0xFF7A5634)],
        ).createShader(top.getBounds()),
    );
    final frontTop = standY + topDepth * 0.65;
    final frontBottom = size.height - shadowHeight;
    final front = Rect.fromLTRB(0, frontTop, w, frontBottom);
    canvas.drawRect(
      front,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4A3019), Color(0xFF2E1D0E), Color(0xFF22150A)],
          stops: [0, 0.6, 1],
        ).createShader(front),
    );
    // The lit front edge and the theme's accent line beneath it.
    canvas.drawLine(
      Offset(0, frontTop + 0.5),
      Offset(w, frontTop + 0.5),
      Paint()
        ..color = const Color(0xFFB08A5E)
        ..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(0, frontTop + 2.5),
      Offset(w, frontTop + 2.5),
      Paint()
        ..color = lip
        ..strokeWidth = 1.2,
    );
    // Wood grain, very faint.
    final grain = Paint()
      ..color = Colors.black.withValues(alpha: 0.10)
      ..strokeWidth = 0.6;
    for (var y = frontTop + 7; y < frontBottom - 3; y += 6) {
      canvas.drawLine(Offset(0, y), Offset(w, y + 1.5), grain);
    }
    final shadow = Rect.fromLTRB(0, frontBottom, w, size.height);
    canvas.drawRect(
      shadow,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.42),
            Colors.black.withValues(alpha: 0),
          ],
        ).createShader(shadow),
    );
  }

  @override
  bool shouldRepaint(TrophyShelfPainter old) =>
      old.standY != standY || old.wall != wall || old.lip != lip;
}

/// The light falling on one object from the case's lamp; brighter while
/// the object is pointed at, focused or pressed.
class TrophySpotlightPainter extends CustomPainter {
  const TrophySpotlightPainter({required this.intensity});

  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -1.05),
          radius: 1.05,
          colors: [
            Colors.white.withValues(alpha: 0.10 + 0.14 * intensity),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(TrophySpotlightPainter old) => old.intensity != intensity;
}

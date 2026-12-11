import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'trophy_catalog.dart';

/// The Trophy Case's award objects and cabinet, drawn in layers (2.5D):
/// metal shaded for its curvature, highlights where the light catches it,
/// shadows for depth. Nothing here holds a name, number or picture: a
/// holder's artwork is a widget placed in [TrophyGeometry.artworkRect],
/// text is on the plaques. Everything is drawn once per size and kept
/// (each object sits behind a RepaintBoundary); nothing animates here.

/// The fixed materials. Awards keep them in every theme; the cabinet's
/// back wall and accent follow the theme.
abstract final class TrophyMetals {
  /// Across a polished cylinder: shadowed edge, body, highlight, a hot
  /// specular line, body, core shadow, reflected light, edge.
  static const gold = [
    Color(0xFF4E3507),
    Color(0xFF9C6E17),
    Color(0xFFE4BC55),
    Color(0xFFFFF4C8),
    Color(0xFFD5A33B),
    Color(0xFF7C5610),
    Color(0xFFC49733),
    Color(0xFF5A3D09),
  ];
  static const silver = [
    Color(0xFF3B4148),
    Color(0xFF8D96A0),
    Color(0xFFD9DEE4),
    Color(0xFFFFFFFF),
    Color(0xFFB9C0C8),
    Color(0xFF5D656E),
    Color(0xFFA3ABB4),
    Color(0xFF424850),
  ];
  static const bronze = [
    Color(0xFF3E220C),
    Color(0xFF85502A),
    Color(0xFFD59A63),
    Color(0xFFFFE0BC),
    Color(0xFFB9783F),
    Color(0xFF6A3E1C),
    Color(0xFFA56C3C),
    Color(0xFF45260E),
  ];

  /// Gloss-black lacquer for bases, across a block's face.
  static const lacquer = [
    Color(0xFF09090B),
    Color(0xFF1E1E23),
    Color(0xFF45454D),
    Color(0xFF1A1A1E),
    Color(0xFF0B0B0D),
  ];
  static const walnut = [Color(0xFF6B4528), Color(0xFF3A2212)];

  static const _stops8 = [0.0, 0.12, 0.28, 0.36, 0.52, 0.78, 0.9, 1.0];

  /// The brass of a plaque and the ink engraved on it (contrast above
  /// 7:1 on every part of the plate).
  static const plate = [Color(0xFFEBD59E), Color(0xFFCDA963)];
  static const plateEdge = Color(0xFF8A6A2C);
  static const plateInk = Color(0xFF261A07);
  static const plateInkSoft = Color(0xFF453310);
}

/// Where an object's artwork sits, as fractions of its box.
class TrophyGeometry {
  const TrophyGeometry._(this.center, this.extent, {this.circular = true});

  /// The artwork's centre.
  final Offset center;

  /// Its width (and height), as a fraction of the box's width.
  final double extent;
  final bool circular;

  /// Every object's box is a little taller than wide.
  static const double aspect = 1.1;

  static TrophyGeometry of(TrophyForm form) => switch (form) {
    TrophyForm.cup => const TrophyGeometry._(Offset(0.5, 0.285), 0.29),
    // A generous label, so the holder reads at shelf size.
    TrophyForm.goldRecord => const TrophyGeometry._(Offset(0.5, 0.40), 0.31),
    TrophyForm.statuette => const TrophyGeometry._(Offset(0.5, 0.745), 0.26),
    TrophyForm.crystal => const TrophyGeometry._(
      Offset(0.5, 0.47),
      0.32,
      circular: false,
    ),
    TrophyForm.medallion => const TrophyGeometry._(Offset(0.5, 0.40), 0.31),
    TrophyForm.plaque => const TrophyGeometry._(
      Offset(0.5, 0.37),
      0.40,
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

/// Metal shaded across [rect] as a cylinder: light from the upper left.
Shader _cylinder(List<Color> metal, Rect rect) => LinearGradient(
  colors: metal,
  stops: metal.length == 8 ? TrophyMetals._stops8 : null,
).createShader(rect);

/// Metal on a surface facing up: bright at the back, darker to the front.
Shader _topLit(List<Color> metal, Rect rect) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [metal[3], metal[2], metal[4], metal[5]],
  stops: const [0, 0.3, 0.7, 1],
).createShader(rect);

/// Metal lit from the upper left on a flat or domed face.
Shader _diagonal(List<Color> metal, Rect rect) => LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [metal[3], metal[2], metal[1], metal[5], metal[6], metal[0]],
  stops: const [0, 0.2, 0.45, 0.7, 0.85, 1],
).createShader(rect);

Paint _shade(Shader shader) => Paint()
  ..shader = shader
  ..isAntiAlias = true;

Paint _line(Color color, double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..color = color
  ..isAntiAlias = true;

/// A soft vertical gleam inside [rect]: transparent at both edges.
Paint _gleam(Rect rect, double alpha) => Paint()
  ..shader = LinearGradient(
    colors: [
      Colors.white.withValues(alpha: 0),
      Colors.white.withValues(alpha: alpha),
      Colors.white.withValues(alpha: 0),
    ],
  ).createShader(rect);

/// The object behind its artwork.
class TrophyBackPainter extends CustomPainter {
  const TrophyBackPainter({required this.form, required this.crystalTint});

  final TrophyForm form;

  /// The theme's accent, a faint tint in the crystal.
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
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.985),
        width: w * 0.80,
        height: h * 0.05,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
    );
  }

  /// A gloss-black block with a metal trim and a small engraved plate:
  /// the base every standing award shares.
  void _base(Canvas canvas, Rect rect, List<Color> trim) {
    final top = Rect.fromLTRB(
      rect.left + rect.width * 0.03,
      rect.top - rect.height * 0.16,
      rect.right - rect.width * 0.03,
      rect.top,
    );
    // The top face, seen from a little above.
    canvas.drawPath(
      Path()
        ..moveTo(top.left, top.top)
        ..lineTo(top.right, top.top)
        ..lineTo(rect.right, rect.top)
        ..lineTo(rect.left, rect.top)
        ..close(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3A3A40), Color(0xFF202024)],
        ).createShader(top),
    );
    canvas.drawRect(rect, _shade(_cylinder(TrophyMetals.lacquer, rect)));
    canvas.drawLine(
      rect.topLeft,
      rect.topRight,
      _line(Colors.white.withValues(alpha: 0.28), 0.8),
    );
    final band = Rect.fromLTWH(
      rect.left,
      rect.top + rect.height * 0.14,
      rect.width,
      math.max(1.2, rect.height * 0.07),
    );
    canvas.drawRect(band, _shade(_cylinder(trim, band)));
    final plate = Rect.fromCenter(
      center: Offset(rect.center.dx, rect.top + rect.height * 0.60),
      width: rect.width * 0.42,
      height: rect.height * 0.36,
    );
    canvas.drawRect(plate, _shade(_diagonal(trim, plate)));
    final engraving = _line(Colors.black.withValues(alpha: 0.45), 0.7);
    for (final f in [0.38, 0.66]) {
      final y = plate.top + plate.height * f;
      final inset = plate.width * (f < 0.5 ? 0.16 : 0.28);
      canvas.drawLine(
        Offset(plate.left + inset, y),
        Offset(plate.right - inset, y),
        engraving,
      );
    }
  }

  // ---------------------------------------------------------------- cup

  void _cup(Canvas canvas, double w, double h) {
    final gold = TrophyMetals.gold;
    _base(
      canvas,
      Rect.fromLTRB(w * 0.27, h * 0.875, w * 0.73, h * 0.985),
      gold,
    );

    // A domed foot, flaring to its rim.
    final foot = Path()
      ..moveTo(w * 0.33, h * 0.862)
      ..cubicTo(w * 0.35, h * 0.80, w * 0.44, h * 0.795, w * 0.466, h * 0.755)
      ..lineTo(w * 0.534, h * 0.755)
      ..cubicTo(w * 0.56, h * 0.795, w * 0.65, h * 0.80, w * 0.67, h * 0.862)
      ..close();
    canvas.drawPath(foot, _shade(_cylinder(gold, foot.getBounds())));
    final footRim = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.862),
      width: w * 0.36,
      height: h * 0.022,
    );
    canvas.drawOval(footRim, _shade(_topLit(gold, footRim)));

    // A slender stem with a knop and a collar under the bowl.
    final stem = Rect.fromLTRB(w * 0.476, h * 0.585, w * 0.524, h * 0.76);
    canvas.drawRect(stem, _shade(_cylinder(gold, stem)));
    for (final (y, width, height) in [
      (0.69, 0.12, 0.034),
      (0.592, 0.14, 0.026),
    ]) {
      final r = Rect.fromCenter(
        center: Offset(w * 0.5, h * y),
        width: w * width,
        height: h * height,
      );
      canvas.drawOval(r, _shade(_cylinder(gold, r)));
      canvas.drawArc(
        r.deflate(0.6),
        math.pi * 1.1,
        math.pi * 0.5,
        false,
        _line(Colors.white.withValues(alpha: 0.5), 0.7),
      );
    }

    // Handles: fine ear-shaped loops, tucked behind the bowl.
    for (final mirror in [false, true]) {
      double x(double f) => mirror ? w * (1 - f) : w * f;
      final loop = Path()
        ..moveTo(x(0.215), h * 0.125)
        ..cubicTo(x(0.045), h * 0.095, x(0.035), h * 0.30, x(0.285), h * 0.385);
      canvas.drawPath(
        loop,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.03
          ..strokeCap = StrokeCap.round
          ..shader = _diagonal(gold, Rect.fromLTWH(0, 0, w, h * 0.45)),
      );
      canvas.drawPath(
        loop,
        _line(Colors.white.withValues(alpha: mirror ? 0.18 : 0.42), w * 0.007),
      );
    }

    // The bowl: a tulip, widest at the rim.
    final bowl = Path()
      ..moveTo(w * 0.20, h * 0.085)
      ..cubicTo(w * 0.195, h * 0.32, w * 0.33, h * 0.53, w * 0.462, h * 0.585)
      ..lineTo(w * 0.538, h * 0.585)
      ..cubicTo(w * 0.67, h * 0.53, w * 0.805, h * 0.32, w * 0.80, h * 0.085)
      ..close();
    final bowlBox = bowl.getBounds();
    canvas.drawPath(bowl, _shade(_cylinder(gold, bowlBox)));
    canvas.save();
    canvas.clipPath(bowl);
    // The rim's shadow on the bowl, and the bowl darkening underneath.
    canvas.drawRect(
      Rect.fromLTRB(0, h * 0.085, w, h * 0.15),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.38),
            Colors.black.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTRB(0, h * 0.085, w, h * 0.15)),
    );
    canvas.drawRect(
      Rect.fromLTRB(0, h * 0.40, w, h * 0.59),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.28),
          ],
        ).createShader(Rect.fromLTRB(0, h * 0.40, w, h * 0.59)),
    );
    // A long gleam that follows the bowl's curve, and reflected light on
    // its shadowed side.
    final gleam = Path()
      ..moveTo(w * 0.265, h * 0.12)
      ..cubicTo(w * 0.262, h * 0.30, w * 0.30, h * 0.43, w * 0.39, h * 0.52)
      ..lineTo(w * 0.425, h * 0.51)
      ..cubicTo(w * 0.35, h * 0.42, w * 0.318, h * 0.30, w * 0.325, h * 0.12)
      ..close();
    canvas.drawPath(gleam, _gleam(gleam.getBounds(), 0.75));
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.775, h * 0.12)
        ..cubicTo(w * 0.775, h * 0.30, w * 0.70, h * 0.45, w * 0.60, h * 0.53),
      _line(const Color(0xFFFFE6A0).withValues(alpha: 0.35), w * 0.012),
    );
    canvas.restore();
    canvas.drawPath(
      bowl,
      _line(const Color(0xFF3A2805).withValues(alpha: 0.6), 0.8),
    );

    // The rim: its lip in perspective, the dark inside of the cup behind.
    final rim = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.085),
      width: w * 0.62,
      height: h * 0.08,
    );
    canvas.drawOval(rim, _shade(_topLit(gold, rim)));
    final inside = rim.deflate(w * 0.022);
    canvas.drawOval(
      inside,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A1C04), Color(0xFF6A4A10), Color(0xFFB88A2A)],
          stops: [0, 0.6, 1],
        ).createShader(inside),
    );
    canvas.drawArc(
      rim,
      0.05 * math.pi,
      0.9 * math.pi,
      false,
      _line(const Color(0xFFFFF4C8).withValues(alpha: 0.9), 1.1),
    );

    _bezel(canvas, w, h, gold);
  }

  // -------------------------------------------------------- gold record

  void _goldRecord(Canvas canvas, double w, double h) {
    // The frame casts a shadow onto the case behind it.
    final frame = Rect.fromLTRB(w * 0.07, h * 0.025, w * 0.93, h * 0.955);
    canvas.drawRect(
      frame.shift(Offset(w * 0.012, h * 0.012)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    // A bevelled black moulding: each side lit by where it faces.
    final m = w * 0.065;
    final inner = frame.deflate(m);
    void side(List<Offset> points, Color color) => canvas.drawPath(
      Path()..addPolygon(points, true),
      Paint()..color = color,
    );
    side([
      frame.topLeft,
      frame.topRight,
      inner.topRight,
      inner.topLeft,
    ], const Color(0xFF3E3E45));
    side([
      frame.topLeft,
      inner.topLeft,
      inner.bottomLeft,
      frame.bottomLeft,
    ], const Color(0xFF2C2C32));
    side([
      frame.topRight,
      frame.bottomRight,
      inner.bottomRight,
      inner.topRight,
    ], const Color(0xFF151518));
    side([
      frame.bottomLeft,
      inner.bottomLeft,
      inner.bottomRight,
      frame.bottomRight,
    ], const Color(0xFF0C0C0E));
    canvas.drawRect(frame, _line(Colors.white.withValues(alpha: 0.16), 0.7));
    // A gold fillet inside the moulding.
    canvas.drawRect(
      inner.deflate(w * 0.006),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..shader = _diagonal(TrophyMetals.gold, inner),
    );
    // Black suede mount, lighter where the lamp falls.
    final mount = inner.deflate(w * 0.013);
    canvas.drawRect(
      mount,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.6),
          radius: 1.1,
          colors: [Color(0xFF2B2B31), Color(0xFF111114)],
        ).createShader(mount),
    );

    // The disc, lifted off the mount.
    final center = Offset(w * 0.5, h * 0.40);
    final radius = w * 0.305;
    final disc = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center + Offset(w * 0.008, h * 0.012),
      radius,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFE9C460), Color(0xFFC3922E), Color(0xFF9A6E19)],
          stops: [0.3, 0.75, 1],
        ).createShader(disc),
    );
    // Brushed reflections sweep around a turning disc.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = SweepGradient(
          transform: const GradientRotation(-math.pi / 5),
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.55),
            Colors.white.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(disc),
    );
    // Fine grooves, with the smooth lead-in and run-out bands.
    final step = math.max(1.1, radius * 0.028);
    var odd = false;
    for (var r = radius * 0.58; r < radius * 0.93; r += step) {
      canvas.drawCircle(
        center,
        r,
        _line(
          const Color(0xFF4E3507).withValues(alpha: odd ? 0.20 : 0.32),
          0.45,
        ),
      );
      odd = !odd;
    }
    canvas.drawCircle(
      center,
      radius * 0.95,
      _line(Colors.white.withValues(alpha: 0.25), 0.6),
    );
    canvas.drawCircle(
      center,
      radius - 0.4,
      _line(const Color(0xFF4E3507).withValues(alpha: 0.8), 0.8),
    );
    canvas.drawArc(
      disc.deflate(1),
      math.pi * 1.08,
      math.pi * 0.34,
      false,
      _line(Colors.white.withValues(alpha: 0.7), 1),
    );
    // The label's gold ring.
    final label = TrophyGeometry.of(
      TrophyForm.goldRecord,
    ).artworkRect(Size(w, h));
    canvas.drawOval(
      label.inflate(w * 0.018),
      _shade(_diagonal(TrophyMetals.gold, label.inflate(w * 0.018))),
    );
    canvas.drawOval(
      label.inflate(0.6),
      Paint()..color = const Color(0xFF1A1204),
    );

    // The certification plate beneath the disc.
    final plate = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.815),
      width: w * 0.40,
      height: h * 0.055,
    );
    canvas.drawRect(plate, _shade(_diagonal(TrophyMetals.gold, plate)));
    canvas.drawRect(plate, _line(const Color(0xFF4E3507), 0.6));
    for (final (f, inset) in [(0.38, 0.12), (0.68, 0.24)]) {
      final y = plate.top + plate.height * f;
      canvas.drawLine(
        Offset(plate.left + plate.width * inset, y),
        Offset(plate.right - plate.width * inset, y),
        _line(const Color(0xFF4E3507).withValues(alpha: 0.7), 0.6),
      );
    }
  }

  // ----------------------------------------------------------- statuette

  void _statuette(Canvas canvas, double w, double h) {
    final silver = TrophyMetals.silver;
    _base(
      canvas,
      Rect.fromLTRB(w * 0.22, h * 0.915, w * 0.78, h * 0.985),
      silver,
    );

    // A gloss-black column, its round top seen from above.
    final column = Rect.fromLTRB(w * 0.29, h * 0.60, w * 0.71, h * 0.905);
    canvas.drawRect(column, _shade(_cylinder(TrophyMetals.lacquer, column)));
    final bottom = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.905),
      width: column.width,
      height: h * 0.03,
    );
    canvas.drawOval(bottom, _shade(_cylinder(TrophyMetals.lacquer, bottom)));
    final band = Rect.fromLTRB(column.left, h * 0.865, column.right, h * 0.877);
    canvas.drawRect(band, _shade(_cylinder(TrophyMetals.gold, band)));
    final top = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.60),
      width: column.width,
      height: h * 0.045,
    );
    canvas.drawOval(
      top,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4A4A52), Color(0xFF1C1C20)],
        ).createShader(top),
    );
    canvas.drawOval(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..shader = _cylinder(TrophyMetals.gold, top),
    );
    final gleam = Rect.fromLTRB(w * 0.33, h * 0.62, w * 0.40, h * 0.89);
    canvas.drawRect(gleam, _gleam(gleam, 0.22));

    // The microphone: a slim stand, a yoke, the capsule.
    final rod = Rect.fromLTRB(w * 0.486, h * 0.41, w * 0.514, h * 0.60);
    canvas.drawRect(rod, _shade(_cylinder(silver, rod)));
    final mount = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.596),
      width: w * 0.12,
      height: h * 0.022,
    );
    canvas.drawOval(mount, _shade(_cylinder(silver, mount)));

    final yoke = Path()
      ..moveTo(w * 0.355, h * 0.215)
      ..cubicTo(w * 0.35, h * 0.37, w * 0.43, h * 0.415, w * 0.5, h * 0.415)
      ..cubicTo(w * 0.57, h * 0.415, w * 0.65, h * 0.37, w * 0.645, h * 0.215);
    canvas.drawPath(
      yoke,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.024
        ..strokeCap = StrokeCap.round
        ..shader = _diagonal(silver, Rect.fromLTWH(0, h * 0.2, w, h * 0.22)),
    );
    canvas.drawPath(
      yoke,
      _line(Colors.white.withValues(alpha: 0.45), w * 0.006),
    );

    final capsule = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.385, h * 0.035, w * 0.615, h * 0.345),
      Radius.circular(w * 0.115),
    );
    canvas.drawRRect(capsule, _shade(_cylinder(silver, capsule.outerRect)));
    // The grille: a fine woven mesh over the upper capsule.
    canvas.save();
    canvas.clipRRect(capsule);
    canvas.clipRect(Rect.fromLTRB(0, 0, w, h * 0.255));
    final mesh = _line(const Color(0xFF2A3036).withValues(alpha: 0.42), 0.55);
    final pitch = math.max(1.6, w * 0.02);
    for (var d = -h * 0.4; d < w; d += pitch) {
      canvas.drawLine(Offset(d, 0), Offset(d + h * 0.4, h * 0.4), mesh);
      canvas.drawLine(Offset(d + h * 0.4, 0), Offset(d, h * 0.4), mesh);
    }
    canvas.restore();
    // A gold band, the smooth lower body, the capsule's highlights.
    final ring = Rect.fromLTRB(w * 0.385, h * 0.255, w * 0.615, h * 0.278);
    canvas.drawRect(ring, _shade(_cylinder(TrophyMetals.gold, ring)));
    final streak = Rect.fromLTRB(w * 0.41, h * 0.05, w * 0.47, h * 0.33);
    canvas.drawRRect(
      RRect.fromRectAndRadius(streak, Radius.circular(w * 0.03)),
      _gleam(streak, 0.75),
    );
    canvas.drawRRect(capsule, _line(const Color(0xFF2A3036), 0.7));
    for (final x in [0.355, 0.645]) {
      final knob = Rect.fromCircle(
        center: Offset(w * x, h * 0.24),
        radius: w * 0.026,
      );
      canvas.drawOval(knob, _shade(_diagonal(silver, knob)));
    }

    _bezel(canvas, w, h, TrophyMetals.gold);
  }

  // ------------------------------------------------------------- crystal

  static List<Offset> _outline(double w, double h) => [
    Offset(w * 0.24, h * 0.17),
    Offset(w * 0.31, h * 0.045),
    Offset(w * 0.71, h * 0.13),
    Offset(w * 0.765, h * 0.245),
    Offset(w * 0.745, h * 0.825),
    Offset(w * 0.255, h * 0.825),
  ];

  static List<Offset> _face(double w, double h) => [
    Offset(w * 0.315, h * 0.195),
    Offset(w * 0.685, h * 0.265),
    Offset(w * 0.675, h * 0.80),
    Offset(w * 0.325, h * 0.80),
  ];

  void _crystal(Canvas canvas, double w, double h) {
    _base(
      canvas,
      Rect.fromLTRB(w * 0.20, h * 0.855, w * 0.80, h * 0.985),
      TrophyMetals.silver,
    );
    final o = _outline(w, h);
    final f = _face(w, h);
    final tint = crystalTint;
    void facet(List<Offset> points, List<Color> colors, Alignment begin) {
      final path = Path()..addPolygon(points, true);
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: begin,
            end: -begin,
            colors: colors,
          ).createShader(path.getBounds()),
      );
    }

    // The slab's faces, each catching the light differently.
    facet(
      [o[0], o[1], f[0], f[3], o[5]],
      [
        Colors.white.withValues(alpha: 0.42),
        Color.lerp(Colors.white, tint, 0.3)!.withValues(alpha: 0.16),
      ],
      Alignment.topLeft,
    );
    facet(
      [o[1], o[2], o[3], f[1], f[0]],
      [
        Colors.white.withValues(alpha: 0.62),
        Colors.white.withValues(alpha: 0.24),
      ],
      Alignment.topLeft,
    );
    facet(
      [o[3], o[4], f[2], f[1]],
      [
        Color.lerp(Colors.white, tint, 0.55)!.withValues(alpha: 0.26),
        Color.lerp(Colors.black, tint, 0.3)!.withValues(alpha: 0.32),
      ],
      Alignment.topRight,
    );
    facet(
      [f[3], f[2], o[4], o[5]],
      [
        Colors.white.withValues(alpha: 0.30),
        Colors.white.withValues(alpha: 0.10),
      ],
      Alignment.topCenter,
    );
    facet(f, [
      Colors.white.withValues(alpha: 0.20),
      Color.lerp(Colors.white, tint, 0.4)!.withValues(alpha: 0.08),
      Colors.white.withValues(alpha: 0.14),
    ], Alignment.topLeft);
    // Light rising from the base into the glass.
    final glow = Rect.fromLTRB(w * 0.25, h * 0.55, w * 0.75, h * 0.83);
    canvas.drawPath(
      Path()..addPolygon(o, true),
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 1),
          radius: 0.9,
          colors: [
            Color.lerp(Colors.white, tint, 0.35)!.withValues(alpha: 0.30),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(glow),
    );
    // A frosted, etched band where the award's name would be cut.
    final frost = Rect.fromLTRB(w * 0.34, h * 0.68, w * 0.66, h * 0.76);
    canvas.drawRect(
      frost,
      Paint()..color = Colors.white.withValues(alpha: 0.20),
    );
    for (final (y, inset) in [(0.705, 0.05), (0.735, 0.09)]) {
      canvas.drawLine(
        Offset(frost.left + w * inset, h * y),
        Offset(frost.right - w * inset, h * y),
        _line(Colors.white.withValues(alpha: 0.55), 0.7),
      );
    }
  }

  // ----------------------------------------------------------- medallion

  void _medallion(Canvas canvas, double w, double h) {
    final gold = TrophyMetals.gold;
    _base(
      canvas,
      Rect.fromLTRB(w * 0.25, h * 0.895, w * 0.75, h * 0.985),
      gold,
    );
    // A cradle holds the medal above its base.
    final riser = Rect.fromLTRB(w * 0.465, h * 0.76, w * 0.535, h * 0.88);
    canvas.drawRect(riser, _shade(_cylinder(gold, riser)));
    final cradle = Path()
      ..moveTo(w * 0.25, h * 0.56)
      ..cubicTo(w * 0.27, h * 0.74, w * 0.40, h * 0.79, w * 0.5, h * 0.79)
      ..cubicTo(w * 0.60, h * 0.79, w * 0.73, h * 0.74, w * 0.75, h * 0.56);
    canvas.drawPath(
      cradle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.022
        ..strokeCap = StrokeCap.round
        ..shader = _diagonal(gold, Rect.fromLTWH(0, h * 0.5, w, h * 0.3)),
    );

    final center = Offset(w * 0.5, h * 0.40);
    final outer = w * 0.355;
    final medal = Rect.fromCircle(center: center, radius: outer);
    canvas.drawCircle(
      center + Offset(w * 0.01, h * 0.014),
      outer,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    // The raised rim.
    canvas.drawCircle(center, outer, _shade(_diagonal(gold, medal)));
    // A milled edge.
    final tick = Paint()..strokeWidth = 0.8;
    for (var i = 0; i < 90; i++) {
      final a = i * math.pi * 2 / 90;
      final dir = Offset(math.cos(a), math.sin(a));
      tick.color = (i.isEven ? const Color(0xFF4E3507) : Colors.white)
          .withValues(alpha: i.isEven ? 0.5 : 0.18);
      canvas.drawLine(
        center + dir * (outer * 0.93),
        center + dir * outer,
        tick,
      );
    }
    // The recessed field: lit from the opposite side, so it reads sunken.
    final field = Rect.fromCircle(center: center, radius: outer * 0.84);
    canvas.drawCircle(
      center,
      outer * 0.84,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomRight,
          end: Alignment.topLeft,
          colors: [gold[3], gold[2], gold[1], gold[5]],
          stops: const [0, 0.3, 0.7, 1],
        ).createShader(field),
    );
    canvas.drawCircle(
      center,
      outer * 0.84,
      _line(const Color(0xFF3A2805).withValues(alpha: 0.7), 1),
    );
    // A laurel wreath engraved around the artwork: two stems, then leaves.
    final stemRect = Rect.fromCircle(center: center, radius: outer * 0.70);
    for (final side in [-1.0, 1.0]) {
      canvas.drawArc(
        stemRect,
        math.pi / 2 + side * math.pi * 0.17,
        side * math.pi * 0.56,
        false,
        _line(const Color(0xFF5A3D09).withValues(alpha: 0.6), 0.9),
      );
    }
    final leaf = Paint()
      ..color = const Color(0xFF5A3D09).withValues(alpha: 0.75);
    final lit = Paint()
      ..color = const Color(0xFFFFF0B8).withValues(alpha: 0.55);
    for (final side in [-1.0, 1.0]) {
      for (var i = 0; i < 7; i++) {
        final a = math.pi / 2 + side * (math.pi * 0.20 + i * math.pi * 0.085);
        final p = center + Offset(math.cos(a), math.sin(a)) * (outer * 0.70);
        canvas.save();
        canvas.translate(p.dx, p.dy);
        canvas.rotate(a + side * math.pi / 2 + side * 0.5);
        // A pointed leaf, lit along one edge.
        final l = outer * 0.085;
        final leafPath = Path()
          ..moveTo(-l, 0)
          ..quadraticBezierTo(0, -l * 0.62, l, 0)
          ..quadraticBezierTo(0, l * 0.62, -l, 0)
          ..close();
        canvas.drawPath(leafPath.shift(const Offset(0, 0.6)), lit);
        canvas.drawPath(leafPath, leaf);
        canvas.drawLine(
          Offset(-l * 0.8, 0),
          Offset(l * 0.8, 0),
          _line(const Color(0xFFFFE39A).withValues(alpha: 0.35), 0.5),
        );
        canvas.restore();
      }
    }
    canvas.drawArc(
      medal.deflate(1.2),
      math.pi * 1.05,
      math.pi * 0.42,
      false,
      _line(Colors.white.withValues(alpha: 0.75), 1.2),
    );
    _bezel(canvas, w, h, gold);
  }

  // -------------------------------------------------------------- plaque

  void _plaque(Canvas canvas, double w, double h) {
    // Two feet behind the board stand it upright.
    for (final x in [0.26, 0.74]) {
      canvas.drawRect(
        Rect.fromLTRB(w * (x - 0.04), h * 0.90, w * (x + 0.04), h * 0.985),
        Paint()..color = const Color(0xFF111113),
      );
    }
    final board = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.09, h * 0.03, w * 0.91, h * 0.95),
      Radius.circular(w * 0.03),
    );
    canvas.drawRRect(
      board.shift(Offset(w * 0.01, h * 0.012)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(
      board,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF7A5030), Color(0xFF4A2C16), Color(0xFF2E1A0B)],
        ).createShader(board.outerRect),
    );
    // Grain in the walnut.
    canvas.save();
    canvas.clipRRect(board);
    final grain = _line(Colors.black.withValues(alpha: 0.14), 0.6);
    for (var i = 0; i < 16; i++) {
      final y = h * (0.05 + i * 0.058);
      canvas.drawPath(
        Path()
          ..moveTo(0, y)
          ..cubicTo(
            w * 0.3,
            y + h * 0.012 * (i.isEven ? 1 : -1),
            w * 0.6,
            y - h * 0.01,
            w,
            y + h * 0.006,
          ),
        grain,
      );
    }
    canvas.restore();
    // A routed bevel: lit above, shadowed below.
    final bevel = board.deflate(w * 0.025);
    canvas.drawRRect(
      bevel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.30),
            Colors.black.withValues(alpha: 0.45),
          ],
        ).createShader(bevel.outerRect),
    );

    // A brushed bronze plate with an engraved border.
    final plate = Rect.fromLTRB(w * 0.17, h * 0.095, w * 0.83, h * 0.885);
    canvas.drawRect(plate, _shade(_diagonal(TrophyMetals.bronze, plate)));
    canvas.save();
    canvas.clipRect(plate);
    final brush = _line(Colors.white.withValues(alpha: 0.06), 0.5);
    for (var y = plate.top; y < plate.bottom; y += 1.6) {
      canvas.drawLine(Offset(plate.left, y), Offset(plate.right, y), brush);
    }
    canvas.restore();
    canvas.drawLine(
      plate.topLeft,
      plate.topRight,
      _line(const Color(0xFFFFE0BC).withValues(alpha: 0.7), 0.8),
    );
    canvas.drawLine(
      plate.bottomLeft,
      plate.bottomRight,
      _line(const Color(0xFF2A1607), 1),
    );
    final border = plate.deflate(w * 0.03);
    canvas.drawRect(
      border,
      _line(const Color(0xFF3E220C).withValues(alpha: 0.8), 0.9),
    );
    canvas.drawRect(
      border.shift(const Offset(0.6, 0.6)),
      _line(const Color(0xFFFFE0BC).withValues(alpha: 0.35), 0.5),
    );
    for (final (y, f) in [(0.66, 0.40), (0.715, 0.30), (0.77, 0.20)]) {
      final half = w * f / 2;
      final a = Offset(w * 0.5 - half, h * y);
      final b = Offset(w * 0.5 + half, h * y);
      canvas.drawLine(a, b, _line(const Color(0xFF3E220C), 1.4));
      canvas.drawLine(
        a + const Offset(0, 1.1),
        b + const Offset(0, 1.1),
        _line(const Color(0xFFFFE0BC).withValues(alpha: 0.4), 0.6),
      );
    }
    // Slotted screw heads.
    for (final (x, y) in [
      (0.21, 0.13),
      (0.79, 0.13),
      (0.21, 0.85),
      (0.79, 0.85),
    ]) {
      final c = Offset(w * x, h * y);
      final r = w * 0.017;
      canvas.drawCircle(
        c,
        r,
        _shade(
          _diagonal(TrophyMetals.bronze, Rect.fromCircle(center: c, radius: r)),
        ),
      );
      canvas.drawLine(
        c + Offset(-r * 0.7, r * 0.3),
        c + Offset(r * 0.7, -r * 0.3),
        _line(const Color(0xFF2A1607), 0.8),
      );
    }
    final art = TrophyGeometry.of(TrophyForm.plaque).artworkRect(Size(w, h));
    canvas.drawRect(
      art.inflate(w * 0.018),
      Paint()..color = const Color(0xFF2A1607),
    );
  }

  /// The metal ring the artwork is set into, on cups, statuettes and
  /// medals.
  void _bezel(Canvas canvas, double w, double h, List<Color> metal) {
    final art = TrophyGeometry.of(form).artworkRect(Size(w, h));
    final ring = art.inflate(w * 0.026);
    canvas.drawOval(
      ring.shift(Offset(0, w * 0.008)),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    canvas.drawOval(ring, _shade(_diagonal(metal, ring)));
    canvas.drawOval(
      art.inflate(w * 0.006),
      Paint()..color = Colors.black.withValues(alpha: 0.6),
    );
  }

  @override
  bool shouldRepaint(TrophyBackPainter old) =>
      old.form != form || old.crystalTint != crystalTint;
}

/// What lies over the artwork: the crystal's glass, the framed record's
/// glazing and spindle, a polished ring's edge.
class TrophyFrontPainter extends CustomPainter {
  const TrophyFrontPainter({required this.form});

  final TrophyForm form;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final art = TrophyGeometry.of(form).artworkRect(size);
    switch (form) {
      case TrophyForm.crystal:
        _crystal(canvas, w, h, art);
      case TrophyForm.goldRecord:
        _glazing(canvas, w, h, art);
      case TrophyForm.plaque:
        canvas.drawRect(
          art,
          _line(const Color(0xFFFFE0BC).withValues(alpha: 0.65), 0.9),
        );
        _glint(canvas, art, square: true);
      case TrophyForm.cup:
      case TrophyForm.medallion:
        _ring(canvas, art, w, const Color(0xFFFFE9A0));
      case TrophyForm.statuette:
        _ring(canvas, art, w, const Color(0xFFFFF4C8));
    }
  }

  void _crystal(Canvas canvas, double w, double h, Rect art) {
    final o = TrophyBackPainter._outline(w, h);
    final f = TrophyBackPainter._face(w, h);
    final glass = Path()..addPolygon(o, true);
    // The glass in front of the etched picture: faint, so it stays clear.
    canvas.drawRect(
      art,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.02),
            Colors.white.withValues(alpha: 0.10),
          ],
        ).createShader(art),
    );
    canvas.drawPath(glass, _line(Colors.white.withValues(alpha: 0.85), 0.9));
    final edges = _line(Colors.white.withValues(alpha: 0.5), 0.7);
    for (final (a, b) in [
      (o[0], f[0]),
      (o[1], f[0]),
      (o[2], f[1]),
      (o[3], f[1]),
      (o[4], f[2]),
      (o[5], f[3]),
    ]) {
      canvas.drawLine(a, b, edges);
    }
    canvas.drawPath(Path()..addPolygon(f, true), edges);
    // One restrained reflection running through the slab.
    canvas.save();
    canvas.clipPath(glass);
    final flash = Path()
      ..moveTo(w * 0.20, h * 0.42)
      ..lineTo(w * 0.58, h * 0.08)
      ..lineTo(w * 0.63, h * 0.11)
      ..lineTo(w * 0.24, h * 0.47)
      ..close();
    canvas.drawPath(
      flash,
      Paint()..color = Colors.white.withValues(alpha: 0.16),
    );
    canvas.restore();
  }

  void _glazing(Canvas canvas, double w, double h, Rect art) {
    // The glass over the whole mount; no spindle over the holder's face.
    _ring(canvas, art, w, const Color(0xFFE4BC55));
    final mount = Rect.fromLTRB(w * 0.148, h * 0.098, w * 0.852, h * 0.882);
    canvas.save();
    canvas.clipRect(mount);
    canvas.drawPath(
      Path()
        ..moveTo(mount.left, mount.top + mount.height * 0.34)
        ..lineTo(mount.left + mount.width * 0.52, mount.top)
        ..lineTo(mount.left + mount.width * 0.72, mount.top)
        ..lineTo(mount.left, mount.top + mount.height * 0.56)
        ..close(),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.11),
            Colors.white.withValues(alpha: 0.02),
          ],
        ).createShader(mount),
    );
    canvas.restore();
    canvas.drawLine(
      mount.topLeft,
      mount.topRight,
      _line(Colors.white.withValues(alpha: 0.22), 0.6),
    );
  }

  void _ring(Canvas canvas, Rect art, double w, Color light) {
    canvas.drawOval(art, _line(light.withValues(alpha: 0.9), w * 0.009));
    _glint(canvas, art);
  }

  /// A small specular glint on the glass over the artwork, upper left.
  void _glint(Canvas canvas, Rect art, {bool square = false}) {
    canvas.save();
    if (square) {
      canvas.clipRect(art);
    } else {
      canvas.clipPath(Path()..addOval(art));
    }
    canvas.drawPath(
      Path()
        ..moveTo(art.left, art.top + art.height * 0.30)
        ..lineTo(art.left + art.width * 0.30, art.top)
        ..lineTo(art.left + art.width * 0.48, art.top)
        ..lineTo(art.left, art.top + art.height * 0.48)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.16),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(TrophyFrontPainter old) => old.form != form;
}

/// One shelf of the case: a recessed niche of the back wall, the shelf's
/// walnut top (where objects stand, at [standY]) behind a brass-trimmed
/// edge, and its front apron, which carries the plaques; then the shadow
/// the shelf casts.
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

  /// A hairline of the theme's accent under the brass trim.
  final Color lip;

  static const double topDepth = 12;
  static const double shadowHeight = 12;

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
            Color.lerp(wall, Colors.black, 0.55)!,
            Color.lerp(wall, Colors.black, 0.30)!,
          ],
        ).createShader(niche),
    );
    // The niche's ceiling and side walls throw shadow onto the back.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, 20),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.5),
            Colors.black.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, 20)),
    );
    for (final left in [true, false]) {
      final r = left
          ? Rect.fromLTWH(0, 0, 16, standY)
          : Rect.fromLTWH(w - 16, 0, 16, standY);
      canvas.drawRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: left ? Alignment.centerLeft : Alignment.centerRight,
            end: left ? Alignment.centerRight : Alignment.centerLeft,
            colors: [
              Colors.black.withValues(alpha: 0.4),
              Colors.black.withValues(alpha: 0),
            ],
          ).createShader(r),
      );
    }

    // Top surface, seen from slightly above: lighter at the front.
    final back = standY - topDepth * 0.35;
    final frontTop = standY + topDepth * 0.65;
    final top = Path()
      ..moveTo(8, back)
      ..lineTo(w - 8, back)
      ..lineTo(w, frontTop)
      ..lineTo(0, frontTop)
      ..close();
    canvas.drawPath(
      top,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3E2816), Color(0xFF7E5634)],
        ).createShader(top.getBounds()),
    );
    // A brass edge strip catching the lamp, the theme's accent below it.
    final trim = Rect.fromLTRB(0, frontTop, w, frontTop + 2.6);
    canvas.drawRect(trim, _shade(_topLit(TrophyMetals.gold, trim)));
    canvas.drawLine(
      Offset(0, frontTop + 3.2),
      Offset(w, frontTop + 3.2),
      _line(lip, 0.8),
    );

    // The apron: walnut with a soft grain.
    final frontBottom = size.height - shadowHeight;
    final front = Rect.fromLTRB(0, frontTop + 3.6, w, frontBottom);
    canvas.drawRect(
      front,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF55361E), Color(0xFF3A2312), Color(0xFF2A190B)],
          stops: [0, 0.55, 1],
        ).createShader(front),
    );
    canvas.save();
    canvas.clipRect(front);
    final grain = _line(Colors.black.withValues(alpha: 0.13), 0.6);
    final light = _line(const Color(0xFFB08058).withValues(alpha: 0.07), 0.6);
    var i = 0;
    for (var y = front.top + 5; y < frontBottom; y += 5.5) {
      final bend = (i % 3 - 1) * 2.2;
      final path = Path()
        ..moveTo(0, y)
        ..cubicTo(w * 0.3, y + bend, w * 0.65, y - bend, w, y + bend * 0.5);
      canvas.drawPath(path, i.isEven ? grain : light);
      i++;
    }
    canvas.restore();
    canvas.drawLine(
      Offset(0, frontBottom - 0.5),
      Offset(w, frontBottom - 0.5),
      _line(Colors.black.withValues(alpha: 0.4), 1),
    );
    final shadow = Rect.fromLTRB(0, frontBottom, w, size.height);
    canvas.drawRect(
      shadow,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.45),
            Colors.black.withValues(alpha: 0),
          ],
        ).createShader(shadow),
    );
  }

  @override
  bool shouldRepaint(TrophyShelfPainter old) =>
      old.standY != standY || old.wall != wall || old.lip != lip;
}

/// The walnut body of the cabinet: grain, a bevelled edge, and brass trim
/// round the opening the shelves sit in.
class TrophyCabinetPainter extends CustomPainter {
  const TrophyCabinetPainter({
    required this.frame,
    required this.crown,
    required this.radius,
  });

  /// The frame's width round the shelves, and the crown's height above.
  final double frame;
  final double crown;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF74492A), Color(0xFF4C2D17), Color(0xFF2E1A0B)],
          stops: [0, 0.5, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.save();
    canvas.clipRRect(body);
    final w = size.width;
    final grain = _line(Colors.black.withValues(alpha: 0.10), 0.7);
    final light = _line(const Color(0xFFC08A5A).withValues(alpha: 0.06), 0.7);
    var i = 0;
    for (var x = -size.height * 0.2; x < w; x += 7) {
      final bend = (i % 4 - 1.5) * 3;
      canvas.drawPath(
        Path()
          ..moveTo(x, 0)
          ..cubicTo(
            x + bend,
            size.height * 0.33,
            x - bend,
            size.height * 0.66,
            x + bend * 0.5,
            size.height,
          ),
        i.isEven ? grain : light,
      );
      i++;
    }
    canvas.restore();
    canvas.drawRRect(
      body.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFFD9A877).withValues(alpha: 0.5),
            Colors.black.withValues(alpha: 0.5),
          ],
        ).createShader(Offset.zero & size),
    );
    final opening = Rect.fromLTRB(
      frame,
      crown,
      size.width - frame,
      size.height - frame,
    );
    final trim = RRect.fromRectAndRadius(
      opening.inflate(1.5),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      trim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = _diagonal(TrophyMetals.gold, trim.outerRect),
    );
  }

  @override
  bool shouldRepaint(TrophyCabinetPainter old) =>
      old.frame != frame || old.crown != crown || old.radius != radius;
}

/// Warm gallery light falling on one object from the case's lamp; it
/// brightens while the object is pointed at, focused or pressed.
class TrophySpotlightPainter extends CustomPainter {
  const TrophySpotlightPainter({required this.intensity});

  final double intensity;

  static const Color _warm = Color(0xFFFFE2B0);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    // A soft cone from the lamp above, and the pool it lights.
    final cone = Path()
      ..moveTo(w * 0.36, 0)
      ..lineTo(w * 0.64, 0)
      ..lineTo(w * 0.98, size.height)
      ..lineTo(w * 0.02, size.height)
      ..close();
    canvas.drawPath(
      cone,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _warm.withValues(alpha: 0.11 + 0.10 * intensity),
            _warm.withValues(alpha: 0.02),
          ],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -1.1),
          radius: 0.9,
          colors: [
            _warm.withValues(alpha: 0.16 + 0.14 * intensity),
            _warm.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(TrophySpotlightPainter old) => old.intensity != intensity;
}

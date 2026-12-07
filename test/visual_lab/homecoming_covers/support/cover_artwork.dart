// Stand-in artwork for the Homecoming cover renders (lab only).
//
// The repository is public: no real photo or cover is used. Each picture
// is painted from shapes in the palette and mood of the private design
// references (kept out of the repository), as one flat image, the
// way a user's artwork arrives: nothing here is layered for the masthead.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

enum CoverArt {
  artistNight('Portrait, night'),

  /// Face in the top fifth of the frame, on a light grey studio wall, as
  /// in the real artist photo on the 2026-12-05 device review.
  artistFaceHigh('Portrait, face high'),
  songNeon('Neon street'),
  albumCharcoal('Charcoal, gold'),
  bright('Near-white'),
  busy('Busy'),

  /// A standing figure from the frame's top edge to its bottom, beside a
  /// large star: cropping its height cuts the head or the feet (the real
  /// Song artwork on the 2026-12-05 device screenshots).
  figureFull('Figure, head to toe'),

  /// A small seated figure low in the frame under a faint large face (the
  /// real Album artwork on the 2026-12-05 device screenshots).
  figureSmall('Small figure, faint face'),

  /// A type-led cover: words along the top and bottom edges inside a thin
  /// border. Anything that crops or fades an edge shows here.
  edgeType('Type at the edges'),
  none('No artwork');

  const CoverArt(this.label);
  final String label;
}

class CoverArtPainter extends CustomPainter {
  const CoverArtPainter(this.art);

  final CoverArt art;

  @override
  void paint(Canvas canvas, Size size) {
    switch (art) {
      case CoverArt.artistNight:
        _artistNight(canvas, size);
      case CoverArt.artistFaceHigh:
        _artistFaceHigh(canvas, size);
      case CoverArt.songNeon:
        _songNeon(canvas, size);
      case CoverArt.albumCharcoal:
        _albumCharcoal(canvas, size);
      case CoverArt.bright:
        _bright(canvas, size);
      case CoverArt.busy:
        _busy(canvas, size);
      case CoverArt.figureFull:
        _figureFull(canvas, size);
      case CoverArt.figureSmall:
        _figureSmall(canvas, size);
      case CoverArt.edgeType:
        _edgeType(canvas, size);
      case CoverArt.none:
        break;
    }
  }

  @override
  bool shouldRepaint(CoverArtPainter oldDelegate) => oldDelegate.art != art;
}

Paint _glow(Color c, double sigma) => Paint()
  ..color = c
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

void _vertical(
  Canvas canvas,
  Size s,
  List<Color> colors, [
  List<double>? stops,
]) {
  canvas.drawRect(
    Offset.zero & s,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, s.height),
        colors,
        stops ??
            [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)],
      ),
  );
}

/// A head-and-shoulders figure: shoulders, neck, face and hair, centred on
/// [cx] with the face centre at [cy].
void _figure(
  Canvas canvas,
  Size s, {
  required double cx,
  required double cy,
  required double r,
  required Color skin,
  required Color skinShade,
  required Color hair,
  required Color clothing,
  Color? rim,
}) {
  final shoulders = Path()
    ..moveTo(cx - r * 3.2, s.height)
    ..cubicTo(
      cx - r * 3.0,
      cy + r * 2.3,
      cx - r * 1.4,
      cy + r * 1.9,
      cx - r * 0.55,
      cy + r * 1.75,
    )
    ..lineTo(cx + r * 0.55, cy + r * 1.75)
    ..cubicTo(
      cx + r * 1.4,
      cy + r * 1.9,
      cx + r * 3.0,
      cy + r * 2.3,
      cx + r * 3.2,
      s.height,
    )
    ..close();
  canvas.drawPath(shoulders, Paint()..color = clothing);
  if (rim != null) {
    canvas.drawPath(
      shoulders,
      _glow(rim.withValues(alpha: 0.35), 6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }
  final neck = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: Offset(cx, cy + r * 1.35),
      width: r * 0.9,
      height: r * 1.1,
    ),
    Radius.circular(r * 0.3),
  );
  canvas.drawRRect(neck, Paint()..color = skinShade);
  // Hair behind the face.
  final hairPaint = Paint()..color = hair;
  for (final (dx, dy, k) in const [
    (-0.95, -0.25, 0.75),
    (0.95, -0.25, 0.75),
    (-0.75, 0.55, 0.62),
    (0.75, 0.55, 0.62),
    (0.0, -0.75, 0.95),
    (-0.5, -0.65, 0.7),
    (0.5, -0.65, 0.7),
  ]) {
    canvas.drawCircle(Offset(cx + r * dx, cy + r * dy), r * k, hairPaint);
  }
  final face = Rect.fromCenter(
    center: Offset(cx, cy + r * 0.1),
    width: r * 1.5,
    height: r * 1.95,
  );
  canvas.drawOval(
    face,
    Paint()
      ..shader = ui.Gradient.radial(
        face.center.translate(-r * 0.25, -r * 0.3),
        r * 1.3,
        [skin, skinShade],
      ),
  );
  // Soft features: brows, eyes, lips (suggested, not a likeness).
  final feature = Paint()..color = skinShade.withValues(alpha: 0.9);
  for (final side in const [-1.0, 1.0]) {
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx + side * r * 0.33, cy),
        width: r * 0.32,
        height: r * 0.11,
      ),
      Paint()..color = const Color(0xFF1B1418),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx + side * r * 0.33, cy - r * 0.2),
        width: r * 0.38,
        height: r * 0.06,
      ),
      feature,
    );
  }
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(cx, cy + r * 0.62),
      width: r * 0.42,
      height: r * 0.15,
    ),
    Paint()..color = const Color(0xFFB8324E),
  );
  // Hair fringe over the forehead.
  canvas.drawArc(
    Rect.fromCenter(
      center: Offset(cx, cy - r * 0.55),
      width: r * 1.7,
      height: r * 1.1,
    ),
    math.pi,
    math.pi,
    true,
    hairPaint,
  );
}

void _artistNight(Canvas canvas, Size s) {
  _vertical(
    canvas,
    s,
    const [Color(0xFF0C1630), Color(0xFF1A1036), Color(0xFF07080E)],
    const [0, 0.55, 1],
  );
  final random = math.Random(7);
  for (var i = 0; i < 26; i++) {
    final c = [
      const Color(0xFF2EC4D6),
      const Color(0xFF3A6BFF),
      const Color(0xFFFFB347),
      const Color(0xFFFF5FA2),
    ][i % 4];
    canvas.drawCircle(
      Offset(random.nextDouble() * s.width, random.nextDouble() * s.height),
      12 + random.nextDouble() * 34,
      _glow(c.withValues(alpha: 0.18 + random.nextDouble() * 0.25), 14),
    );
  }
  _figure(
    canvas,
    s,
    cx: s.width * 0.52,
    cy: s.height * 0.34,
    r: s.width * 0.2,
    skin: const Color(0xFFF2CDBB),
    skinShade: const Color(0xFFB98572),
    hair: const Color(0xFFE88BC4),
    clothing: const Color(0xFF111114),
    rim: const Color(0xFFFF4FC8),
  );
}

void _artistFaceHigh(Canvas canvas, Size s) {
  _vertical(
    canvas,
    s,
    const [Color(0xFFB9BCC2), Color(0xFF8E9096), Color(0xFF3B3A3E)],
    const [0, 0.5, 1],
  );
  _figure(
    canvas,
    s,
    cx: s.width * 0.55,
    cy: s.height * 0.2,
    r: s.width * 0.17,
    skin: const Color(0xFFD9A98C),
    skinShade: const Color(0xFF9A6A52),
    hair: const Color(0xFF3A2A22),
    clothing: const Color(0xFF8A6B4E),
    rim: const Color(0xFFF2E6D8),
  );
}

void _songNeon(Canvas canvas, Size s) {
  _vertical(canvas, s, const [
    Color(0xFF04131A),
    Color(0xFF071C24),
    Color(0xFF020507),
  ]);
  final vanish = Offset(s.width * 0.55, s.height * 0.42);
  // Buildings.
  final building = Paint()..color = const Color(0xFF060B10);
  canvas.drawPath(
    Path()
      ..moveTo(0, 0)
      ..lineTo(vanish.dx - 40, vanish.dy - 120)
      ..lineTo(vanish.dx - 40, vanish.dy + 10)
      ..lineTo(0, s.height * 0.78)
      ..close(),
    building,
  );
  canvas.drawPath(
    Path()
      ..moveTo(s.width, 0)
      ..lineTo(vanish.dx + 40, vanish.dy - 120)
      ..lineTo(vanish.dx + 40, vanish.dy + 10)
      ..lineTo(s.width, s.height * 0.8)
      ..close(),
    building,
  );
  // Neon signs.
  void sign(Rect r, Color c) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(4)),
      _glow(c.withValues(alpha: 0.55), 10),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(4)),
      Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  sign(
    Rect.fromLTWH(s.width * 0.08, s.height * 0.2, 120, 54),
    const Color(0xFF3EF0F0),
  );
  sign(
    Rect.fromLTWH(s.width * 0.3, s.height * 0.3, 26, 110),
    const Color(0xFFFF4D5E),
  );
  sign(
    Rect.fromLTWH(s.width * 0.78, s.height * 0.16, 30, 150),
    const Color(0xFF3EF0F0),
  );
  sign(
    Rect.fromLTWH(s.width * 0.66, s.height * 0.36, 60, 22),
    const Color(0xFFFF4D5E),
  );
  // Fog.
  canvas.drawCircle(vanish, s.width * 0.45, _glow(const Color(0x332A5560), 60));
  // Wet street with reflections.
  final street = Path()
    ..moveTo(vanish.dx - 30, vanish.dy + 10)
    ..lineTo(vanish.dx + 30, vanish.dy + 10)
    ..lineTo(s.width * 1.1, s.height)
    ..lineTo(-s.width * 0.1, s.height)
    ..close();
  canvas.drawPath(
    street,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, vanish.dy),
        Offset(0, s.height),
        const [Color(0xFF0A1D26), Color(0xFF03080B)],
      ),
  );
  final random = math.Random(3);
  for (var i = 0; i < 18; i++) {
    final x = s.width * (0.1 + random.nextDouble() * 0.8);
    final c = i.isEven ? const Color(0xFFFF4D5E) : const Color(0xFF3EF0F0);
    canvas.drawRect(
      Rect.fromLTWH(
        x,
        s.height * (0.55 + random.nextDouble() * 0.15),
        6,
        s.height * (0.15 + random.nextDouble() * 0.2),
      ),
      _glow(c.withValues(alpha: 0.35), 8),
    );
  }
  // Figure with umbrella.
  final figure = Paint()..color = const Color(0xFF010203);
  final fx = s.width * 0.5, fy = s.height * 0.6;
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(fx - 12, fy, 24, 70),
      const Radius.circular(8),
    ),
    figure,
  );
  canvas.drawArc(
    Rect.fromCenter(center: Offset(fx, fy), width: 90, height: 44),
    math.pi,
    math.pi,
    true,
    figure,
  );
  // Rain.
  final rain = Paint()
    ..color = const Color(0x33BFEFFF)
    ..strokeWidth = 1;
  for (var i = 0; i < 160; i++) {
    final x = random.nextDouble() * s.width, y = random.nextDouble() * s.height;
    canvas.drawLine(Offset(x, y), Offset(x - 4, y + 18), rain);
  }
}

void _albumCharcoal(Canvas canvas, Size s) {
  canvas.drawRect(
    Offset.zero & s,
    Paint()
      ..shader = ui.Gradient.radial(
        Offset(s.width * 0.7, s.height * 0.35),
        s.height * 0.8,
        const [Color(0xFF3A3A3C), Color(0xFF151516)],
      ),
  );
  // Profile, head tilted back, right of centre.
  final p = Path()
    ..moveTo(s.width * 0.55, s.height)
    ..cubicTo(
      s.width * 0.5,
      s.height * 0.78,
      s.width * 0.5,
      s.height * 0.62,
      s.width * 0.46,
      s.height * 0.5,
    )
    ..cubicTo(
      s.width * 0.4,
      s.height * 0.45,
      s.width * 0.36,
      s.height * 0.4,
      s.width * 0.37,
      s.height * 0.35,
    )
    ..cubicTo(
      s.width * 0.39,
      s.height * 0.31,
      s.width * 0.42,
      s.height * 0.28,
      s.width * 0.45,
      s.height * 0.26,
    )
    ..cubicTo(
      s.width * 0.55,
      s.height * 0.18,
      s.width * 0.78,
      s.height * 0.2,
      s.width * 0.84,
      s.height * 0.34,
    )
    ..cubicTo(
      s.width * 0.9,
      s.height * 0.5,
      s.width * 0.8,
      s.height * 0.6,
      s.width * 0.76,
      s.height * 0.66,
    )
    ..cubicTo(
      s.width * 0.86,
      s.height * 0.76,
      s.width * 1.05,
      s.height * 0.85,
      s.width * 1.1,
      s.height,
    )
    ..close();
  canvas.drawPath(
    p,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(s.width * 0.36, 0),
        Offset(s.width * 0.9, 0),
        const [Color(0xFF4B4A4C), Color(0xFF1C1B1D)],
      ),
  );
  // Gold seams.
  final random = math.Random(11);
  final gold = Paint()
    ..color = const Color(0xFFE2B657)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeJoin = StrokeJoin.round;
  for (var line = 0; line < 3; line++) {
    final path = Path();
    var x = s.width * (0.48 + line * 0.07), y = s.height * (0.3 + line * 0.12);
    path.moveTo(x, y);
    for (var i = 0; i < 9; i++) {
      x += (random.nextDouble() - 0.35) * 26;
      y += 18 + random.nextDouble() * 30;
      path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      _glow(const Color(0x88E2B657), 4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
    canvas.drawPath(path, gold);
  }
}

void _bright(Canvas canvas, Size s) {
  _vertical(canvas, s, const [
    Color(0xFFF7F5F2),
    Color(0xFFE9E6E2),
    Color(0xFFD8D4CF),
  ]);
  _figure(
    canvas,
    s,
    cx: s.width * 0.5,
    cy: s.height * 0.36,
    r: s.width * 0.19,
    skin: const Color(0xFFEBD3C4),
    skinShade: const Color(0xFFC9A592),
    hair: const Color(0xFF8C7B70),
    clothing: const Color(0xFFF2F0EC),
  );
}

void _busy(Canvas canvas, Size s) {
  canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF2A2140));
  final random = math.Random(21);
  const colours = [
    Color(0xFFFFD23F),
    Color(0xFFEE4266),
    Color(0xFF3BCEAC),
    Color(0xFF540D6E),
    Color(0xFFFFFFFF),
    Color(0xFF0EAD69),
  ];
  for (var i = 0; i < 70; i++) {
    final c = colours[random.nextInt(colours.length)];
    final o = Offset(
      random.nextDouble() * s.width,
      random.nextDouble() * s.height,
    );
    final r = 14 + random.nextDouble() * 70;
    if (i.isEven) {
      canvas.drawCircle(o, r, Paint()..color = c.withValues(alpha: 0.85));
    } else {
      canvas.save();
      canvas.translate(o.dx, o.dy);
      canvas.rotate(random.nextDouble() * math.pi);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 0.5),
        Paint()..color = c,
      );
      canvas.restore();
    }
  }
}

void _figureFull(Canvas canvas, Size s) {
  _vertical(canvas, s, const [Color(0xFF2C2A2E), Color(0xFF18171A)]);
  final random = math.Random(7);
  final speck = Paint()..color = const Color(0x66FFFFFF);
  for (var i = 0; i < 900; i++) {
    canvas.drawCircle(
      Offset(random.nextDouble() * s.width, random.nextDouble() * s.height),
      0.6 + random.nextDouble() * 1.6,
      speck,
    );
  }
  // A large pink star, right of centre.
  final star = Path();
  final c = Offset(s.width * 0.68, s.height * 0.42);
  for (var i = 0; i < 10; i++) {
    final r = i.isEven ? s.width * 0.42 : s.width * 0.17;
    final a = -math.pi / 2 + i * math.pi / 5;
    final p = c + Offset(math.cos(a) * r, math.sin(a) * r);
    i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
  }
  star.close();
  canvas.drawPath(star, Paint()..color = const Color(0xFFE7B9C6));
  canvas.drawPath(
    star,
    Paint()
      ..color = const Color(0xFFC9A04A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8,
  );
  // The figure: head at the top edge, feet at the bottom.
  final x = s.width * 0.3;
  final skin = Paint()..color = const Color(0xFFC99A7A);
  canvas.drawCircle(Offset(x, s.height * 0.075), s.width * 0.06, skin);
  canvas.drawCircle(
    Offset(x - s.width * 0.01, s.height * 0.055),
    s.width * 0.065,
    Paint()..color = const Color(0xFF6B4A32),
  );
  canvas.drawCircle(Offset(x, s.height * 0.085), s.width * 0.05, skin);
  final shirt = RRect.fromRectAndRadius(
    Rect.fromLTRB(
      x - s.width * 0.13,
      s.height * 0.15,
      x + s.width * 0.13,
      s.height * 0.5,
    ),
    Radius.circular(s.width * 0.05),
  );
  canvas.drawRRect(shirt, Paint()..color = const Color(0xFFF1F0EC));
  final text = TextPainter(
    text: const TextSpan(
      text: 'LEAK\nTHIS',
      style: TextStyle(
        color: Color(0xFF1C1C1C),
        fontSize: 54,
        fontWeight: FontWeight.w900,
        height: 0.95,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout(maxWidth: s.width * 0.26);
  text.paint(canvas, Offset(x - text.width / 2, s.height * 0.22));
  final legs = Paint()..color = const Color(0xFF2B3A55);
  canvas.drawRect(
    Rect.fromLTRB(
      x - s.width * 0.1,
      s.height * 0.5,
      x - s.width * 0.02,
      s.height * 0.94,
    ),
    legs,
  );
  canvas.drawRect(
    Rect.fromLTRB(
      x + s.width * 0.02,
      s.height * 0.5,
      x + s.width * 0.1,
      s.height * 0.94,
    ),
    legs,
  );
  final shoes = Paint()..color = const Color(0xFFEDEDED);
  canvas.drawOval(
    Rect.fromLTRB(
      x - s.width * 0.13,
      s.height * 0.93,
      x - s.width * 0.01,
      s.height * 0.975,
    ),
    shoes,
  );
  canvas.drawOval(
    Rect.fromLTRB(
      x + s.width * 0.01,
      s.height * 0.93,
      x + s.width * 0.13,
      s.height * 0.975,
    ),
    shoes,
  );
}

void _figureSmall(Canvas canvas, Size s) {
  _vertical(
    canvas,
    s,
    const [Color(0xFF3A3532), Color(0xFF26221F), Color(0xFF4A4440)],
    const [0, 0.6, 1],
  );
  // A faint large face in the upper half.
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(s.width * 0.5, s.height * 0.28),
      width: s.width * 0.5,
      height: s.height * 0.42,
    ),
    _glow(const Color(0x33E8D2C0), 30),
  );
  // Floor light.
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(s.width * 0.5, s.height * 0.86),
      width: s.width * 0.9,
      height: s.height * 0.12,
    ),
    _glow(const Color(0x22FFFFFF), 24),
  );
  // A small seated figure, lower middle.
  final skin = Paint()..color = const Color(0xFFD7B095);
  final cx = s.width * 0.42;
  final cy = s.height * 0.7;
  canvas.drawCircle(
    Offset(cx, cy - s.height * 0.09),
    s.width * 0.035,
    Paint()..color = const Color(0xFFC9A26B),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTRB(
        cx - s.width * 0.04,
        cy - s.height * 0.06,
        cx + s.width * 0.04,
        cy + s.height * 0.04,
      ),
      const Radius.circular(12),
    ),
    Paint()..color = const Color(0xFFEDE6DC),
  );
  final leg = Path()
    ..moveTo(cx + s.width * 0.02, cy + s.height * 0.03)
    ..lineTo(cx + s.width * 0.22, cy + s.height * 0.06)
    ..lineTo(cx + s.width * 0.3, cy + s.height * 0.12)
    ..lineTo(cx + s.width * 0.28, cy + s.height * 0.13)
    ..lineTo(cx + s.width * 0.18, cy + s.height * 0.09)
    ..lineTo(cx, cy + s.height * 0.06)
    ..close();
  canvas.drawPath(leg, skin);
  canvas.drawRect(
    Rect.fromLTRB(
      cx - s.width * 0.09,
      cy + s.height * 0.02,
      cx - s.width * 0.075,
      cy + s.height * 0.1,
    ),
    skin,
  );
}

void _edgeType(Canvas canvas, Size s) {
  canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFE9E2D0));
  canvas.drawRect(
    (Offset.zero & s).deflate(s.width * 0.03),
    Paint()
      ..color = const Color(0xFFB3261E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * 0.012,
  );
  void words(String text, double top, double size) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: const Color(0xFF151515),
          fontSize: size,
          fontWeight: FontWeight.w900,
          letterSpacing: 4,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset((s.width - painter.width) / 2, top));
  }

  words('NORTHERN', s.height * 0.05, s.width * 0.15);
  canvas.drawCircle(
    Offset(s.width * 0.5, s.height * 0.5),
    s.width * 0.2,
    Paint()..color = const Color(0xFFB3261E),
  );
  words('ATLAS', s.height * 0.8, s.width * 0.15);
}

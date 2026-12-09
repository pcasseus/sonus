// Photo-like generated covers for the Album Profile evidence
// (EXPR-1.5-ACCEPTANCE-CLOSURE): made from noise and shapes only, standing
// in for the owner's two inspiration references (a bright seaside
// photograph and a dark night-time crowd photograph). No real or
// third-party image is used or copied.
import 'dart:math' as math;

typedef Rgb = (double, double, double);

/// Smooth value noise in [0, 1], a few octaves.
double photoNoise(double x, double y, {int octaves = 3}) {
  double hash(int i, int j) {
    var h = (i * 374761393 + j * 668265263) & 0x7fffffff;
    h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
    return (h & 0xffff) / 0xffff;
  }

  double smooth(double x, double y) {
    final i = x.floor(), j = y.floor();
    final fx = x - i, fy = y - j;
    final u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy);
    final a = hash(i, j), b = hash(i + 1, j);
    final c = hash(i, j + 1), d = hash(i + 1, j + 1);
    final top = a + (b - a) * u;
    final bottom = c + (d - c) * u;
    return top + (bottom - top) * v;
  }

  var sum = 0.0, amp = 0.5, freq = 1.0, norm = 0.0;
  for (var o = 0; o < octaves; o++) {
    sum += smooth(x * freq, y * freq) * amp;
    norm += amp;
    amp *= 0.5;
    freq *= 2;
  }
  return sum / norm;
}

Rgb _mix(Rgb a, Rgb b, double t) {
  final k = t.clamp(0.0, 1.0);
  return (
    a.$1 + (b.$1 - a.$1) * k,
    a.$2 + (b.$2 - a.$2) * k,
    a.$3 + (b.$3 - a.$3) * k,
  );
}

num _sq(double v) => v * v;

/// A bright seaside photograph: pale sky with cloud, a hillside town, sea,
/// a white boat deck with two sunbathing figures, a warm grey deck below.
/// [x] and [y] run from 0 to 1 across the cover.
Rgb photoBright(double x, double y) {
  final n = photoNoise(x * 24, y * 24);
  // Sky, pale towards the horizon, with soft cloud.
  var c = _mix((0.47, 0.67, 0.84), (0.86, 0.90, 0.93), y / 0.4);
  final cloud = photoNoise(x * 5 + 3, y * 9, octaves: 4);
  if (cloud > 0.52) c = _mix(c, (0.97, 0.97, 0.98), (cloud - 0.52) * 3);
  // Hillside town, left.
  final ridge = 0.33 + 0.035 * math.sin(x * 11) + 0.02 * photoNoise(x * 8, 1);
  if (y > ridge && y < 0.47 && x < 0.55) {
    c = _mix((0.42, 0.47, 0.36), (0.80, 0.78, 0.72), n > 0.62 ? 0.8 : n * 0.4);
  }
  // Sea.
  if (y >= 0.47 && y < 0.6 && x < 0.3) {
    c = _mix(
      (0.17, 0.36, 0.50),
      (0.42, 0.60, 0.72),
      photoNoise(x * 60, y * 14),
    );
  }
  // The boat: a white curved deck, its grey hull band beneath.
  final deckTop = 0.36 + 0.08 * (1 - x) * (1 - x);
  if (x > 0.14 && y > deckTop && y < 0.55) {
    c = _mix((0.97, 0.96, 0.94), (0.80, 0.80, 0.80), (y - deckTop) * 4);
  }
  if (x > 0.12 && y >= 0.55 && y < 0.66) {
    c = _mix((0.52, 0.55, 0.58), (0.38, 0.41, 0.45), (y - 0.55) * 8 + n * 0.3);
  }
  // The deck below, warm grey, darkening slightly.
  if (y >= 0.66 || (x <= 0.12 && y >= 0.6)) {
    c = _mix((0.60, 0.58, 0.56), (0.45, 0.43, 0.42), (y - 0.62) * 2.4);
    c = _mix(c, (0.70, 0.68, 0.66), (n - 0.5) * 0.5);
  }
  // Rail.
  if ((x - 0.88).abs() < 0.008 && y > 0.5 && y < 0.86) c = (0.75, 0.76, 0.78);
  // A reclining figure on the deck (skin, white swimwear), and a seated
  // one in front of the hull.
  const skin = (0.86, 0.66, 0.52);
  final shade = 0.85 + 0.15 * photoNoise(x * 30, y * 30);
  final lying =
      _sq((x - 0.5) / 0.26) + _sq((y - 0.33) / 0.05) < 1 &&
      y < 0.36 + 0.4 * (x - 0.3);
  final torso = _sq((x - 0.64) / 0.07) + _sq((y - 0.24) / 0.09) < 1;
  final head = _sq((x - 0.66) / 0.04) + _sq((y - 0.13) / 0.05) < 1;
  final man = (x - 0.62).abs() < 0.11 - (0.8 - y) * 0.06 && y > 0.5 && y < 0.82;
  final manHead = _sq((x - 0.6) / 0.05) + _sq((y - 0.44) / 0.06) < 1;
  if (lying || torso || man) {
    c = (skin.$1 * shade, skin.$2 * shade, skin.$3 * shade);
  }
  if (head || manHead) c = (0.42 * shade, 0.30 * shade, 0.20 * shade);
  if (torso && (y - 0.22).abs() < 0.025) c = (0.96, 0.96, 0.95);
  if (man && (y - 0.76).abs() < 0.03) c = (0.94, 0.94, 0.93);
  return c;
}

/// A dark night photograph: flash lights over a crowd behind a metal
/// barrier, a figure in white, a warm brown pavement, and a title set in
/// gold near the bottom (embedded cover typography, which must stay
/// visible).
Rgb photoDark(double x, double y) {
  final n = photoNoise(x * 20, y * 20);
  Rgb c = (0.05 + 0.04 * n, 0.045 + 0.035 * n, 0.04 + 0.03 * n);
  // Flash lights.
  for (final (lx, ly) in const [(0.14, 0.09), (0.46, 0.07), (0.82, 0.1)]) {
    final d = math.sqrt(_sq(x - lx) + _sq((y - ly) * 1.4));
    final glow = math.max(0.0, 1 - d / 0.13);
    c = _mix(c, (0.95, 0.96, 1.0), glow * glow);
  }
  // The crowd: dark, warm, mottled, with heads.
  if (y > 0.14 && y < 0.56) {
    final body = photoNoise(x * 9, y * 6, octaves: 4);
    c = _mix(c, (0.22, 0.18, 0.15), body * 0.9);
    for (var i = 0; i < 9; i++) {
      final hx = 0.05 + i * 0.112, hy = 0.2 + 0.04 * ((i * 7) % 3);
      if (_sq((x - hx) / 0.035) + _sq((y - hy) / 0.045) < 1) {
        c = (0.36 * (0.8 + n * 0.3), 0.26 * (0.8 + n * 0.3), 0.20);
      }
    }
  }
  // The pavement.
  if (y >= 0.56) {
    c = _mix((0.27, 0.21, 0.16), (0.21, 0.16, 0.12), (y - 0.56) * 2.2);
    c = _mix(c, (0.33, 0.26, 0.19), (n - 0.45) * 0.6);
  }
  // The barrier: rails and posts.
  final rail = (y - 0.5).abs() < 0.006 || (y - 0.74).abs() < 0.005;
  final post = y > 0.5 && y < 0.74 && ((x * 22) % 1) < 0.12;
  if (rail || post) c = _mix((0.56, 0.53, 0.50), c, 0.25 + n * 0.3);
  // The figure: white outfit, hair, legs.
  final dress =
      (x - 0.5).abs() < 0.05 + (y - 0.2) * 0.12 && y > 0.2 && y < 0.44;
  final hair = _sq((x - 0.49) / 0.035) + _sq((y - 0.16) / 0.06) < 1;
  final legs =
      y >= 0.44 &&
      y < 0.72 &&
      ((x - 0.47).abs() < 0.016 || (x - 0.53).abs() < 0.016);
  if (dress) c = _mix((0.93, 0.92, 0.9), (0.75, 0.74, 0.72), n);
  if (hair) c = (0.70, 0.55, 0.36);
  if (legs) c = (0.72 * (0.85 + n * 0.2), 0.52, 0.38);
  // The title in gold: a small line of blocky letters, then a large one.
  if (x > 0.2 && x < 0.8) {
    final letter = ((x - 0.2) * 14) % 1;
    double? row;
    if (y > 0.8 && y < 0.835) row = (y - 0.8) / 0.035;
    if (y > 0.845 && y < 0.92) row = (y - 0.845) / 0.075;
    if (row != null &&
        letter < 0.68 &&
        (row < 0.22 || row > 0.78 || letter < 0.2 || letter > 0.5)) {
      c = (0.96, 0.66, 0.10);
    }
  }
  return c;
}

/// A bright beach photograph: pale sky, a thin sea, then pale sand over
/// the lower half with a striped parasol and a towel (closure 2).
Rgb photoSand(double x, double y) {
  final n = photoNoise(x * 30, y * 30);
  Rgb c = _mix((0.62, 0.78, 0.92), (0.88, 0.93, 0.96), y / 0.3);
  if (y >= 0.3 && y < 0.38) {
    c = _mix((0.20, 0.50, 0.64), (0.46, 0.72, 0.80), photoNoise(x * 50, y * 9));
  }
  if (y >= 0.38) {
    // Pale sand with ripples and grain.
    final ripple = 0.03 * math.sin(x * 40 + y * 90);
    c = _mix((0.93, 0.86, 0.74), (0.86, 0.78, 0.64), n + ripple);
  }
  // Parasol: a striped canopy on a pole.
  final canopy = _sq((x - 0.36) / 0.2) + _sq((y - 0.46) / 0.06) < 1 && y < 0.47;
  if (canopy) {
    c = ((x * 12).floor().isEven) ? (0.86, 0.22, 0.20) : (0.97, 0.95, 0.92);
  }
  if ((x - 0.36).abs() < 0.005 && y >= 0.46 && y < 0.7) c = (0.4, 0.35, 0.3);
  // A towel and a reclining figure.
  if (x > 0.52 && x < 0.86 && y > 0.66 && y < 0.74) {
    c = ((y * 60).floor().isEven) ? (0.18, 0.42, 0.62) : (0.94, 0.93, 0.9);
  }
  if (_sq((x - 0.68) / 0.13) + _sq((y - 0.66) / 0.025) < 1) {
    c = (0.80 * (0.9 + n * 0.1), 0.58, 0.44);
  }
  return c;
}

/// A pale sky photograph: soft clouds over almost all of it, a kite and
/// a low line of hills at the very bottom, pale blue below (closure 2).
Rgb photoSky(double x, double y) {
  Rgb c = _mix((0.56, 0.74, 0.90), (0.80, 0.88, 0.95), y);
  final cloud = photoNoise(x * 4 + 7, y * 6, octaves: 5);
  if (cloud > 0.5) c = _mix(c, (0.98, 0.98, 0.99), (cloud - 0.5) * 2.4);
  // A kite and its string.
  final kite = (x - 0.62).abs() / 0.06 + (y - 0.3).abs() / 0.09 < 1;
  if (kite) c = x < 0.62 ? (0.92, 0.36, 0.22) : (0.98, 0.78, 0.22);
  final string = (x - (0.62 - (y - 0.39) * 0.5)).abs() < 0.002 && y > 0.39;
  if (string) c = (0.4, 0.4, 0.45);
  return c;
}

/// A studio portrait on a bright yellow backdrop: a figure in dark
/// clothes, the yellow floor below (closure 2).
Rgb photoYellow(double x, double y) {
  final n = photoNoise(x * 16, y * 16);
  Rgb c = _mix((0.98, 0.84, 0.16), (0.95, 0.78, 0.10), y + (n - 0.5) * 0.2);
  // A soft floor line and shadow.
  if (y > 0.78) c = _mix(c, (0.90, 0.72, 0.08), (y - 0.78) * 2);
  final shadow = _sq((x - 0.56) / 0.2) + _sq((y - 0.8) / 0.03) < 1;
  if (shadow) c = _mix(c, (0.7, 0.55, 0.06), 0.5);
  // The figure.
  final head = _sq((x - 0.5) / 0.06) + _sq((y - 0.2) / 0.075) < 1;
  final body =
      (x - 0.5).abs() < 0.1 + (y - 0.28) * 0.12 && y > 0.28 && y < 0.62;
  final legs =
      y >= 0.62 &&
      y < 0.79 &&
      ((x - 0.46).abs() < 0.03 || (x - 0.55).abs() < 0.03);
  if (body || legs) c = (0.10 + n * 0.05, 0.10, 0.12);
  if (head) c = (0.62, 0.42, 0.30);
  return c;
}

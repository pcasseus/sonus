// Generated, photo-like artwork for the Now Playing evidence renders
// (EXPR-1.5-ACCEPTANCE-CLOSURE). The repository is public: every picture is
// drawn from a formula (a summer scene with sky, clouds, hills, sea, a pale
// boat deck and sunlit figures, with film grain), never a real photograph.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../visual_baselines/support/generated_artwork.dart';

typedef _Rgb = (double, double, double);

_Rgb _mix(_Rgb a, _Rgb b, double t) => (
  a.$1 + (b.$1 - a.$1) * t,
  a.$2 + (b.$2 - a.$2) * t,
  a.$3 + (b.$3 - a.$3) * t,
);

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Inside-ness (0 to 1, soft edge) of an ellipse at ([cx], [cy]).
double _ellipse(
  double u,
  double v,
  double cx,
  double cy,
  double rx,
  double ry, {
  double soft = 0.08,
  double tilt = 0,
}) {
  final du = u - cx, dv = v - cy;
  final c = math.cos(tilt), s = math.sin(tilt);
  final x = (du * c + dv * s) / rx, y = (-du * s + dv * c) / ry;
  final d = math.sqrt(x * x + y * y);
  return 1 - _smooth(1 - soft, 1 + soft, d);
}

double _hash(int x, int y) {
  var h = x * 374761393 + y * 668265263;
  h = (h ^ (h >> 13)) * 1274126177;
  return ((h ^ (h >> 16)) & 0xffff) / 0xffff;
}

/// The summer scene at scene coordinates [u] (0 left to 1 right) and [v]
/// (0 top to 1 bottom). Bright, with a pale deck along the foot: the
/// hardest case for white text.
_Rgb _scene(double u, double v) {
  // Sky: deeper blue at the top, hazy near the horizon.
  _Rgb c = _mix((0.42, 0.62, 0.84), (0.80, 0.88, 0.95), _smooth(0, 0.42, v));
  // Clouds: soft white heaps.
  var cloud = 0.0;
  for (final (cx, cy, rx, ry) in const [
    (0.12, 0.10, 0.16, 0.05),
    (0.30, 0.08, 0.10, 0.04),
    (0.20, 0.22, 0.18, 0.04),
    (0.05, 0.30, 0.10, 0.03),
  ]) {
    cloud = math.max(cloud, _ellipse(u, v, cx, cy, rx, ry, soft: 0.5));
  }
  c = _mix(c, (0.97, 0.97, 0.98), cloud * 0.85);
  // Hills on the left with pale houses.
  final ridge = 0.33 + 0.03 * math.sin(u * 17) + 0.02 * math.sin(u * 41);
  if (v > ridge && v < 0.47 && u < 0.62) {
    c = _mix((0.30, 0.38, 0.30), (0.52, 0.55, 0.50), (v - ridge) / 0.14);
    if (_hash((u * 90).floor(), (v * 90).floor()) > 0.82) {
      c = _mix(c, (0.93, 0.90, 0.86), 0.8);
    }
  }
  // Sea.
  if (v >= 0.47) {
    c = _mix((0.16, 0.34, 0.55), (0.10, 0.24, 0.42), _smooth(0.47, 0.7, v));
    if (_hash((u * 160).floor(), (v * 240).floor()) > 0.93) {
      c = _mix(c, (0.85, 0.92, 0.98), 0.6);
    }
  }
  // The boat: a pale curved deck across the lower half, its dark hull side
  // on the left, a pale floor along the foot.
  final deckTop = 0.50 + 0.12 * (1 - u) * (1 - u);
  if (v > deckTop) {
    c = _mix((0.95, 0.94, 0.92), (0.86, 0.85, 0.83), _smooth(deckTop, 1, v));
    final hullTop = deckTop + 0.07;
    if (v > hullTop && v < hullTop + 0.11 && u < 0.78) {
      c = _mix((0.22, 0.26, 0.33), (0.34, 0.38, 0.44), (v - hullTop) / 0.11);
    }
    if (v > 0.84) {
      c = _mix((0.90, 0.88, 0.85), (0.82, 0.79, 0.75), _smooth(0.84, 1, v));
    }
  }
  // Rails on the right.
  if ((u - 0.9).abs() < 0.012 && v > 0.6) c = (0.72, 0.74, 0.76);
  // Two sunlit figures: one reclining on the deck, one sitting below.
  const skin = (0.86, 0.64, 0.50);
  const shade = (0.62, 0.42, 0.32);
  const hair = (0.48, 0.32, 0.18);
  final reclining = math.max(
    _ellipse(u, v, 0.48, 0.47, 0.20, 0.035, tilt: -0.15, soft: 0.2),
    _ellipse(u, v, 0.72, 0.36, 0.06, 0.11, tilt: 0.3, soft: 0.2),
  );
  final sitting = math.max(
    _ellipse(u, v, 0.66, 0.66, 0.11, 0.15, soft: 0.15),
    _ellipse(u, v, 0.60, 0.86, 0.16, 0.05, soft: 0.2),
  );
  final figure = math.max(reclining, sitting);
  if (figure > 0) {
    final lit = _mix(skin, shade, _smooth(0.4, 1, u));
    c = _mix(c, lit, figure);
  }
  // Heads and hair.
  c = _mix(c, skin, _ellipse(u, v, 0.76, 0.24, 0.04, 0.05, soft: 0.2));
  c = _mix(c, hair, _ellipse(u, v, 0.77, 0.21, 0.05, 0.04, soft: 0.3));
  c = _mix(c, skin, _ellipse(u, v, 0.66, 0.48, 0.045, 0.055, soft: 0.2));
  c = _mix(c, hair, _ellipse(u, v, 0.66, 0.45, 0.05, 0.035, soft: 0.3));
  // Pale swimwear.
  c = _mix(c, (
    0.94,
    0.95,
    0.95,
  ), _ellipse(u, v, 0.74, 0.32, 0.05, 0.02, soft: 0.3));
  c = _mix(c, (
    0.70,
    0.80,
    0.80,
  ), _ellipse(u, v, 0.66, 0.78, 0.10, 0.03, soft: 0.3));
  return c;
}

/// A poster-shaped (9:16) cover with its title set across the top and the
/// artist across the foot: shows whether type is cropped.
_Rgb _poster(double x, double y) {
  _Rgb c = _mix((0.10, 0.12, 0.30), (0.45, 0.16, 0.32), y);
  c = _mix(c, (0.98, 0.70, 0.40), _ellipse(x, y, 0.5, 0.52, 0.28, 0.16));
  final top = y > 0.05 && y < 0.13 && x > 0.08 && x < 0.92;
  final foot = y > 0.87 && y < 0.93 && x > 0.2 && x < 0.8;
  if (top && ((x * 16).floor().isEven || y > 0.11)) return (0.98, 0.86, 0.36);
  if (foot && ((x * 20).floor().isEven || y > 0.915)) return (0.96, 0.96, 0.96);
  return c;
}

/// The colours of the two marks of [NowPlayingPhotoArt.markedPoster] and
/// [NowPlayingPhotoArt.markedSquare].
const markTop = (0.98, 0.98, 0.98);
const markFoot = (0.98, 0.84, 0.20);

/// A poster (9:16) with a solid mark at its very top and its very foot:
/// shows whether any edge content is cropped, hidden or dissolved.
_Rgb _markedPoster(double x, double y) {
  if (x > 0.15 && x < 0.85 && y > 0.015 && y < 0.07) return markTop;
  if (x > 0.15 && x < 0.85 && y > 0.93 && y < 0.985) return markFoot;
  _Rgb c = _mix((0.12, 0.14, 0.32), (0.42, 0.16, 0.30), y);
  return _mix(c, (0.98, 0.70, 0.40), _ellipse(x, y, 0.5, 0.5, 0.3, 0.17));
}

/// A square cover with the same marks at its very top and foot.
_Rgb _markedSquare(double x, double y) => _markedPoster(x, y);

/// Writes the generated pictures once per test isolate.
class NowPlayingPhotoArt {
  NowPlayingPhotoArt._(
    this.photoSquare,
    this.photoPortrait,
    this.photoLandscape,
    this.poster,
    this.markedPoster,
    this.markedSquare,
  );

  static NowPlayingPhotoArt? _instance;

  static NowPlayingPhotoArt ensure() {
    final existing = _instance;
    if (existing != null) return existing;
    final dir = Directory.systemTemp.createTempSync('sonus_np_photo_art');
    String write(String name, int w, int h, _Rgb Function(double, double) at) {
      final rgb = Uint8List(w * h * 3);
      int byte(double v) => (v.clamp(0.0, 1.0) * 255).round();
      for (var py = 0; py < h; py++) {
        for (var px = 0; px < w; px++) {
          final (r, g, b) = at(px / (w - 1), py / (h - 1));
          // Film grain.
          final n = (_hash(px, py) - 0.5) * 0.035;
          final i = (py * w + px) * 3;
          rgb[i] = byte(r + n);
          rgb[i + 1] = byte(g + n);
          rgb[i + 2] = byte(b + n);
        }
      }
      final file = File('${dir.path}${Platform.pathSeparator}$name.png')
        ..writeAsBytesSync(encodePngRgb(w, h, rgb), flush: true);
      return file.path;
    }

    return _instance = NowPlayingPhotoArt._(
      write('photo_square', 480, 480, _scene),
      // The same scene framed tall (2:3) and wide (16:9).
      write('photo_portrait', 400, 600, (x, y) => _scene(0.12 + 0.76 * x, y)),
      write('photo_landscape', 640, 360, (x, y) => _scene(x, 0.18 + 0.64 * y)),
      write('poster', 360, 640, _poster),
      write('marked_poster', 360, 640, _markedPoster),
      write('marked_square', 480, 480, _markedSquare),
    );
  }

  final String photoSquare;
  final String photoPortrait;
  final String photoLandscape;
  final String poster;
  final String markedPoster;
  final String markedSquare;
}

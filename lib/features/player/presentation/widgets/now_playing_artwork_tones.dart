import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../domain/models/playback_repeat_mode.dart';
import '../../domain/models/playback_state.dart';
import '../controllers/playback_state_controller.dart';

import '../../../../core/design/widgets/playback/sonus_now_playing_view.dart';

/// Reads, from a cover file, what Now Playing needs to lay the artwork out
/// as the screen and keep its text readable (EXPR-1.5-ACCEPTANCE-CLOSURE):
/// the picture's own shape, the brightest colour its soft continuation can
/// show at each height, how much detail (lettering, edges) each height
/// holds, and the colours along its top and foot.
///
/// The cover is decoded once, small ([decodeWidth] px), off the frame;
/// results are kept for the most recent [capacity] covers.
class NowPlayingArtworkToneSampler {
  NowPlayingArtworkToneSampler({this.capacity = 24});

  /// The app-wide sampler.
  static final NowPlayingArtworkToneSampler shared =
      NowPlayingArtworkToneSampler();

  final int capacity;

  /// Decoded this wide: enough for soft colour and brightness.
  static const int decodeWidth = 96;

  final Map<String, SonusNowPlayingArtworkTones?> _results =
      <String, SonusNowPlayingArtworkTones?>{};
  final Map<String, Future<SonusNowPlayingArtworkTones?>> _pending =
      <String, Future<SonusNowPlayingArtworkTones?>>{};

  /// Whether [path] has been read (its result may still be null, for a
  /// file that could not be decoded).
  bool hasResult(String path) => _results.containsKey(path);

  /// The tones read for [path], if any.
  SonusNowPlayingArtworkTones? cached(String path) => _results[path];

  /// The tones of the cover Now Playing showed last: while a new cover is
  /// read, a cover of the same shape keeps that placement.
  SonusNowPlayingArtworkTones? lastShown;

  /// Reads [path] once; later calls share the result. The read belongs to
  /// no caller (it runs in the root zone), so a page that closes, or a
  /// read ahead that nobody waits for, still fills the cache.
  Future<SonusNowPlayingArtworkTones?> tonesFor(String path) {
    if (_results.containsKey(path)) {
      return SynchronousFuture<SonusNowPlayingArtworkTones?>(_results[path]);
    }
    return _pending[path] ??= Zone.root.run(
      () => _read(path).then((tones) {
        _pending.remove(path);
        _results.remove(path);
        _results[path] = tones;
        while (_results.length > capacity) {
          _results.remove(_results.keys.first);
        }
        return tones;
      }),
    );
  }

  @visibleForTesting
  void clear() {
    _results.clear();
    _pending.clear();
    lastShown = null;
  }

  static Future<SonusNowPlayingArtworkTones?> _read(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.min(decodeWidth, width),
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final tones = data == null
          ? null
          : analyse(
              width: image.width,
              height: image.height,
              rgba: data.buffer.asUint8List(),
              aspect: width / height,
            );
      image.dispose();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      return tones;
    } on Object {
      return null;
    }
  }

  /// The blur of the artwork's continuation as a share of the picture's
  /// width, across and down: a little less than Now Playing draws
  /// ([SonusNowPlayingView.stageBlurSigma] over a phone-wide picture, its
  /// reflection stretched twofold), as a lighter blur averages less, so
  /// its brightest colours are, if anything, brighter than those shown.
  static const double blurAcross = 0.08;
  static const double blurDown = 0.04;

  /// Number of bands the picture's height is read in.
  static const int bands = 20;

  /// The tones of a decoded picture: [rgba] is [width] x [height] pixels,
  /// [aspect] the original picture's width over height.
  @visibleForTesting
  static SonusNowPlayingArtworkTones analyse({
    required int width,
    required int height,
    required Uint8List rgba,
    required double aspect,
  }) {
    final channels = List<Float64List>.generate(
      3,
      (_) => Float64List(width * height),
    );
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 4;
        for (var c = 0; c < 3; c++) {
          channels[c][y * width + x] = rgba[i + c] / 255;
        }
      }
    }

    Float64List kernel(double sigma, int reach) {
      final weights = Float64List(reach * 2 + 1);
      var total = 0.0;
      for (var k = -reach; k <= reach; k++) {
        final w = math.exp(-(k * k) / (2 * sigma * sigma));
        weights[k + reach] = w;
        total += w;
      }
      for (var k = 0; k < weights.length; k++) {
        weights[k] /= total;
      }
      return weights;
    }

    // As Now Playing draws it: the sides extended (clamped), the top and
    // foot reflected (mirrored).
    int mirror(int i, int n) {
      if (n == 1) return 0;
      final period = 2 * n;
      var m = i % period;
      if (m < 0) m += period;
      return m < n ? m : period - 1 - m;
    }

    Float64List blur(Float64List source, bool across) {
      final sigma = math.max(0.5, (across ? blurAcross : blurDown) * width);
      final reach = (sigma * 3).ceil();
      final weights = kernel(sigma, reach);
      final out = Float64List(source.length);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          var sum = 0.0;
          for (var k = -reach; k <= reach; k++) {
            final sx = across ? (x + k).clamp(0, width - 1) : x;
            final sy = across ? y : mirror(y + k, height);
            sum += source[sy * width + sx] * weights[k + reach];
          }
          out[y * width + x] = sum;
        }
      }
      return out;
    }

    final blurred = [
      for (final channel in channels) blur(blur(channel, true), false),
    ];

    Color at(int x, int y) => Color.from(
      alpha: 1,
      red: blurred[0][y * width + x].clamp(0.0, 1.0),
      green: blurred[1][y * width + x].clamp(0.0, 1.0),
      blue: blurred[2][y * width + x].clamp(0.0, 1.0),
    );

    final brightest = <Color>[];
    for (var band = 0; band < bands; band++) {
      final from = (band * height / bands).floor();
      final to = math.max(from + 1, ((band + 1) * height / bands).floor());
      Color? best;
      var bestLuminance = -1.0;
      for (var y = from; y < math.min(to, height); y++) {
        for (var x = 0; x < width; x++) {
          final colour = at(x, y);
          final luminance = colour.computeLuminance();
          if (luminance > bestLuminance) {
            bestLuminance = luminance;
            best = colour;
          }
        }
      }
      brightest.add(best ?? brightest.lastOrNull ?? const Color(0xFFFFFFFF));
    }

    Color average(int from, int to) {
      final sums = [0.0, 0.0, 0.0];
      var count = 0;
      for (var y = from; y < to; y++) {
        for (var x = 0; x < width; x++) {
          for (var c = 0; c < 3; c++) {
            sums[c] += channels[c][y * width + x];
          }
          count++;
        }
      }
      return Color.from(
        alpha: 1,
        red: sums[0] / count,
        green: sums[1] / count,
        blue: sums[2] / count,
      );
    }

    // Detail: per row, the mean step in brightness to the next pixel
    // across and down; a band keeps its busiest row. Lettering and hard
    // edges score high, sky, gradients and grain low.
    double luminanceAt(int x, int y) {
      final i = y * width + x;
      return 0.2126 * channels[0][i] +
          0.7152 * channels[1][i] +
          0.0722 * channels[2][i];
    }

    final rowDetail = List<double>.generate(height, (y) {
      var sum = 0.0;
      for (var x = 0; x < width; x++) {
        final here = luminanceAt(x, y);
        if (x + 1 < width) sum += (luminanceAt(x + 1, y) - here).abs();
        if (y + 1 < height) sum += (luminanceAt(x, y + 1) - here).abs();
      }
      return sum / width;
    });
    final detail = <double>[
      for (var band = 0; band < bands; band++)
        () {
          final from = (band * height / bands).floor();
          final to = math.max(from + 1, ((band + 1) * height / bands).floor());
          var most = 0.0;
          for (var y = from; y < math.min(to, height); y++) {
            most = math.max(most, rowDetail[y]);
          }
          return most;
        }(),
    ];

    final edge = math.max(1, (height * 0.08).round());
    return SonusNowPlayingArtworkTones(
      aspect: aspect,
      brightest: brightest,
      top: average(0, edge),
      foot: average(height - edge, height),
      detail: detail,
    );
  }
}

/// Reads covers ahead for Now Playing (EXPR-1.5-ACCEPTANCE-CLOSURE): the
/// current song's as soon as playback knows it, then the next [lookAhead]
/// in the queue, so opening Now Playing, or the next song arriving on it,
/// normally finds the placement already known and nothing moves.
///
/// Cheap: each cover is read once (a small decode, shared with the page
/// through [NowPlayingArtworkToneSampler]), one at a time, only when the
/// current song or the queue around it changes; never on playback ticks.
/// The read is needed in every appearance (Low effects included: it sets
/// where the picture sits and how strong the scrim is), and adds no blur.
class NowPlayingArtworkPrefetcher {
  NowPlayingArtworkPrefetcher({
    required this._state,
    NowPlayingArtworkToneSampler? sampler,
    this.lookAhead = 2,
  }) : _sampler = sampler ?? NowPlayingArtworkToneSampler.shared {
    _state.addListener(_update);
    _update();
  }

  final PlaybackStateController _state;
  final NowPlayingArtworkToneSampler _sampler;

  /// How many songs after the current one are read ahead.
  final int lookAhead;

  List<String> _wanted = const [];
  bool _reading = false;
  bool _disposed = false;

  /// The covers wanted now, the current song's first.
  static List<String> coversAround(PlaybackState state, {int lookAhead = 2}) {
    final queue = state.queue;
    if (!queue.hasCurrentTrack) return const [];
    final tracks = queue.tracks;
    final wraps = state.repeatMode == PlaybackRepeatMode.all;
    final paths = <String>[];
    for (var step = 0; step <= lookAhead; step++) {
      var index = queue.currentIndex + step;
      if (index >= tracks.length) {
        if (!wraps) break;
        index %= tracks.length;
      }
      final path = tracks[index].artworkPath?.trim();
      if (path != null && path.isNotEmpty && !paths.contains(path)) {
        paths.add(path);
      }
    }
    return paths;
  }

  void _update() {
    final wanted = coversAround(_state.state, lookAhead: lookAhead);
    if (listEquals(wanted, _wanted)) return;
    _wanted = wanted;
    if (!_reading) unawaited(_readWanted());
  }

  Future<void> _readWanted() async {
    _reading = true;
    try {
      // Re-checked after every read: the queue may have moved on.
      while (!_disposed) {
        final next = _wanted
            .where((path) => !_sampler.hasResult(path))
            .firstOrNull;
        if (next == null) break;
        await _sampler.tonesFor(next);
      }
    } finally {
      _reading = false;
    }
  }

  void dispose() {
    _disposed = true;
    _state.removeListener(_update);
  }
}

import 'dart:math' as math;
import 'dart:typed_data';

import 'onset_accumulator.dart';
import 'rhythm_parameters.dart';

// App Update 1.7 Fusion F6-1: from the stored onset features to the
// normalised onset envelope, the activity mask and the autocorrelation.

/// A run of frames [start, end) with sound, separated from its neighbours
/// by at least the minimum silence gap.
class ActiveSegment {
  const ActiveSegment(this.start, this.end);

  final int start;
  final int end;

  int get length => end - start;
}

class RhythmSignal {
  const RhythmSignal({
    required this.framesPerSecond,
    required this.onset,
    required this.lowOnset,
    required this.segments,
    required this.activeFrames,
  });

  final int framesPerSecond;

  /// The onset envelope: flux above its 1 s local mean, divided by its
  /// standard deviation; zero outside the segments.
  final Float64List onset;

  /// The same for the low band (not normalised to the full band).
  final Float64List lowOnset;

  final List<ActiveSegment> segments;
  final int activeFrames;

  int get length => onset.length;

  double get activeSeconds => activeFrames / framesPerSecond;
}

/// The total level of each frame from its coarse band levels.
Float64List frameLevels(OnsetFeatures features) {
  const bands = OnsetAccumulator.coarseBands;
  final n = features.length;
  final out = Float64List(n);
  for (var k = 0; k < n; k++) {
    var power = 0.0;
    for (var c = 0; c < bands; c++) {
      final db = OnsetAccumulator.decodeLevel(features.levels[k * bands + c]);
      power += math.pow(10, db / 10);
    }
    out[k] = 10 * math.log(power) / math.ln10;
  }
  return out;
}

RhythmSignal prepareSignal(OnsetFeatures features, RhythmParameters p) {
  final n = features.length;
  final fps = features.framesPerSecond;
  final level = frameLevels(features);

  // Activity: within activeRelativeDb of the loud level (95th percentile
  // of frames above the floor), and above the absolute floor.
  final floorTotal =
      p.floorDb + 10 * math.log(OnsetAccumulator.coarseBands) / math.ln10;
  final audible = [
    for (final l in level)
      if (l > floorTotal + 1) l,
  ]..sort();
  final loud = audible.isEmpty
      ? p.floorDb
      : audible[((audible.length - 1) * 0.95).round()];
  final threshold = math.max(p.activeFloorDb, loud - p.activeRelativeDb);
  final active = [for (final l in level) l >= threshold];

  // Segments: active runs joined across gaps shorter than the minimum.
  final minGap = (p.minSilenceGapSeconds * fps).round();
  final segments = <ActiveSegment>[];
  var k = 0;
  var activeFrames = 0;
  while (k < n) {
    if (!active[k]) {
      k++;
      continue;
    }
    final start = k;
    var end = k;
    var quiet = 0;
    while (k < n && quiet < minGap) {
      if (active[k]) {
        end = k + 1;
        quiet = 0;
      } else {
        quiet++;
      }
      k++;
    }
    segments.add(ActiveSegment(start, end));
    activeFrames += end - start;
    k = end;
  }

  final onset = _novelty(features.flux, fps, segments);
  final low = _novelty(features.lowFlux, fps, segments);
  _normalise(onset, segments);
  _normalise(low, segments);
  return RhythmSignal(
    framesPerSecond: fps,
    onset: onset,
    lowOnset: low,
    segments: List.unmodifiable(segments),
    activeFrames: activeFrames,
  );
}

/// Flux above its local (1 s) mean, inside segments only.
Float64List _novelty(Float32List flux, int fps, List<ActiveSegment> segments) {
  final n = flux.length;
  final prefix = Float64List(n + 1);
  for (var i = 0; i < n; i++) {
    prefix[i + 1] = prefix[i] + flux[i];
  }
  final half = fps ~/ 2;
  final out = Float64List(n);
  for (final s in segments) {
    for (var i = s.start; i < s.end; i++) {
      final lo = math.max(s.start, i - half);
      final hi = math.min(s.end, i + half + 1);
      final mean = (prefix[hi] - prefix[lo]) / (hi - lo);
      final v = flux[i] - mean;
      out[i] = v > 0 ? v : 0;
    }
  }
  return out;
}

/// Divides by the standard deviation over the segments (unchanged when it
/// is zero).
void _normalise(Float64List x, List<ActiveSegment> segments) {
  var sum = 0.0;
  var squares = 0.0;
  var count = 0;
  for (final s in segments) {
    for (var i = s.start; i < s.end; i++) {
      sum += x[i];
      squares += x[i] * x[i];
      count++;
    }
  }
  if (count == 0) return;
  final mean = sum / count;
  final variance = squares / count - mean * mean;
  if (variance <= 1e-12) return;
  final sd = math.sqrt(variance);
  for (var i = 0; i < x.length; i++) {
    x[i] /= sd;
  }
}

/// Normalised, unbiased autocorrelation of the mean-removed onset envelope
/// inside the segments, for lags 0..[maxLag]. r[0] == 1 unless the
/// envelope is flat (then every value is 0).
Float64List autocorrelation(RhythmSignal signal, int maxLag) {
  final n = signal.length;
  final x = Float64List(n);
  var sum = 0.0;
  for (final s in signal.segments) {
    for (var i = s.start; i < s.end; i++) {
      sum += signal.onset[i];
    }
  }
  final mean = signal.activeFrames == 0 ? 0.0 : sum / signal.activeFrames;
  for (final s in signal.segments) {
    for (var i = s.start; i < s.end; i++) {
      x[i] = signal.onset[i] - mean;
    }
  }
  final lags = math.min(maxLag, n - 1);
  final r = Float64List(maxLag + 1);
  if (lags < 0) return r;
  for (var l = 0; l <= lags; l++) {
    var acc = 0.0;
    for (var i = 0; i + l < n; i++) {
      acc += x[i] * x[i + l];
    }
    r[l] = acc * n / (n - l);
  }
  final zero = r[0];
  if (zero <= 1e-12) return Float64List(maxLag + 1);
  for (var l = 0; l <= maxLag; l++) {
    r[l] /= zero;
  }
  return r;
}

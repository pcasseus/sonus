import 'dart:math' as math;
import 'dart:typed_data';

import 'rhythm_signal.dart';

// App Update 1.7 Fusion F6-2: beat tracking by dynamic programming (Ellis,
// "Beat Tracking by Dynamic Programming", JNMR 2007; the formulation
// librosa uses). Each active segment is tracked on its own, so no beat is
// invented across a silence and tracking restarts after it.

/// Beat frames over every segment of [signal] for a beat [period] in
/// frames. Increasing.
List<int> trackBeats(RhythmSignal signal, double period, double tightness) {
  final beats = <int>[];
  for (final segment in signal.segments) {
    if (segment.length < 2 * period) continue;
    beats.addAll(
      _trackSegment(
        signal.onset,
        segment.start,
        segment.end,
        period,
        tightness,
      ),
    );
  }
  return beats;
}

List<int> _trackSegment(
  Float64List onset,
  int from,
  int to,
  double period,
  double tightness,
) {
  final n = to - from;
  final score = _localScore(onset, from, to, period);
  final lo = math.max(1, (period / 2).round());
  final hi = math.max(lo, (2 * period).round());
  final penalty = Float64List(hi + 1);
  for (var d = lo; d <= hi; d++) {
    final x = math.log(d / period);
    penalty[d] = tightness * x * x;
  }
  final cumulative = Float64List(n);
  final back = Int32List(n);
  for (var t = 0; t < n; t++) {
    var best = double.negativeInfinity;
    var arg = -1;
    final first = math.max(0, t - hi);
    for (var q = t - lo; q >= first; q--) {
      final v = cumulative[q] - penalty[t - q];
      if (v > best) {
        best = v;
        arg = q;
      }
    }
    if (arg >= 0 && best > 0) {
      cumulative[t] = score[t] + best;
      back[t] = arg;
    } else {
      cumulative[t] = score[t];
      back[t] = -1;
    }
  }
  final last = _lastBeat(cumulative);
  if (last < 0) return const [];
  final reversed = <int>[];
  for (var t = last; t >= 0; t = back[t]) {
    reversed.add(t);
  }
  final beats = [for (final t in reversed.reversed) t + from];
  return _trim(beats, onset);
}

/// The onset envelope smoothed by a Gaussian of period/32 (Ellis).
Float64List _localScore(Float64List onset, int from, int to, double period) {
  final n = to - from;
  final sigma = period / 32;
  final out = Float64List(n);
  if (sigma < 0.5) {
    for (var i = 0; i < n; i++) {
      out[i] = onset[from + i];
    }
    return out;
  }
  final radius = (3 * sigma).ceil();
  final kernel = Float64List(2 * radius + 1);
  var total = 0.0;
  for (var j = -radius; j <= radius; j++) {
    final w = math.exp(-0.5 * (j / sigma) * (j / sigma));
    kernel[j + radius] = w;
    total += w;
  }
  for (var i = 0; i < n; i++) {
    var acc = 0.0;
    for (var j = -radius; j <= radius; j++) {
      final k = i + j;
      if (k >= 0 && k < n) acc += kernel[j + radius] * onset[from + k];
    }
    out[i] = acc / total;
  }
  return out;
}

/// The last local maximum of the cumulative score that reaches half the
/// median of its local maxima (librosa's rule).
int _lastBeat(Float64List cumulative) {
  final n = cumulative.length;
  final maxima = <int>[];
  for (var t = 1; t + 1 < n; t++) {
    if (cumulative[t] > cumulative[t - 1] &&
        cumulative[t] >= cumulative[t + 1]) {
      maxima.add(t);
    }
  }
  if (maxima.isEmpty) return n == 0 ? -1 : n - 1;
  final values = [for (final t in maxima) cumulative[t]]..sort();
  final half = 0.5 * values[values.length ~/ 2];
  for (var i = maxima.length - 1; i >= 0; i--) {
    if (cumulative[maxima[i]] >= half) return maxima[i];
  }
  return maxima.last;
}

/// Removes weak beats at either end (fade-ins and fade-outs, where the
/// tracker only extrapolates).
List<int> _trim(List<int> beats, Float64List onset) {
  if (beats.length < 3) return beats;
  final strength = [for (final b in beats) beatStrength(onset, b)];
  var squares = 0.0;
  for (final s in strength) {
    squares += s * s;
  }
  final threshold = 0.5 * math.sqrt(squares / strength.length);
  var first = 0;
  var last = beats.length - 1;
  while (first < last && strength[first] < threshold) {
    first++;
  }
  while (last > first && strength[last] < threshold) {
    last--;
  }
  return beats.sublist(first, last + 1);
}

/// The largest onset within one frame of [frame].
double beatStrength(Float64List onset, int frame) {
  var best = 0.0;
  for (var k = frame - 1; k <= frame + 1; k++) {
    if (k >= 0 && k < onset.length && onset[k] > best) best = onset[k];
  }
  return best;
}

/// The time (in frames, fractional) of the onset peak a beat sits on: the
/// largest onset within one frame, refined by a parabola through its
/// neighbours. Without a peak there, the beat frame itself.
double refineBeat(Float64List onset, int frame) {
  var m = frame;
  for (var k = frame - 1; k <= frame + 1; k++) {
    if (k > 0 && k + 1 < onset.length && onset[k] > onset[m]) m = k;
  }
  if (m <= 0 || m + 1 >= onset.length) return frame.toDouble();
  final y0 = onset[m - 1];
  final y1 = onset[m];
  final y2 = onset[m + 1];
  if (!(y1 > y0 && y1 >= y2)) return frame.toDouble();
  final denominator = y0 - 2 * y1 + y2;
  if (denominator >= 0) return m.toDouble();
  final delta = 0.5 * (y0 - y2) / denominator;
  return m + delta.clamp(-0.5, 0.5);
}

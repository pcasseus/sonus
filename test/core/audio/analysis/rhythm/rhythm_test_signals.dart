import 'dart:math' as math;
import 'dart:typed_data';

// App Update 1.7 Fusion F6 evaluation: synthetic, labelled rhythm signals.
// No recordings are used: every beat, downbeat and section start is known
// because the signal was built from it. Deterministic (seeded).

enum RhythmStyle {
  /// A click on every beat (accented bar starts when [TrackSpec.accent]).
  click,

  /// Kick on 1 and 3, snare on 2 and 4, eighth-note hats, a chord per bar
  /// and bass on 1 and 3.
  rock,

  /// As rock, with the off-beat hats swung to two thirds of the beat.
  swing,

  /// Kick on 1, the "and" of 2 and the "and" of 3; snare on 2 and 4;
  /// sixteenth-note hats; chords pushed an eighth early.
  syncopated,

  /// Three-beat bars: kick on 1, hats and snare on 2 and 3.
  waltz,
}

class TrackSpec {
  const TrackSpec({
    required this.bpm,
    this.style = RhythmStyle.rock,
    this.seconds = 40,
    this.drift = 0,
    this.gaps = const [],
    this.snrDb,
    this.accent = false,
    this.sectionBars = 0,
    this.seed = 1,
    this.start = 0.3,
  });

  final double bpm;
  final RhythmStyle style;
  final double seconds;

  /// Tempo ramps linearly from bpm * (1 - drift) to bpm * (1 + drift).
  final double drift;

  /// Digital silence (start seconds, length seconds).
  final List<(double, double)> gaps;

  /// White noise at this signal-to-noise ratio (dB); null for none.
  final double? snrDb;

  final bool accent;

  /// Bars per section (instrumentation, key and level change); 0 = none.
  final int sectionBars;
  final int seed;

  /// When the first beat sounds (seconds).
  final double start;

  String get name =>
      '${style.name}@${bpm.toStringAsFixed(0)}'
      '${drift > 0 ? ' drift±${(drift * 100).toStringAsFixed(0)}%' : ''}'
      '${gaps.isNotEmpty ? ' gaps' : ''}'
      '${snrDb != null ? ' snr${snrDb!.toStringAsFixed(0)}' : ''}'
      '${accent ? ' accent' : ''}'
      '${sectionBars > 0 ? ' sections$sectionBars' : ''}';
}

class SyntheticTrack {
  const SyntheticTrack({
    required this.spec,
    required this.rate,
    required this.samples,
    required this.beats,
    required this.downbeats,
    required this.sectionStarts,
  });

  final TrackSpec spec;
  final int rate;
  final Float32List samples;

  /// True beat, downbeat and section-start times (seconds), excluding any
  /// that fall in a gap, and section starts without four bars after them.
  final List<double> beats;
  final List<double> downbeats;
  final List<double> sectionStarts;
}

/// Chord roots (semitones above C) of each section's progression.
const List<List<int>> _progressions = [
  [0, 9, 5, 7], // C Am F G
  [2, 7, 11, 4], // D G B E
  [5, 0, 10, 3], // F C Bb Eb
  [9, 4, 2, 7], // A E D G
];

SyntheticTrack renderTrack(TrackSpec spec, {int rate = 11025}) {
  final n = (spec.seconds * rate).round();
  final out = Float64List(n);
  final random = math.Random(spec.seed);
  final beatsPerBar = spec.style == RhythmStyle.waltz ? 3 : 4;

  // Beat times with optional linear drift.
  final beats = <double>[];
  final approxCount = (spec.seconds * spec.bpm / 60).ceil() + 1;
  var t = spec.start;
  for (var i = 0; t < spec.seconds - 0.5; i++) {
    beats.add(t);
    final f = approxCount <= 1 ? 0.0 : i / (approxCount - 1);
    final bpm = spec.bpm * (1 - spec.drift + 2 * spec.drift * f);
    t += 60 / bpm;
  }
  double at(double beat) {
    final i = beat.floor();
    if (i + 1 >= beats.length) {
      final p = beats.length > 1 ? beats.last - beats[beats.length - 2] : 0.5;
      return beats.last + (beat - beats.length + 1) * p;
    }
    return beats[i] + (beat - i) * (beats[i + 1] - beats[i]);
  }

  final kick = _kick(rate);
  final snare = _snare(rate, random);
  final hat = _hat(rate, random);
  final click = _click(rate, 2000, 0.5);
  final accentClick = _click(rate, 1200, 0.9);

  final bars = beats.length ~/ beatsPerBar + 1;
  final sectionStarts = <double>[];
  for (var bar = 0; bar < bars; bar++) {
    final b0 = bar * beatsPerBar;
    if (b0 >= beats.length) break;
    final section = spec.sectionBars > 0 ? bar ~/ spec.sectionBars : 0;
    // A section start counts when four complete bars follow it (what a
    // boundary detector comparing four bars either side can see).
    if (spec.sectionBars > 0 &&
        bar > 0 &&
        bar % spec.sectionBars == 0 &&
        b0 + 5 * beatsPerBar <= beats.length) {
      sectionStarts.add(beats[b0]);
    }
    final gain = spec.sectionBars > 0 && section.isOdd ? 1.6 : 1.0;
    final bright = spec.sectionBars > 0 && section.isOdd;
    final progression = _progressions[section % _progressions.length];
    final root = progression[bar % 4];
    void hit(Float64List sound, double beat, [double g = 1]) =>
        _mix(out, sound, (at(b0 + beat) * rate).round(), g * gain);

    switch (spec.style) {
      case RhythmStyle.click:
        for (var k = 0; k < beatsPerBar; k++) {
          hit(spec.accent && k == 0 ? accentClick : click, k.toDouble());
        }
      case RhythmStyle.rock:
      case RhythmStyle.swing:
        hit(kick, 0);
        hit(kick, 2);
        hit(snare, 1);
        hit(snare, 3);
        final off = spec.style == RhythmStyle.swing ? 2 / 3 : 0.5;
        if (!bright || spec.sectionBars == 0) {
          for (var k = 0; k < 4; k++) {
            hit(hat, k.toDouble());
            hit(hat, k + off, 0.6);
          }
        } else {
          for (var k = 0; k < 4; k++) {
            hit(hat, k.toDouble(), 1.4);
          }
        }
        _chord(out, rate, root, at(b0.toDouble()), at(b0 + 4.0), gain, bright);
        _bass(out, rate, root, at(b0.toDouble()), gain);
        _bass(out, rate, root, at(b0 + 2.0), gain * 0.8);
      case RhythmStyle.syncopated:
        hit(kick, 0);
        hit(kick, 1.5, 0.8);
        hit(kick, 2.5, 0.8);
        hit(snare, 1);
        hit(snare, 3);
        for (var k = 0; k < 16; k++) {
          hit(hat, k / 4, k.isEven ? 0.6 : 0.3);
        }
        // Chords arrive an eighth before the bar line.
        _chord(
          out,
          rate,
          root,
          at(math.max(0, b0 - 0.5)),
          at(b0 + 3.5),
          gain,
          bright,
        );
        _bass(out, rate, root, at(b0.toDouble()), gain);
        _bass(out, rate, root, at(b0 + 1.5), gain * 0.7);
      case RhythmStyle.waltz:
        hit(kick, 0);
        hit(snare, 1, 0.5);
        hit(snare, 2, 0.5);
        for (var k = 0; k < 3; k++) {
          hit(hat, k.toDouble(), 0.7);
        }
        _chord(out, rate, root, at(b0.toDouble()), at(b0 + 3.0), gain, false);
        _bass(out, rate, root, at(b0.toDouble()), gain);
    }
  }

  if (spec.snrDb != null) {
    var power = 0.0;
    for (final x in out) {
      power += x * x;
    }
    power /= n;
    final noiseRms = math.sqrt(power / math.pow(10, spec.snrDb! / 10));
    final a = noiseRms * math.sqrt(3);
    for (var i = 0; i < n; i++) {
      out[i] += a * (random.nextDouble() * 2 - 1);
    }
  }

  bool inGap(double time) {
    for (final (start, length) in spec.gaps) {
      if (time >= start - 0.05 && time < start + length + 0.05) return true;
    }
    return false;
  }

  for (final (start, length) in spec.gaps) {
    final from = (start * rate).round().clamp(0, n);
    final to = ((start + length) * rate).round().clamp(0, n);
    for (var i = from; i < to; i++) {
      out[i] = 0;
    }
  }

  // Normalise to a -1 dBFS peak.
  var peak = 0.0;
  for (final x in out) {
    peak = math.max(peak, x.abs());
  }
  final scale = peak <= 0 ? 1.0 : 0.89 / peak;
  final samples = Float32List(n);
  for (var i = 0; i < n; i++) {
    samples[i] = out[i] * scale;
  }
  final downbeats = [
    for (var i = 0; i < beats.length; i += beatsPerBar) beats[i],
  ];
  return SyntheticTrack(
    spec: spec,
    rate: rate,
    samples: samples,
    beats: [
      for (final b in beats)
        if (!inGap(b)) b,
    ],
    downbeats: [
      for (final b in downbeats)
        if (!inGap(b)) b,
    ],
    sectionStarts: [
      for (final b in sectionStarts)
        if (!inGap(b)) b,
    ],
  );
}

void _mix(Float64List out, Float64List sound, int at, double gain) {
  for (var i = 0; i < sound.length; i++) {
    final k = at + i;
    if (k >= 0 && k < out.length) out[k] += sound[i] * gain;
  }
}

Float64List _kick(int rate) {
  final n = (0.25 * rate).round();
  final out = Float64List(n);
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    final hz = 50 + 100 * math.exp(-t / 0.03);
    phase += 2 * math.pi * hz / rate;
    out[i] = 0.9 * math.sin(phase) * math.exp(-t / 0.08);
  }
  return out;
}

Float64List _snare(int rate, math.Random random) {
  final n = (0.2 * rate).round();
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    out[i] =
        0.4 * (random.nextDouble() * 2 - 1) * math.exp(-t / 0.05) +
        0.3 * math.sin(2 * math.pi * 180 * t) * math.exp(-t / 0.06);
  }
  return out;
}

Float64List _hat(int rate, math.Random random) {
  final n = (0.06 * rate).round();
  final out = Float64List(n);
  var previous = 0.0;
  for (var i = 0; i < n; i++) {
    final x = random.nextDouble() * 2 - 1;
    out[i] = 0.15 * (x - previous) * math.exp(-i / rate / 0.015);
    previous = x;
  }
  return out;
}

Float64List _click(int rate, double hz, double amplitude) {
  final n = (0.03 * rate).round();
  return Float64List.fromList([
    for (var i = 0; i < n; i++)
      amplitude *
          math.sin(2 * math.pi * hz * i / rate) *
          math.exp(-i / rate / 0.006),
  ]);
}

double _hz(int semitonesAboveC, int octave) =>
    261.6256 * math.pow(2, (semitonesAboveC + 12 * (octave - 4)) / 12);

/// A major or minor triad (minor on A and E roots) with a soft attack,
/// sustained from [from] to [to] seconds.
void _chord(
  Float64List out,
  int rate,
  int root,
  double from,
  double to,
  double gain,
  bool bright,
) {
  final minor = root == 9 || root == 4 || root == 11;
  final notes = [root, root + (minor ? 3 : 4), root + 7];
  final start = (from * rate).round();
  final end = math.min(out.length, (to * rate).round());
  for (var i = math.max(0, start); i < end; i++) {
    final t = (i - start) / rate;
    final envelope =
        math.min(1, t / 0.01) * math.min(1, (end - i) / rate / 0.05);
    var v = 0.0;
    for (final note in notes) {
      final f = _hz(note, 4);
      v += math.sin(2 * math.pi * f * t) + 0.5 * math.sin(4 * math.pi * f * t);
      if (bright) v += 0.4 * math.sin(6 * math.pi * f * t);
    }
    out[i] += 0.05 * gain * envelope * v;
  }
}

void _bass(Float64List out, int rate, int root, double at, double gain) {
  final f = _hz(root, 2);
  final start = (at * rate).round();
  final n = (0.35 * rate).round();
  for (var i = 0; i < n; i++) {
    final k = start + i;
    if (k < 0 || k >= out.length) continue;
    final t = i / rate;
    out[k] += 0.3 * gain * math.sin(2 * math.pi * f * t) * math.exp(-t / 0.15);
  }
}

/// White noise only (no rhythm).
Float32List noiseOnly(double seconds, {int rate = 11025, int seed = 7}) {
  final random = math.Random(seed);
  return Float32List.fromList([
    for (var i = 0; i < (seconds * rate).round(); i++)
      0.3 * (random.nextDouble() * 2 - 1),
  ]);
}

/// Sustained chords changing at random times, with no percussion.
Float32List arrhythmicPad(double seconds, {int rate = 11025, int seed = 3}) {
  final random = math.Random(seed);
  final out = Float64List((seconds * rate).round());
  var t = 0.0;
  while (t < seconds) {
    final length = 0.7 + random.nextDouble() * 2.6;
    _chord(out, rate, random.nextInt(12), t, t + length, 1, false);
    t += length;
  }
  return Float32List.fromList(out);
}

/// Clicks at random (Poisson) times.
Float32List randomClicks(double seconds, {int rate = 11025, int seed = 5}) {
  final random = math.Random(seed);
  final out = Float64List((seconds * rate).round());
  final click = _click(rate, 2000, 0.5);
  var t = 0.0;
  while (t < seconds) {
    t += -math.log(1 - random.nextDouble()) * 0.4;
    _mix(out, click, (t * rate).round(), 1);
  }
  return Float32List.fromList(out);
}

/// Two click streams in a 3:2 polyrhythm at [bpm] and 1.5 x [bpm].
Float32List polyrhythm(double bpm, double seconds, {int rate = 11025}) {
  final out = Float64List((seconds * rate).round());
  final a = _click(rate, 2000, 0.5);
  final b = _click(rate, 900, 0.5);
  for (var t = 0.3; t < seconds; t += 60 / bpm) {
    _mix(out, a, (t * rate).round(), 1);
  }
  for (var t = 0.3; t < seconds; t += 40 / bpm) {
    _mix(out, b, (t * rate).round(), 1);
  }
  return Float32List.fromList(out);
}

// ------------------------------------------------------------------ metrics

/// Beat F-measure: one-to-one matches within [tolerance] seconds.
double fMeasure(
  List<double> detected,
  List<double> truth, {
  double tolerance = 0.07,
}) {
  if (detected.isEmpty && truth.isEmpty) return 1;
  if (detected.isEmpty || truth.isEmpty) return 0;
  final used = List.filled(truth.length, false);
  var hits = 0;
  var j = 0;
  for (final d in detected) {
    while (j < truth.length && truth[j] < d - tolerance) {
      j++;
    }
    for (var k = j; k < truth.length && truth[k] <= d + tolerance; k++) {
      if (!used[k]) {
        used[k] = true;
        hits++;
        break;
      }
    }
  }
  final precision = hits / detected.length;
  final recall = hits / truth.length;
  return precision + recall == 0
      ? 0
      : 2 * precision * recall / (precision + recall);
}

/// Signed offsets (seconds) of matched beats from the truth.
List<double> beatOffsets(
  List<double> detected,
  List<double> truth, {
  double tolerance = 0.07,
}) {
  final out = <double>[];
  for (final d in detected) {
    var best = double.infinity;
    for (final t in truth) {
      if ((d - t).abs() < best.abs()) best = d - t;
    }
    if (best.abs() <= tolerance) out.add(best);
  }
  return out;
}

bool tempoExact(double estimate, double truth) =>
    (estimate / truth - 1).abs() <= 0.02;

bool tempoOctave(double estimate, double truth) {
  for (final f in const [1.0, 2.0, 0.5, 3.0, 1 / 3]) {
    if ((estimate / (truth * f) - 1).abs() <= 0.02) return true;
  }
  return false;
}

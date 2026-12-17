import 'dart:math' as math;
import 'dart:typed_data';

import '../rhythm/real_fft.dart';
import 'key_estimation.dart';

/// Sonus 1.7 Fusion musical intelligence: the pitch-class (chroma) evidence
/// for key and harmonic compatibility.
///
/// The rhythm analysis already keeps a 12-bin chroma, but from a 46 ms
/// window above 400 Hz: its bins (21.5 Hz at 11,025 Hz) are wider than a
/// semitone below about 380 Hz and it never sees the bass, which carries
/// much of a song's tonality. This accumulator takes the same mono analysis
/// stream through a long window (≥ 0.37 s, 2.7 Hz bins at 11,025 Hz) from
/// 80 Hz (at least two bins per semitone) to 2 kHz.
///
/// Only reduced features are kept: 36 chroma values (12 after folding) and
/// a level per hop (about 0.19 s), never the audio.
class HarmonyAccumulator {
  HarmonyAccumulator(this.sampleRate)
    : fftSize = _fftSizeFor(sampleRate),
      hop = _fftSizeFor(sampleRate) ~/ 2 {
    if (sampleRate <= 0) throw ArgumentError.value(sampleRate, 'sampleRate');
    _fft = RealFft(fftSize);
    _history = Float64List(fftSize);
    _frame = Float64List(fftSize);
    _power = Float64List(fftSize ~/ 2 + 1);
    _window = Float64List(fftSize);
    for (var i = 0; i < fftSize; i++) {
      _window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / fftSize);
    }
    final bins = fftSize ~/ 2 + 1;
    _pitch = Float64List(bins);
    for (var b = 0; b < bins; b++) {
      final hz = b * sampleRate / fftSize;
      _pitch[b] = hz >= lowHz && hz < highHz
          ? 12 * math.log(hz / 440) / math.ln2 + 69
          : double.nan;
      if (!_pitch[b].isNaN) {
        final third = 3 * _pitch[b];
        _coverage[third.round()] += 1 - (third - third.round()).abs();
      }
    }
  }

  static const double lowHz = 80;
  static const double highHz = 2000;

  final int sampleRate;
  final int fftSize;
  final int hop;

  late final RealFft _fft;
  late final Float64List _history;
  late final Float64List _frame;
  late final Float64List _power;
  late final Float64List _window;

  /// MIDI pitch of each FFT bin, NaN outside [lowHz, highHz).
  late final Float64List _pitch;

  /// The bin weight each third of a semitone (by absolute pitch, MIDI × 3)
  /// receives. A higher octave spreads one note over more FFT bins; each
  /// note's energy is divided by its coverage so every note counts the
  /// same whatever its octave, as in a constant-Q analysis. Without this,
  /// even white noise would look tonal.
  final Float64List _coverage = Float64List(3 * 128);

  final List<double> _chroma = [];
  final List<double> _levels = [];
  final Float64List _deviation = Float64List(_tuningBins);
  int _position = 0;
  int _sinceHop = 0;
  bool _finished = false;

  static const int _tuningBins = 20;

  /// The smallest power of two of at least 0.37 s.
  static int _fftSizeFor(int rate) {
    var n = 1;
    while (n < rate * 0.37) {
      n <<= 1;
    }
    return n;
  }

  void add(Float32List samples) {
    if (_finished) throw StateError('add after finish');
    final mask = fftSize - 1;
    for (var i = 0; i < samples.length; i++) {
      _history[_position & mask] = samples[i];
      _position++;
      if (++_sinceHop == hop && _position >= fftSize) {
        _sinceHop = 0;
        _compute();
      } else if (_sinceHop == hop) {
        _sinceHop = 0;
      }
    }
  }

  void finish() => _finished = true;

  void _compute() {
    final mask = fftSize - 1;
    final start = _position - fftSize;
    for (var i = 0; i < fftSize; i++) {
      _frame[i] = _history[(start + i) & mask] * _window[i];
    }
    _fft.powerSpectrum(_frame, _power);
    final chroma = Float64List(36);
    var total = 0.0;
    for (var b = 1; b < _power.length; b++) {
      final pitch = _pitch[b];
      if (pitch.isNaN) continue;
      final p = _power[b];
      total += p;
      // Magnitude, compressed, so a loud bass note does not swamp the rest.
      final m = math.sqrt(math.sqrt(p));
      // Thirds of a semitone; triangular weight between the two nearest.
      final third = 3 * pitch;
      final nearest = third.round();
      chroma[nearest % 36] +=
          m * (1 - (third - nearest).abs()) / _coverage[nearest];
      final d = pitch - pitch.round();
      _deviation[((d + 0.5) * _tuningBins).floor().clamp(0, _tuningBins - 1)] +=
          m;
    }
    final level = total <= 0
        ? -120.0
        : 10 * math.log(total / (fftSize * fftSize / 4)) / math.ln10;
    _levels.add(level);
    _chroma.addAll(chroma);
  }

  /// Folds each hop's 36 bins (thirds of a semitone) into 12 pitch
  /// classes centred on the recording's own tuning: the third (in tune,
  /// sharp or flat) that holds the most energy over the whole recording.
  HarmonyFeatures snapshot() {
    final totals = Float64List(3);
    for (var i = 0; i < _chroma.length; i++) {
      totals[i % 3] += _chroma[i];
    }
    var offset = 0;
    for (var o = 1; o < 3; o++) {
      if (totals[o] > totals[offset]) offset = o;
    }
    final hops = _chroma.length ~/ 36;
    final folded = Float32List(hops * 12);
    // 80 Hz–2 kHz is not a whole number of octaves: some classes hold one
    // more note than others. Each class is the mean of its notes.
    final notes = Float64List(36);
    for (var t = 0; t < _coverage.length; t++) {
      if (_coverage[t] > 0) notes[t % 36] += 1;
    }
    for (var h = 0; h < hops; h++) {
      for (var k = 0; k < 12; k++) {
        final centre = 3 * k + offset;
        double at(int c) =>
            notes[c % 36] == 0 ? 0 : _chroma[h * 36 + c % 36] / notes[c % 36];
        folded[h * 12 + k] =
            0.5 * at(centre + 35) + at(centre) + 0.5 * at(centre + 1);
      }
    }
    return HarmonyFeatures(
      hopSeconds: hop / sampleRate,
      chroma: folded,
      levels: Float32List.fromList(_levels),
      tuningCents: _tuningCents(),
    );
  }

  /// The magnitude-weighted mode of the bins' offset from equal
  /// temperament at A440, in cents (−50..50).
  double _tuningCents() {
    var best = 0;
    for (var i = 1; i < _tuningBins; i++) {
      if (_deviation[i] > _deviation[best]) best = i;
    }
    return ((best + 0.5) / _tuningBins - 0.5) * 100;
  }
}

/// The reduced harmony features of a whole recording.
class HarmonyFeatures {
  const HarmonyFeatures({
    required this.hopSeconds,
    required this.chroma,
    required this.levels,
    this.tuningCents = 0,
  });

  final double hopSeconds;

  /// 12 values per hop (C, C#, … B), unnormalised.
  final Float32List chroma;

  /// Per hop, the level (dB) between 55 Hz and 2 kHz.
  final Float32List levels;

  /// Estimated tuning offset from A440, in cents. The chroma is already
  /// folded around the nearest third of a semitone; a recording near a
  /// quarter-tone off stays ambiguous and is reported with lower confidence.
  final double tuningCents;

  int get frames => levels.length;
}

/// The opening, closing and overall pitch-class profiles of a recording,
/// with how far they may be trusted. Profiles are normalised to sum 1.
class HarmonyAnalysis {
  const HarmonyAnalysis({
    this.intro,
    this.outro,
    this.whole,
    required this.introConfidence,
    required this.outroConfidence,
    this.tuningCents = 0,
  });

  /// No usable tonal evidence (too little audible audio).
  const HarmonyAnalysis.unknown()
    : intro = null,
      outro = null,
      whole = null,
      introConfidence = 0,
      outroConfidence = 0,
      tuningCents = 0;

  final List<double>? intro;
  final List<double>? outro;
  final List<double>? whole;

  /// 0..1: enough audible audio in the window, times the share of its
  /// 5 s slices that read the same key (or its relative).
  final double introConfidence;
  final double outroConfidence;

  final double tuningCents;

  bool get isKnown => intro != null || outro != null;

  Map<String, Object?> toJson() => {
    'intro': intro,
    'outro': outro,
    'introConfidence': introConfidence,
    'outroConfidence': outroConfidence,
    'tuningCents': tuningCents,
  };
}

/// Settings for [computeHarmony].
class HarmonyParameters {
  const HarmonyParameters({
    this.windowSeconds = 30,
    this.activeRelativeDb = 30,
    this.minActiveSeconds = 8,
    this.fullConfidenceSeconds = 20,
    this.subWindowSeconds = 5,
    this.quarterToneMarginCents = 8,
  });

  /// How much audible audio the intro and outro profiles cover.
  final double windowSeconds;

  /// A hop is audible within this many dB of the 95th-percentile level.
  final double activeRelativeDb;

  /// Fewer audible seconds than this in a window: that profile is unknown.
  final double minActiveSeconds;

  /// Audible seconds at which coverage stops limiting the confidence.
  final double fullConfidenceSeconds;

  /// The slice length for the key-agreement part of the confidence.
  final double subWindowSeconds;

  /// Within this many cents of a quarter-tone (±50) the semitone mapping
  /// is ambiguous: confidence is halved.
  final double quarterToneMarginCents;
}

HarmonyAnalysis computeHarmony(
  HarmonyFeatures features, [
  HarmonyParameters p = const HarmonyParameters(),
]) {
  final n = features.frames;
  if (n == 0) return const HarmonyAnalysis.unknown();
  final sorted = List<double>.of(features.levels)..sort();
  final loud = sorted[((n - 1) * 0.95).round()];
  final active = [
    for (var i = 0; i < n; i++)
      if (features.levels[i] >= loud - p.activeRelativeDb &&
          features.levels[i] > -100)
        i,
  ];
  final windowFrames = (p.windowSeconds / features.hopSeconds).round();
  if (active.isEmpty) return const HarmonyAnalysis.unknown();
  final introFrames = active.take(windowFrames).toList();
  final outroFrames = active.length <= windowFrames
      ? active
      : active.sublist(active.length - windowFrames);
  final tuning = 50 - features.tuningCents.abs() < p.quarterToneMarginCents
      ? 0.5
      : 1.0;
  final (intro, introConfidence) = _profile(features, introFrames, p);
  final (outro, outroConfidence) = _profile(features, outroFrames, p);
  final (whole, _) = _profile(features, active, p);
  return HarmonyAnalysis(
    intro: intro,
    outro: outro,
    whole: whole,
    introConfidence: introConfidence * tuning,
    outroConfidence: outroConfidence * tuning,
    tuningCents: features.tuningCents,
  );
}

/// The mean of the frames' normalised chroma, and its confidence:
/// coverage × agreement. Agreement is the share of the window's
/// [HarmonyParameters.subWindowSeconds] slices whose own key is the
/// window's key or its relative: a key change, an atonal passage or noise
/// gives slices that disagree, so the profile is not trusted.
(List<double>?, double) _profile(
  HarmonyFeatures f,
  List<int> frames,
  HarmonyParameters p,
) {
  final seconds = frames.length * f.hopSeconds;
  if (seconds < p.minActiveSeconds) return (null, 0);
  final mean = _mean(f, frames);
  final key = mean == null ? null : KeyEstimate.of(mean);
  if (mean == null || key == null) return (null, 0);
  final slice = math.max(1, (p.subWindowSeconds / f.hopSeconds).round());
  var slices = 0;
  var agreeing = 0;
  for (var i = 0; i + slice <= frames.length; i += slice) {
    final part = _mean(f, frames.sublist(i, i + slice));
    final partKey = part == null ? null : KeyEstimate.of(part);
    slices++;
    if (partKey != null && partKey.sameKeySet(key)) agreeing++;
  }
  final agreement = slices == 0 ? 0.0 : agreeing / slices;
  final coverage = math.min(1.0, seconds / p.fullConfidenceSeconds);
  return (List.unmodifiable(mean), coverage * agreement);
}

/// The mean of [frames]' chroma, each frame normalised to sum 1.
List<double>? _mean(HarmonyFeatures f, List<int> frames) {
  final mean = List<double>.filled(12, 0);
  var counted = 0;
  for (final i in frames) {
    var sum = 0.0;
    for (var k = 0; k < 12; k++) {
      sum += f.chroma[i * 12 + k];
    }
    if (sum <= 0) continue;
    for (var k = 0; k < 12; k++) {
      mean[k] += f.chroma[i * 12 + k] / sum;
    }
    counted++;
  }
  if (counted == 0) return null;
  return [for (final v in mean) v / counted];
}

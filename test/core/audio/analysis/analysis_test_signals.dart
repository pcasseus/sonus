import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sonus_next/core/audio/analysis/analysis_accumulators.dart';

/// Synthetic signals for the F0-2 analysis tests. No recordings are used:
/// every expected value follows from how the signal was made.

double amplitudeOf(double dbfs) => math.pow(10, dbfs / 20).toDouble();

Float32List sine(
  int frames, {
  required int rate,
  double hz = 1000,
  double dbfs = -20,
  double phase = 0,
}) {
  final a = amplitudeOf(dbfs);
  return Float32List.fromList([
    for (var i = 0; i < frames; i++)
      a * math.sin(2 * math.pi * hz * i / rate + phase),
  ]);
}

Float32List zeros(int frames) => Float32List(frames);

/// Gaussian-ish noise at [rmsDbfs] RMS, seeded.
Float32List noise(int frames, {required double rmsDbfs, int seed = 1}) {
  final random = math.Random(seed);
  final a = amplitudeOf(rmsDbfs) * math.sqrt(3); // uniform: rms = a / sqrt(3)
  return Float32List.fromList([
    for (var i = 0; i < frames; i++) a * (random.nextDouble() * 2 - 1),
  ]);
}

/// A sine whose level changes linearly in dB from [fromDbfs] to [toDbfs].
Float32List fade(
  int frames, {
  required int rate,
  required double fromDbfs,
  required double toDbfs,
  double hz = 1000,
}) => Float32List.fromList([
  for (var i = 0; i < frames; i++)
    amplitudeOf(fromDbfs + (toDbfs - fromDbfs) * i / frames) *
        math.sin(2 * math.pi * hz * i / rate),
]);

Float32List concat(List<Float32List> parts) {
  final out = Float32List(parts.fold(0, (n, p) => n + p.length));
  var at = 0;
  for (final p in parts) {
    out.setRange(at, at + p.length, p);
    at += p.length;
  }
  return out;
}

int framesOf(double seconds, int rate) => (seconds * rate).round();

/// Feeds [samples] in chunks of [chunk] frames and returns the windows.
MonoWindows windowsOf(Float32List samples, int rate, {int chunk = 1000}) {
  final accumulator = MonoWindowAccumulator(rate);
  for (var i = 0; i < samples.length; i += chunk) {
    accumulator.add(
      Float32List.sublistView(samples, i, math.min(i + chunk, samples.length)),
    );
  }
  accumulator.finish();
  return accumulator.snapshot();
}

/// The K-weighted mean square of a 100 ms segment at [lufs]
/// (BS.1770: L = -0.691 + 10 log10(z)). -infinity gives silence.
double powerOfLufs(double lufs) =>
    lufs.isInfinite ? 0 : math.pow(10, (lufs + 0.691) / 10).toDouble();

/// Level segments for a programme of (seconds, LUFS) parts, as the native
/// meter reports a stereo 1 kHz sine: the EBU Tech 3341 / 3342 test
/// signals are 1 kHz stereo sines, which read X LUFS at X dBFS (the
/// Kotlin LevelMeter tests verify that calibration).
LevelSegments segmentsFor(
  List<(double, double)> parts, {
  int rate = 48000,
  int channels = 2,
  double samplePeak = 0.5,
  double truePeak = 0.5,
  int overs = 0,
  bool knownLayout = true,
  int extraFrames = 0,
}) {
  final powers = <double>[];
  final frames = <int>[];
  var segment = 0;
  int full(int k) => (k + 1) * rate ~/ 10 - k * rate ~/ 10;
  for (final (seconds, lufs) in parts) {
    final count = (seconds * 10).round();
    for (var i = 0; i < count; i++) {
      powers.add(powerOfLufs(lufs));
      frames.add(full(segment++));
    }
  }
  if (extraFrames > 0) {
    powers.add(powers.isEmpty ? 0 : powers.last);
    frames.add(extraFrames);
  }
  return LevelSegments(
    sampleRate: rate,
    channels: channels,
    knownLayout: knownLayout,
    oversampling: 4,
    weightedMeanSquare: Float64List.fromList(powers),
    frames: Int32List.fromList(frames),
    samplePeak: samplePeak,
    truePeak: truePeak,
    overs: overs,
  );
}

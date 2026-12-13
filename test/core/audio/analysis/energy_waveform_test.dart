import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/analysis_accumulators.dart';
import 'package:sonus_next/core/audio/analysis/analysis_computations.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';

import 'analysis_test_signals.dart';

// F0-2 energy curve and waveform peaks.

void main() {
  for (final rate in [11025, 22050]) {
    test('windows have exact frame boundaries at $rate Hz', () {
      final frames = rate * 3 + 77;
      final windows = windowsOf(Float32List(frames), rate, chunk: 997);
      expect(windows.length, 301);
      var total = 0;
      for (var k = 0; k < windows.length; k++) {
        expect(windows.startFrame(k), k * rate ~/ 100);
        total += windows.frames(k);
      }
      expect(total, frames);
      expect(windows.frames(windows.length - 1), 77);
    });
  }

  test('window statistics do not depend on chunking', () {
    final signal = concat([
      noise(5000, rmsDbfs: -30, seed: 4),
      sine(9000, rate: 11025, dbfs: -6),
    ]);
    MonoWindows run(int chunk) => windowsOf(signal, 11025, chunk: chunk);
    final a = run(1);
    for (final chunk in [7, 110, 111, 4096, signal.length]) {
      final b = run(chunk);
      expect(b.meanSquare, a.meanSquare, reason: 'chunk $chunk');
      expect(b.minimums, a.minimums);
      expect(b.maximums, a.maximums);
      expect(b.peak, a.peak);
    }
  });

  test('waveform buckets hold the true min and max of their samples', () {
    final signal = noise(11025 * 2, rmsDbfs: -12, seed: 9);
    final waveform = computeWaveform(windowsOf(signal, 11025));
    for (var k = 0; k < waveform.length; k++) {
      final from = k * 11025 ~/ 100;
      final to = math.min((k + 1) * 11025 ~/ 100, signal.length);
      final slice = signal.sublist(from, to);
      expect(waveform.minimums[k], slice.reduce(math.min));
      expect(waveform.maximums[k], slice.reduce(math.max));
    }
  });

  test('waveform values are not clamped above full scale', () {
    final signal = Float32List(2000)..[500] = 1.4;
    signal[900] = -1.2;
    final waveform = computeWaveform(windowsOf(signal, 11025));
    expect(waveform.maximums.reduce(math.max), closeTo(1.4, 1e-6));
    expect(waveform.minimums.reduce(math.min), closeTo(-1.2, 1e-6));
  });

  test('waveform reduction is deterministic and composes', () {
    final waveform = computeWaveform(
      windowsOf(noise(11025 * 5 + 123, rmsDbfs: -20, seed: 3), 11025),
    );
    final byTen = waveform.reduce(10);
    expect(byTen.length, (waveform.length + 9) ~/ 10);
    expect(byTen.windowsPerBucket, 10);
    expect(byTen.bucketDuration, const Duration(milliseconds: 100));
    final composed = waveform.reduce(2).reduce(5);
    expect(composed.minimums, byTen.minimums);
    expect(composed.maximums, byTen.maximums);
    expect(waveform.reduce(10).maximums, byTen.maximums);
    expect(waveform.reduce(1), same(waveform));
    expect(() => waveform.reduce(0), throwsArgumentError);
  });

  test('waveform buckets map to predictable times', () {
    final waveform = computeWaveform(windowsOf(Float32List(11025 * 2), 11025));
    expect(waveform.startOf(0), Duration.zero);
    expect(waveform.startOf(100), const Duration(seconds: 1));
    // Window 75 starts at frame floor(75 * 11025 / 100) = 8268: times are
    // exact frame positions, not rounded milliseconds.
    expect(
      waveform.reduce(25).startOf(3),
      const Duration(microseconds: 8268 * 1000000 ~/ 11025),
    );
  });

  test('the energy curve follows level changes to the 100 ms point', () {
    const rate = 11025;
    final curve = computeEnergyCurve(
      windowsOf(
        concat([
          sine(framesOf(2, rate), rate: rate, dbfs: -40),
          sine(framesOf(2, rate), rate: rate, dbfs: -10),
          zeros(framesOf(1, rate)),
        ]),
        rate,
      ),
    );
    expect(curve.length, 50);
    // RMS of a sine is 3.01 dB below its peak.
    expect(curve.levelsDbfs[19], closeTo(-43.01, 0.05));
    expect(curve.levelsDbfs[20], closeTo(-13.01, 0.05));
    expect(curve.levelsDbfs[39], closeTo(-13.01, 0.05));
    expect(curve.levelsDbfs[40], EnergyCurve.floorDbfs);
    expect(curve.startOf(20), const Duration(seconds: 2));
    expect(curve.indexAt(const Duration(milliseconds: 2050)), 20);
    expect(curve.indexAt(const Duration(seconds: 5)), isNull);
  });

  test('the energy curve shows a fade as a steady slope', () {
    const rate = 11025;
    final curve = computeEnergyCurve(
      windowsOf(
        fade(framesOf(4, rate), rate: rate, fromDbfs: -10, toDbfs: -50),
        rate,
      ),
    );
    // 10 dB per second: 1 dB per point, within rounding of the sine.
    for (var p = 2; p < curve.length - 1; p++) {
      expect(curve.levelsDbfs[p] - curve.levelsDbfs[p - 1], closeTo(-1, 0.1));
    }
  });

  test('analysis is deterministic', () {
    final signal = noise(11025 * 3, rmsDbfs: -18, seed: 11);
    final a = computeEnergyCurve(windowsOf(signal, 11025, chunk: 512));
    final b = computeEnergyCurve(windowsOf(signal, 11025, chunk: 2048));
    expect(a.levelsDbfs, b.levelsDbfs);
  });

  test('add after finish is refused', () {
    final accumulator = MonoWindowAccumulator(11025)..finish();
    expect(() => accumulator.add(Float32List(10)), throwsStateError);
  });

  test('accumulation is fast enough for decoding', () {
    // Ten minutes at 11025 Hz in one-second chunks.
    final chunk = noise(11025, rmsDbfs: -20);
    final accumulator = MonoWindowAccumulator(11025);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 600; i++) {
      accumulator.add(chunk);
    }
    accumulator.finish();
    final snapshot = accumulator.snapshot();
    watch.stop();
    expect(snapshot.length, 60000);
    // About 10 bytes of state per 10 ms window.
    final bytes =
        snapshot.meanSquare.lengthInBytes +
        snapshot.minimums.lengthInBytes +
        snapshot.maximums.lengthInBytes;
    expect(bytes, 60000 * 12);
    // Generous bound for CI; the measured figure is in the F0-2 report.
    expect(watch.elapsedMilliseconds, lessThan(2000));
  });
}

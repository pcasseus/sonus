// F6-1: the FFT and the streaming onset envelope.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/onset_accumulator.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/real_fft.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';

import 'rhythm_test_signals.dart';
import 'rhythm_test_support.dart';

void main() {
  group('RealFft', () {
    for (final size in const [4, 8, 64, 512, 1024]) {
      test('matches a direct DFT at size $size', () {
        final random = math.Random(size);
        final input = Float64List.fromList([
          for (var i = 0; i < size; i++) random.nextDouble() * 2 - 1,
        ]);
        final power = Float64List(size ~/ 2 + 1);
        RealFft(size).powerSpectrum(input, power);
        for (var k = 0; k <= size ~/ 2; k++) {
          var re = 0.0, im = 0.0;
          for (var n = 0; n < size; n++) {
            re += input[n] * math.cos(2 * math.pi * k * n / size);
            im -= input[n] * math.sin(2 * math.pi * k * n / size);
          }
          expect(power[k], closeTo(re * re + im * im, 1e-9 * size * size));
        }
      });
    }

    test('refuses sizes that are not powers of two', () {
      expect(() => RealFft(48), throwsArgumentError);
      expect(() => RealFft(2), throwsArgumentError);
    });
  });

  group('OnsetAccumulator', () {
    final track = renderTrack(const TrackSpec(bpm: 120, seconds: 12));

    test('results do not depend on how the audio is split into chunks', () {
      final a = onsetsOf(track.samples, chunk: 1);
      final b = onsetsOf(track.samples, chunk: 777);
      final c = onsetsOf(track.samples, chunk: track.samples.length);
      expect(b.flux, a.flux);
      expect(c.flux, a.flux);
      expect(b.lowFlux, a.lowFlux);
      expect(b.levels, a.levels);
      expect(b.chroma, a.chroma);
    });

    test('one frame per 20 ms, centred on the audio, and compact', () {
      final f = onsetsOf(track.samples);
      final seconds = track.samples.length / 11025;
      expect(f.length, (seconds * 50).ceil());
      expect(f.levels.length, f.length * OnsetAccumulator.coarseBands);
      expect(f.chroma.length, (f.length / 5).ceil() * 12);
      final bytesPerMinute =
          (f.flux.lengthInBytes +
              f.lowFlux.lengthInBytes +
              f.levels.lengthInBytes +
              f.chroma.lengthInBytes) /
          seconds *
          60;
      expect(bytesPerMinute, lessThan(56 * 1024));
    });

    test('the window size follows the analysis rate', () {
      const p = RhythmParameters();
      expect(p.fftSizeFor(11025), 512);
      expect(p.fftSizeFor(22050), 1024);
    });

    test('digital silence has no flux', () {
      final f = onsetsOf(Float32List(11025 * 3));
      expect(f.flux.every((v) => v == 0), isTrue);
      expect(f.chroma.every((v) => v == 0), isTrue);
    });

    test('a click raises the flux within one frame of its time', () {
      final samples = Float32List(11025 * 2);
      final at = (1.0 * 11025).round();
      for (var i = 0; i < 300; i++) {
        samples[at + i] =
            0.5 * math.sin(2 * math.pi * 2000 * i / 11025) * math.exp(-i / 60);
      }
      final f = onsetsOf(samples);
      var peak = 0;
      for (var k = 1; k < f.length; k++) {
        if (f.flux[k] > f.flux[peak]) peak = k;
      }
      // The 46 ms window reaches the click one 20 ms frame early.
      expect(f.timeOf(peak), closeTo(1.0, 0.021));
    });

    test('add after finish is refused', () {
      final accumulator = OnsetAccumulator(11025)..finish();
      expect(() => accumulator.add(Float32List(10)), throwsStateError);
    });
  });
}

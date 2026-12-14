// F1-1: the analysis cache's binary curve format.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_curve_codec.dart';

void main() {
  group('level curves', () {
    test('round-trip to 0.01 dB, keeping "no value"', () {
      final bytes = AnalysisCurveCodec.encodeLevels(
        LevelCurveKind.energyDbfs,
        10,
        [-120, -35.504, 0, 3.25, double.negativeInfinity, double.nan],
      );
      final curve = AnalysisCurveCodec.decodeLevels(bytes);
      expect(curve.kind, LevelCurveKind.energyDbfs);
      expect(curve.pointsPerSecond, 10);
      expect(curve.values.sublist(0, 4), [-120, -35.5, 0, 3.25]);
      expect(curve.values[4], double.negativeInfinity);
      expect(curve.values[5], double.negativeInfinity);
    });

    test('the encoding is fixed: header, little-endian centi-dB', () {
      final bytes = AnalysisCurveCodec.encodeLevels(
        LevelCurveKind.momentaryLufs,
        10,
        [-23.0, 1.5],
      );
      expect(bytes, [
        0x53, 0x4C, 1, 2, 10, 0, 2, 0, 0, 0, //
        0x04, 0xF7, 0x96, 0x00,
      ]);
      expect(
        AnalysisCurveCodec.encodeLevels(LevelCurveKind.momentaryLufs, 10, [
          -23.0,
          1.5,
        ]),
        bytes,
        reason: 'deterministic',
      );
    });

    test('values beyond the range are clamped, never wrapped', () {
      final curve = AnalysisCurveCodec.decodeLevels(
        AnalysisCurveCodec.encodeLevels(LevelCurveKind.energyDbfs, 10, [
          -999,
          999,
        ]),
      );
      expect(curve.values, [-327.67, 327.67]);
    });

    test('an empty curve round-trips', () {
      final curve = AnalysisCurveCodec.decodeLevels(
        AnalysisCurveCodec.encodeLevels(LevelCurveKind.energyDbfs, 10, []),
      );
      expect(curve.values, isEmpty);
    });
  });

  group('waveform', () {
    test('round-trips within one step, overshoot above 1.0 kept', () {
      final curve = AnalysisCurveCodec.decodeWaveform(
        AnalysisCurveCodec.encodeWaveform(
          10000,
          [-1.0625, -0.3],
          [1.09375, 0.3],
        ),
      );
      expect(curve.bucketMicros, 10000);
      expect(curve.minimums[0], -1.0625);
      expect(curve.maximums[0], 1.09375);
      expect(curve.minimums[1], closeTo(-0.3, 1 / 16384));
      expect(curve.maximums[1], closeTo(0.3, 1 / 16384));
    });

    test('values beyond +-2 are clamped', () {
      final curve = AnalysisCurveCodec.decodeWaveform(
        AnalysisCurveCodec.encodeWaveform(10000, [-5], [5]),
      );
      expect(curve.minimums.single, -2.0);
      expect(curve.maximums.single, closeTo(2.0, 1 / 16384));
    });

    test('mismatched lists are refused', () {
      expect(
        () => AnalysisCurveCodec.encodeWaveform(10000, [0], [0, 1]),
        throwsArgumentError,
      );
    });
  });

  group('malformed payloads are refused, never guessed', () {
    final good = AnalysisCurveCodec.encodeLevels(
      LevelCurveKind.energyDbfs,
      10,
      [-10, -20],
    );
    final goodWave = AnalysisCurveCodec.encodeWaveform(10000, [0], [0]);

    Uint8List changed(Uint8List bytes, int at, int value) =>
        Uint8List.fromList(bytes)..[at] = value;

    for (final (name, bytes) in [
      ('empty', Uint8List(0)),
      ('wrong magic', changed(good, 0, 0x00)),
      ('a waveform', goodWave),
      ('unknown format', changed(good, 2, 9)),
      ('unknown kind', changed(good, 3, 7)),
      ('zero rate', changed(good, 4, 0)),
      ('truncated', Uint8List.sublistView(good, 0, good.length - 1)),
      ('extra bytes', Uint8List.fromList([...good, 0])),
      ('count too large', changed(good, 6, 3)),
    ]) {
      test('level curve: $name', () {
        expect(
          () => AnalysisCurveCodec.decodeLevels(bytes),
          throwsFormatException,
        );
      });
    }

    for (final (name, bytes) in [
      ('a level curve', good),
      ('unknown format', changed(goodWave, 2, 2)),
      ('reserved byte set', changed(goodWave, 3, 1)),
      ('zero bucket', Uint8List.fromList(goodWave)..setAll(4, [0, 0, 0, 0])),
      ('truncated', Uint8List.sublistView(goodWave, 0, goodWave.length - 2)),
    ]) {
      test('waveform: $name', () {
        expect(
          () => AnalysisCurveCodec.decodeWaveform(bytes),
          throwsFormatException,
        );
      });
    }
  });
}

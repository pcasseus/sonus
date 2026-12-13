import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/analysis_computations.dart';
import 'package:sonus_next/core/audio/analysis/analysis_parameters.dart';

import 'analysis_test_signals.dart';

// F0-2 loudness: BS.1770-4 gating and EBU Tech 3342 loudness range. The
// K-weighting itself is native and tested in LevelMeterTest (BS.1770
// coefficients, -23 LUFS calibration, pyloudnorm cross-check). References
// here are the published EBU test cases, whose expected values come from
// the standards, not from this code.

void main() {
  const parameters = LoudnessParameters();

  group('EBU Tech 3341 minimum requirements (expected -23.0 ±0.1 LUFS)', () {
    final cases = <String, (List<(double, double)>, double)>{
      'case 1: 20 s at -23': ([(20, -23)], -23),
      'case 2: 20 s at -33': ([(20, -33)], -33),
      'case 3: -36, -23 (60 s), -36': ([(10, -36), (60, -23), (10, -36)], -23),
      'case 4: -72, -36, -23 (60 s), -36, -72': (
        [(10, -72), (10, -36), (60, -23), (10, -36), (10, -72)],
        -23,
      ),
      'case 5: -26, -20 (20.1 s), -26': (
        [(20, -26), (20.1, -20), (20, -26)],
        -23,
      ),
    };
    cases.forEach((name, spec) {
      test(name, () {
        final result = computeLoudness(segmentsFor(spec.$1), parameters);
        expect(result.integratedLufs, closeTo(spec.$2, 0.1));
      });
    });
  });

  group('EBU Tech 3342 loudness range (expected ±1 LU)', () {
    final cases = <String, (List<(double, double)>, double)>{
      'case 1: -20 then -30': ([(20, -20), (20, -30)], 10),
      'case 2: -20 then -15': ([(20, -20), (20, -15)], 5),
      'case 3: -40 then -20': ([(20, -40), (20, -20)], 20),
      'case 4: -50, -35, -20, -35, -50': (
        [(20, -50), (20, -35), (20, -20), (20, -35), (20, -50)],
        15,
      ),
    };
    cases.forEach((name, spec) {
      test(name, () {
        final result = computeLoudness(segmentsFor(spec.$1), parameters);
        expect(result.loudnessRangeLu, closeTo(spec.$2, 1));
      });
    });
  });

  test('a steady programme has no loudness range', () {
    final result = computeLoudness(segmentsFor([(10, -18)]), parameters);
    expect(result.loudnessRangeLu, closeTo(0, 1e-9));
  });

  test('the absolute gate removes digital silence entirely', () {
    // 5 s silence, 10 s at -23, 5 s silence. Blocks wholly in silence are
    // gated out. 97 whole -23 blocks remain, plus 3 blocks at each edge
    // that overlap the tone by 3/4, 1/2 and 1/4 (all far above both
    // gates): mean power = (97 + 2 * 1.5) / 103 of the tone's.
    final result = computeLoudness(
      segmentsFor([
        (5, double.negativeInfinity),
        (10, -23),
        (5, double.negativeInfinity),
      ]),
      parameters,
    );
    expect(result.integratedLufs, closeTo(-23 + 10 * _log10(100 / 103), 1e-9));
    expect(result.gatedBlocks, 103);
    expect(result.totalBlocks, 197);
  });

  test('the relative gate removes audio more than 10 LU below', () {
    // 10 s at -23 then 10 s at -40 (17 LU down). All 197 blocks pass the
    // absolute gate; their power mean is half of (p + q), which sets the
    // relative gate. The 97 whole -40 blocks fall below it; the 97 whole
    // -23 blocks and the 3 blocks straddling the change remain.
    final result = computeLoudness(
      segmentsFor([(10, -23), (10, -40)]),
      parameters,
    );
    final q = _pow10(-1.7); // -40 relative to -23, as power
    expect(
      result.relativeGateLufs,
      closeTo(-23 + 10 * _log10(0.5 * (1 + q)) - 10, 1e-9),
    );
    expect(
      result.integratedLufs,
      closeTo(-23 + 10 * _log10((98.5 + 1.5 * q) / 100), 1e-9),
    );
    expect(result.gatedBlocks, 100);
  });

  test('audio within 10 LU is power-averaged, not dB-averaged', () {
    // Equal time at -20 and -26: power mean = -20 + 10log10((1 + 10^-0.6)/2).
    final result = computeLoudness(
      segmentsFor([(20, -20), (20, -26)]),
      parameters,
    );
    final expected = -20 + 10 * _log10((1 + _pow10(-0.6)) / 2);
    expect(result.integratedLufs, closeTo(expected, 0.05));
  });

  test('a near-silent recording below -70 LUFS has no integrated loudness', () {
    final result = computeLoudness(segmentsFor([(10, -75)]), parameters);
    expect(result.integratedLufs, isNull);
    expect(result.totalBlocks, 97);
    expect(result.gatedBlocks, 0);
  });

  test('just above the absolute gate is still measured', () {
    final result = computeLoudness(segmentsFor([(10, -69)]), parameters);
    expect(result.integratedLufs, closeTo(-69, 1e-9));
  });

  test('under 400 ms there are no blocks and no loudness', () {
    final result = computeLoudness(segmentsFor([(0.3, -20)]), parameters);
    expect(result.totalBlocks, 0);
    expect(result.integratedLufs, isNull);
    expect(result.loudnessRangeLu, isNull);
  });

  test('a short final segment is left out of the 400 ms blocks', () {
    final whole = computeLoudness(segmentsFor([(2, -20)]), parameters);
    final withTail = computeLoudness(
      segmentsFor([(2, -20)], extraFrames: 1234),
      parameters,
    );
    expect(withTail.totalBlocks, whole.totalBlocks);
  });

  test('the momentary curve has one 400 ms block every 100 ms', () {
    final result = computeLoudness(
      segmentsFor([(2, -30), (2, -10), (1, double.negativeInfinity)]),
      parameters,
    );
    expect(result.momentaryLufs.length, 50 - 3);
    expect(result.momentaryLufs[0], closeTo(-30, 1e-4));
    expect(result.momentaryLufs[20], closeTo(-10, 1e-4));
    expect(result.momentaryLufs.last, -120);
  });

  test('segments at 44.1 kHz (4410 frames) give the same loudness', () {
    final a = computeLoudness(segmentsFor([(10, -23), (10, -30)]), parameters);
    final b = computeLoudness(
      segmentsFor([(10, -23), (10, -30)], rate: 44100),
      parameters,
    );
    expect(b.integratedLufs, closeTo(a.integratedLufs!, 1e-9));
  });
}

double _log10(double x) => math.log(x) / math.ln10;
double _pow10(double x) => math.pow(10, x).toDouble();

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/analysis_computations.dart';
import 'package:sonus_next/core/audio/analysis/analysis_parameters.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';

import 'analysis_test_signals.dart';

// F0-2 silence detection on the mono analysis stream. Expected times come
// from where the synthetic signals were built; the documented precision is
// one 10 ms window.

const int rate = 11025;
const params = SilenceParameters();
const window = Duration(milliseconds: 10);

SilenceAnalysis detect(
  List<Float32List> parts, {
  bool endDecoded = true,
  SilenceParameters parameters = params,
  int chunk = 1000,
}) => detectSilence(
  windowsOf(concat(parts), rate, chunk: chunk),
  parameters,
  endDecoded: endDecoded,
);

Duration secs(double s) => Duration(microseconds: (s * 1e6).round());

Matcher near(Duration expected, [Duration within = window]) =>
    predicate<Duration?>(
      (d) => d != null && (d - expected).abs() <= within,
      'within ${within.inMilliseconds} ms of ${expected.inMilliseconds} ms',
    );

void main() {
  test('leading and trailing digital silence are found to the window', () {
    final result = detect([
      zeros(framesOf(2, rate)),
      sine(framesOf(5, rate), rate: rate),
      zeros(framesOf(1.5, rate)),
    ]);
    expect(result.leading, near(secs(2)));
    expect(result.leadingDigital, near(secs(2)));
    expect(result.trailing, near(secs(1.5)));
    expect(result.trailingDigital, near(secs(1.5)));
    expect(result.entirelySilent, isFalse);
    expect(result.gaps, isEmpty);
    // A -20 dBFS sine has RMS -23 dBFS: threshold -23 - 45 = -68 dBFS.
    // (The -60 ceiling applies from about -15 dBFS RMS, typical of modern
    // masters.)
    expect(result.referenceDbfs, closeTo(-23.01, 0.05));
    expect(result.thresholdDbfs, closeTo(-68.01, 0.05));
  });

  test('results do not depend on how the stream was chunked', () {
    final parts = [
      zeros(framesOf(0.73, rate)),
      sine(framesOf(2.2, rate), rate: rate),
      noise(framesOf(0.4, rate), rmsDbfs: -100),
    ];
    final a = detect(parts, chunk: 1);
    final b = detect(parts, chunk: 333);
    final c = detect(parts, chunk: 11025);
    for (final other in [b, c]) {
      expect(other.toJson(), a.toJson());
    }
  });

  test('low-level noise is silence, but not digital silence', () {
    final result = detect([
      noise(framesOf(1, rate), rmsDbfs: -100),
      sine(framesOf(3, rate), rate: rate),
    ]);
    expect(result.leading, near(secs(1)));
    expect(result.leadingDigital, Duration.zero);
  });

  test('digital silence followed by noise floor is reported in two parts', () {
    final result = detect([
      zeros(framesOf(0.5, rate)),
      noise(framesOf(1, rate), rmsDbfs: -95),
      sine(framesOf(3, rate), rate: rate),
    ]);
    expect(result.leading, near(secs(1.5)));
    expect(result.leadingDigital, near(secs(0.5)));
  });

  test('a very quiet passage in a loud recording is not silence', () {
    // -55 dBFS sine: RMS -58, above the -60 dBFS threshold.
    final result = detect([
      sine(framesOf(3, rate), rate: rate),
      sine(framesOf(3, rate), rate: rate, dbfs: -55),
      sine(framesOf(3, rate), rate: rate),
    ]);
    expect(result.leading, Duration.zero);
    expect(result.trailing, Duration.zero);
    expect(result.gaps, isEmpty);
  });

  test('the threshold follows a quiet recording down', () {
    // A quiet recording (RMS about -53 dBFS) with a -85 dBFS intro: the
    // threshold drops to -90 (floor), so the soft intro is kept as sound.
    final quiet = detect([
      noise(framesOf(1, rate), rmsDbfs: -85),
      sine(framesOf(5, rate), rate: rate, dbfs: -50),
    ]);
    expect(quiet.thresholdDbfs, -90);
    expect(quiet.leading, Duration.zero);

    // The same intro before a loud recording is below its -60 threshold.
    final loud = detect([
      noise(framesOf(1, rate), rmsDbfs: -85),
      sine(framesOf(5, rate), rate: rate, dbfs: -10),
    ]);
    expect(loud.thresholdDbfs, -60);
    expect(loud.leading, near(secs(1)));
  });

  test('a moderately quiet recording gets a relative threshold', () {
    // RMS about -33 dBFS: threshold = -33 - 45 = -78 dBFS.
    final result = detect([sine(framesOf(4, rate), rate: rate, dbfs: -30)]);
    expect(result.thresholdDbfs, closeTo(-78.01, 0.05));
  });

  test('a fade-out is sound until it falls below the threshold', () {
    // 3 s at -20 dBFS, then 3 s fading 60 dB (20 dB/s), then 1 s of zeros.
    final result = detect([
      sine(framesOf(3, rate), rate: rate),
      fade(framesOf(3, rate), rate: rate, fromDbfs: -20, toDbfs: -80),
      zeros(framesOf(1, rate)),
    ]);
    // RMS = peak - 3.01 dB; the fade crosses the threshold at:
    final crossing = 3 + (-20 - 3.01 - result.thresholdDbfs) / 20;
    expect(
      result.trailing,
      near(secs(7 - crossing), const Duration(milliseconds: 20)),
    );
    expect(result.trailingDigital, near(secs(1)));
    // The fade above the threshold is kept: trailing silence is well
    // short of the fade's start.
    expect(result.trailing! < secs(4), isTrue);
  });

  test('a fade-in ends leading silence where it becomes audible', () {
    final result = detect([
      zeros(framesOf(1, rate)),
      fade(framesOf(4, rate), rate: rate, fromDbfs: -100, toDbfs: -20),
      sine(framesOf(2, rate), rate: rate),
    ]);
    // -100 to -20 over 4 s is 20 dB/s; RMS = level - 3.01.
    final crossing = 1 + (result.thresholdDbfs + 3.01 + 100) / 20;
    expect(
      result.leading,
      near(secs(crossing), const Duration(milliseconds: 20)),
    );
    expect(result.leadingDigital, near(secs(1)));
  });

  test('a silent gap of at least a second is reported, shorter ones not', () {
    final result = detect([
      sine(framesOf(3, rate), rate: rate),
      zeros(framesOf(1.5, rate)),
      sine(framesOf(2, rate), rate: rate),
      zeros(framesOf(0.5, rate)),
      sine(framesOf(2, rate), rate: rate),
    ]);
    expect(result.leading, Duration.zero);
    expect(result.trailing, Duration.zero);
    expect(result.gaps, hasLength(1));
    final gap = result.gaps.single;
    expect(gap.start, near(secs(3)));
    expect(gap.end, near(secs(4.5)));
    expect(gap.digital, isTrue);
  });

  test('the minimum gap is a parameter', () {
    final result = detect(
      [
        sine(framesOf(1, rate), rate: rate),
        zeros(framesOf(0.5, rate)),
        sine(framesOf(1, rate), rate: rate),
      ],
      parameters: const SilenceParameters(
        minimumGap: Duration(milliseconds: 300),
      ),
    );
    expect(result.gaps, hasLength(1));
  });

  test('a click inside leading silence counts as sound', () {
    // Detection is conservative: a single transient is never trimmed.
    final lead = zeros(framesOf(2, rate));
    lead[framesOf(1, rate)] = 0.5;
    final result = detect([lead, sine(framesOf(2, rate), rate: rate)]);
    expect(result.leading, near(secs(1)));
  });

  test('a fully silent recording is entirely silent', () {
    final result = detect([zeros(framesOf(3, rate))]);
    expect(result.entirelySilent, isTrue);
    expect(result.leading, near(secs(3), Duration.zero));
    expect(result.leadingDigital, near(secs(3), Duration.zero));
    expect(result.trailing, near(secs(3), Duration.zero));
    expect(result.referenceDbfs, isNull);
    expect(result.thresholdDbfs, -90);
  });

  test(
    'a recording of only noise floor is entirely silent but not digital',
    () {
      final result = detect([noise(framesOf(2, rate), rmsDbfs: -100)]);
      expect(result.entirelySilent, isTrue);
      expect(result.leadingDigital, Duration.zero);
    },
  );

  test('a very short recording is handled', () {
    final short = detect([sine(framesOf(0.05, rate), rate: rate)]);
    expect(short.leading, Duration.zero);
    expect(short.trailing, Duration.zero);

    final empty = detect([zeros(0)]);
    expect(empty.entirelySilent, isTrue);
    expect(empty.leading, Duration.zero);
  });

  test('when the end was not decoded, trailing silence is unknown', () {
    final result = detect([
      sine(framesOf(2, rate), rate: rate),
      zeros(framesOf(1, rate)),
    ], endDecoded: false);
    expect(result.trailing, isNull);
    expect(result.trailingDigital, isNull);
    expect(result.leading, Duration.zero);
  });

  test('parameters are reported with the result', () {
    expect(params.toJson(), {
      'absoluteCeilingDbfs': -60.0,
      'absoluteFloorDbfs': -90.0,
      'relativeDb': 45.0,
      'peakMarginDb': 20.0,
      'digitalSilenceDbfs': -120.0,
      'minimumGapMs': 1000,
    });
  });
}

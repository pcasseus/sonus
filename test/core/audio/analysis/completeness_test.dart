import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/analysis_computations.dart';
import 'package:sonus_next/core/audio/analysis/analysis_parameters.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';

import 'analysis_test_signals.dart';

// F0-2 decoded-duration validation. The cases reproduce what F0-1-D
// measured on the phone (docs/sonus-1.7/SONUS_1_7_F0_1_DEVICE_QA.md).

AudioSourceInfo info(String mime, {int? durationMs, int rate = 44100}) =>
    AudioSourceInfo(
      mime: mime,
      decoderName: 'test',
      sampleRate: rate,
      channelCount: 2,
      duration: durationMs == null ? null : Duration(milliseconds: durationMs),
      bitrate: null,
      targetSampleRate: 11025,
    );

AudioDecodeStats stats(
  int inputFrames, {
  int rate = 44100,
  AudioStreamTrace? trace,
}) => AudioDecodeStats(
  inputFrames: inputFrames,
  inputSampleRate: rate,
  outputFrames: inputFrames * 11025 ~/ rate,
  outputSampleRate: 11025,
  elapsed: const Duration(seconds: 1),
  startMemoryBytes: 0,
  peakMemoryBytes: 0,
  cancelLatency: null,
  trace: trace,
);

AudioStreamTrace trace({bool eos = true, int gaps = 0, int gapMs = 0}) =>
    AudioStreamTrace(
      inputUnits: 10,
      firstInputTime: Duration.zero,
      lastInputTime: Duration.zero,
      outputBuffers: 10,
      firstOutputTime: Duration.zero,
      lastOutputTime: Duration.zero,
      lastOutputFrames: 0,
      endOfStreamFrames: 0,
      sawEndOfStream: eos,
      timestampGaps: gaps,
      timestampGap: Duration(milliseconds: gapMs),
    );

const params = CompletenessParameters();

void main() {
  group('assessCompleteness', () {
    test(
      'the F0-1-D FLAC shortfall is detected (2 of 2584 frames missing)',
      () {
        // G1: 10,584,000 frames declared (STREAMINFO), 10,575,872 decoded.
        final result = assessCompleteness(
          info('audio/flac', durationMs: 240000),
          stats(10575872),
          params,
        );
        expect(result.lossless, isTrue);
        expect(result.check, DurationCheck.shorterThanDeclared);
        expect(result.missing.inMicroseconds, closeTo(184308, 1));
        expect(result.reachedEnd, isFalse);
      },
    );

    test('intact lossy files within tolerance match', () {
      // F0-1-D: MP3 -44 ms, -32 ms; AAC -13 ms; E-AC3 -73 ms; Opus +3 ms.
      for (final (mime, declared, decoded) in [
        ('audio/mpeg', 139781, 139737),
        ('audio/mpeg', 244793, 244761),
        ('audio/mp4a-latm', 152242, 152229),
        ('audio/eac3-joc', 218880, 218807),
        ('audio/opus', 240000, 240003),
      ]) {
        final result = assessCompleteness(
          info(mime, durationMs: declared, rate: 48000),
          stats(decoded * 48, rate: 48000),
          params,
        );
        expect(result.check, DurationCheck.matches, reason: '$mime $declared');
        expect(result.reachedEnd, isTrue);
      }
    });

    test('a truncated FLAC that decoded without error is incomplete', () {
      // E3: 40 % of the file; STREAMINFO still declares 240 s.
      final result = assessCompleteness(
        info('audio/flac', durationMs: 240000),
        stats(95851 * 441 ~/ 10),
        params,
      );
      expect(result.check, DurationCheck.shorterThanDeclared);
      expect(result.missing, greaterThan(const Duration(seconds: 144)));
    });

    test('a damaged MP3 that resynchronised is incomplete', () {
      // E6: 50 kB overwritten mid-file; 234.305 s of 240.039 s decoded.
      final result = assessCompleteness(
        info('audio/mpeg', durationMs: 240039),
        stats(234305 * 441 ~/ 10),
        params,
      );
      expect(result.check, DurationCheck.shorterThanDeclared);
    });

    test('lossless tolerance is tight, lossy tolerance scales', () {
      expect(
        params.toleranceFor(
          lossless: true,
          declared: const Duration(minutes: 60),
        ),
        const Duration(milliseconds: 5),
      );
      expect(
        params.toleranceFor(
          lossless: false,
          declared: const Duration(minutes: 1),
        ),
        const Duration(milliseconds: 100),
      );
      expect(
        params.toleranceFor(
          lossless: false,
          declared: const Duration(minutes: 60),
        ),
        const Duration(milliseconds: 3600),
      );
    });

    test('more audio than declared is reported, not treated as missing', () {
      final result = assessCompleteness(
        info('audio/flac', durationMs: 1000),
        stats(44100 + 4410),
        params,
      );
      expect(result.check, DurationCheck.longerThanDeclared);
      expect(result.missing, Duration.zero);
      expect(result.reachedEnd, isTrue);
    });

    test('no declared duration cannot be verified', () {
      final result = assessCompleteness(
        info('audio/mpeg'),
        stats(44100),
        params,
      );
      expect(result.check, DurationCheck.noDeclaredDuration);
      expect(result.declared, isNull);
    });

    test('timestamp gaps count as missing audio', () {
      final result = assessCompleteness(
        info('audio/mpeg', durationMs: 10000),
        stats(441000, trace: trace(gaps: 2, gapMs: 300)),
        params,
      );
      expect(result.check, DurationCheck.matches);
      expect(result.timestampGaps, 2);
      expect(result.missing, const Duration(milliseconds: 300));
    });

    test('a decoder that never signalled the end did not reach it', () {
      final result = assessCompleteness(
        info('audio/mpeg', durationMs: 1000),
        stats(44100, trace: trace(eos: false)),
        params,
      );
      expect(result.reachedEnd, isFalse);
    });
  });

  group('finaliseAnalysis', () {
    AudioAnalysis finalise(
      AudioSourceInfo source,
      AudioDecodeStats decode, {
      bool levels = true,
    }) {
      final seconds = decode.inputFrames / decode.inputSampleRate;
      final samples = concat([
        sine(framesOf(seconds - 1, 11025), rate: 11025),
        zeros(framesOf(1, 11025)),
      ]);
      return finaliseAnalysis(
        AnalysisSnapshot(
          parameters: const AnalysisParameters(),
          info: source,
          stats: decode,
          windows: windowsOf(samples, 11025),
          levels: levels ? segmentsFor([(seconds, -20)], rate: 44100) : null,
        ),
      );
    }

    test('a complete decode is complete with every value', () {
      final result = finalise(
        info('audio/flac', durationMs: 10000),
        stats(441000),
      );
      expect(result.status, AudioAnalysisStatus.complete);
      expect(result.limitations, isEmpty);
      expect(result.silence!.trailing!.inMilliseconds, closeTo(1000, 10));
      expect(result.loudness!.integratedLufs, closeTo(-20, 1e-6));
      expect(result.peaks!.truePeak, isNotNull);
      expect(result.version, AudioAnalysis.currentVersion);
    });

    test(
      'a short decode is incomplete and never reports missing audio as silence',
      () {
        // Declared 12 s, decoded 10 s: the last 2 s are unknown, not silent.
        final result = finalise(
          info('audio/flac', durationMs: 12000),
          stats(441000),
        );
        expect(result.status, AudioAnalysisStatus.incomplete);
        expect(result.silence!.trailing, isNull);
        expect(result.silence!.trailingDigital, isNull);
        expect(result.completeness!.missing, const Duration(seconds: 2));
        expect(
          result.limitations,
          containsAll([
            AnalysisLimitation.decodedShorterThanDeclared,
            AnalysisLimitation.trailingSilenceUnknown,
          ]),
        );
        // Values for the decoded audio are still reported.
        expect(result.loudness!.integratedLufs, isNotNull);
        expect(result.silence!.leading, Duration.zero);
      },
    );

    test('without levels there is no loudness and no true peak', () {
      final result = finalise(
        info('audio/mpeg', durationMs: 10000),
        stats(441000),
        levels: false,
      );
      expect(result.status, AudioAnalysisStatus.complete);
      expect(result.loudness, isNull);
      expect(result.peaks!.truePeak, isNull);
      expect(result.peaks!.truePeakDbtp, isNull);
      expect(result.peaks!.samplePeak, isNull);
      // The analysis-stream peak is reported under its own name.
      expect(result.peaks!.analysisStreamPeak, closeTo(0.1, 0.001));
      expect(
        result.limitations,
        contains(AnalysisLimitation.levelsUnavailable),
      );
    });

    test('peaks above full scale are reported as such', () {
      final result = finaliseAnalysis(
        AnalysisSnapshot(
          parameters: const AnalysisParameters(),
          info: info('audio/mpeg', durationMs: 2000),
          stats: stats(88200),
          windows: windowsOf(sine(22050, rate: 11025), 11025),
          levels: segmentsFor(
            [(2, -8)],
            rate: 44100,
            samplePeak: 1.093,
            truePeak: 1.21,
            overs: 57,
          ),
        ),
      );
      final peaks = result.peaks!;
      expect(peaks.exceedsFullScale, isTrue);
      expect(peaks.samplePeakDbfs, closeTo(0.772, 0.01));
      expect(peaks.truePeakDbtp, closeTo(1.656, 0.01));
      expect(peaks.overs, 57);
    });

    test('an unknown channel layout is a limitation', () {
      final result = finaliseAnalysis(
        AnalysisSnapshot(
          parameters: const AnalysisParameters(),
          info: info('audio/mpeg', durationMs: 2000),
          stats: stats(88200),
          windows: windowsOf(Float32List(22050), 11025),
          levels: segmentsFor(
            [(2, -20)],
            rate: 44100,
            channels: 3,
            knownLayout: false,
          ),
        ),
      );
      expect(
        result.limitations,
        contains(AnalysisLimitation.assumedChannelLayout),
      );
    });

    test('a very short recording reports why loudness is missing', () {
      final result = finaliseAnalysis(
        AnalysisSnapshot(
          parameters: const AnalysisParameters(),
          info: info('audio/mpeg', durationMs: 300),
          stats: stats(13230),
          windows: windowsOf(sine(3307, rate: 11025), 11025),
          levels: segmentsFor([(0.3, -20)], rate: 44100),
        ),
      );
      expect(result.loudness!.integratedLufs, isNull);
      expect(
        result.limitations,
        containsAll([
          AnalysisLimitation.tooShortForLoudness,
          AnalysisLimitation.tooShortForLoudnessRange,
        ]),
      );
    });

    test('the summary JSON is plain data', () {
      final json = finalise(
        info('audio/flac', durationMs: 10000),
        stats(441000),
      ).toJson();
      expect(json['status'], 'complete');
      expect(json['version'], 1);
      expect((json['completeness']! as Map)['check'], 'matches');
      expect((json['peaks']! as Map)['truePeakDbtp'], isA<double>());
    });
  });
}

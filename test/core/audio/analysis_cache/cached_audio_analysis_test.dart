// F1-1: which F0-2 results the cache keeps, and how.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis_cache/audio_content_identity.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';

import 'analysis_fixtures.dart';

const _identity = AudioContentIdentity.justRead('v1:100:abc', 'full');
final _at = DateTime.utc(2026, 12, 14, 9);

CachedAudioAnalysis _entry(AudioAnalysis analysis) {
  final prepared = CachedAnalysisMapper.prepare(
    analysis,
    identity: _identity,
    analysedAt: _at,
  );
  expect(prepared, isA<Cacheable>());
  return (prepared as Cacheable).entry;
}

AnalysisNotCacheableReason _refused(AudioAnalysis analysis) {
  final prepared = CachedAnalysisMapper.prepare(
    analysis,
    identity: _identity,
    analysedAt: _at,
  );
  expect(prepared, isA<NotCacheable>());
  return (prepared as NotCacheable).reason;
}

void main() {
  test('a complete analysis is complete, trusted, with rounded-down times', () {
    final entry = _entry(completeAnalysis());
    expect(entry.status, CachedAnalysisStatus.complete);
    expect(entry.silenceTrusted, isTrue);
    expect(entry.reliabilityFlags, isEmpty);
    expect(entry.leadingSilenceMs, 400);
    expect(entry.trailingSilenceMs, 2539);
    expect(entry.decodedDurationMs, 180000);
    expect(entry.missingMs, 0);
    expect(entry.integratedLufs, -8.25);
    expect(entry.loudnessRangeLu, 5.12);
    expect(entry.samplePeakDbfs, closeTo(-0.175, 0.001));
    expect(entry.truePeakDbtp, isNotNull);
    expect(entry.energyCurve!.values, [-120, -35.5, -12.25, -10]);
    expect(entry.loudnessCurve!.values, [-120, -20.5, -8.125, -7.75]);
    expect(entry.waveform!.bucketMicros, 10000);
    expect(entry.signature, 'v1:100:abc');
    expect(entry.fullHash, 'full');
    expect(entry.analysedAt, _at);
    expect(entry.retryable, isFalse);
    expect(entry.diagnosticsJson, contains('"check":"matches"'));
  });

  group('an incomplete decode (Samsung FLAC tail)', () {
    late CachedAudioAnalysis entry;
    setUp(() => entry = _entry(incompleteAnalysis()));

    test('is partial and never trusted', () {
      expect(entry.status, CachedAnalysisStatus.partial);
      expect(entry.silenceTrusted, isFalse);
      expect(entry.retryable, isTrue);
    });

    test('keeps trailing silence unknown, never zero', () {
      expect(entry.trailingSilenceMs, isNull);
      expect(entry.leadingSilenceMs, 400);
      expect(
        entry.reliabilityFlags,
        containsAll([
          AnalysisReliabilityFlag.incompleteDecode,
          AnalysisReliabilityFlag.trailingSilenceUnknown,
        ]),
      );
    });

    test('keeps the trustworthy measurements and the shortfall', () {
      expect(entry.integratedLufs, -8.25);
      expect(entry.energyCurve, isNotNull);
      expect(entry.missingMs, 185, reason: '184.309 ms, rounded up');
      expect(entry.declaredDurationMs, 240000);
      expect(entry.limitations, [
        'decoded_shorter_than_declared',
        'trailing_silence_unknown',
      ]);
    });
  });

  test('out-of-phase stereo that reads silent in mono is partial, untrusted, '
      'its loudness kept', () {
    final entry = _entry(
      completeAnalysis(
        silenceValue: silence(
          leading: const Duration(seconds: 10),
          trailing: const Duration(seconds: 10),
          entirelySilent: true,
        ),
        peaksValue: peaks(samplePeak: 0.1, monoPeak: 0),
        loudnessValue: loudness(integrated: -19.99),
      ),
    );
    expect(entry.status, CachedAnalysisStatus.partial);
    expect(entry.silenceTrusted, isFalse);
    expect(
      entry.reliabilityFlags,
      contains(AnalysisReliabilityFlag.monoCancellationSuspected),
    );
    expect(entry.integratedLufs, -19.99);
  });

  test('a mono stream 20 dB below the full-resolution peak is suspect', () {
    expect(
      _entry(
        completeAnalysis(peaksValue: peaks(samplePeak: 0.9, monoPeak: 0.08)),
      ).reliabilityFlags,
      contains(AnalysisReliabilityFlag.monoCancellationSuspected),
    );
    expect(
      _entry(
        completeAnalysis(peaksValue: peaks(samplePeak: 0.9, monoPeak: 0.5)),
      ).reliabilityFlags,
      isEmpty,
    );
  });

  test('a genuinely silent recording is complete: no loudness is not zero', () {
    final entry = _entry(
      completeAnalysis(
        silenceValue: silence(
          leading: const Duration(seconds: 5),
          trailing: const Duration(seconds: 5),
          entirelySilent: true,
        ),
        peaksValue: peaks(samplePeak: 0, monoPeak: 0),
        loudnessValue: loudness(integrated: null),
        limitations: const {AnalysisLimitation.belowAbsoluteGate},
      ),
    );
    expect(entry.status, CachedAnalysisStatus.complete);
    expect(entry.integratedLufs, isNull);
    expect(entry.loudnessRangeLu, isNull);
    expect(entry.samplePeakDbfs, isNull, reason: '-inf is unknown, not 0');
  });

  for (final limitation in [
    AnalysisLimitation.durationUnverified,
    AnalysisLimitation.levelsUnavailable,
    AnalysisLimitation.timestampGaps,
    AnalysisLimitation.noEndOfStream,
  ]) {
    test('${limitation.key} makes a finished analysis partial', () {
      final entry = _entry(completeAnalysis(limitations: {limitation}));
      expect(entry.status, CachedAnalysisStatus.partial);
      expect(entry.silenceTrusted, isFalse);
    });
  }

  test('content failures are cached as failed, with no measurement', () {
    for (final code in [
      AudioDecodeErrorCode.unreadable,
      AudioDecodeErrorCode.noAudioTrack,
      AudioDecodeErrorCode.unsupportedFormat,
      AudioDecodeErrorCode.malformedStream,
      AudioDecodeErrorCode.decoderFailure,
    ]) {
      final entry = _entry(failedAnalysis(code.wireName));
      expect(entry.status, CachedAnalysisStatus.failed);
      expect(entry.failureCode, code.wireName);
      expect(entry.leadingSilenceMs, isNull);
      expect(entry.integratedLufs, isNull);
      expect(entry.energyCurve, isNull);
      expect(entry.retryable, isTrue);
    }
  });

  test('a missing, forbidden or busy source is never cached', () {
    for (final code in [
      AudioDecodeErrorCode.notFound.wireName,
      AudioDecodeErrorCode.permissionDenied.wireName,
      AudioDecodeErrorCode.busy.wireName,
      AudioDecodeErrorCode.invalidArgument.wireName,
      AudioDecodeErrorCode.protocol.wireName,
      AudioDecodeErrorCode.internal.wireName,
      AudioAnalysisFailure.analysisError,
    ]) {
      expect(
        _refused(failedAnalysis(code)),
        AnalysisNotCacheableReason.failureNotAboutContent,
        reason: code,
      );
    }
  });

  test('cancelled, other-version and inconsistent results are refused', () {
    expect(
      _refused(const AudioAnalysis(status: AudioAnalysisStatus.cancelled)),
      AnalysisNotCacheableReason.cancelled,
    );
    expect(
      _refused(completeAnalysis(version: AudioAnalysis.currentVersion + 1)),
      AnalysisNotCacheableReason.otherAlgorithmVersion,
    );
    expect(
      _refused(const AudioAnalysis(status: AudioAnalysisStatus.complete)),
      AnalysisNotCacheableReason.inconsistent,
    );
  });

  test('a long failure message is shortened', () {
    final entry = _entry(
      AudioAnalysis(
        status: AudioAnalysisStatus.failed,
        failure: AudioAnalysisFailure('unreadable', 'x' * 2000),
      ),
    );
    expect(entry.failureMessage, hasLength(500));
  });
}

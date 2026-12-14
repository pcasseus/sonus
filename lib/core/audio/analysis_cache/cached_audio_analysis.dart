import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../analysis/audio_analysis_models.dart';
import '../decoding/audio_decode_models.dart';
import 'analysis_curve_codec.dart';
import 'audio_content_identity.dart';

/// App Update 1.7 Audio Lab, F1-1: the status of a cached analysis.
/// Each name is permanent: it is the `status` text in `audio_analysis`.
enum CachedAnalysisStatus {
  /// Every measurement is known and trustworthy.
  complete,

  /// Some audio was not decoded, or something is uncertain. Measurements
  /// describe the decoded audio only; see the limitations and flags.
  partial,

  /// The content could not be analysed. No measurement is kept.
  failed;

  static CachedAnalysisStatus? fromName(Object? name) {
    for (final status in values) {
      if (status.name == name) return status;
    }
    return null;
  }
}

/// Why a cached result's boundaries or values deserve less trust. Each key
/// is permanent (`reliability_flags`).
enum AnalysisReliabilityFlag {
  /// The end of the recording was not decoded, or audio was skipped, so
  /// the decoded timeline is not the file's.
  incompleteDecode('incomplete_decode'),

  /// Trailing silence is unknown (never zero).
  trailingSilenceUnknown('trailing_silence_unknown'),

  /// The mono analysis stream is much quieter than the full-resolution
  /// audio (out-of-phase stereo cancelling in the downmix), so silence,
  /// energy and waveform may understate what is heard. Device QA (F0-2-D
  /// Q3): antiphase stereo read as entirely silent at -19.99 LUFS.
  monoCancellationSuspected('mono_cancellation_suspected'),

  /// No full-resolution levels: loudness and peaks are unknown.
  levelsUnavailable('levels_unavailable'),

  /// The file declares no duration, so completeness cannot be proven.
  completenessUnverified('completeness_unverified');

  const AnalysisReliabilityFlag(this.key);

  final String key;

  static AnalysisReliabilityFlag? fromKey(String key) {
    for (final flag in values) {
      if (flag.key == key) return flag;
    }
    return null;
  }
}

/// One cached analysis: plain values read from, or about to be written to,
/// `audio_analysis`. NULL (null here) always means unknown, never zero.
@immutable
class CachedAudioAnalysis {
  const CachedAudioAnalysis({
    required this.signature,
    required this.fullHash,
    required this.analysisVersion,
    required this.status,
    required this.analysedAt,
    this.mime,
    this.decoderName,
    this.sampleRate,
    this.channels,
    this.analysisSampleRate,
    this.declaredDurationMs,
    this.decodedDurationMs,
    this.missingMs,
    this.leadingSilenceMs,
    this.trailingSilenceMs,
    this.silenceTrusted = false,
    this.integratedLufs,
    this.loudnessRangeLu,
    this.samplePeakDbfs,
    this.truePeakDbtp,
    this.energyCurve,
    this.loudnessCurve,
    this.waveform,
    this.limitations = const [],
    this.reliabilityFlags = const {},
    this.diagnosticsJson,
    this.failureCode,
    this.failureMessage,
  });

  /// The audio's cache key; empty for a session-only result (F1-2): audio
  /// with no cache identity, such as a non-MP3 recording, which is never
  /// stored (the schema refuses an empty key).
  final String signature;
  final String? fullHash;
  final int analysisVersion;
  final CachedAnalysisStatus status;
  final DateTime analysedAt;

  final String? mime;
  final String? decoderName;
  final int? sampleRate;
  final int? channels;
  final int? analysisSampleRate;

  final int? declaredDurationMs;
  final int? decodedDurationMs;
  final int? missingMs;

  /// Silence at each end, rounded down to whole milliseconds.
  final int? leadingSilenceMs;
  final int? trailingSilenceMs;

  /// Whether the silence boundaries may be acted on (for example trimmed).
  /// Only ever true for a complete result without mono cancellation.
  final bool silenceTrusted;

  final double? integratedLufs;
  final double? loudnessRangeLu;
  final double? samplePeakDbfs;
  final double? truePeakDbtp;

  final LevelCurve? energyCurve;
  final LevelCurve? loudnessCurve;
  final WaveformCurve? waveform;

  /// F0-2 limitation keys, sorted. Unknown keys from a newer build are kept
  /// as text.
  final List<String> limitations;
  final Set<AnalysisReliabilityFlag> reliabilityFlags;
  final String? diagnosticsJson;
  final String? failureCode;
  final String? failureMessage;

  /// Whether a deliberate retry may replace this result.
  bool get retryable => status != CachedAnalysisStatus.complete;

  /// Whether this entry has a cache identity; false for a session-only
  /// result, which is never stored.
  bool get identified => signature.isNotEmpty;
}

/// Why an analysis result is not written to the cache.
enum AnalysisNotCacheableReason {
  /// Cancelled: nothing was measured.
  cancelled,

  /// The result was made by another algorithm version.
  otherAlgorithmVersion,

  /// The failure is about this device or moment (missing file, no
  /// permission, busy decoder, an internal error), not about the audio, so
  /// storing it under the audio's identity would mislead.
  failureNotAboutContent,

  /// A complete or incomplete result without the values it must have.
  inconsistent,
}

/// An analysis prepared for the cache, or why it cannot be cached.
sealed class CacheableAnalysis {
  const CacheableAnalysis();
}

final class Cacheable extends CacheableAnalysis {
  const Cacheable(this.entry);

  final CachedAudioAnalysis entry;
}

final class NotCacheable extends CacheableAnalysis {
  const NotCacheable(this.reason);

  final AnalysisNotCacheableReason reason;
}

/// Turns an F0-2 [AudioAnalysis] into what the cache keeps.
abstract final class CachedAnalysisMapper {
  /// Failures that describe the audio itself, so they are worth
  /// remembering (and retrying deliberately, for example after a decoder
  /// update). Anything else is not cached.
  static final Set<String> contentFailureCodes = {
    AudioDecodeErrorCode.unreadable.wireName,
    AudioDecodeErrorCode.noAudioTrack.wireName,
    AudioDecodeErrorCode.unsupportedFormat.wireName,
    AudioDecodeErrorCode.malformedStream.wireName,
    AudioDecodeErrorCode.decoderFailure.wireName,
  };

  /// Limitations that make a finished analysis partial: audio was not
  /// decoded, or completeness or the levels are unknown.
  static const Set<AnalysisLimitation> partialLimitations = {
    AnalysisLimitation.decodedShorterThanDeclared,
    AnalysisLimitation.timestampGaps,
    AnalysisLimitation.noEndOfStream,
    AnalysisLimitation.trailingSilenceUnknown,
    AnalysisLimitation.durationUnverified,
    AnalysisLimitation.levelsUnavailable,
  };

  /// The mono stream counts as cancelled when its peak is this far (20 dB)
  /// below the full-resolution sample peak.
  static const double monoCancellationRatio = 0.1;

  static const int failureMessageLimit = 500;

  /// What the cache would keep of [analysis]. A null [identity] prepares a
  /// session-only entry (empty signature) for audio the cache cannot key;
  /// the same rules decide its status and trust.
  static CacheableAnalysis prepare(
    AudioAnalysis analysis, {
    required AudioContentIdentity? identity,
    required DateTime analysedAt,
  }) {
    if (analysis.version != AudioAnalysis.currentVersion) {
      return const NotCacheable(
        AnalysisNotCacheableReason.otherAlgorithmVersion,
      );
    }
    switch (analysis.status) {
      case AudioAnalysisStatus.cancelled:
        return const NotCacheable(AnalysisNotCacheableReason.cancelled);
      case AudioAnalysisStatus.failed:
        final failure = analysis.failure;
        if (failure == null || !contentFailureCodes.contains(failure.code)) {
          return const NotCacheable(
            AnalysisNotCacheableReason.failureNotAboutContent,
          );
        }
        return Cacheable(
          CachedAudioAnalysis(
            signature: identity?.signature ?? '',
            fullHash: identity?.fullHash,
            analysisVersion: analysis.version,
            status: CachedAnalysisStatus.failed,
            analysedAt: analysedAt.toUtc(),
            mime: analysis.source?.mime,
            decoderName: analysis.source?.decoderName,
            sampleRate: analysis.source?.sampleRate,
            channels: analysis.source?.channels,
            failureCode: failure.code,
            failureMessage: _limit(failure.message),
          ),
        );
      case AudioAnalysisStatus.complete:
      case AudioAnalysisStatus.incomplete:
        return _measured(analysis, identity, analysedAt);
    }
  }

  static CacheableAnalysis _measured(
    AudioAnalysis analysis,
    AudioContentIdentity? identity,
    DateTime analysedAt,
  ) {
    final silence = analysis.silence;
    final completeness = analysis.completeness;
    if (silence == null || completeness == null) {
      return const NotCacheable(AnalysisNotCacheableReason.inconsistent);
    }
    final flags = reliabilityFlagsOf(analysis);
    final partial =
        analysis.status == AudioAnalysisStatus.incomplete ||
        analysis.limitations.any(partialLimitations.contains) ||
        flags.contains(AnalysisReliabilityFlag.monoCancellationSuspected) ||
        silence.trailing == null;
    final status = partial
        ? CachedAnalysisStatus.partial
        : CachedAnalysisStatus.complete;
    final loudness = analysis.loudness;
    final peaks = analysis.peaks;
    final energy = analysis.energy;
    final waveform = analysis.waveform;
    return Cacheable(
      CachedAudioAnalysis(
        signature: identity?.signature ?? '',
        fullHash: identity?.fullHash,
        analysisVersion: analysis.version,
        status: status,
        analysedAt: analysedAt.toUtc(),
        mime: analysis.source?.mime,
        decoderName: analysis.source?.decoderName,
        sampleRate: analysis.source?.sampleRate,
        channels: analysis.source?.channels,
        analysisSampleRate: analysis.analysisSampleRate,
        declaredDurationMs: _floorMs(completeness.declared),
        decodedDurationMs: _floorMs(completeness.decoded),
        missingMs: _ceilMs(completeness.missing),
        leadingSilenceMs: _floorMs(silence.leading),
        trailingSilenceMs: _floorMs(silence.trailing),
        silenceTrusted: status == CachedAnalysisStatus.complete,
        integratedLufs: _finite(loudness?.integratedLufs),
        loudnessRangeLu: _finite(loudness?.loudnessRangeLu),
        samplePeakDbfs: _finite(peaks?.samplePeakDbfs),
        truePeakDbtp: _finite(peaks?.truePeakDbtp),
        energyCurve: energy == null
            ? null
            : LevelCurve(
                LevelCurveKind.energyDbfs,
                EnergyCurve.pointsPerSecond,
                Float64List.fromList(energy.levelsDbfs),
              ),
        loudnessCurve: loudness == null
            ? null
            : LevelCurve(
                LevelCurveKind.momentaryLufs,
                10,
                Float64List.fromList(loudness.momentaryLufs),
              ),
        waveform: waveform == null
            ? null
            : WaveformCurve(
                waveform.bucketDuration.inMicroseconds,
                waveform.minimums,
                waveform.maximums,
              ),
        limitations: [for (final l in analysis.limitations) l.key]..sort(),
        reliabilityFlags: flags,
        diagnosticsJson: jsonEncode(completeness.toJson()),
      ),
    );
  }

  /// What lowers trust in [analysis]'s boundaries and values.
  static Set<AnalysisReliabilityFlag> reliabilityFlagsOf(
    AudioAnalysis analysis,
  ) {
    final limits = analysis.limitations;
    final flags = <AnalysisReliabilityFlag>{};
    if (analysis.status == AudioAnalysisStatus.incomplete ||
        limits.contains(AnalysisLimitation.decodedShorterThanDeclared) ||
        limits.contains(AnalysisLimitation.timestampGaps) ||
        limits.contains(AnalysisLimitation.noEndOfStream)) {
      flags.add(AnalysisReliabilityFlag.incompleteDecode);
    }
    if (limits.contains(AnalysisLimitation.trailingSilenceUnknown) ||
        (analysis.silence != null && analysis.silence!.trailing == null)) {
      flags.add(AnalysisReliabilityFlag.trailingSilenceUnknown);
    }
    if (limits.contains(AnalysisLimitation.levelsUnavailable) ||
        analysis.peaks?.samplePeak == null) {
      flags.add(AnalysisReliabilityFlag.levelsUnavailable);
    }
    if (limits.contains(AnalysisLimitation.durationUnverified)) {
      flags.add(AnalysisReliabilityFlag.completenessUnverified);
    }
    if (_monoCancelled(analysis)) {
      flags.add(AnalysisReliabilityFlag.monoCancellationSuspected);
    }
    return flags;
  }

  /// Out-of-phase content cancels in the mono downmix: the mono stream is
  /// silent (or 20 dB quieter) while the full-resolution audio is not.
  static bool _monoCancelled(AudioAnalysis analysis) {
    final samplePeak = analysis.peaks?.samplePeak;
    if (samplePeak == null || samplePeak <= 0) return false;
    final silentButLoud =
        analysis.silence?.entirelySilent == true &&
        analysis.loudness?.integratedLufs != null;
    final monoPeak = analysis.peaks!.analysisStreamPeak;
    return silentButLoud || monoPeak < samplePeak * monoCancellationRatio;
  }

  static int? _floorMs(Duration? value) =>
      value == null ? null : value.inMicroseconds ~/ 1000;

  static int _ceilMs(Duration value) => (value.inMicroseconds + 999) ~/ 1000;

  static double? _finite(double? value) =>
      value == null || !value.isFinite ? null : value;

  static String _limit(String message) => message.length <= failureMessageLimit
      ? message
      : message.substring(0, failureMessageLimit);
}

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../analysis/audio_analysis_models.dart';
import '../analysis/rhythm/rhythm_models.dart';
import '../decoding/audio_decode_models.dart';
import 'analysis_curve_codec.dart';
import 'audio_content_identity.dart';
import 'harmony_profile_codec.dart';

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
    this.tempoBpm,
    this.tempoConfidence,
    this.beats,
    this.downbeats,
    this.phraseBoundaries,
    this.harmony,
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

  /// Whether this row was made by the current analysis algorithm, so
  /// readers outside the analysis code need not import it.
  bool get isCurrentVersion => analysisVersion == AudioAnalysis.currentVersion;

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

  /// F6 rhythm (experimental; gate every use on its confidence). Tempo is
  /// kept whenever it was estimated. Beats, downbeats and phrases are
  /// times on the decoded timeline, so they are dropped when the decoder
  /// skipped audio mid-stream. All rhythm is dropped when the mono stream
  /// cancelled (the onsets were measured on it). Phrases are stored (maybe
  /// empty) whenever downbeats are: an empty list means none was clear,
  /// NULL means unknown.
  final double? tempoBpm;
  final double? tempoConfidence;
  final RhythmEventList? beats;
  final RhythmEventList? downbeats;
  final RhythmEventList? phraseBoundaries;

  /// Fusion key evidence (experimental; gate every use on its confidence):
  /// the opening and closing pitch-class profiles. Dropped, like the
  /// rhythm, when the mono stream cancelled (it was measured on it). NULL
  /// means unknown.
  final CachedHarmony? harmony;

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
    final rhythm = _keptRhythm(analysis, flags);
    final tempo = rhythm?.tempo;
    final timed =
        rhythm != null &&
        !analysis.limitations.contains(AnalysisLimitation.timestampGaps);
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
        tempoBpm: tempo == null ? null : _finite(tempo.bpm),
        tempoConfidence: tempo == null ? null : _unit(tempo.confidence),
        beats: timed ? beatEvents(rhythm.beats) : null,
        downbeats: timed ? downbeatEvents(rhythm.downbeats) : null,
        phraseBoundaries: timed && rhythm.downbeats != null
            ? phraseEvents(rhythm.phrases, rhythm.downbeats!.confidence)
            : null,
        harmony: _keptHarmony(analysis, flags),
        limitations: [for (final l in analysis.limitations) l.key]..sort(),
        reliabilityFlags: flags,
        diagnosticsJson: jsonEncode(completeness.toJson()),
      ),
    );
  }

  /// The rhythm worth keeping: none when the onsets came from a mono
  /// stream that cancelled.
  static RhythmAnalysis? _keptRhythm(
    AudioAnalysis analysis,
    Set<AnalysisReliabilityFlag> flags,
  ) {
    if (flags.contains(AnalysisReliabilityFlag.monoCancellationSuspected)) {
      return null;
    }
    final tempo = analysis.rhythm?.tempo;
    if (tempo == null || !tempo.bpm.isFinite || tempo.bpm <= 0) return null;
    return analysis.rhythm;
  }

  /// The harmony worth keeping: none when the mono stream cancelled, or
  /// when neither side was measured.
  static CachedHarmony? _keptHarmony(
    AudioAnalysis analysis,
    Set<AnalysisReliabilityFlag> flags,
  ) {
    final harmony = analysis.harmony;
    if (harmony == null ||
        !harmony.isKnown ||
        flags.contains(AnalysisReliabilityFlag.monoCancellationSuspected)) {
      return null;
    }
    return CachedHarmony(
      intro: harmony.intro,
      outro: harmony.outro,
      introConfidence: _unit(harmony.introConfidence),
      outroConfidence: _unit(harmony.outroConfidence),
    );
  }

  static RhythmEventList? beatEvents(BeatGrid? beats) => beats == null
      ? null
      : _events(
          RhythmEventKind.beats,
          beats.confidence,
          beats.times,
          beats.strengths,
        );

  static RhythmEventList? downbeatEvents(DownbeatGrid? downbeats) =>
      downbeats == null
      ? null
      : _events(
          RhythmEventKind.downbeats,
          downbeats.confidence,
          downbeats.times,
          downbeats.strengths,
          beatsPerBar: downbeats.beatsPerBar,
        );

  static RhythmEventList phraseEvents(
    List<PhraseBoundary> phrases,
    double confidence,
  ) => _events(
    RhythmEventKind.phraseBoundaries,
    confidence,
    [for (final p in phrases) p.time],
    [for (final p in phrases) p.confidence],
    tags: [for (final p in phrases) p.barsSincePrevious],
  );

  static RhythmEventList _events(
    RhythmEventKind kind,
    double confidence,
    List<double> seconds,
    List<double> strengths, {
    int beatsPerBar = 0,
    List<int>? tags,
  }) {
    final times = Int32List(seconds.length);
    var previous = 0;
    for (var i = 0; i < seconds.length; i++) {
      // Never before zero, never decreasing (refinement may nudge a beat).
      final ms = (seconds[i] * 1000).round();
      previous = ms < previous ? previous : ms;
      times[i] = previous;
    }
    return RhythmEventList(
      kind: kind,
      confidence: _unit(confidence),
      beatsPerBar: beatsPerBar,
      timesMs: times,
      strengths: Uint8List.fromList([
        for (final s in strengths) (_unit(s) * 255).round(),
      ]),
      tags: Uint8List.fromList(tags ?? List.filled(seconds.length, 0)),
    );
  }

  static double _unit(double value) =>
      value.isNaN ? 0 : value.clamp(0, 1).toDouble();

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

/// Analysis constants that readers of cached rows need, so code outside the
/// analysis (planning, playback) never imports the F0-2 core itself.
abstract final class CachedAnalysisLevels {
  /// The energy curve's floor: a point at or below it is digital silence.
  static const double energyFloorDbfs = EnergyCurve.floorDbfs;
}

import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import '../decoding/audio_decode_models.dart';
import 'harmony/harmony_analysis.dart';
import 'rhythm/rhythm_models.dart';
import 'rhythm/rhythm_parameters.dart';

// App Update 1.7 Audio Lab, F0-2: the immutable result of analysing one
// recording. Nothing here touches playback, the library or listening
// history. Every value is plain data (numbers, strings, typed lists), so a
// result can cross isolates and can later be stored by the F1 analysis
// cache without change. Typed lists are owned by the result: do not modify
// them.

/// The overall outcome.
enum AudioAnalysisStatus {
  /// The whole recording was decoded and analysed.
  complete,

  /// Audio was analysed, but some of the recording was not decoded (the
  /// decoder returned less than the file declares, or skipped audio).
  /// Values describe the decoded audio only; see the limitations.
  incomplete,

  cancelled,
  failed,
}

/// How the decoded length compares with the declared length.
enum DurationCheck {
  matches,
  shorterThanDeclared,
  longerThanDeclared,
  noDeclaredDuration,
}

/// What the result cannot claim. Each value is permanent (cache key text).
enum AnalysisLimitation {
  /// No full-fidelity levels: no loudness, no sample peak and no true peak.
  levelsUnavailable('levels_unavailable'),

  /// Under 400 ms of audio: BS.1770 integrated loudness is undefined.
  tooShortForLoudness('too_short_for_loudness'),

  /// Every 400 ms block is below -70 LUFS: no integrated loudness.
  belowAbsoluteGate('below_absolute_gate'),

  /// Under 3 s of gated audio: no loudness range.
  tooShortForLoudnessRange('too_short_for_loudness_range'),

  /// Channel weights were assumed (every channel 1.0), not known.
  assumedChannelLayout('assumed_channel_layout'),

  /// The decoder returned less audio than the file declares.
  decodedShorterThanDeclared('decoded_shorter_than_declared'),

  /// The decoder returned more audio than the file declares.
  decodedLongerThanDeclared('decoded_longer_than_declared'),

  /// The file declares no duration, so completeness cannot be checked.
  durationUnverified('duration_unverified'),

  /// The decoder skipped audio mid-stream. Times after a gap are on the
  /// decoded timeline, not the file's.
  timestampGaps('timestamp_gaps'),

  /// The decoder never signalled end-of-stream.
  noEndOfStream('no_end_of_stream'),

  /// The end of the recording was not decoded, so trailing silence is
  /// unknown. Missing audio is never reported as silence.
  trailingSilenceUnknown('trailing_silence_unknown');

  const AnalysisLimitation(this.key);

  final String key;
}

@immutable
class AudioAnalysisFailure {
  const AudioAnalysisFailure(this.code, this.message);

  /// An AudioDecodeErrorCode wire name, or `analysis_error`.
  final String code;
  final String message;

  static const String analysisError = 'analysis_error';

  Map<String, Object?> toJson() => {'code': code, 'message': message};
}

/// The decoded length against the declared one, and what the decoder said
/// about how the stream ended.
@immutable
class DecodeCompleteness {
  const DecodeCompleteness({
    required this.check,
    required this.lossless,
    required this.declared,
    required this.decoded,
    required this.tolerance,
    required this.sawEndOfStream,
    required this.timestampGaps,
    required this.timestampGap,
    this.trace,
  });

  final DurationCheck check;

  /// Whether the format declares an exact length (FLAC, WAV).
  final bool lossless;
  final Duration? declared;
  final Duration decoded;
  final Duration tolerance;

  /// Null when the decoder gave no trace.
  final bool? sawEndOfStream;
  final int timestampGaps;
  final Duration timestampGap;

  /// The decoder's end-of-stream trace, for diagnosis; null without one.
  final AudioStreamTrace? trace;

  Duration? get difference => declared == null ? null : decoded - declared!;

  /// Audio the file declares that the decoder never returned: at the end,
  /// plus any gaps. Zero when nothing is known to be missing.
  Duration get missing {
    final tail = check == DurationCheck.shorterThanDeclared
        ? declared! - decoded
        : Duration.zero;
    return tail > timestampGap ? tail : timestampGap;
  }

  /// Whether the end of the recording was decoded.
  bool get reachedEnd =>
      check != DurationCheck.shorterThanDeclared && sawEndOfStream != false;

  Map<String, Object?> toJson() => {
    'check': check.name,
    'lossless': lossless,
    'declaredUs': declared?.inMicroseconds,
    'decodedUs': decoded.inMicroseconds,
    'toleranceUs': tolerance.inMicroseconds,
    'sawEndOfStream': sawEndOfStream,
    'timestampGaps': timestampGaps,
    'timestampGapUs': timestampGap.inMicroseconds,
    'missingUs': missing.inMicroseconds,
    'trace': trace?.toJson(),
  };
}

/// A silent run inside the recording (not a boundary).
@immutable
class SilentGap {
  const SilentGap({
    required this.start,
    required this.end,
    required this.digital,
  });

  final Duration start;
  final Duration end;

  /// Every window in the gap is digital silence.
  final bool digital;

  Duration get duration => end - start;

  Map<String, Object?> toJson() => {
    'startUs': start.inMicroseconds,
    'endUs': end.inMicroseconds,
    'digital': digital,
  };

  @override
  bool operator ==(Object other) =>
      other is SilentGap &&
      other.start == start &&
      other.end == end &&
      other.digital == digital;

  @override
  int get hashCode => Object.hash(start, end, digital);
}

/// Leading and trailing silence. Detection only: nothing is trimmed and
/// playback is unchanged. Times are accurate to one 10 ms window.
@immutable
class SilenceAnalysis {
  const SilenceAnalysis({
    required this.thresholdDbfs,
    required this.referenceDbfs,
    required this.windowDuration,
    required this.leading,
    required this.leadingDigital,
    required this.trailing,
    required this.trailingDigital,
    required this.gaps,
    required this.entirelySilent,
  });

  /// The RMS threshold used (see SilenceParameters).
  final double thresholdDbfs;

  /// The recording's own level the threshold followed; null when every
  /// window is below the absolute floor.
  final double? referenceDbfs;

  final Duration windowDuration;

  /// From the start to the first sound.
  final Duration leading;

  /// The part of [leading] that is digital silence, from the start.
  final Duration leadingDigital;

  /// From the end of the last sound to the end. Null when the end of the
  /// recording was not decoded: missing audio is not silence.
  final Duration? trailing;
  final Duration? trailingDigital;

  /// Silent runs of at least the minimum gap between sounds.
  final List<SilentGap> gaps;

  /// No window is sound. [leading] is then the whole decoded audio.
  final bool entirelySilent;

  Map<String, Object?> toJson() => {
    'thresholdDbfs': thresholdDbfs,
    'referenceDbfs': referenceDbfs,
    'windowUs': windowDuration.inMicroseconds,
    'leadingUs': leading.inMicroseconds,
    'leadingDigitalUs': leadingDigital.inMicroseconds,
    'trailingUs': trailing?.inMicroseconds,
    'trailingDigitalUs': trailingDigital?.inMicroseconds,
    'gaps': [for (final gap in gaps) gap.toJson()],
    'entirelySilent': entirelySilent,
  };
}

/// ITU-R BS.1770-4 loudness and EBU Tech 3342 loudness range, from the
/// decoder's full-rate, all-channel PCM.
@immutable
class LoudnessAnalysis {
  const LoudnessAnalysis({
    required this.integratedLufs,
    required this.relativeGateLufs,
    required this.loudnessRangeLu,
    required this.totalBlocks,
    required this.gatedBlocks,
    required this.momentaryLufs,
    required this.sampleRate,
    required this.channels,
    required this.knownLayout,
  });

  /// Values below this mean "no energy" in [momentaryLufs].
  static const double floorLufs = -120;

  /// Null when undefined (too short, or every block below -70 LUFS).
  final double? integratedLufs;
  final double? relativeGateLufs;
  final double? loudnessRangeLu;

  /// 400 ms blocks (75 % overlap) and how many passed both gates.
  final int totalBlocks;
  final int gatedBlocks;

  /// Loudness of each 400 ms block, one every 100 ms: block k covers
  /// 100 ms segments k to k + 3. Silent blocks hold [floorLufs].
  final Float32List momentaryLufs;

  final int sampleRate;
  final int channels;
  final bool knownLayout;

  Map<String, Object?> toJson() => {
    'integratedLufs': integratedLufs,
    'relativeGateLufs': relativeGateLufs,
    'loudnessRangeLu': loudnessRangeLu,
    'totalBlocks': totalBlocks,
    'gatedBlocks': gatedBlocks,
    'momentaryBlocks': momentaryLufs.length,
    'sampleRate': sampleRate,
    'channels': channels,
    'knownLayout': knownLayout,
  };
}

double _db(double linear) =>
    linear <= 0 ? double.negativeInfinity : 20 * math.log(linear) / math.ln10;

/// Peaks. The sample peak and true peak come from the full-rate decoder
/// output; [analysisStreamPeak] is the peak of the reduced mono stream and
/// is never a substitute for either. Values are linear and unclamped, so
/// above 1.0 is above full scale.
@immutable
class PeakAnalysis {
  const PeakAnalysis({
    required this.samplePeak,
    required this.truePeak,
    required this.oversampling,
    required this.overs,
    required this.analysisStreamPeak,
  });

  /// Largest absolute sample on any channel; null without levels.
  final double? samplePeak;

  /// Oversampled estimate (BS.1770-4 Annex 2); null without levels.
  final double? truePeak;
  final int? oversampling;

  /// Samples above full scale; null without levels.
  final int? overs;

  /// Peak of the mono analysis stream (downmixed and resampled).
  final double analysisStreamPeak;

  double? get samplePeakDbfs => samplePeak == null ? null : _db(samplePeak!);
  double? get truePeakDbtp => truePeak == null ? null : _db(truePeak!);

  /// Whether any measured peak is above 0 dBFS.
  bool get exceedsFullScale =>
      (samplePeak ?? 0) > 1 || (truePeak ?? 0) > 1 || (overs ?? 0) > 0;

  Map<String, Object?> toJson() => {
    'samplePeak': samplePeak,
    'samplePeakDbfs': _finite(samplePeakDbfs),
    'truePeak': truePeak,
    'truePeakDbtp': _finite(truePeakDbtp),
    'oversampling': oversampling,
    'overs': overs,
    'analysisStreamPeak': analysisStreamPeak,
    'exceedsFullScale': exceedsFullScale,
  };
}

double? _finite(double? value) =>
    value == null || !value.isFinite ? null : value;

/// Short-term energy of the analysis stream: RMS level in dBFS, one point
/// per 100 ms. Point k covers analysis frames floor(k * rate / 10) up to
/// floor((k + 1) * rate / 10), so times never drift. The last point may
/// cover less.
@immutable
class EnergyCurve {
  const EnergyCurve({
    required this.sampleRate,
    required this.levelsDbfs,
    required this.frameCount,
  });

  static const int pointsPerSecond = 10;

  /// The level of a point with no energy.
  static const double floorDbfs = -120;

  final int sampleRate;
  final Float32List levelsDbfs;
  final int frameCount;

  int get length => levelsDbfs.length;

  Duration startOf(int index) => Duration(
    microseconds:
        (index * sampleRate ~/ pointsPerSecond) * 1000000 ~/ sampleRate,
  );

  /// The point covering [time], or null past the end.
  int? indexAt(Duration time) {
    if (time.isNegative) return null;
    final frame = time.inMicroseconds * sampleRate ~/ 1000000;
    if (frame >= frameCount) return null;
    var index = frame * pointsPerSecond ~/ sampleRate;
    while (index + 1 < length &&
        (index + 1) * sampleRate ~/ pointsPerSecond <= frame) {
      index++;
    }
    return index;
  }

  Map<String, Object?> toJson() => {
    'sampleRate': sampleRate,
    'pointsPerSecond': pointsPerSecond,
    'points': length,
  };
}

/// Waveform peaks: the minimum and maximum of the mono analysis stream per
/// bucket. At level 0 a bucket is one 10 ms window; [reduce] merges
/// buckets for zoomed-out views. Bucket k covers windows
/// k * windowsPerBucket up to (k + 1) * windowsPerBucket, and window w
/// covers analysis frames floor(w * rate / 100) up to
/// floor((w + 1) * rate / 100).
@immutable
class WaveformPeaks {
  const WaveformPeaks({
    required this.sampleRate,
    required this.windowsPerBucket,
    required this.minimums,
    required this.maximums,
  });

  static const int windowsPerSecond = 100;

  final int sampleRate;
  final int windowsPerBucket;
  final Float32List minimums;
  final Float32List maximums;

  int get length => minimums.length;

  Duration get bucketDuration =>
      Duration(microseconds: windowsPerBucket * 1000000 ~/ windowsPerSecond);

  Duration startOf(int bucket) {
    final frame = bucket * windowsPerBucket * sampleRate ~/ windowsPerSecond;
    return Duration(microseconds: frame * 1000000 ~/ sampleRate);
  }

  /// Merges every [factor] buckets into one. Deterministic: the same input
  /// gives the same buckets, and reduce(a).reduce(b) == reduce(a * b).
  WaveformPeaks reduce(int factor) {
    if (factor < 1) throw ArgumentError.value(factor, 'factor');
    if (factor == 1) return this;
    final count = (length + factor - 1) ~/ factor;
    final mins = Float32List(count);
    final maxs = Float32List(count);
    for (var b = 0; b < count; b++) {
      final from = b * factor;
      final to = math.min(from + factor, length);
      var lo = minimums[from];
      var hi = maximums[from];
      for (var i = from + 1; i < to; i++) {
        if (minimums[i] < lo) lo = minimums[i];
        if (maximums[i] > hi) hi = maximums[i];
      }
      mins[b] = lo;
      maxs[b] = hi;
    }
    return WaveformPeaks(
      sampleRate: sampleRate,
      windowsPerBucket: windowsPerBucket * factor,
      minimums: mins,
      maximums: maxs,
    );
  }

  Map<String, Object?> toJson() => {
    'sampleRate': sampleRate,
    'windowsPerBucket': windowsPerBucket,
    'buckets': length,
  };
}

/// What the analysis was given about the source.
@immutable
class AnalysedSource {
  const AnalysedSource({
    required this.mime,
    required this.decoderName,
    required this.sampleRate,
    required this.channels,
  });

  final String mime;
  final String? decoderName;
  final int sampleRate;
  final int channels;

  Map<String, Object?> toJson() => {
    'mime': mime,
    'decoderName': decoderName,
    'sampleRate': sampleRate,
    'channels': channels,
  };
}

/// The result of analysing one recording.
@immutable
class AudioAnalysis {
  const AudioAnalysis({
    required this.status,
    this.version = currentVersion,
    this.source,
    this.analysisSampleRate,
    this.completeness,
    this.silence,
    this.loudness,
    this.peaks,
    this.energy,
    this.waveform,
    this.rhythm,
    this.harmony,
    this.limitations = const {},
    this.failure,
  });

  /// The algorithm version. Bump it whenever an algorithm or default
  /// parameter changes, so cached results are recomputed.
  ///
  /// - 1: F0-2 (silence, loudness, peaks, energy, waveform).
  /// - 2: F6-1..F6-3 add the rhythm analysis (tempo, beats, downbeats,
  ///   phrases). Every earlier measurement is computed exactly as in 1.
  /// - 3: the Fusion key analysis adds the harmony profiles (intro and
  ///   outro pitch classes). Every earlier measurement is as in 2.
  /// - 4: Sonus 1.7 Fusion: tempo, beats, downbeats and phrases come from
  ///   the on-device beat tracker (a Beat This! port) when it ran; when it
  ///   is unavailable or fails, from the F6 heuristic as in 3. Everything
  ///   else is as in 3.
  /// - 5: the tracker's beat and downbeat times are refined below its
  ///   20 ms frame (a parabola through each peak's logits), for beat
  ///   matching. Everything else is as in 4.
  ///
  /// Versions 2 to 5 apply only to builds that activate the rhythm
  /// analysis ([rhythmAnalysisActivated]); there, cached rows of an earlier
  /// version are stale, so each recording is analysed again the next time
  /// it is queued (D6: current and upcoming tracks only). Every other build
  /// stays on 1 and keeps its cache exactly as before (owner decision,
  /// 2026-12-14).
  static const int currentVersion = rhythmAnalysisActivated ? 5 : 1;

  final int version;
  final AudioAnalysisStatus status;
  final AnalysedSource? source;
  final int? analysisSampleRate;
  final DecodeCompleteness? completeness;
  final SilenceAnalysis? silence;

  /// Null without full-fidelity levels.
  final LoudnessAnalysis? loudness;
  final PeakAnalysis? peaks;
  final EnergyCurve? energy;
  final WaveformPeaks? waveform;

  /// F6 rhythm (experimental); null when it was not computed.
  final RhythmAnalysis? rhythm;

  /// Fusion key evidence (experimental, with the rhythm analysis); null
  /// when it was not computed.
  final HarmonyAnalysis? harmony;
  final Set<AnalysisLimitation> limitations;
  final AudioAnalysisFailure? failure;

  bool get hasValues =>
      status == AudioAnalysisStatus.complete ||
      status == AudioAnalysisStatus.incomplete;

  /// A summary for logs and the debug harness. Large curves are counted,
  /// not listed.
  Map<String, Object?> toJson() => {
    'version': version,
    'status': status.name,
    'source': source?.toJson(),
    'analysisSampleRate': analysisSampleRate,
    'completeness': completeness?.toJson(),
    'silence': silence?.toJson(),
    'loudness': loudness?.toJson(),
    'peaks': peaks?.toJson(),
    'energy': energy?.toJson(),
    'waveform': waveform?.toJson(),
    'rhythm': rhythm?.toJson(),
    'harmony': harmony?.toJson(),
    'limitations': [for (final l in limitations) l.key]..sort(),
    'failure': failure?.toJson(),
  };
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'rhythm/rhythm_parameters.dart';

// App Update 1.7 Audio Lab, F0-2: every tunable of the analysis, explicit so
// tests can pin it and a future cache can record which values produced a
// result. Changing a default changes results: bump
// AudioAnalysis.currentVersion with it.

/// How leading and trailing silence are found (see `detectSilence`).
///
/// The analysis stream is cut into 10 ms windows. A window is silent when
/// its RMS level is below the threshold and its peak is below the threshold
/// plus [peakMarginDb], so a single click is sound, not silence. The
/// threshold follows the recording's own level:
///
///     threshold = clamp(reference - relativeDb, absoluteFloorDbfs,
///                       absoluteCeilingDbfs)
///
/// where the reference is the RMS level of every window above the floor.
/// A loud master gets -60 dBFS; a quiet classical recording gets a lower
/// threshold, so its soft passages are never called silence.
@immutable
class SilenceParameters {
  const SilenceParameters({
    this.absoluteCeilingDbfs = -60,
    this.absoluteFloorDbfs = -90,
    this.relativeDb = 45,
    this.peakMarginDb = 20,
    this.digitalSilenceDbfs = -120,
    this.minimumGap = const Duration(seconds: 1),
  });

  /// The threshold never rises above this, however loud the recording.
  final double absoluteCeilingDbfs;

  /// The threshold never falls below this. Windows quieter than this are
  /// silent in every recording (below 16-bit dither).
  final double absoluteFloorDbfs;

  /// How far below the recording's reference level the threshold sits.
  final double relativeDb;

  /// A window whose peak is this far above the threshold is sound, even
  /// when its RMS is low.
  final double peakMarginDb;

  /// A window whose peak is at or below this is digital silence (zeros, or
  /// what a decoder or resampler leaves of them).
  final double digitalSilenceDbfs;

  /// Silent runs inside the recording shorter than this are not reported.
  /// They are never boundaries: only the start and end can be trimmed.
  final Duration minimumGap;

  double thresholdFor(double? referenceDbfs) {
    if (referenceDbfs == null) return absoluteFloorDbfs;
    return (referenceDbfs - relativeDb)
        .clamp(absoluteFloorDbfs, absoluteCeilingDbfs)
        .toDouble();
  }

  Map<String, Object?> toJson() => {
    'absoluteCeilingDbfs': absoluteCeilingDbfs,
    'absoluteFloorDbfs': absoluteFloorDbfs,
    'relativeDb': relativeDb,
    'peakMarginDb': peakMarginDb,
    'digitalSilenceDbfs': digitalSilenceDbfs,
    'minimumGapMs': minimumGap.inMilliseconds,
  };
}

/// BS.1770-4 gating and EBU Tech 3342 loudness range.
@immutable
class LoudnessParameters {
  const LoudnessParameters({
    this.absoluteGateLufs = -70,
    this.relativeGateLu = -10,
    this.rangeRelativeGateLu = -20,
    this.rangeLowPercentile = 0.10,
    this.rangeHighPercentile = 0.95,
  });

  final double absoluteGateLufs;
  final double relativeGateLu;
  final double rangeRelativeGateLu;
  final double rangeLowPercentile;
  final double rangeHighPercentile;

  Map<String, Object?> toJson() => {
    'absoluteGateLufs': absoluteGateLufs,
    'relativeGateLu': relativeGateLu,
    'rangeRelativeGateLu': rangeRelativeGateLu,
    'rangeLowPercentile': rangeLowPercentile,
    'rangeHighPercentile': rangeHighPercentile,
  };
}

/// When decoded audio counts as the whole recording.
///
/// Lossless containers (FLAC, WAV) declare an exact sample count, so the
/// decoded length must match within [losslessTolerance]. Lossy containers
/// estimate their duration and add encoder delay and padding; device QA
/// measured -73 ms to +39 ms on intact files, so they get the larger of
/// [lossyTolerance] and [lossyRelativeTolerance] of the declared length.
@immutable
class CompletenessParameters {
  const CompletenessParameters({
    this.losslessTolerance = const Duration(milliseconds: 5),
    this.lossyTolerance = const Duration(milliseconds: 100),
    this.lossyRelativeTolerance = 0.001,
  });

  final Duration losslessTolerance;
  final Duration lossyTolerance;
  final double lossyRelativeTolerance;

  Duration toleranceFor({required bool lossless, required Duration declared}) {
    if (lossless) return losslessTolerance;
    final relative = (declared.inMicroseconds * lossyRelativeTolerance).round();
    return Duration(
      microseconds: math.max(lossyTolerance.inMicroseconds, relative),
    );
  }

  Map<String, Object?> toJson() => {
    'losslessToleranceMs': losslessTolerance.inMilliseconds,
    'lossyToleranceMs': lossyTolerance.inMilliseconds,
    'lossyRelativeTolerance': lossyRelativeTolerance,
  };
}

@immutable
class AnalysisParameters {
  const AnalysisParameters({
    this.silence = const SilenceParameters(),
    this.loudness = const LoudnessParameters(),
    this.completeness = const CompletenessParameters(),
    this.rhythm = const RhythmParameters(),
    this.targetSampleRate = 11025,
    this.measureLevels = true,
  });

  final SilenceParameters silence;
  final LoudnessParameters loudness;
  final CompletenessParameters completeness;

  /// Onset envelope, tempo, beats, downbeats and phrases (F6).
  final RhythmParameters rhythm;

  /// The rate of the mono analysis stream (11025 or 22050 Hz).
  final int targetSampleRate;

  /// Ask the decoder for full-fidelity levels. Without them there is no
  /// loudness and no true peak; the result says so.
  final bool measureLevels;

  Map<String, Object?> toJson() => {
    'silence': silence.toJson(),
    'loudness': loudness.toJson(),
    'completeness': completeness.toJson(),
    'rhythm': rhythm.toJson(),
    'targetSampleRate': targetSampleRate,
    'measureLevels': measureLevels,
  };
}

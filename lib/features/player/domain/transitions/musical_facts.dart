/// Sonus 1.7 Fusion musical intelligence (F6-4..F6-6, Development
/// Package 9): the musical facts Fusion may read about one recording, as
/// plain data. Every value carries its own confidence; null always means
/// unknown, and unknown never changes a plan.
///
/// Sources (see plan §22):
/// - [TrackRhythmFacts] from the F6-1..F6-3 rhythm analysis in the F1-1
///   cache (`tempo_bpm`, `beat_grid`, `downbeat_offsets`,
///   `phrase_boundaries`). The analysis itself is off in normal builds.
/// - [TrackHarmonyFacts] from a 12-bin chroma summary of the song's intro
///   and outro. The analysis computes chroma, but the cache does not keep
///   it: nothing feeds these facts in the app yet.
/// - [TrackVocalFacts] from a vocal-activity curve, for example derived
///   from synced lyrics (`VocalActivityFromLyrics`). Nothing feeds these
///   facts in the app yet.
library;

import 'package:flutter/foundation.dart';

/// A phrase boundary (F6-3) at a downbeat.
@immutable
class RhythmPhraseFact {
  const RhythmPhraseFact(this.time, this.confidence);

  final Duration time;
  final double confidence;
}

/// Tempo, beats, downbeats and phrases of one recording (F6-1..F6-3), on
/// the file's own timeline.
@immutable
class TrackRhythmFacts {
  const TrackRhythmFacts({
    required this.tempoBpm,
    required this.tempoConfidence,
    this.beats = const [],
    this.beatConfidence = 0,
    this.downbeats = const [],
    this.downbeatConfidence = 0,
    this.phrases = const [],
  });

  final double tempoBpm;

  /// Probability (0..1) that [tempoBpm] is right within 2 % (F6-1).
  final double tempoConfidence;

  /// Beat times, increasing.
  final List<Duration> beats;
  final double beatConfidence;

  /// Downbeat times (four-beat bars only), increasing.
  final List<Duration> downbeats;
  final double downbeatConfidence;

  final List<RhythmPhraseFact> phrases;

  /// The beat period at [tempoBpm].
  Duration get beatPeriod => Duration(microseconds: (60e6 / tempoBpm).round());
}

/// A 12-bin pitch-class profile (C, C#, … B) of the song's opening and
/// closing sections, with how far it may be trusted.
@immutable
class TrackHarmonyFacts {
  const TrackHarmonyFacts({
    this.introChroma,
    this.outroChroma,
    required this.confidence,
    double? introConfidence,
    double? outroConfidence,
  }) : introConfidence = introConfidence ?? confidence,
       outroConfidence = outroConfidence ?? confidence;

  /// Mean chroma of the opening (what is heard as the song enters).
  final List<double>? introChroma;

  /// Mean chroma of the closing section (what is heard as it leaves).
  final List<double>? outroChroma;

  /// 0..1: how reliable the profiles are (enough tonal, audible audio).
  final double confidence;

  /// The same for each end separately (the analysis measures them apart:
  /// a song can open clearly in one key and fade out over noise). Default
  /// to [confidence].
  final double introConfidence;
  final double outroConfidence;
}

/// How likely a voice sings at each moment of a recording.
@immutable
class TrackVocalFacts {
  const TrackVocalFacts({
    required this.likelihood,
    required this.confidence,
    this.pointDuration = const Duration(milliseconds: 100),
  });

  /// Per point, 0..1, from the start of the file.
  final List<double> likelihood;

  /// 0..1: how far the curve as a whole may be trusted.
  final double confidence;

  final Duration pointDuration;

  /// The likelihood at [time]; null outside the curve (unknown).
  double? at(Duration time) {
    if (time.isNegative) return null;
    final index = time.inMicroseconds ~/ pointDuration.inMicroseconds;
    if (index >= likelihood.length) return null;
    return likelihood[index];
  }
}

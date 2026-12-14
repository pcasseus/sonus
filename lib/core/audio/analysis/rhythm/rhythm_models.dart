import 'dart:typed_data';

// App Update 1.7 Fusion F6-1..F6-3: the rhythm part of an analysis. Plain
// data, so it crosses isolates and is stored by the analysis cache.
// Experimental (§2 of the plan): nothing here changes playback; consumers
// must gate on the confidences.

/// Why some rhythm value is unknown. Each key is permanent.
enum RhythmUnknownReason {
  /// The rhythm analysis was switched off.
  disabled('disabled'),

  /// Too little active (non-silent) audio for a tempo.
  tooLittleAudio('too_little_audio'),

  /// No periodicity: the onset envelope is flat or random.
  noPeriodicity('no_periodicity'),

  /// Downbeats or phrases: the evidence is too weak or contradictory.
  ambiguous('ambiguous'),

  /// Downbeats: the bars do not look like four beats.
  notFourBeatBars('not_four_beat_bars'),

  /// Phrases need downbeats.
  noDownbeats('no_downbeats');

  const RhythmUnknownReason(this.key);

  final String key;
}

/// F6-1: the beat tempo.
class TempoEstimate {
  const TempoEstimate({
    required this.bpm,
    required this.confidence,
    required this.periodicity,
    required this.stability,
    required this.octaveContrast,
    required this.competitorRatio,
    required this.levelMargin,
    required this.beatAlignment,
  });

  /// Beats per minute of the beat level (tactus).
  final double bpm;

  /// Estimated probability (0..1) that [bpm] is right within 2 %, at this
  /// metrical level or at double or half of it. Calibrated on the
  /// synthetic evaluation set (F6 report §4); low when the periodicity is
  /// weak, competing tempos are close, or the tempo wanders.
  final double confidence;

  /// Normalised autocorrelation at the beat period and its multiples.
  final double periodicity;

  /// Fraction of 8-beat windows whose local tempo is within 3 % of [bpm].
  final double stability;

  /// Alternate-beat onset ratio at this level (1 = even pulses).
  final double octaveContrast;

  /// Salience of the strongest unrelated tempo over the chosen family's.
  final double competitorRatio;

  /// How clearly the metrical level was decided (log-ratio units; 0 = on
  /// the threshold).
  final double levelMargin;

  /// Mean onset on the beats over the mean onset of the active audio.
  final double beatAlignment;

  Map<String, Object?> toJson() => {
    'bpm': bpm,
    'confidence': confidence,
    'periodicity': periodicity,
    'stability': stability,
    'octaveContrast': octaveContrast,
    'competitorRatio': competitorRatio,
    'levelMargin': levelMargin,
    'beatAlignment': beatAlignment,
  };
}

/// F6-2: beat times from dynamic-programming tracking.
class BeatGrid {
  const BeatGrid({
    required this.times,
    required this.strengths,
    required this.confidence,
  });

  /// Seconds from the start of the decoded audio, increasing.
  final Float64List times;

  /// Per beat, 0..1: how strongly an onset supports it.
  final Float32List strengths;

  /// Estimated probability (0..1) that the beats are right (F-measure at
  /// least 0.8 at ±70 ms against the true beats).
  final double confidence;

  int get length => times.length;
}

/// F6-3: downbeats (the first beat of each bar). Only four-beat bars are
/// claimed; anything else is unknown.
class DownbeatGrid {
  const DownbeatGrid({
    required this.beatsPerBar,
    required this.beatIndices,
    required this.times,
    required this.strengths,
    required this.confidence,
  });

  final int beatsPerBar;

  /// Index into [BeatGrid.times] of each downbeat.
  final Int32List beatIndices;
  final Float64List times;

  /// Per downbeat, 0..1: agreement of the local evidence.
  final Float32List strengths;

  /// Estimated probability (0..1) that the bar phase is right.
  final double confidence;

  int get length => times.length;
}

/// F6-3: a likely phrase boundary at a downbeat.
class PhraseBoundary {
  const PhraseBoundary({
    required this.time,
    required this.bar,
    required this.barsSincePrevious,
    required this.confidence,
  });

  /// Seconds from the start.
  final double time;

  /// The index of the bar it starts (into [DownbeatGrid.times]).
  final int bar;

  /// Bars since the previous reported boundary (4, 8 or 16 when regular),
  /// or 0 for the first or an irregular one.
  final int barsSincePrevious;

  final double confidence;
}

class RhythmAnalysis {
  const RhythmAnalysis({
    this.tempo,
    this.beats,
    this.downbeats,
    this.phrases = const [],
    this.tempoUnknown,
    this.downbeatsUnknown,
    this.phrasesUnknown,
  });

  const RhythmAnalysis.unknown(RhythmUnknownReason reason)
    : tempo = null,
      beats = null,
      downbeats = null,
      phrases = const [],
      tempoUnknown = reason,
      downbeatsUnknown = reason,
      phrasesUnknown = reason;

  final TempoEstimate? tempo;
  final BeatGrid? beats;
  final DownbeatGrid? downbeats;
  final List<PhraseBoundary> phrases;

  /// Why each part is missing (null when present).
  final RhythmUnknownReason? tempoUnknown;
  final RhythmUnknownReason? downbeatsUnknown;
  final RhythmUnknownReason? phrasesUnknown;

  Map<String, Object?> toJson() => {
    'tempo': tempo?.toJson(),
    'tempoUnknown': tempoUnknown?.key,
    'beats': beats?.length,
    'beatConfidence': beats?.confidence,
    'downbeats': downbeats?.length,
    'downbeatConfidence': downbeats?.confidence,
    'downbeatsUnknown': downbeatsUnknown?.key,
    'phrases': phrases.length,
    'phrasesUnknown': phrasesUnknown?.key,
  };
}

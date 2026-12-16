// Synthetic, labelled musical facts for the DP9 Fusion intelligence
// tests. Nothing is decoded: grids are built from their definition.
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';

Duration seconds(double s) => Duration(microseconds: (s * 1e6).round());

/// A steady four-beat grid at [bpm] from [start] to [end] (seconds), with
/// a phrase boundary every [phraseBars] bars from the first downbeat.
TrackRhythmFacts rhythmOf({
  required double bpm,
  double start = 0,
  required double end,
  double tempoConfidence = 0.95,
  double beatConfidence = 0.9,
  double downbeatConfidence = 0.8,
  int phraseBars = 8,
  double phraseConfidence = 0.8,
  bool withPhrases = true,
}) {
  final period = 60 / bpm;
  final beats = <Duration>[];
  final downbeats = <Duration>[];
  final phrases = <RhythmPhraseFact>[];
  var i = 0;
  for (var t = start; t <= end; t = start + ++i * period) {
    beats.add(seconds(t));
    if (i % 4 == 0) {
      downbeats.add(seconds(t));
      final bar = i ~/ 4;
      if (withPhrases && bar > 0 && bar % phraseBars == 0) {
        phrases.add(RhythmPhraseFact(seconds(t), phraseConfidence));
      }
    }
  }
  return TrackRhythmFacts(
    tempoBpm: bpm,
    tempoConfidence: tempoConfidence,
    beats: List.unmodifiable(beats),
    beatConfidence: beatConfidence,
    downbeats: List.unmodifiable(downbeats),
    downbeatConfidence: downbeatConfidence,
    phrases: List.unmodifiable(phrases),
  );
}

/// [facts] with musical facts added.
TrackTransitionFacts withMusic(
  TrackTransitionFacts facts, {
  TrackRhythmFacts? rhythm,
  TrackHarmonyFacts? harmony,
  TrackVocalFacts? vocals,
}) {
  final a = facts.analysis!;
  return TrackTransitionFacts(
    songId: facts.songId,
    duration: facts.duration,
    albumEditionId: facts.albumEditionId,
    albumContinuity: facts.albumContinuity,
    live: facts.live,
    keepSilence: facts.keepSilence,
    audioEdit: facts.audioEdit,
    playbackGainDb: facts.playbackGainDb,
    analysis: TrackAnalysisFacts(
      complete: a.complete,
      silenceTrusted: a.silenceTrusted,
      currentVersion: a.currentVersion,
      identityVerified: a.identityVerified,
      declaredDuration: a.declaredDuration,
      decodedDuration: a.decodedDuration,
      leadingSilence: a.leadingSilence,
      trailingSilence: a.trailingSilence,
      leadingDigital: a.leadingDigital,
      trailingDigital: a.trailingDigital,
      hasReliabilityFlags: a.hasReliabilityFlags,
      integratedLufs: a.integratedLufs,
      truePeakDbtp: a.truePeakDbtp,
      energyDbfs: a.energyDbfs,
      rhythm: rhythm ?? a.rhythm,
      harmony: harmony ?? a.harmony,
      vocals: vocals ?? a.vocals,
    ),
  );
}

/// The chroma of a major (or natural minor) scale on [tonic], with the
/// tonic triad emphasised: a clearly tonal profile.
List<double> scaleChroma(int tonic, {bool minor = false}) {
  final steps = minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11];
  final triad = minor ? [0, 3, 7] : [0, 4, 7];
  return [
    for (var pc = 0; pc < 12; pc++)
      triad.contains((pc - tonic) % 12)
          ? 1.0
          : steps.contains((pc - tonic) % 12)
          ? 0.5
          : 0.05,
  ];
}

TrackHarmonyFacts harmonyOf(
  int tonic, {
  bool minor = false,
  double confidence = 0.9,
}) => TrackHarmonyFacts(
  introChroma: scaleChroma(tonic, minor: minor),
  outroChroma: scaleChroma(tonic, minor: minor),
  confidence: confidence,
);

/// A vocal curve of [total] seconds, sung (0.9) in the given spans.
TrackVocalFacts vocalsOf(
  double total,
  List<(double, double)> sung, {
  double confidence = 0.8,
}) {
  final points = (total * 10).ceil();
  return TrackVocalFacts(
    likelihood: [
      for (var p = 0; p < points; p++)
        sung.any((s) => p / 10 >= s.$1 && p / 10 < s.$2) ? 0.9 : 0.05,
    ],
    confidence: confidence,
  );
}

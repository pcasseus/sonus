import 'package:flutter/foundation.dart';

/// The QA-only build flag for Fusion musical intelligence (DP9):
/// `--dart-define=SONUS_FUSION_INTELLIGENCE=true`. Normal builds leave it
/// false, and Fusion then plans exactly as v1 (F5). Every part is an
/// experimental feature under plan §0.1: off until it passes §9 by
/// listening (F6-7).
const bool fusionIntelligenceActivated = bool.fromEnvironment(
  'SONUS_FUSION_INTELLIGENCE',
);

/// Which F6 musical-intelligence features Fusion may use, and their
/// tunables. The default is everything off: v1 behaviour, unchanged.
///
/// Every feature can only make a v1 plan more conservative or (phrase
/// alignment) move a v1 blend's start later: it never lengthens an
/// overlap, never moves an exit earlier and never drops more content.
/// Every threshold is an engineering judgement on synthetic data,
/// unverified until listening QA.
@immutable
class FusionIntelligence {
  const FusionIntelligence({
    this.phraseAlignment = false,
    this.harmonicGuard = false,
    this.energyGuard = false,
    this.vocalGuard = false,
    this.beatMatching = false,
    this.bassSwap = false,
    this.maximumRateDeviation = 0.02,
    this.glidePerRateDeviation = const Duration(seconds: 200),
    this.minimumGlide = const Duration(seconds: 2),
    this.maximumGlide = const Duration(seconds: 6),
    this.minimumTempoConfidence = 0.8,
    this.minimumBeatConfidence = 0.7,
    this.minimumDownbeatConfidence = 0.6,
    this.minimumPhraseConfidence = 0.5,
    this.maximumTempoDeviation = 0.02,
    this.minimumAlignedOverlap = const Duration(seconds: 4),
    this.incomingDownbeatSearch = const Duration(seconds: 4),
    this.phraseTolerance = const Duration(milliseconds: 70),
    this.maximumMedianOffset = const Duration(milliseconds: 10),
    this.maximumP95Offset = const Duration(milliseconds: 20),
    this.minimumMatchedBeats = 4,
    this.minimumMatchedShare = 0.9,
    this.minimumHarmonyConfidence = 0.6,
    this.harmonicClashMaximumOverlap = const Duration(seconds: 6),
    this.maximumEnergyStepDb = 15,
    this.vocalThreshold = 0.6,
    this.minimumVocalConfidence = 0.6,
    this.maximumVocalOverlap = const Duration(milliseconds: 1500),
  });

  /// Every feature on (QA builds with [fusionIntelligenceActivated]).
  const FusionIntelligence.experimental()
    : this(
        phraseAlignment: true,
        harmonicGuard: true,
        energyGuard: true,
        vocalGuard: true,
        beatMatching: true,
        bassSwap: true,
      );

  /// What this build uses: [FusionIntelligence.experimental] with the QA
  /// flag, otherwise everything off.
  static const FusionIntelligence forBuild = fusionIntelligenceActivated
      ? FusionIntelligence.experimental()
      : FusionIntelligence();

  /// F6-4: start a blend so the incoming song's first downbeat lands on
  /// an outgoing downbeat (a phrase boundary when one fits), when both
  /// songs have confident rhythm at matching tempo. Never earlier than
  /// the v1 blend, never past its exit.
  final bool phraseAlignment;

  /// Harmonic compatibility: a confident key clash caps blends at
  /// [harmonicClashMaximumOverlap].
  final bool harmonicGuard;

  /// Energy continuity: no blend in which, after C, the outgoing song is
  /// heard more than [maximumEnergyStepDb] above the incoming one (a loud
  /// tail burying a quiet intro).
  final bool energyGuard;

  /// F6-6: no blend with more than [maximumVocalOverlap] of both songs
  /// likely singing.
  final bool vocalGuard;

  /// Sonus 1.7 Fusion beat matching: a blend whose outgoing song glides
  /// (varispeed) to the incoming song's tempo, within
  /// [maximumRateDeviation], with the incoming song's first downbeat on an
  /// outgoing downbeat (a phrase boundary when one fits). Unlike
  /// [phraseAlignment] it may choose its own overlap and exit, within every
  /// v1 blend rule and the personality's drop ceiling.
  final bool beatMatching;

  /// Sonus 1.7 Fusion: in a beat-matched blend, the low band moves from the
  /// outgoing song to the incoming one at the incoming downbeat nearest C
  /// (EQ bass swap), so the two kick drums and bass lines never sum.
  final bool bassSwap;

  bool get anyEnabled =>
      phraseAlignment ||
      harmonicGuard ||
      energyGuard ||
      vocalGuard ||
      beatMatching;

  // ---- Beat matching ----------------------------------------------------

  /// Varispeed changes pitch with tempo: ±2 % is about ±34 cents, on a
  /// song that is fading out. Wider differences need time-stretching.
  final double maximumRateDeviation;

  /// The glide to the matched rate, in heard time: this much per unit of
  /// rate deviation (200 s: 4 s for 2 %), within [minimumGlide] and
  /// [maximumGlide], so the pitch moves at most about 9 cents a second.
  final Duration glidePerRateDeviation;
  final Duration minimumGlide;
  final Duration maximumGlide;

  // ---- Phrase alignment (F6-4) ---------------------------------------

  /// The owner's experimental gate (2026-12-14): tempo confidence ≥ 0.8.
  final double minimumTempoConfidence;
  final double minimumBeatConfidence;

  /// F6-3 reports downbeats only at ≥ 0.6.
  final double minimumDownbeatConfidence;
  final double minimumPhraseConfidence;

  /// Plan §6 F6-4: matching tempo within ±2 %.
  final double maximumTempoDeviation;

  /// An aligned blend is never shorter than this.
  final Duration minimumAlignedOverlap;

  /// The incoming song's first downbeat must come this soon after its
  /// entry, or there is nothing to align (a free-time intro).
  final Duration incomingDownbeatSearch;

  /// An outgoing downbeat this close to a phrase boundary is on it.
  final Duration phraseTolerance;

  /// Plan §9 beatMix bar, applied to the two beat grids over the overlap
  /// (a prediction; the bar itself is on the rendered mix).
  final Duration maximumMedianOffset;
  final Duration maximumP95Offset;

  /// At least this many incoming beats must meet an outgoing beat, and
  /// this share of those where both grids have beats.
  final int minimumMatchedBeats;
  final double minimumMatchedShare;

  // ---- Harmony ---------------------------------------------------------

  final double minimumHarmonyConfidence;
  final Duration harmonicClashMaximumOverlap;

  // ---- Energy ------------------------------------------------------------

  final double maximumEnergyStepDb;

  // ---- Vocals (F6-6) -----------------------------------------------------

  /// Plan §9: vocal likelihood above 0.6 on both decks …
  final double vocalThreshold;
  final double minimumVocalConfidence;

  /// … for at most 1.5 s (Balanced; applied to every personality).
  final Duration maximumVocalOverlap;
}

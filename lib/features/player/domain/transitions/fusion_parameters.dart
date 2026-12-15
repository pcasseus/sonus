import 'package:flutter/foundation.dart';

import 'transition_plan.dart';

/// The listener's Fusion settings.
@immutable
class FusionSettings {
  const FusionSettings({
    this.personality = FusionPersonality.balanced,
    this.skipSilence = false,
  });

  final FusionPersonality personality;

  /// The S-A6 "Skip silence" switch. Fusion itself may leave out trusted
  /// silence at a transition under S-A6's rules whatever this says (§20);
  /// the switch still governs Repeat One, which is never a transition.
  final bool skipSilence;
}

/// Every tunable of Fusion v1, explicit so tests can pin it. Changing a
/// value changes plans: bump [TransitionPlan.planVersion] with it.
///
/// The thresholds are engineering judgements on the F0-2 energy curve, not
/// measured musical preferences: they are unverified until listening QA
/// (plan §9, F5-4).
@immutable
class FusionParameters {
  const FusionParameters({
    this.minimumTrackLength = const Duration(seconds: 30),
    this.blendLengths = const [
      Duration(seconds: 6),
      Duration(seconds: 8),
      Duration(seconds: 10),
      Duration(seconds: 12),
    ],
    this.tailDropDb = 10,
    this.hardEndingTail = const Duration(seconds: 1),
    this.audibleDb = 30,
    this.lastSoundDb = 45,
    this.tailUnderOverlapDb = 6,
    this.pauseQuietDb = 40,
    this.pauseMinimumRun = const Duration(milliseconds: 1500),
    this.hiddenTrackMinimumGap = const Duration(seconds: 10),
    this.maximumLoudnessGapLu = 6,
    this.maximumMixDipDb = 9,
    this.audibleBeforeCrossover = 0.5,
    this.peakCeilingDbtp = -1,
    this.peakToleranceDb = 0.5,
    this.minimumBlendScore = -6,
    this.loudnessPenaltyPerLu = 0.5,
    this.dropPenaltyPerSecond = 1,
  });

  /// D3 R-13: no overlap for a recording shorter than this.
  final Duration minimumTrackLength;

  /// The blend overlaps tried, each within the personality's maximum.
  final List<Duration> blendLengths;

  /// The closing section quieter than body − this is the outgoing tail.
  final double tailDropDb;

  /// A tail shorter than this is a hard ending, which is preserved.
  final Duration hardEndingTail;

  /// Audio quieter than body − this is treated as inaudible under an
  /// incoming song: the only content Fusion may drop.
  final double audibleDb;

  /// Without trusted silence, the last point above body − this is taken
  /// as the last sound.
  final double lastSoundDb;

  /// A blend must overlap the outgoing tail: its level before C at most
  /// body − this.
  final double tailUnderOverlapDb;

  /// A run quieter than body − [pauseQuietDb] for [pauseMinimumRun],
  /// followed by sound, is an intentional pause; overlaps avoid it.
  final double pauseQuietDb;
  final Duration pauseMinimumRun;

  /// Such a run of at least this in the second half of the outgoing song
  /// marks a hidden track: its ending is never overlapped.
  final Duration hiddenTrackMinimumGap;

  /// Blends need the two songs' heard loudness within this.
  final double maximumLoudnessGapLu;

  /// Energy continuity: the heard mix may not dip more than this below
  /// the quieter of its two ends (the outgoing level as the overlap
  /// starts, the incoming level as it ends).
  final double maximumMixDipDb;

  /// The outgoing song must still be audible this fraction of the way
  /// from the overlap start to C, so the incoming never fades in over
  /// near-silence; this decides how early a blend exits.
  final double audibleBeforeCrossover;

  /// The predicted overlap peak may not exceed the larger of this and the
  /// louder song's own heard true peak, plus [peakToleranceDb] (the true
  /// peak limiter is the backstop; §20).
  final double peakCeilingDbtp;
  final double peakToleranceDb;

  /// Blends scoring below this are not chosen.
  final double minimumBlendScore;
  final double loudnessPenaltyPerLu;
  final double dropPenaltyPerSecond;

  /// The personality's maximum overlap (feasibility §6).
  Duration maximumOverlap(FusionPersonality personality) =>
      switch (personality) {
        FusionPersonality.subtle => const Duration(seconds: 4),
        FusionPersonality.balanced => const Duration(seconds: 8),
        FusionPersonality.bold => const Duration(seconds: 12),
      };

  /// The personality's short fade (feasibility §6: 1.5–4 s).
  Duration fadeLength(FusionPersonality personality) => switch (personality) {
    FusionPersonality.subtle => const Duration(seconds: 2),
    FusionPersonality.balanced => const Duration(seconds: 3),
    FusionPersonality.bold => const Duration(seconds: 4),
  };

  /// How much a longer blend is preferred, per second of overlap.
  double lengthPreferencePerSecond(FusionPersonality personality) =>
      switch (personality) {
        FusionPersonality.subtle => 0,
        FusionPersonality.balanced => 0.25,
        FusionPersonality.bold => 0.5,
      };
}

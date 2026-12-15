import 'energy_profile.dart';
import 'fusion_parameters.dart';
import 'silence_window_policy.dart';
import 'transition_facts.dart';

/// How far Fusion may rely on one recording's analysis (feasibility §9:
/// every score carries the confidence of the analysis it used).
enum AnalysisConfidence {
  /// No usable analysis: only gapless or cut.
  none,

  /// An energy curve, but not trusted silence (partial analysis, such as
  /// the incomplete FLAC tail, or a session-only result): at most a fade.
  measured,

  /// S-A6-eligible analysis with energy, loudness and true peak: blends
  /// are possible.
  trusted,
}

AnalysisConfidence confidenceOf(
  TrackTransitionFacts track,
  SilenceWindowPolicy policy,
) {
  final analysis = track.analysis;
  final energy = analysis?.energyDbfs;
  if (analysis == null || energy == null || energy.isEmpty) {
    return AnalysisConfidence.none;
  }
  final levelsKnown =
      analysis.integratedLufs != null && analysis.truePeakDbtp != null;
  return policy.ineligibilityOf(track) == null && levelsKnown
      ? AnalysisConfidence.trusted
      : AnalysisConfidence.measured;
}

/// What Fusion knows about how the outgoing song ends.
class FusionOutgoingSide {
  FusionOutgoingSide._({
    required this.track,
    required this.confidence,
    required this.profile,
    required this.windowEnd,
    required this.lastSound,
    required this.hardEnding,
    required this.hiddenTrack,
    required this.audibleUntil,
  });

  factory FusionOutgoingSide.of(
    TrackTransitionFacts track, {
    required Duration windowEnd,
    required SilenceWindowPolicy policy,
    required FusionParameters parameters,
  }) {
    final confidence = confidenceOf(track, policy);
    final profile = confidence == AnalysisConfidence.none
        ? null
        : EnergyProfile(track.analysis!.energyDbfs!);
    final lastSound = _lastSound(
      track,
      confidence,
      profile,
      windowEnd,
      parameters,
    );
    final body = profile?.bodyDbfs ?? EnergyProfile.floorDbfs;
    return FusionOutgoingSide._(
      track: track,
      confidence: confidence,
      profile: profile,
      windowEnd: windowEnd,
      lastSound: lastSound,
      // An ending that cannot be seen is preserved like a hard one.
      hardEnding:
          profile == null ||
          lastSound -
                  profile.quietRunStartBefore(
                    lastSound,
                    body - parameters.tailDropDb,
                  ) <
              parameters.hardEndingTail,
      hiddenTrack:
          profile != null &&
          profile.hasPauseWithin(
            lastSound ~/ 2,
            lastSound,
            quietDbfs: body - parameters.pauseQuietDb,
            soundDbfs: body - parameters.audibleDb,
            minRun: parameters.hiddenTrackMinimumGap,
          ),
      audibleUntil: profile?.lastTimeAtOrAbove(
        body - parameters.audibleDb,
        before: lastSound,
      ),
    );
  }

  final TrackTransitionFacts track;
  final AnalysisConfidence confidence;
  final EnergyProfile? profile;

  /// Where the outgoing window ends (S-A6 or the file's end).
  final Duration windowEnd;

  /// Where the last sound ends, within the window.
  final Duration lastSound;

  /// The song stops at full level: its ending is preserved (no overlap).
  final bool hardEnding;

  /// A long internal pause followed by sound in the second half.
  final bool hiddenTrack;

  /// The end of the last audible point (body − audibleDb), if any.
  final Duration? audibleUntil;

  double get bodyDbfs => profile?.bodyDbfs ?? EnergyProfile.floorDbfs;

  static Duration _lastSound(
    TrackTransitionFacts track,
    AnalysisConfidence confidence,
    EnergyProfile? profile,
    Duration windowEnd,
    FusionParameters parameters,
  ) {
    Duration? sound;
    if (confidence == AnalysisConfidence.trusted) {
      sound = track.analysis!.lastSound;
    } else if (profile != null) {
      sound =
          profile.lastTimeAtOrAbove(
            profile.bodyDbfs - parameters.lastSoundDb,
          ) ??
          profile.end;
    }
    if (sound == null || sound > windowEnd) return windowEnd;
    return sound;
  }
}

/// What Fusion knows about how the incoming song starts.
class FusionIncomingSide {
  FusionIncomingSide.of(
    this.track, {
    required this.entry,
    required SilenceWindowPolicy policy,
  }) : confidence = confidenceOf(track, policy),
       profile = track.analysis?.energyDbfs?.isNotEmpty == true
           ? EnergyProfile(track.analysis!.energyDbfs!)
           : null;

  final TrackTransitionFacts track;
  final AnalysisConfidence confidence;
  final EnergyProfile? profile;

  /// Incoming-file time where it starts.
  final Duration entry;
}

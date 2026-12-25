import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'beat_match.dart';
import 'fusion_intelligence.dart';
import 'fusion_parameters.dart';
import 'fusion_sides.dart';
import 'harmonic_compatibility.dart';
import 'phrase_alignment.dart';
import 'silence_window_policy.dart';
import 'transition_curves.dart';
import 'transition_edges.dart';
import 'transition_facts.dart';
import 'transition_plan.dart';
import 'transition_protection.dart';
import 'vocal_activity.dart';

/// Why a Fusion candidate was not acceptable.
enum FusionRejection {
  /// D3 R-13: a recording shorter than 30 s.
  tooShort,

  /// Not enough analysis confidence for this kind.
  lowConfidence,

  /// A live recording or an Audio Edit: conservative bounds only.
  conservativeBounds,

  /// The outgoing song stops at full level (or its ending is unseen).
  hardEnding,

  /// A hidden track follows a long pause near the end.
  hiddenTrack,

  /// An intentional pause inside the overlap.
  pauseInOverlap,

  /// The overlap would cover the outgoing song's body, not its tail.
  overlapsBody,

  /// The outgoing song is inaudible at C.
  outgoingInaudible,

  /// Heard loudness too far apart for a blend.
  loudnessMismatch,

  /// The heard mix would dip (a gap in energy) during the overlap.
  levelMismatch,

  /// The predicted overlap peak is too high.
  peakTooHigh,

  /// More content would be dropped than the personality's ceiling.
  dropExceedsCeiling,

  /// DP9 harmonic guard: a confident key clash, and the blend is longer
  /// than the clash maximum.
  harmonicClash,

  /// DP9 energy guard: the two songs differ too much while they overlap.
  energyStep,

  /// DP9 vocal guard (F6-6): both songs likely sing for too long at once.
  vocalClash,

  /// DP9: once a guard rejected v1's blend, an alternative that overlaps
  /// longer or drops more than v1's choice is not taken.
  notSaferThanV1,

  /// Beat matching: the outgoing song would be inaudible for most of the
  /// way to C (what v1's exit rule keeps a blend from).
  outgoingFadesTooEarly,
}

/// One concrete transition Fusion considered, with its verdict.
@immutable
class FusionCandidate {
  const FusionCandidate(this.plan, {this.rejection, this.score = 0});

  final TransitionPlan plan;
  final FusionRejection? rejection;

  /// Higher is better; meaningful between blends only.
  final double score;

  bool get accepted => rejection == null;

  @override
  String toString() =>
      'FusionCandidate($plan, ${rejection?.name ?? 'ok'}, '
      '${score.toStringAsFixed(2)})';
}

/// Why the chosen plan was chosen (diagnostics and tests).
enum FusionChoice {
  /// Repeat One: never a self-transition.
  sameEntry,

  /// A protected album pair: gapless, no trimming.
  protectedPair,

  /// The best acceptable blend.
  blend,

  /// The best acceptable blend, started later so the bars line up (F6-4,
  /// experimental; DP9).
  alignedBlend,

  /// Sonus 1.7: a blend with the outgoing song's tempo matched to the
  /// incoming one's and their downbeats aligned (experimental).
  beatMatchedBlend,

  /// No acceptable blend; the short fade was acceptable.
  fade,

  /// Nothing better was acceptable: gapless, or a cut after silence.
  conservative,
}

@immutable
class FusionDecision {
  const FusionDecision({
    required this.plan,
    required this.choice,
    this.protection = PairProtection.none,
    this.outgoingConfidence = AnalysisConfidence.none,
    this.incomingConfidence = AnalysisConfidence.none,
    this.candidates = const [],
    this.alignment,
    this.harmony,
    this.beatMatch,
  });

  final TransitionPlan plan;
  final FusionChoice choice;
  final PairProtection protection;
  final AnalysisConfidence outgoingConfidence;
  final AnalysisConfidence incomingConfidence;

  /// Every candidate evaluated, in generation order (empty when the pair
  /// was decided before candidates: Repeat One, protected pairs).
  final List<FusionCandidate> candidates;

  /// F6-4 diagnostics: null unless phrase alignment was tried (enabled,
  /// and v1 chose a blend).
  final AlignmentResult? alignment;

  /// DP9 diagnostics: null unless the harmonic guard is enabled.
  final HarmonicAssessment? harmony;

  /// Beat matching diagnostics: null unless it was tried.
  final BeatMatchResult? beatMatch;
}

/// App Update 1.7 Audio Lab, F5-1/F5-2: Fusion planner v1.
///
/// Analyze → generate candidates → evaluate → select (feasibility §9.1).
/// Kinds: gapless, cut, fade, blend (no beatMix; F6 rhythm is not used).
/// Pure and deterministic: the same facts and settings always give the
/// same plan. A failed guard or low confidence only ever moves towards
/// fade, cut or gapless.
///
/// DP9 musical intelligence ([FusionIntelligence], all off by default and
/// then exactly v1): harmonic, energy and vocal guards that only reject
/// blends, and F6-4 phrase alignment that only starts an accepted v1
/// blend later (same exit, same drop) when both songs' rhythm is
/// confident at matching tempo and every guard still passes.
///
/// Silence: Fusion leaves out trusted leading and trailing silence under
/// S-A6's eligibility and protections, even when the listener's "Skip
/// silence" switch is off, and never silence S-A6 would keep (§20).
///
/// Content: Subtle drops none; Balanced and Bold at most
/// [fusionDropCeiling], and only audio quieter than body − audibleDb at
/// the very end of a fade-out tail: as little as the blend needs.
class FusionPlanner {
  const FusionPlanner({
    this.policy = const SilenceWindowPolicy(),
    this.parameters = const FusionParameters(),
    this.intelligence = const FusionIntelligence(),
  });

  final SilenceWindowPolicy policy;
  final FusionParameters parameters;
  final FusionIntelligence intelligence;

  static const TransitionOrigin _origin = TransitionOrigin.fusion;

  TransitionPlan plan(TransitionPairFacts pair, FusionSettings settings) =>
      decide(pair, settings).plan;

  FusionDecision decide(TransitionPairFacts pair, FusionSettings settings) {
    if (pair.sameEntry) {
      final edges = _edges(pair, skipSilence: settings.skipSilence);
      return FusionDecision(
        plan: edges.noOverlap(_origin),
        choice: FusionChoice.sameEntry,
      );
    }
    final protection = PairProtectionClassifier.classify(
      pair,
      unknownIsProtected: true,
    );
    if (protection != PairProtection.none) {
      return FusionDecision(
        plan: _edges(pair, skipSilence: false).noOverlap(_origin),
        choice: FusionChoice.protectedPair,
        protection: protection,
      );
    }
    return _FusionEvaluation(
      pair: pair,
      settings: settings,
      edges: _edges(pair, skipSilence: true),
      policy: policy,
      parameters: parameters,
      intelligence: intelligence,
    ).decide();
  }

  TransitionEdges _edges(
    TransitionPairFacts pair, {
    required bool skipSilence,
  }) => TransitionEdges(
    current: pair.current,
    outgoingWindow: policy.windowFor(pair.current, skipSilence: skipSilence),
    next: pair.next,
    incomingWindow: policy.windowFor(pair.next, skipSilence: skipSilence),
  );
}

/// One pair's candidates and their evaluation.
class _FusionEvaluation {
  _FusionEvaluation({
    required this.pair,
    required this.settings,
    required this.edges,
    required this.policy,
    required this.parameters,
    required this.intelligence,
  }) : outgoing = FusionOutgoingSide.of(
         pair.current,
         windowEnd: edges.outgoingEnd,
         policy: policy,
         parameters: parameters,
       ),
       incoming = FusionIncomingSide.of(
         pair.next,
         entry: edges.incomingStart,
         policy: policy,
       );

  final TransitionPairFacts pair;
  final FusionSettings settings;
  final TransitionEdges edges;
  final SilenceWindowPolicy policy;
  final FusionParameters parameters;
  final FusionIntelligence intelligence;
  final FusionOutgoingSide outgoing;
  final FusionIncomingSide incoming;

  FusionPersonality get _personality => settings.personality;

  FusionDecision decide() {
    final conservative = FusionCandidate(
      edges.noOverlap(FusionPlanner._origin),
    );
    final fade = _fadeCandidate();
    var blends = [
      for (final length in parameters.blendLengths)
        if (length <= parameters.maximumOverlap(_personality))
          _blendCandidate(length),
    ];
    var (plan, choice) = _select(conservative, fade, blends);
    final v1 = plan;
    if (choice == FusionChoice.blend && _guardsEnabled) {
      // DP9 guards act only on v1's choice and its alternatives that are
      // no longer and drop no more: they can only make a plan safer.
      blends = [for (final blend in blends) _guarded(blend, v1)];
      (plan, choice) = _select(conservative, fade, blends);
    }
    final candidates = [conservative, fade, ...blends];
    AlignmentResult? alignment;
    if (choice == FusionChoice.blend && intelligence.phraseAlignment) {
      alignment = _align(plan);
      final aligned = alignment.alignment;
      if (aligned != null) {
        final candidate = _alignedCandidate(plan, aligned);
        candidates.add(candidate);
        if (candidate.accepted) {
          plan = candidate.plan;
          choice = FusionChoice.alignedBlend;
        }
      }
    }
    BeatMatchResult? beatMatch;
    if (intelligence.beatMatching &&
        (choice == FusionChoice.blend ||
            choice == FusionChoice.alignedBlend ||
            choice == FusionChoice.fade)) {
      beatMatch = _beatMatch();
      final matched = [for (final m in beatMatch.matches) _beatMatched(m)];
      candidates.addAll(matched);
      final accepted = [
        for (final c in matched)
          if (c.accepted) c,
      ];
      if (accepted.isNotEmpty) {
        // The matcher's order is the preference (phrase, exit, offsets).
        plan = accepted.first.plan;
        choice = FusionChoice.beatMatchedBlend;
      }
    }
    return FusionDecision(
      plan: plan,
      choice: choice,
      outgoingConfidence: outgoing.confidence,
      incomingConfidence: incoming.confidence,
      candidates: List.unmodifiable(candidates),
      alignment: alignment,
      harmony: intelligence.harmonicGuard ? _harmony : null,
      beatMatch: beatMatch,
    );
  }

  // ---- Beat matching (experimental) -------------------------------------

  BeatMatchResult _beatMatch() {
    final ceiling = _dropCeiling;
    final lastSound = outgoing.lastSound;
    // With no ceiling the exit is the window end (nothing skipped).
    final earliestExit = ceiling == Duration.zero
        ? edges.outgoingEnd
        : (lastSound - ceiling > edges.outgoingWindow.start
              ? lastSound - ceiling
              : edges.outgoingWindow.start);
    return BeatMatcher(intelligence).match(
      outgoing: pair.current.analysis?.rhythm,
      incoming: pair.next.analysis?.rhythm,
      bounds: BeatMatchBounds(
        earliestGlideStart: edges.outgoingWindow.start,
        earliestExit: earliestExit,
        latestExit: edges.outgoingEnd,
        entry: edges.incomingStart,
        minimumOverlap: parameters.blendLengths.reduce((a, b) => a < b ? a : b),
        maximumOverlap: _overlapCap,
      ),
    );
  }

  /// [m] as a plan, checked by every blend rule and DP9 guard.
  FusionCandidate _beatMatched(BeatMatch m) {
    final rate = (m.rate - 1).abs() < nativeRateTolerance ? 1.0 : m.rate;
    final plan = TransitionPlan(
      kind: TransitionKind.blend,
      origin: FusionPlanner._origin,
      outgoingFadeStart: m.fadeStart,
      outgoingExit: m.exit,
      incomingEntry: edges.incomingStart,
      crossoverOffset: TransitionCurves.crossoverOffset(m.overlap),
      droppedContent: _droppedBy(m.exit),
      trimmedTrailing: _silenceNotPlayed(m.exit),
      trimmedLeading: edges.trimmedLeading,
      planVersion: 2,
      outgoingRate: rate,
      rateGlide: rate == 1 ? Duration.zero : m.glide,
      bassSwapOffset: intelligence.bassSwap ? m.swapOffset : null,
    );
    final rejection =
        _blendRejection(plan, plan.overlap, plan.outgoingExit) ??
        _intelligenceRejection(plan) ??
        (_audibleTowardsCrossover(plan)
            ? null
            : FusionRejection.outgoingFadesTooEarly);
    return FusionCandidate(
      plan,
      rejection: rejection,
      score: rejection == null ? _blendScore(plan) : double.negativeInfinity,
    );
  }

  /// v1's exit rule ([_blendExit]) for a placement it did not choose: the
  /// outgoing song stays audible for [FusionParameters.audibleBeforeCrossover]
  /// of the way to C.
  bool _audibleTowardsCrossover(TransitionPlan plan) {
    final audible = outgoing.audibleUntil;
    if (audible == null) return false;
    final lead = plan.crossoverOffset * parameters.audibleBeforeCrossover;
    return audible >= plan.outgoingAt(lead);
  }

  bool get _guardsEnabled =>
      intelligence.harmonicGuard ||
      intelligence.energyGuard ||
      intelligence.vocalGuard;

  /// [blend] after the DP9 guards: rejected when a guard rejects it, or
  /// when it would overlap longer or drop more than v1's choice [v1].
  FusionCandidate _guarded(FusionCandidate blend, TransitionPlan v1) {
    if (!blend.accepted) return blend;
    final rejection =
        _intelligenceRejection(blend.plan) ??
        (blend.plan.overlap > v1.overlap ||
                blend.plan.droppedContent > v1.droppedContent
            ? FusionRejection.notSaferThanV1
            : null);
    return rejection == null
        ? blend
        : FusionCandidate(
            blend.plan,
            rejection: rejection,
            score: double.negativeInfinity,
          );
  }

  // ---- F6-4 phrase alignment (experimental) -----------------------------

  AlignmentResult _align(TransitionPlan blend) =>
      PhraseAligner(intelligence).align(
        outgoing: pair.current.analysis?.rhythm,
        incoming: pair.next.analysis?.rhythm,
        earliestFadeStart: blend.outgoingFadeStart,
        exit: blend.outgoingExit,
        entry: blend.incomingEntry,
      );

  /// [blend] started at the aligned point: the same exit, entry and drop,
  /// a shorter (never longer) overlap, re-checked by every blend guard.
  FusionCandidate _alignedCandidate(
    TransitionPlan blend,
    PhraseAlignment alignment,
  ) {
    final overlap = blend.outgoingExit - alignment.fadeStart;
    final plan = TransitionPlan(
      kind: TransitionKind.blend,
      origin: FusionPlanner._origin,
      outgoingFadeStart: alignment.fadeStart,
      outgoingExit: blend.outgoingExit,
      incomingEntry: blend.incomingEntry,
      crossoverOffset: TransitionCurves.crossoverOffset(overlap),
      droppedContent: blend.droppedContent,
      trimmedTrailing: blend.trimmedTrailing,
      trimmedLeading: blend.trimmedLeading,
    );
    final rejection =
        _blendRejection(plan, overlap, plan.outgoingExit) ??
        _intelligenceRejection(plan);
    return FusionCandidate(
      plan,
      rejection: rejection,
      score: rejection == null ? _blendScore(plan) : double.negativeInfinity,
    );
  }

  (TransitionPlan, FusionChoice) _select(
    FusionCandidate conservative,
    FusionCandidate fade,
    List<FusionCandidate> blends,
  ) {
    final accepted = [
      for (final blend in blends)
        if (blend.accepted && blend.score >= parameters.minimumBlendScore)
          blend,
    ]..sort(_byPreference);
    if (accepted.isNotEmpty) return (accepted.first.plan, FusionChoice.blend);
    if (fade.accepted) return (fade.plan, FusionChoice.fade);
    return (conservative.plan, FusionChoice.conservative);
  }

  /// Best score first; ties go to the shorter overlap, then the smaller
  /// drop, so the choice is deterministic.
  static int _byPreference(FusionCandidate a, FusionCandidate b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byOverlap = a.plan.overlap.compareTo(b.plan.overlap);
    if (byOverlap != 0) return byOverlap;
    return a.plan.droppedContent.compareTo(b.plan.droppedContent);
  }

  // ---- Candidates -------------------------------------------------------

  FusionCandidate _fadeCandidate() {
    var length = parameters.fadeLength(_personality);
    if (_conservativeBounds) {
      length = _shorter(
        length,
        parameters.fadeLength(FusionPersonality.subtle),
      );
    }
    length = _shorter(length, _overlapCap);
    final plan = edges.overlapping(
      kind: TransitionKind.fade,
      origin: FusionPlanner._origin,
      overlap: length,
    );
    return FusionCandidate(plan, rejection: _fadeRejection(plan));
  }

  FusionCandidate _blendCandidate(Duration length) {
    final crossover = TransitionCurves.crossoverOffset(length);
    final exit = _blendExit(length, crossover);
    final plan = edges.overlapping(
      kind: TransitionKind.blend,
      origin: FusionPlanner._origin,
      overlap: length,
      exit: exit,
      droppedContent: _droppedBy(exit),
      trimmedTrailing: _silenceNotPlayed(exit),
    );
    final rejection = _blendRejection(plan, length, exit);
    return FusionCandidate(
      plan,
      rejection: rejection,
      score: rejection == null ? _blendScore(plan) : double.negativeInfinity,
    );
  }

  /// The latest exit that keeps the outgoing song audible part of the way
  /// to C ([FusionParameters.audibleBeforeCrossover]): the window end when
  /// that already does, else earlier, into the inaudible tail.
  Duration _blendExit(Duration length, Duration crossover) {
    final audible = outgoing.audibleUntil;
    if (audible == null) return edges.outgoingEnd;
    final lead = crossover * parameters.audibleBeforeCrossover;
    final latest = audible + length - lead;
    if (latest >= edges.outgoingEnd) return edges.outgoingEnd;
    // Never fade from before the window starts (such a plan is rejected
    // by the ceiling anyway; this keeps every candidate well-formed).
    final earliest = edges.outgoingWindow.start + length;
    return latest < earliest ? earliest : latest;
  }

  Duration _droppedBy(Duration exit) {
    final dropped = outgoing.lastSound - exit;
    return dropped.isNegative ? Duration.zero : dropped;
  }

  /// Trusted silence left unplayed when the exit comes before the window
  /// end: everything after the later of the exit and the last sound.
  Duration _silenceNotPlayed(Duration exit) {
    if (exit >= edges.outgoingEnd) return edges.trimmedTrailing;
    final from = exit > outgoing.lastSound ? exit : outgoing.lastSound;
    return pair.current.duration - from;
  }

  // ---- Guards -----------------------------------------------------------

  FusionRejection? _fadeRejection(TransitionPlan plan) {
    if (_tooShort) return FusionRejection.tooShort;
    if (outgoing.confidence == AnalysisConfidence.none) {
      return FusionRejection.lowConfidence;
    }
    if (outgoing.hiddenTrack) return FusionRejection.hiddenTrack;
    if (outgoing.hardEnding) return FusionRejection.hardEnding;
    if (_outgoingPause(plan)) return FusionRejection.pauseInOverlap;
    if (_levelsKnown && !_peakAcceptable(plan)) {
      return FusionRejection.peakTooHigh;
    }
    return null;
  }

  FusionRejection? _blendRejection(
    TransitionPlan plan,
    Duration length,
    Duration exit,
  ) {
    if (_tooShort || length > _overlapCap) return FusionRejection.tooShort;
    if (outgoing.confidence != AnalysisConfidence.trusted ||
        incoming.confidence != AnalysisConfidence.trusted) {
      return FusionRejection.lowConfidence;
    }
    if (_conservativeBounds) return FusionRejection.conservativeBounds;
    if (outgoing.hiddenTrack) return FusionRejection.hiddenTrack;
    if (outgoing.hardEnding) return FusionRejection.hardEnding;
    if (outgoing.audibleUntil == null) return FusionRejection.outgoingInaudible;
    if (!_dropAcceptable(plan, exit)) {
      return FusionRejection.dropExceedsCeiling;
    }
    if (_outgoingPause(plan) || _incomingPause(plan)) {
      return FusionRejection.pauseInOverlap;
    }
    if (!_overlapsTail(plan)) return FusionRejection.overlapsBody;
    if (_loudnessGap > parameters.maximumLoudnessGapLu) {
      return FusionRejection.loudnessMismatch;
    }
    if (_mixDipDb(plan) > parameters.maximumMixDipDb) {
      return FusionRejection.levelMismatch;
    }
    if (!_peakAcceptable(plan)) return FusionRejection.peakTooHigh;
    return null;
  }

  // ---- DP9 guards (experimental; each can only reject a blend) ----------

  late final HarmonicAssessment _harmony = const HarmonicCompatibility().assess(
    pair.current.analysis?.harmony,
    pair.next.analysis?.harmony,
  );

  FusionRejection? _intelligenceRejection(TransitionPlan plan) {
    if (intelligence.harmonicGuard &&
        _harmony.verdict == HarmonicVerdict.clash &&
        _harmony.confidence >= intelligence.minimumHarmonyConfidence &&
        plan.overlap > intelligence.harmonicClashMaximumOverlap) {
      return FusionRejection.harmonicClash;
    }
    if (intelligence.energyGuard &&
        _energyStepDb(plan) > intelligence.maximumEnergyStepDb) {
      return FusionRejection.energyStep;
    }
    if (intelligence.vocalGuard && _vocalsClash(plan)) {
      return FusionRejection.vocalClash;
    }
    return null;
  }

  /// How far the outgoing song, heard through its gain and curve, stands
  /// above the incoming song after C (when the incoming song is current
  /// and credited), sampled every 100 ms: a loud outgoing passage that
  /// would bury a quiet intro. A loud intro over a quiet tail is not
  /// counted: the same step is heard with a fade or gapless.
  double _energyStepDb(TransitionPlan plan) {
    final outProfile = outgoing.profile!;
    final inProfile = incoming.profile!;
    final outGain = pair.current.playbackGainDb;
    final inGain = pair.next.playbackGainDb;
    final total = plan.overlap.inMilliseconds;
    var worst = double.negativeInfinity;
    for (var ms = plan.crossoverOffset.inMilliseconds; ms <= total; ms += 100) {
      final t = total == 0 ? 1.0 : ms / total;
      final step = Duration(milliseconds: ms);
      final heardOut = _db(
        _power(
          outProfile.levelAt(plan.outgoingAt(step)) + outGain,
          TransitionCurves.fadeOutGain(plan.outCurve, t),
        ),
      );
      final heardIn = _db(
        _power(
          inProfile.levelAt(plan.incomingEntry + step) + inGain,
          TransitionCurves.fadeInGain(plan.inCurve, t),
        ),
      );
      worst = math.max(worst, heardOut - heardIn);
    }
    return worst;
  }

  bool _vocalsClash(TransitionPlan plan) {
    final out = pair.current.analysis?.vocals;
    final into = pair.next.analysis?.vocals;
    if (out == null ||
        into == null ||
        out.confidence < intelligence.minimumVocalConfidence ||
        into.confidence < intelligence.minimumVocalConfidence) {
      return false;
    }
    return vocalOverlap(
          outgoing: out,
          incoming: into,
          outgoingStart: plan.outgoingFadeStart,
          incomingStart: plan.incomingEntry,
          overlap: plan.overlap,
          threshold: intelligence.vocalThreshold,
        ) >
        intelligence.maximumVocalOverlap;
  }

  /// D3 R-13 on what is actually played.
  bool get _tooShort {
    final minimum = parameters.minimumTrackLength;
    return pair.current.duration < minimum ||
        pair.next.duration < minimum ||
        edges.outgoingPlayable < minimum ||
        edges.incomingPlayable < minimum;
  }

  /// At most a third of either played length, and the personality's
  /// maximum.
  Duration get _overlapCap {
    final shorter = _shorter(edges.outgoingPlayable, edges.incomingPlayable);
    return _shorter(
      Duration(milliseconds: shorter.inMilliseconds ~/ 3),
      parameters.maximumOverlap(_personality),
    );
  }

  /// Live recordings and Audio Edits get conservative bounds (feasibility
  /// §6): a short fade at most, and no content drop.
  bool get _conservativeBounds =>
      pair.current.live ||
      pair.next.live ||
      pair.current.audioEdit != null ||
      pair.next.audioEdit != null;

  /// The content ceiling for this outgoing song: zero unless its silence
  /// is S-A6-trimmable (eligible, unprotected), its ending is not a hidden
  /// track and its trailing silence is not so long that S-A6 keeps it.
  Duration get _dropCeiling {
    final analysis = pair.current.analysis;
    if (analysis == null ||
        !policy.mayTrim(pair.current) ||
        outgoing.hiddenTrack ||
        analysis.trailingSilence! > policy.parameters.maximumTrailing) {
      return Duration.zero;
    }
    return fusionDropCeiling(_personality, pair.current.duration);
  }

  /// Leaving before the window end is allowed only within the ceiling;
  /// with a zero ceiling, not at all (that would skip kept silence).
  bool _dropAcceptable(TransitionPlan plan, Duration exit) {
    if (exit >= edges.outgoingEnd) return true;
    final ceiling = _dropCeiling;
    if (ceiling == Duration.zero) return false;
    return plan.droppedContent <= ceiling;
  }

  bool _outgoingPause(TransitionPlan plan) {
    final profile = outgoing.profile;
    if (profile == null) return false;
    return profile.hasPauseWithin(
      plan.outgoingFadeStart,
      outgoing.lastSound,
      quietDbfs: outgoing.bodyDbfs - parameters.pauseQuietDb,
      soundDbfs: outgoing.bodyDbfs - parameters.audibleDb,
      minRun: parameters.pauseMinimumRun,
    );
  }

  bool _incomingPause(TransitionPlan plan) {
    final profile = incoming.profile;
    if (profile == null) return false;
    final from = incoming.track.analysis?.firstSound ?? plan.incomingEntry;
    return profile.hasPauseWithin(
      from,
      plan.incomingEntry + plan.overlap,
      quietDbfs: profile.bodyDbfs - parameters.pauseQuietDb,
      soundDbfs: profile.bodyDbfs - parameters.audibleDb,
      minRun: parameters.pauseMinimumRun,
    );
  }

  /// Before C the overlap covers the outgoing tail, not its body.
  bool _overlapsTail(TransitionPlan plan) {
    final profile = outgoing.profile!;
    final level = profile.meanDb(
      plan.outgoingFadeStart,
      plan.crossoverInOutgoing,
    );
    return level <= outgoing.bodyDbfs - parameters.tailUnderOverlapDb;
  }

  // ---- Levels -----------------------------------------------------------

  bool get _levelsKnown =>
      outgoing.profile != null &&
      incoming.profile != null &&
      pair.current.analysis?.truePeakDbtp != null &&
      pair.next.analysis?.truePeakDbtp != null;

  double get _loudnessGap {
    final out = pair.current.analysis!.integratedLufs!;
    final into = pair.next.analysis!.integratedLufs!;
    return ((out + pair.current.playbackGainDb) -
            (into + pair.next.playbackGainDb))
        .abs();
  }

  /// Energy continuity: how far the heard mix (power sum of both decks
  /// with their gains) falls below the quieter of its two ends.
  double _mixDipDb(TransitionPlan plan) {
    final outProfile = outgoing.profile!;
    final inProfile = incoming.profile!;
    final outGain = pair.current.playbackGainDb;
    final inGain = pair.next.playbackGainDb;
    final total = plan.overlap.inMilliseconds;
    final startLevel = outProfile.levelAt(plan.outgoingFadeStart) + outGain;
    final endLevel =
        inProfile.levelAt(plan.incomingEntry + plan.overlap) + inGain;
    final floor = math.min(startLevel, endLevel);
    var lowest = double.infinity;
    for (var ms = 0; ms <= total; ms += 100) {
      final t = total == 0 ? 1.0 : ms / total;
      final step = Duration(milliseconds: ms);
      final out = _power(
        outProfile.levelAt(plan.outgoingAt(step)) + outGain,
        TransitionCurves.fadeOutGain(plan.outCurve, t),
      );
      final into = _power(
        inProfile.levelAt(plan.incomingEntry + step) + inGain,
        TransitionCurves.fadeInGain(plan.inCurve, t),
      );
      lowest = math.min(lowest, _db(out + into));
    }
    final dip = floor - lowest;
    return dip > 0 ? dip : 0;
  }

  /// The summed peak over the overlap, estimated per 100 ms from each
  /// song's true peak scaled by its local energy relative to its loudest
  /// point (a heuristic; the engine's limiter is the backstop).
  bool _peakAcceptable(TransitionPlan plan) {
    final outPeak =
        pair.current.analysis!.truePeakDbtp! + pair.current.playbackGainDb;
    final inPeak = pair.next.analysis!.truePeakDbtp! + pair.next.playbackGainDb;
    final ceiling =
        math.max(parameters.peakCeilingDbtp, math.max(outPeak, inPeak)) +
        parameters.peakToleranceDb;
    return _predictedPeakDb(plan, outPeak, inPeak) <= ceiling;
  }

  double _predictedPeakDb(TransitionPlan plan, double outPeak, double inPeak) {
    final outProfile = outgoing.profile!;
    final inProfile = incoming.profile!;
    final outMax = outProfile.maxDb(Duration.zero, outProfile.end);
    final inMax = inProfile.maxDb(Duration.zero, inProfile.end);
    final total = plan.overlap.inMilliseconds;
    var peak = 0.0;
    for (var ms = 0; ms <= total; ms += 100) {
      final t = total == 0 ? 1.0 : ms / total;
      final step = Duration(milliseconds: ms);
      final out =
          _linear(
            outPeak + outProfile.levelAt(plan.outgoingAt(step)) - outMax,
          ) *
          TransitionCurves.fadeOutGain(plan.outCurve, t);
      final into =
          _linear(
            inPeak + inProfile.levelAt(plan.incomingEntry + step) - inMax,
          ) *
          TransitionCurves.fadeInGain(plan.inCurve, t);
      peak = math.max(peak, out + into);
    }
    return peak <= 0
        ? double.negativeInfinity
        : 20 * math.log(peak) / math.ln10;
  }

  // ---- Score ------------------------------------------------------------

  double _blendScore(TransitionPlan plan) {
    final seconds = plan.overlap.inMilliseconds / 1000;
    final dropped = plan.droppedContent.inMilliseconds / 1000;
    return parameters.lengthPreferencePerSecond(_personality) * seconds -
        _mixDipDb(plan) -
        parameters.loudnessPenaltyPerLu * _loudnessGap -
        parameters.dropPenaltyPerSecond * dropped;
  }
}

Duration _shorter(Duration a, Duration b) => a < b ? a : b;

double _linear(double db) => math.pow(10, db / 20).toDouble();

/// The power of a level (dBFS) through a gain.
double _power(double levelDb, double gain) =>
    math.pow(10, levelDb / 10).toDouble() * gain * gain;

double _db(double power) =>
    power <= 0 ? -240 : 10 * math.log(power) / math.ln10;

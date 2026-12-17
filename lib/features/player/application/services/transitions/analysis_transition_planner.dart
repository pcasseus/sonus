import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../../domain/transitions/crossfade_planner.dart';
import '../../../domain/transitions/fusion_intelligence.dart';
import '../../../domain/transitions/fusion_parameters.dart';
import '../../../domain/transitions/fusion_planner.dart';
import '../../../domain/transitions/harmonic_compatibility.dart';
import '../../../domain/transitions/phrase_alignment.dart';
import '../../../domain/transitions/playback_transition_planner.dart';
import '../../../domain/transitions/playback_transition_settings.dart';
import '../../../domain/transitions/silence_window_policy.dart';
import '../../../domain/transitions/transition_facts.dart';
import '../../../domain/transitions/transition_plan.dart';
import 'transition_facts_resolver.dart';

/// Sonus 1.7: the real planners behind the native engine's seam. S-A6
/// windows come from [SilenceWindowPolicy], overlapping transitions from
/// [CrossfadePlanner] (F4-2) or [FusionPlanner] (F5), all fed from cached
/// analysis through [TransitionFactsResolver] (read-only).
///
/// Unknown always means "as today": a song the resolver cannot describe
/// plays in full, and a pair it cannot describe gets no plan (gapless).
/// The engine still checks every plan with `TransitionPlanGuard`.
class AnalysisTransitionPlanner implements PlaybackTransitionPlanner {
  AnalysisTransitionPlanner({
    required this._facts,
    SilenceWindowPolicy policy = const SilenceWindowPolicy(),
    CrossfadePlanner? crossfade,
    FusionPlanner? fusion,
  }) : _policy = policy,
       _crossfade = crossfade ?? CrossfadePlanner(policy: policy),
       _fusion =
           fusion ??
           FusionPlanner(
             policy: policy,
             // Off (exactly v1) unless the QA-only build flag is set.
             intelligence: FusionIntelligence.forBuild,
           );

  final TransitionFactsResolver _facts;
  final SilenceWindowPolicy _policy;
  final CrossfadePlanner _crossfade;
  final FusionPlanner _fusion;

  @override
  Future<PlaybackWindow> windowFor(
    TransitionSong song,
    PlaybackTransitionSettings settings,
  ) async {
    if (!settings.skipSilence) return const PlaybackWindow.full();
    final ref = _refOf(song);
    if (ref == null) return const PlaybackWindow.full();
    final facts = await _facts.resolveTrack(ref);
    if (facts == null) return const PlaybackWindow.full();
    return _policy.windowFor(facts, skipSilence: true);
  }

  @override
  Future<TransitionPlan?> planFor({
    required TransitionSong outgoing,
    required PlaybackWindow outgoingWindow,
    required TransitionSong incoming,
    required PlaybackWindow incomingWindow,
    required PlaybackTransitionSettings settings,
  }) async {
    final origin = settings.origin;
    if (origin == null) return null;
    final current = _refOf(outgoing);
    final next = _refOf(incoming);
    if (current == null || next == null) {
      _logForQa(nullDecisionQaLine(origin, 'noSource'));
      return null;
    }
    final sameEntry =
        outgoing.entry != null && outgoing.entry == incoming.entry;
    final pair = await _facts.resolvePair(current, next, sameEntry: sameEntry);
    if (pair == null) {
      _logForQa(nullDecisionQaLine(origin, 'noFacts'));
      return null;
    }
    try {
      switch (origin) {
        case TransitionOrigin.crossfade:
          return _crossfade.plan(
            pair,
            CrossfadeSettings(
              duration: settings.crossfadeDuration,
              skipSilence: settings.skipSilence,
            ),
          );
        case TransitionOrigin.fusion:
          final decision = _fusion.decide(
            pair,
            FusionSettings(
              personality: settings.fusionPersonality,
              skipSilence: settings.skipSilence,
            ),
          );
          _logForQa(
            fusionDecisionQaLine(
              decision,
              outgoingSilence: _silenceOf(pair.current),
              incomingSilence: _silenceOf(pair.next),
            ),
          );
          return decision.plan;
      }
    } catch (error, stackTrace) {
      // A planner fault must never stop playback: gapless, as today.
      developer.log(
        'Transition planning failed; playing gapless',
        name: 'sonus.transitions',
        error: error,
        stackTrace: stackTrace,
      );
      _logForQa(nullDecisionQaLine(origin, 'threw'));
      return null;
    }
  }

  /// Device QA diagnostics: why the planner gave no plan. Kinds and
  /// reasons only (no song data).
  @visibleForTesting
  static String nullDecisionQaLine(TransitionOrigin origin, String why) =>
      'SONUS_TRANSITION_DECISION origin=${origin.name} planner=null:$why';

  /// Device QA diagnostics: what Fusion chose and why, so a pair it
  /// declines to overlap (or plays as a fade rather than a blend) is a
  /// visible, deliberate decision: the choice, the pair protection, both
  /// sides' confidence, the silence protections that kept the windows
  /// whole, and each candidate's verdict. Times and reasons only.
  @visibleForTesting
  static String fusionDecisionQaLine(
    FusionDecision decision, {
    required String outgoingSilence,
    required String incomingSilence,
  }) {
    final plan = decision.plan;
    final candidates = [
      for (final candidate in decision.candidates)
        if (candidate.plan.overlaps)
          '${candidate.plan.kind.name}${candidate.plan.overlap.inMilliseconds}:'
              '${candidate.rejection?.name ?? 'ok'}',
    ];
    return [
      'SONUS_TRANSITION_DECISION origin=fusion',
      'choice=${decision.choice.name}',
      'kind=${plan.kind.name}',
      'overlapMs=${plan.overlap.inMilliseconds}',
      'protection=${decision.protection.name}',
      'confidence=${decision.outgoingConfidence.name}/'
          '${decision.incomingConfidence.name}',
      'silence=$outgoingSilence/$incomingSilence',
      if (candidates.isNotEmpty) 'candidates=${candidates.join(',')}',
      if (decision.harmony case final harmony?)
        'harmony=${_harmonyOf(harmony)}',
      'alignment=${_alignmentOf(decision.alignment)}',
    ].join(' ');
  }

  /// The DP9 key assessment: verdict, both keys (Camelot), wheel distance,
  /// chroma similarity and confidence; `-` where a value is unknown.
  static String _harmonyOf(HarmonicAssessment h) {
    String key(KeyEstimate? k) =>
        k == null ? '-' : '${k.camelot}${k.minor ? 'A' : 'B'}';
    return [
      h.verdict.name,
      '${key(h.outgoingKey)}>${key(h.incomingKey)}',
      'wd${h.wheelDistance ?? '-'}',
      'sim${h.similarity?.toStringAsFixed(2) ?? '-'}',
      'conf${h.confidence.toStringAsFixed(2)}',
    ].join(':');
  }

  /// F6-4 phrase alignment: `notTried` (no blend, or alignment off), why it
  /// was refused, or where it aligned and how well the beat grids agree.
  static String _alignmentOf(AlignmentResult? result) {
    if (result == null) return 'notTried';
    final aligned = result.alignment;
    if (aligned == null) return 'refused:${result.refusal!.name}';
    return [
      'aligned',
      aligned.onPhrase ? 'phrase' : 'bar',
      'beats${aligned.matchedBeats}',
      'medMs${aligned.medianOffset.inMilliseconds}',
      'p95Ms${aligned.p95Offset.inMilliseconds}',
    ].join(':');
  }

  /// Whether S-A6 (and so Fusion) may leave out [track]'s silence:
  /// `trimmable`, else the protection or ineligibility that keeps it.
  String _silenceOf(TrackTransitionFacts track) {
    final protection = _policy.protectionOf(track);
    if (protection != SilenceProtection.none) return protection.name;
    return _policy.ineligibilityOf(track)?.name ?? 'trimmable';
  }

  static void _logForQa(String line) {
    if (!kReleaseMode) debugPrint(line);
  }

  /// The resolver's reference for [song], or null when the engine does not
  /// know which file it plays.
  TransitionTrackRef? _refOf(TransitionSong song) {
    final source = song.source;
    if (source == null || source.isEmpty) return null;
    return TransitionTrackRef(
      songId: song.songId,
      filePath: source,
      duration: song.duration,
      // Unknown while the lookup runs: planned as unlevelled until the
      // engine re-plans with the gain.
      playbackGainDb: song.gainDb ?? 0,
    );
  }
}

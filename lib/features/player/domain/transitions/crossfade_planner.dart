import 'package:flutter/foundation.dart';

import 'silence_window_policy.dart';
import 'transition_edges.dart';
import 'transition_facts.dart';
import 'transition_plan.dart';
import 'transition_protection.dart';

/// The listener's conventional crossfade settings (used when Fusion is
/// off).
@immutable
class CrossfadeSettings {
  const CrossfadeSettings({required this.duration, this.skipSilence = false});

  /// The fixed overlap the listener chose; zero means gapless.
  final Duration duration;

  /// The S-A6 "Skip silence" switch.
  final bool skipSilence;
}

/// App Update 1.7 Audio Lab, F4-2: the conventional crossfade. A fixed,
/// equal-power overlap at the end of the outgoing window, recorded as a
/// `crossfadeHandoff` (origin [TransitionOrigin.crossfade]).
///
/// Guards (D3 R-13 and §1.3):
/// - no overlap when either recording is shorter than 30 s;
/// - the overlap is shortened to at most a third of either recording;
/// - album-consecutive tracks of a continuous (or live) album play gapless
///   with no trimming;
/// - Repeat One never transitions into itself.
/// It never drops content: the overlap ends at the outgoing window's end.
class CrossfadePlanner {
  const CrossfadePlanner({this.policy = const SilenceWindowPolicy()});

  static const Duration minimumTrackLength = Duration(seconds: 30);

  final SilenceWindowPolicy policy;

  TransitionPlan plan(TransitionPairFacts pair, CrossfadeSettings settings) {
    // A conventional crossfade acts only on continuity that is known;
    // Fusion is stricter (§20).
    final protection = PairProtectionClassifier.classify(
      pair,
      unknownIsProtected: false,
    );
    if (protection != PairProtection.none) {
      return _edges(pair, skipSilence: false).noOverlap(_origin);
    }
    final edges = _edges(pair, skipSilence: settings.skipSilence);
    if (pair.sameEntry) return edges.noOverlap(_origin);
    final overlap = _overlap(pair, edges, settings.duration);
    if (overlap <= Duration.zero) return edges.noOverlap(_origin);
    return edges.overlapping(
      kind: TransitionKind.fade,
      origin: _origin,
      overlap: overlap,
    );
  }

  static const TransitionOrigin _origin = TransitionOrigin.crossfade;

  TransitionEdges _edges(
    TransitionPairFacts pair, {
    required bool skipSilence,
  }) => TransitionEdges(
    current: pair.current,
    outgoingWindow: policy.windowFor(pair.current, skipSilence: skipSilence),
    next: pair.next,
    incomingWindow: policy.windowFor(pair.next, skipSilence: skipSilence),
  );

  /// The overlap after the R-13 guards; zero when none is allowed.
  Duration _overlap(
    TransitionPairFacts pair,
    TransitionEdges edges,
    Duration requested,
  ) {
    if (requested <= Duration.zero) return Duration.zero;
    final outgoing = _shorter(pair.current.duration, edges.outgoingPlayable);
    final incoming = _shorter(pair.next.duration, edges.incomingPlayable);
    if (outgoing < minimumTrackLength || incoming < minimumTrackLength) {
      return Duration.zero;
    }
    return _shorter(requested, _third(_shorter(outgoing, incoming)));
  }
}

Duration _shorter(Duration a, Duration b) => a < b ? a : b;

/// A third, rounded down to the millisecond so the cap is never exceeded.
Duration _third(Duration length) =>
    Duration(milliseconds: length.inMilliseconds ~/ 3);

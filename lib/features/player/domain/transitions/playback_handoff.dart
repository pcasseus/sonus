import 'transition_plan.dart';

/// Sonus 1.7 D3: an automatic transition that just passed its crossover
/// point C, so the current entry moved from the outgoing song to the
/// incoming one without a user command.
///
/// It travels on the one [PlaybackState] that announces the change of
/// entry (with `PlaybackTransitionCause.automatic`), so listening accounting
/// can end the outgoing session as a handoff (`completed`, ending kind
/// `fusionHandoff` or `crossfadeHandoff`) instead of a natural completion.
/// A handoff is never a skip, and never by itself a qualified stream: the
/// outgoing song qualifies only on its credited time (decision §7.1).
class PlaybackHandoff {
  const PlaybackHandoff({
    required this.plan,
    this.outgoingWindow = const PlaybackWindow.full(),
    this.incomingWindow = const PlaybackWindow.full(),
  });

  /// The frozen plan that was executed (D3 R-14).
  final TransitionPlan plan;

  /// The windows the two songs were played with (S-A6).
  final PlaybackWindow outgoingWindow;
  final PlaybackWindow incomingWindow;

  TransitionOrigin get origin => plan.origin;

  /// Outgoing audio heard after C (not credited): the rest of the overlap.
  Duration get outgoingAudibleAfterCredit {
    final rest = plan.overlap - plan.crossoverOffset;
    return rest > Duration.zero ? rest : Duration.zero;
  }

  /// Incoming audio heard before C (not credited).
  Duration get incomingAudibleBeforeCredit => plan.crossoverOffset;

  @override
  bool operator ==(Object other) =>
      other is PlaybackHandoff &&
      other.plan == plan &&
      other.outgoingWindow == outgoingWindow &&
      other.incomingWindow == incomingWindow;

  @override
  int get hashCode => Object.hash(plan, outgoingWindow, incomingWindow);

  @override
  String toString() => 'PlaybackHandoff($plan)';
}

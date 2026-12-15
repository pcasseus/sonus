import 'transition_curves.dart';
import 'transition_facts.dart';
import 'transition_plan.dart';

/// The fixed points of one transition once both playback windows are
/// known: where the outgoing window ends, where the incoming window
/// starts, and how much trusted silence the windows leave out. Shared by
/// the crossfade and Fusion planners so both build plans the same way.
class TransitionEdges {
  TransitionEdges({
    required TrackTransitionFacts current,
    required this.outgoingWindow,
    required TrackTransitionFacts next,
    required this.incomingWindow,
  }) : outgoingEnd = _endOf(outgoingWindow, current.duration),
       incomingStart = incomingWindow.start,
       trimmedTrailing = _trailingTrim(outgoingWindow, current.duration),
       trimmedLeading = incomingWindow.reason == PlaybackWindowReason.trimmed
           ? incomingWindow.start
           : Duration.zero,
       outgoingPlayable = _playable(outgoingWindow, current.duration),
       incomingPlayable = _playable(incomingWindow, next.duration);

  final PlaybackWindow outgoingWindow;
  final PlaybackWindow incomingWindow;

  /// Outgoing-file time where its window ends.
  final Duration outgoingEnd;

  /// Incoming-file time where its window starts.
  final Duration incomingStart;

  /// Trusted silence left out by the windows (S-A6 trims only; an Audio
  /// Edit's bounds are not silence).
  final Duration trimmedTrailing;
  final Duration trimmedLeading;

  /// How much of each recording its window plays.
  final Duration outgoingPlayable;
  final Duration incomingPlayable;

  bool get trimsSilence =>
      trimmedTrailing > Duration.zero || trimmedLeading > Duration.zero;

  /// No overlap: the incoming window starts as the outgoing window ends.
  /// A `cut` when trusted silence was left out, else `gapless`.
  TransitionPlan noOverlap(TransitionOrigin origin) => TransitionPlan(
    kind: trimsSilence ? TransitionKind.cut : TransitionKind.gapless,
    origin: origin,
    outgoingFadeStart: outgoingEnd,
    outgoingExit: outgoingEnd,
    incomingEntry: incomingStart,
    crossoverOffset: Duration.zero,
    trimmedTrailing: trimmedTrailing,
    trimmedLeading: trimmedLeading,
  );

  /// An equal-power overlap of [overlap] ending at [exit] (the window end
  /// unless content is dropped), with C from the curves.
  TransitionPlan overlapping({
    required TransitionKind kind,
    required TransitionOrigin origin,
    required Duration overlap,
    Duration? exit,
    Duration droppedContent = Duration.zero,
    Duration? trimmedTrailing,
  }) {
    final outgoingExit = exit ?? outgoingEnd;
    return TransitionPlan(
      kind: kind,
      origin: origin,
      outgoingFadeStart: outgoingExit - overlap,
      outgoingExit: outgoingExit,
      incomingEntry: incomingStart,
      crossoverOffset: TransitionCurves.crossoverOffset(overlap),
      droppedContent: droppedContent,
      trimmedTrailing: trimmedTrailing ?? this.trimmedTrailing,
      trimmedLeading: trimmedLeading,
    );
  }

  static Duration _endOf(PlaybackWindow window, Duration duration) {
    final end = window.end;
    return end == null || end > duration ? duration : end;
  }

  static Duration _trailingTrim(PlaybackWindow window, Duration duration) {
    if (window.reason != PlaybackWindowReason.trimmed) return Duration.zero;
    final end = window.end;
    return end == null || end >= duration ? Duration.zero : duration - end;
  }

  static Duration _playable(PlaybackWindow window, Duration duration) {
    final length = _endOf(window, duration) - window.start;
    return length.isNegative ? Duration.zero : length;
  }
}

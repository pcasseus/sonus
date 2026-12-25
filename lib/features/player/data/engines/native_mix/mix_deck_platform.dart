/// App Update 1.7 Audio Lab, F3-1: the native playback deck as the Dart
/// player sees it. One deck plays the current item and holds the next one
/// ready, so items follow each other gaplessly (ExoPlayer's own playlist);
/// Dart decides what "next" is (queue order, shuffle, repeat) and keeps it
/// up to date. Items carry a token that stays with a queue entry through
/// inserts, moves and removals.
///
/// Sonus 1.7 F4-2/F4-3/F5 (additive): an item may carry its playback
/// window, and "next" may carry the transition plan from the current item
/// to it. The native side then plays the incoming item on its second deck,
/// moves the current item to it exactly once at the crossover point C
/// ([MixDeckCrossover]) and releases the outgoing deck at its exit. With no
/// window and no plan, every call and map is exactly as before.
library;

import '../../../domain/transitions/transition_plan.dart';

/// One playable item: [token] identifies the queue entry, [source] is a
/// file path or a `content://` URI, [gainDb] its loudness gain when known
/// (F4-4), so it applies from the item's first frame.
class MixDeckItem {
  const MixDeckItem({
    required this.token,
    required this.source,
    this.gainDb,
    this.window,
  });

  final int token;
  final String source;
  final double? gainDb;

  /// The part of the file that is played (S-A6); null plays all of it.
  final PlaybackWindow? window;

  Map<String, Object> toMap() => {
    'token': token,
    'source': source,
    'gainDb': ?gainDb,
    'window': ?windowMap(window),
  };

  /// `{startMs, endMs?, fadeInMs, fadeOutMs}`, or null for the whole file.
  static Map<String, Object>? windowMap(PlaybackWindow? window) {
    if (window == null || window.isFullFile) return null;
    return {
      'startMs': window.start.inMilliseconds,
      'endMs': ?window.end?.inMilliseconds,
      'fadeInMs': window.fadeIn.inMilliseconds,
      'fadeOutMs': window.fadeOut.inMilliseconds,
    };
  }

  /// The plan's map for the native side (file times in ms; curve keys).
  static Map<String, Object> planMap(TransitionPlan plan) => {
    'kind': plan.kind.name,
    'origin': plan.origin.name,
    'outgoingFadeStartMs': plan.outgoingFadeStart.inMilliseconds,
    'outgoingExitMs': plan.outgoingExit.inMilliseconds,
    'incomingEntryMs': plan.incomingEntry.inMilliseconds,
    'crossoverOffsetMs': plan.crossoverOffset.inMilliseconds,
    'outCurve': plan.outCurve.name,
    'inCurve': plan.inCurve.name,
    if (plan.beatMatched) 'outgoingRate': plan.outgoingRate,
    if (plan.beatMatched) 'rateGlideMs': plan.rateGlide.inMilliseconds,
    if (plan.bassSwapOffset case final swap?)
      'bassSwapOffsetMs': swap.inMilliseconds,
  };

  @override
  bool operator ==(Object other) =>
      other is MixDeckItem &&
      other.token == token &&
      other.source == source &&
      other.gainDb == gainDb &&
      other.window == window;

  @override
  int get hashCode => Object.hash(token, source, gainDb, window);
}

/// What the deck reports.
sealed class MixDeckEvent {
  const MixDeckEvent();
}

/// Playback of item [token] reached [position].
class MixDeckPosition extends MixDeckEvent {
  const MixDeckPosition(this.token, this.position);
  final int token;
  final Duration position;
}

/// Item [token]'s duration became known (null: unknown).
class MixDeckDuration extends MixDeckEvent {
  const MixDeckDuration(this.token, this.duration);
  final int token;
  final Duration? duration;
}

/// The deck is waiting for data (true) or ready to play (false).
class MixDeckBuffering extends MixDeckEvent {
  const MixDeckBuffering(this.buffering);
  final bool buffering;
}

/// The current item finished and the deck moved on to [token] (the next
/// item it held), without a gap.
class MixDeckAdvanced extends MixDeckEvent {
  const MixDeckAdvanced(this.token);
  final int token;
}

/// The current item finished and there was no next item.
class MixDeckEnded extends MixDeckEvent {
  const MixDeckEnded();
}

/// Item [token] cannot be played.
class MixDeckError extends MixDeckEvent {
  const MixDeckError(this.token, this.code, this.message);
  final int token;
  final int code;
  final String message;
}

/// The engine was paused from outside Dart: audio focus was lost or the
/// output became noisy (headphones or Bluetooth disconnected).
class MixDeckInterrupted extends MixDeckEvent {
  const MixDeckInterrupted(this.reason);

  /// `focusLoss`, `focusLossTransient` or `becomingNoisy`.
  final String reason;
}

/// Transient focus came back after [MixDeckInterrupted] with
/// `focusLossTransient`: playback may resume.
class MixDeckResumable extends MixDeckEvent {
  const MixDeckResumable();
}

/// The overlap of the transition from [outgoingToken] to [incomingToken]
/// started: both are audible and the plan is frozen (D3 R-14).
class MixDeckTransitionStarted extends MixDeckEvent {
  const MixDeckTransitionStarted(this.outgoingToken, this.incomingToken);
  final int outgoingToken;
  final int incomingToken;
}

/// The crossover point C was heard: [incomingToken] is now the current
/// item, at [position] in its file. Reported exactly once per transition.
class MixDeckCrossover extends MixDeckEvent {
  const MixDeckCrossover(this.outgoingToken, this.incomingToken, this.position);
  final int outgoingToken;
  final int incomingToken;
  final Duration position;
}

/// The planned transition to [incomingToken] will not happen: its deck was
/// released silently and the items follow each other gaplessly. [reason]:
/// `incomingFailed` (load or decode error), `notReady` (not pre-rolled in
/// time), `seek`, `replaced` (a new next or load).
class MixDeckTransitionCancelled extends MixDeckEvent {
  const MixDeckTransitionCancelled(this.incomingToken, this.reason);
  final int incomingToken;
  final String reason;
}

/// The native deck (see [MethodChannelMixDeckPlatform]).
abstract interface class MixDeckPlatform {
  Stream<MixDeckEvent> get events;

  /// Loads [current] at [position] with [next] held behind it. Completes
  /// once the deck is ready (or has reported an error).
  Future<void> load({
    required MixDeckItem current,
    required MixDeckItem? next,
    required Duration position,
    required bool playWhenReady,
  });

  /// Replaces the item held behind the current one. With [plan] (an
  /// overlapping transition), the item is played on the second deck
  /// according to it; without, it follows gaplessly. A transition whose
  /// overlap has started is not changed (D3 R-14).
  Future<void> setNext(MixDeckItem? next, {TransitionPlan? plan});

  /// Manual Next during an overlap, before C: the incoming item becomes the
  /// current one at once, at its position (returned), and the outgoing
  /// deck fades out over 300 ms. Null when no overlap is in progress.
  Future<Duration?> promoteIncoming();

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// The loudness gain of item [token] (F4-4), applied at once if it is
  /// playing, else when it starts.
  Future<void> setItemGain(int token, double gainDb);

  /// The deck's EQ (F4-5), in dB per band.
  Future<void> setEq(double lowDb, double midDb, double highDb);

  /// Whether the current item repeats by itself when it ends.
  Future<void> setRepeatOne(bool enabled);

  /// Releases the decoder; the next [load] prepares again.
  Future<void> stop();
  Future<void> dispose();
}

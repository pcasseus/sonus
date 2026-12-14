/// App Update 1.7 Audio Lab, F3-1: the native playback deck as the Dart
/// player sees it. One deck plays the current item and holds the next one
/// ready, so items follow each other gaplessly (ExoPlayer's own playlist);
/// Dart decides what "next" is (queue order, shuffle, repeat) and keeps it
/// up to date. Items carry a token that stays with a queue entry through
/// inserts, moves and removals.
library;

/// One playable item: [token] identifies the queue entry, [source] is a
/// file path or a `content://` URI, [gainDb] its loudness gain when known
/// (F4-4), so it applies from the item's first frame.
class MixDeckItem {
  const MixDeckItem({required this.token, required this.source, this.gainDb});

  final int token;
  final String source;
  final double? gainDb;

  Map<String, Object> toMap() => {
    'token': token,
    'source': source,
    'gainDb': ?gainDb,
  };

  @override
  bool operator ==(Object other) =>
      other is MixDeckItem &&
      other.token == token &&
      other.source == source &&
      other.gainDb == gainDb;

  @override
  int get hashCode => Object.hash(token, source, gainDb);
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

  /// Replaces the item held behind the current one.
  Future<void> setNext(MixDeckItem? next);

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

import 'playback_queue.dart';
import 'playback_repeat_mode.dart';
import 'playback_transition_cause.dart';
import '../transitions/playback_handoff.dart';
import '../transitions/transition_plan.dart';

enum PlaybackStatus { idle, loading, ready, playing, paused, completed, failed }

class PlaybackState {
  const PlaybackState({
    this.queue = const PlaybackQueue(),
    this.status = PlaybackStatus.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.repeatMode = PlaybackRepeatMode.off,
    this.shuffleEnabled = false,
    this.transitionCause,
    this.errorMessage,
    this.nextAvailable,
    this.previousAvailable,
    this.handoff,
    this.window,
    this.audioEditId,
    this.transitionAccounting = false,
  });

  final PlaybackQueue queue;
  final PlaybackStatus status;
  final Duration position;
  final Duration duration;
  final PlaybackRepeatMode repeatMode;
  final bool shuffleEnabled;
  final PlaybackTransitionCause? transitionCause;
  final String? errorMessage;

  /// Whether the player has a next or previous song. The player follows
  /// the shuffle order and wraps with repeat all, which the queue's list
  /// order cannot show. Null when the engine does not report it.
  final bool? nextAvailable;
  final bool? previousAvailable;

  /// Sonus 1.7 D3: set only on the state that announces an automatic
  /// change of entry made by an overlapping transition (crossfade or
  /// Fusion) at its crossover point; cleared with [transitionCause].
  final PlaybackHandoff? handoff;

  /// The current entry's playback window (S-A6), or null for the whole
  /// file. Natural completion and the 2 s near-end rule use its end.
  final PlaybackWindow? window;

  /// The Audio Edit being played for the current entry, if any (D3 R-8).
  final String? audioEditId;

  /// Whether a transition setting (crossfade, Fusion, skip silence) is on,
  /// so listening accounting also records each session's ending kind. Off,
  /// nothing new is recorded and every row is as before (D3 R-12).
  final bool transitionAccounting;

  bool get canSkipNext => nextAvailable ?? queue.hasNext;

  bool get canSkipPrevious => previousAvailable ?? queue.hasPrevious;

  bool get hasTrack => queue.currentTrack != null;

  bool get isPlaying => status == PlaybackStatus.playing;

  bool get hasError => status == PlaybackStatus.failed;

  double get progress {
    if (duration.inMilliseconds <= 0) {
      return 0;
    }

    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  PlaybackState copyWith({
    PlaybackQueue? queue,
    PlaybackStatus? status,
    Duration? position,
    Duration? duration,
    PlaybackRepeatMode? repeatMode,
    bool? shuffleEnabled,
    PlaybackTransitionCause? transitionCause,
    bool clearTransitionCause = false,
    String? errorMessage,
    bool clearError = false,
    bool? nextAvailable,
    bool? previousAvailable,
    PlaybackHandoff? handoff,
  }) {
    final keepsCause = !clearTransitionCause && transitionCause == null;
    return PlaybackState(
      queue: queue ?? this.queue,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      repeatMode: repeatMode ?? this.repeatMode,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      transitionCause: clearTransitionCause
          ? null
          : transitionCause ?? this.transitionCause,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      nextAvailable: nextAvailable ?? this.nextAvailable,
      previousAvailable: previousAvailable ?? this.previousAvailable,
      // A handoff belongs to the cause it came with: a new cause carries
      // only the handoff given with it, and clearing the cause clears it.
      handoff: keepsCause ? handoff ?? this.handoff : handoff,
      window: window,
      audioEditId: audioEditId,
      transitionAccounting: transitionAccounting,
    );
  }

  /// This state with the engine's view of the current entry's window,
  /// Audio Edit and accounting mode (null clears a window or an edit).
  PlaybackState withTransitionInfo({
    required PlaybackWindow? window,
    required String? audioEditId,
    required bool transitionAccounting,
  }) {
    return PlaybackState(
      queue: queue,
      status: status,
      position: position,
      duration: duration,
      repeatMode: repeatMode,
      shuffleEnabled: shuffleEnabled,
      transitionCause: transitionCause,
      errorMessage: errorMessage,
      nextAvailable: nextAvailable,
      previousAvailable: previousAvailable,
      handoff: handoff,
      window: window,
      audioEditId: audioEditId,
      transitionAccounting: transitionAccounting,
    );
  }
}

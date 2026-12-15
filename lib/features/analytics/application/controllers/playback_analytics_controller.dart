// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../player/domain/models/playback_state.dart';
import '../../../player/domain/models/playback_transition_cause.dart';
import '../../../player/domain/models/playback_track.dart';
import '../../../player/domain/transitions/playback_handoff.dart';
import '../../../player/domain/transitions/transition_plan.dart';
import '../../domain/entities/playback_session.dart';
import '../../domain/entities/playback_session_ending.dart';
import '../../domain/repositories/playback_session_ending_repository.dart';
import '../services/listening_session_start.dart';
import '../services/listening_session_tracker.dart';

typedef PlaybackAnalyticsNow = DateTime Function();
typedef PlaybackAnalyticsUserIdProvider = String? Function();
typedef PlaybackAnalyticsErrorHandler =
    void Function(Object error, StackTrace stackTrace);

class PlaybackAnalyticsController {
  PlaybackAnalyticsController({
    required PlaybackCoordinator playbackCoordinator,
    required ListeningSessionTracker tracker,
    Duration checkpointInterval = const Duration(seconds: 5),
    PlaybackAnalyticsNow? now,
    PlaybackAnalyticsUserIdProvider? userIdProvider,
    PlaybackAnalyticsErrorHandler? onError,
    PlaybackSessionEndingRepository? endings,
  }) : _endings = endings,
       _playbackCoordinator = playbackCoordinator,
       _tracker = tracker,
       _checkpointInterval = checkpointInterval,
       _now = now ?? DateTime.now,
       _userIdProvider = userIdProvider,
       _onError = onError {
    _subscription = _playbackCoordinator.states.listen(_enqueueState);

    _enqueueState(_playbackCoordinator.currentState);
  }

  final PlaybackCoordinator _playbackCoordinator;
  final ListeningSessionTracker _tracker;
  final Duration _checkpointInterval;
  final PlaybackAnalyticsNow _now;
  final PlaybackAnalyticsUserIdProvider? _userIdProvider;
  final PlaybackAnalyticsErrorHandler? _onError;

  /// Sonus 1.7 D3: where ending records go (device-local).
  final PlaybackSessionEndingRepository? _endings;

  // Sonus 1.7 D3: what the open session was played with. An ending record
  // is written only for a session played while a transition setting was on
  // (or one that a handoff ended); otherwise nothing new is written and
  // every row is exactly as before (R-12).
  bool _sessionAccounting = false;
  PlaybackWindow? _sessionWindow;
  String? _sessionEdit;

  /// The handoff whose incoming song has not started its session yet, and
  /// the one that started the open session (its audio before C).
  PlaybackHandoff? _pendingIncomingHandoff;
  PlaybackHandoff? _sessionStartHandoff;

  /// A change of entry was announced and its audio has not yet been heard
  /// to progress (see [_handleState]).
  bool _awaitingProgress = false;

  late final StreamSubscription<PlaybackState> _subscription;

  PlaybackState? _previousState;
  DateTime? _lastCheckpointAt;

  Future<void> _pending = Future<void>.value();

  bool _disposed = false;

  /// Set while a library restore is pending or has replaced the library.
  bool _suspended = false;

  Object? _lastError;

  Object? get lastError => _lastError;

  Future<void> get settled => _pending;

  bool get isSuspended => _suspended;

  /// Stops recording playback for a library restore. Call it after playback
  /// has stopped; the returned future completes once every queued analytics
  /// write has finished.
  ///
  /// The coordinator's current state is queued and suspension starts in the
  /// same synchronous step, so the end of the session is recorded even if
  /// the engine has not delivered its idle state yet, and nothing delivered
  /// afterwards is recorded. A session the drain could not end is abandoned
  /// so it is never written into a restored library.
  Future<void> suspendForRestore() {
    if (_disposed || _suspended) {
      return _pending;
    }

    _enqueueState(_playbackCoordinator.currentState);
    _suspended = true;

    _pending = _pending.then((_) {
      if (_tracker.hasActiveSession) {
        _tracker.abandon();
      }
    });

    return _pending;
  }

  /// Records playback again after a restore that did not change the library.
  void resumeAfterRestore() {
    if (_disposed || !_suspended) {
      return;
    }

    _suspended = false;
    _enqueueState(_playbackCoordinator.currentState);
  }

  Future<void> attachActiveSessionToUser(String userId) {
    if (_disposed) {
      return Future<void>.error(
        StateError('Playback analytics controller is disposed.'),
      );
    }

    // A suspended controller has no active session to attach.
    if (_suspended) {
      return Future<void>.value();
    }

    final completer = Completer<void>();

    _pending = _pending.then((_) async {
      try {
        await _tracker.attachCurrentSessionToUser(userId);

        completer.complete();
      } catch (error, stackTrace) {
        _lastError = error;
        _onError?.call(error, stackTrace);

        completer.completeError(error, stackTrace);
      }
    });

    return completer.future;
  }

  void _enqueueState(PlaybackState state) {
    if (_disposed || _suspended) {
      return;
    }

    _pending = _pending.then((_) => _handleState(state)).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      _lastError = error;
      _onError?.call(error, stackTrace);
    });
  }

  Future<void> _handleState(PlaybackState state) async {
    if (_disposed) {
      return;
    }

    final previous = _previousState;
    final track = state.queue.currentTrack;
    if (state.transitionCause != null) {
      _awaitingProgress = true;
      // D3: only a handoff's own incoming song gets its audio before C
      // recorded; any other change of entry forgets it.
      _pendingIncomingHandoff = state.handoff;
    }

    if (_tracker.hasActiveSession) {
      final activeSongId = _tracker.currentSession!.songId;

      if (track == null ||
          track.songId != activeSongId ||
          _movedToAnotherEntry(previous, state)) {
        final (reason, kind) = _endingForTrackChange(previous, state);
        await _end(
          reason: reason,
          kind: kind,
          position:
              previous?.position ?? _tracker.currentSession!.finalPosition,
          trackDuration: _resolvedDuration(previous),
          handoff: _handoffOf(state),
        );

        _lastCheckpointAt = null;
      } else if (state.transitionCause == PlaybackTransitionCause.repeated) {
        // The song played to its end and started over by itself (Repeat
        // One): that play is complete and the next one is a new listen.
        // The engine reports it; a seek back, even from the last seconds,
        // never is one (BUG-11 hardening).
        await _end(
          reason: PlaybackSessionEndReason.completed,
          kind: _completionKind,
          position:
              previous?.position ?? _tracker.currentSession!.finalPosition,
          trackDuration: _resolvedDuration(previous ?? state),
        );

        _lastCheckpointAt = null;
      } else {
        _noteSessionContext(state);
      }
    }

    if (track == null) {
      _previousState = state;
      return;
    }

    if (!_tracker.hasActiveSession) {
      // A song whose open session was just erased (it was permanently
      // deleted while playing) is not recorded again in the moments before
      // it leaves the queue.
      // After a change of entry (a skip, the next song, a Repeat One
      // loop) the listen starts once its audio is heard to progress. The
      // next file is only loading when the change is announced, and one
      // that cannot be read reports 0:00 before it fails; it leaves no
      // listening behind (BUG-11 hardening). A fresh start or a resume
      // starts at once, as before.
      if (state.status == PlaybackStatus.playing &&
          state.transitionCause == null &&
          (!_awaitingProgress || state.position > Duration.zero) &&
          track.songId != _tracker.erasedSongId) {
        await _startForTrack(track, state);
        _awaitingProgress = false;
      }

      _previousState = state;
      return;
    }

    switch (state.status) {
      case PlaybackStatus.playing:
        await _handlePlaying(state);
        break;

      case PlaybackStatus.paused:
      case PlaybackStatus.ready:
      case PlaybackStatus.loading:
        if (_tracker.isPlaying) {
          await _tracker.markPaused(
            position: state.position,
            trackDuration: _resolvedDuration(state),
          );
        }
        break;

      case PlaybackStatus.completed:
        await _end(
          reason: PlaybackSessionEndReason.completed,
          kind: _completionKind,
          position: state.position,
          trackDuration: _resolvedDuration(state),
        );
        _lastCheckpointAt = null;
        break;

      case PlaybackStatus.failed:
        await _end(
          reason: PlaybackSessionEndReason.failed,
          kind: PlaybackEndingKind.failed,
          position: state.position,
          trackDuration: _resolvedDuration(state),
        );
        _lastCheckpointAt = null;
        break;

      case PlaybackStatus.idle:
        await _end(
          reason: PlaybackSessionEndReason.stopped,
          kind: PlaybackEndingKind.stopped,
          position: state.position,
          trackDuration: _resolvedDuration(state),
        );
        _lastCheckpointAt = null;
        break;
    }

    _previousState = state;
  }

  Future<void> _startForTrack(PlaybackTrack track, PlaybackState state) async {
    final albumEditionId = track.albumEditionId;

    if (albumEditionId == null || albumEditionId.trim().isEmpty) {
      throw StateError(
        'Playback track ${track.songId} is missing an album edition id.',
      );
    }

    await _tracker.start(
      ListeningSessionStart(
        userId: _currentUserId(),
        songId: track.songId,
        artistId: track.artistId,
        albumId: track.albumId,
        albumEditionId: albumEditionId,
        songTitle: track.title,
        artistName: track.artistName,
        albumTitle: track.albumTitle,
        albumEditionTitle: track.albumEditionTitle?.trim().isNotEmpty == true
            ? track.albumEditionTitle!
            : track.albumTitle,
        trackDuration: _resolvedDuration(state) ?? track.duration,
      ),
      initialPosition: state.position,
      playing: true,
    );

    _sessionAccounting = state.transitionAccounting;
    _sessionWindow = state.window;
    _sessionEdit = state.audioEditId;
    _sessionStartHandoff = _pendingIncomingHandoff;
    _pendingIncomingHandoff = null;
    _lastCheckpointAt = _utcNow();
  }

  /// The open session's song is still current: keep what it plays with up
  /// to date (a window found after it started, a setting turned on).
  void _noteSessionContext(PlaybackState state) {
    if (state.window != null) _sessionWindow = state.window;
    if (state.audioEditId != null) _sessionEdit = state.audioEditId;
    if (state.transitionAccounting) _sessionAccounting = true;
  }

  /// Ends the open session as [reason] (the legacy value, unchanged) and,
  /// when a transition setting was on or a handoff ended it, records its
  /// [kind] in the device-local ending record (D3 §1.5).
  Future<void> _end({
    required PlaybackSessionEndReason reason,
    required PlaybackEndingKind kind,
    required Duration position,
    Duration? trackDuration,
    PlaybackHandoff? handoff,
  }) async {
    final record = _sessionAccounting || handoff != null;
    final window = _sessionWindow;
    final edit = _sessionEdit;
    final startHandoff = _sessionStartHandoff;
    _sessionAccounting = false;
    _sessionWindow = null;
    _sessionEdit = null;
    _sessionStartHandoff = null;

    final ended = await _tracker.end(
      reason: reason,
      position: position,
      trackDuration: trackDuration,
    );

    final endings = _endings;
    if (!record || endings == null) return;
    try {
      await endings.record(
        _endingOf(
          ended,
          kind: kind,
          handoff: handoff,
          startHandoff: startHandoff,
          window: window,
          edit: edit,
        ),
      );
    } catch (error, stackTrace) {
      // Diagnostics only: listening itself is already recorded.
      _lastError = error;
      _onError?.call(error, stackTrace);
    }
  }

  PlaybackSessionEnding _endingOf(
    PlaybackSession session, {
    required PlaybackEndingKind kind,
    required PlaybackHandoff? handoff,
    required PlaybackHandoff? startHandoff,
    required PlaybackWindow? window,
    required String? edit,
  }) {
    final credited = session.listenedDuration;
    final afterCredit = handoff?.outgoingAudibleAfterCredit;
    final beforeCredit = startHandoff?.incomingAudibleBeforeCredit;
    final duration = session.trackDuration;
    final windowEnd = window?.end;
    final effectiveEnd =
        windowEnd ?? (duration > Duration.zero ? duration : null);
    return PlaybackSessionEnding(
      playbackSessionId: session.id,
      kind: kind,
      transitionKind: handoff?.plan.kind.name,
      crossoverAt: handoff == null ? null : session.endedAt,
      creditedDuration: credited,
      audibleDuration:
          credited +
          (afterCredit ?? Duration.zero) +
          (beforeCredit ?? Duration.zero),
      incomingAudibleBeforeCredit: beforeCredit,
      outgoingAudibleAfterCredit: afterCredit,
      effectiveEnd: windowEnd,
      outgoingReachedEffectiveEnd: handoff == null || effectiveEnd == null
          ? null
          : handoff.plan.outgoingExit >= effectiveEnd,
      droppedContent: handoff?.plan.droppedContent ?? Duration.zero,
      trimmedLeading: window?.start ?? Duration.zero,
      trimmedTrailing: windowEnd != null && duration > windowEnd
          ? duration - windowEnd
          : Duration.zero,
      audioEditId: edit,
    );
  }

  /// The ending kind of a song that played to its (effective) end: an
  /// Audio Edit reaching its chosen end is `editEnd` (R-8).
  PlaybackEndingKind get _completionKind => _sessionEdit != null
      ? PlaybackEndingKind.editEnd
      : PlaybackEndingKind.naturalCompletion;

  /// The handoff that made this change of entry, if it was one: only an
  /// automatic change carries it (R-4).
  PlaybackHandoff? _handoffOf(PlaybackState state) =>
      state.transitionCause == PlaybackTransitionCause.automatic
      ? state.handoff
      : null;

  Future<void> _handlePlaying(PlaybackState state) async {
    if (!_tracker.isPlaying) {
      await _tracker.markPlaying(
        position: state.position,
        trackDuration: _resolvedDuration(state),
      );

      _lastCheckpointAt = _utcNow();
      return;
    }

    final now = _utcNow();
    final lastCheckpointAt = _lastCheckpointAt;

    if (lastCheckpointAt == null ||
        now.difference(lastCheckpointAt) >= _checkpointInterval) {
      await _tracker.checkpoint(
        position: state.position,
        trackDuration: _resolvedDuration(state),
      );

      _lastCheckpointAt = now;
    }
  }

  /// The legacy end reason (unchanged rules) and the D3 ending kind of a
  /// change of entry. A handoff is `completed` for older readers and its
  /// own kind in the ending record; it is never a skip (R-4). Any user
  /// command stays a skip, including Next before C (§7.1).
  (PlaybackSessionEndReason, PlaybackEndingKind) _endingForTrackChange(
    PlaybackState? previous,
    PlaybackState current,
  ) {
    switch (current.transitionCause) {
      case PlaybackTransitionCause.skipNext:
      case PlaybackTransitionCause.skipPrevious:
      case PlaybackTransitionCause.skipToIndex:
        return (PlaybackSessionEndReason.skipped, PlaybackEndingKind.userSkip);

      case PlaybackTransitionCause.automatic:
        final handoff = current.handoff;
        if (handoff != null) {
          return (
            PlaybackSessionEndReason.completed,
            switch (handoff.origin) {
              TransitionOrigin.fusion => PlaybackEndingKind.fusionHandoff,
              TransitionOrigin.crossfade => PlaybackEndingKind.crossfadeHandoff,
            },
          );
        }
        return (PlaybackSessionEndReason.completed, _completionKind);

      case PlaybackTransitionCause.repeated:
        return (PlaybackSessionEndReason.completed, _completionKind);

      case null:
        break;
    }

    if (previous == null) {
      // Replaced before any state was seen (no legacy kind matches it).
      return (PlaybackSessionEndReason.replaced, PlaybackEndingKind.stopped);
    }

    if (previous.status == PlaybackStatus.completed ||
        _wasNearTrackEnd(previous)) {
      return (PlaybackSessionEndReason.completed, _completionKind);
    }

    return (PlaybackSessionEndReason.skipped, PlaybackEndingKind.userSkip);
  }

  /// Playback moved to another queue entry of the same song: the same
  /// song queued twice, played into or skipped to (BUG-11 hardening). Each
  /// entry is its own listen, as two different songs are. The engine gives
  /// a cause only to a real change of entry, never to an edit that merely
  /// shifts the current entry's position.
  bool _movedToAnotherEntry(PlaybackState? previous, PlaybackState current) =>
      previous != null &&
      current.transitionCause != null &&
      current.queue.currentIndex != previous.queue.currentIndex;

  /// Within 2 s of the end: the effective end when a window ends early
  /// (S-A6, R-7), else the file's end, exactly as before.
  bool _wasNearTrackEnd(PlaybackState state) {
    final duration = state.window?.end ?? _resolvedDuration(state);

    if (duration == null || duration <= Duration.zero) {
      return false;
    }

    final remaining = duration - state.position;

    return remaining <= const Duration(seconds: 2);
  }

  Duration? _resolvedDuration(PlaybackState? state) {
    if (state == null) {
      return null;
    }

    if (state.duration > Duration.zero) {
      return state.duration;
    }

    final trackDuration = state.queue.currentTrack?.duration;

    if (trackDuration != null && trackDuration > Duration.zero) {
      return trackDuration;
    }

    return null;
  }

  String? _currentUserId() {
    final userId = _userIdProvider?.call()?.trim();

    if (userId == null || userId.isEmpty) {
      return null;
    }

    return userId;
  }

  DateTime _utcNow() => _now().toUtc();

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }

    _disposed = true;

    await _subscription.cancel();
    await _pending;

    // A suspended controller belongs to a library that is being, or has
    // been, replaced by a restore; it must not write on the way out.
    if (!_suspended && _tracker.hasActiveSession) {
      final previous = _previousState;

      await _end(
        reason: PlaybackSessionEndReason.interrupted,
        kind: PlaybackEndingKind.interrupted,
        position: previous?.position ?? _tracker.currentSession!.finalPosition,
        trackDuration: _resolvedDuration(previous),
      );
    }
  }
}

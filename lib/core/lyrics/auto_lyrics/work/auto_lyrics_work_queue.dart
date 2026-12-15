/// Sonus 1.7 AutoLyrics: the one-at-a-time work queue bound by owner
/// decision O6 (approved conditionally, 2026-12-14).
///
/// - Work runs only while [AutoLyricsWorkPolicy] allows it under
///   [DeviceWorkSignals.current]: checked before every job and, through
///   [AutoLyricsWorkToken], at every step a job offers.
/// - At most one job runs at a time.
/// - [AutoLyricsWorkQueue.pause] stops the running job at its next step and
///   keeps the queue; [AutoLyricsWorkQueue.resume] goes on with the same
///   song first. Losing a condition (unplugged, no longer idle) does the
///   same until the conditions hold again.
/// - [AutoLyricsWorkQueue.cancel] records a song as `failed`
///   (`cancelled`); [AutoLyricsWorkQueue.cancelAll] instead returns every
///   unfinished song to waiting (`none`). A cancelled song is an outcome, so it is
///   never started again automatically.
/// - Only songs with a waiting status row (`none` or `pending`) are ever
///   queued, and the row is read again before the job starts: an outcome
///   (`AutoLyricsState.isOutcome`) is never re-run, and a song detection
///   left without a row (the listener's or a provider's lyrics, or lyrics
///   the listener cleared) is never touched.
/// - A job that throws is recorded as `failed` once (unless it recorded its
///   own outcome) and is not retried.
/// - Every run is bounded by [AutoLyricsWorkBudget]: a song that uses up
///   its time is asked to stop at its next step, with nothing stored, and
///   recorded once with the retryable reason `timeLimit`
///   ([AutoLyricsStatus.isTimedOut]), not as a transcription failure. It is
///   never re-queued automatically; only the listener's explicit retry
///   (`SqliteAutoLyricsStatusStore.requestRetry`) queues it again. After
///   every job the queue rests for the cool-down before the next song.
///
/// Nothing here starts on its own: the queue works only after
/// [AutoLyricsWorkQueue.start], with a platform binding of
/// [DeviceWorkSignals] (later work).
library;

import 'dart:async';
import 'dart:developer' as developer;

import '../auto_lyrics_status.dart';
import '../sqlite_auto_lyrics_status_store.dart';
import 'auto_lyrics_work_budget.dart';
import 'auto_lyrics_work_policy.dart';
import 'device_work_signals.dart';

/// Why a running job is asked to stop.
enum AutoLyricsWorkStop {
  /// [AutoLyricsWorkQueue.pause] was called.
  paused,

  /// The policy no longer allows work ([AutoLyricsWorkQueue.decision]).
  conditions,

  /// The song, or all songs, were cancelled.
  cancelled,

  /// The queue was disposed.
  disposed,

  /// The song used up its run budget ([AutoLyricsWorkBudget.perSong]).
  timeLimit,
}

/// What one job run did.
enum AutoLyricsWorkResult {
  /// The job is done with the song: it recorded an outcome, or found
  /// nothing to do. The song leaves the queue.
  finished,

  /// The job stopped at a step because [AutoLyricsWorkToken.shouldStop]
  /// was true and recorded nothing: the song stays `pending` and runs again
  /// first (from its own checkpoint, when the job keeps one).
  interrupted,

  /// The job cannot run on this device now (no engine) and recorded
  /// nothing: the song stays `pending` and the queue waits for
  /// [AutoLyricsWorkQueue.resume] or a change of conditions.
  unavailable,
}

/// Handed to a running job: whether it should stop at its next step.
class AutoLyricsWorkToken {
  AutoLyricsWorkToken._(this._queue, this.songId, this._startedAt);

  final AutoLyricsWorkQueue _queue;
  final String songId;
  final DateTime _startedAt;
  bool _cancelled = false;

  /// Set by [AutoLyricsWorkQueue.cancelAll]: a stopped song returns to
  /// waiting instead of being recorded as cancelled.
  bool _release = false;

  /// Null while the job may go on. Reads the conditions and the clock live.
  AutoLyricsWorkStop? get stopReason {
    if (_cancelled) return AutoLyricsWorkStop.cancelled;
    final reason = _queue._stopReason();
    if (reason != null) return reason;
    if (_queue._now().difference(_startedAt) >= _queue.budget.perSong) {
      return AutoLyricsWorkStop.timeLimit;
    }
    return null;
  }

  bool get shouldStop => stopReason != null;
}

/// One kind of AutoLyrics work for one song (alignment, later
/// transcription). A job checks [AutoLyricsWorkToken.shouldStop] between
/// its steps and returns [AutoLyricsWorkResult.interrupted] when asked to
/// stop, without recording anything. It reuses the existing writers and
/// their guards (`LyricsRows.merge`, `SqliteAutoLyricsStatusStore`).
abstract interface class AutoLyricsWorkJob {
  Future<AutoLyricsWorkResult> run(String songId, AutoLyricsWorkToken token);
}

class _Run {
  _Run(this.token);

  final AutoLyricsWorkToken token;
  final Completer<void> done = Completer<void>();
}

class AutoLyricsWorkQueue {
  AutoLyricsWorkQueue({
    required this.statusStore,
    required this.signals,
    required Map<AutoLyricsNeed, AutoLyricsWorkJob> jobs,
    this.policy = const AutoLyricsWorkPolicy(),
    this.budget = const AutoLyricsWorkBudget(),
    DateTime Function()? now,
    Timer Function(Duration, void Function())? timer,
  }) : _jobs = Map.unmodifiable(jobs),
       _now = now ?? DateTime.now,
       _timer = timer ?? Timer.new;

  /// `failure_code` of a song cancelled before it finished.
  static const String cancelledFailureCode = 'cancelled';

  /// `failure_code` of a job that threw without recording an outcome.
  static const String jobErrorFailureCode = 'jobError';

  /// `failure_code` of a song a job finished with without recording an
  /// outcome (for example, its audio file is gone) while it still misses
  /// lyrics. Recorded once, so the song is not run again in a loop.
  static const String noResultFailureCode = 'noResult';

  /// `failure_code` of a song that used up its run budget: a distinct,
  /// retryable reason, not a transcription failure
  /// ([AutoLyricsStatus.isTimedOut]). Never retried automatically.
  static const String timeLimitFailureCode =
      AutoLyricsStatus.timeLimitFailureCode;

  final SqliteAutoLyricsStatusStore statusStore;
  final DeviceWorkSignals signals;
  final AutoLyricsWorkPolicy policy;
  final AutoLyricsWorkBudget budget;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function()) _timer;

  /// The rest after a job; no song starts while it runs.
  Timer? _cooldown;

  /// The job for each need. A need with no job (transcription, until AL3
  /// has an engine) is not run: its song stays `pending`.
  final Map<AutoLyricsNeed, AutoLyricsWorkJob> _jobs;

  final List<String> _waiting = [];
  StreamSubscription<AutoLyricsWorkConditions>? _subscription;
  _Run? _current;
  Future<void>? _working;
  bool _paused = false;
  bool _held = false;
  bool _disposed = false;

  /// The policy's answer for the conditions now.
  AutoLyricsWorkDecision get decision => policy.decide(signals.current);

  bool get isPaused => _paused;

  /// Whether the queue is resting after a job before the next song.
  bool get isCoolingDown => _cooldown?.isActive ?? false;

  /// The song whose job is running, if any.
  String? get runningSongId => _current?.token.songId;

  /// Songs waiting, in the order they will run.
  List<String> get waiting => List.unmodifiable(_waiting);

  /// Completes when no job is running.
  Future<void> get settled => _working ?? Future<void>.value();

  /// Starts following [signals]; work begins whenever it is allowed.
  void start() {
    if (_disposed) return;
    _subscription ??= signals.changes.listen((_) {
      _held = false;
      _kick();
    });
    _kick();
  }

  /// Queues [songId] when its status row is waiting (`none`, which becomes
  /// `pending`, or `pending`). False for a song with no row or with an
  /// outcome: those are never queued.
  ///
  /// [first] puts the song at the front of the waiting songs (the
  /// listener asked for it: "Generate now", "Try again"). It still runs
  /// only when the policy allows work, after the song already running.
  Future<bool> enqueue(String songId, {bool first = false}) async {
    if (_disposed) return false;
    if (runningSongId == songId) return true;
    if (_waiting.contains(songId)) {
      if (first) {
        _waiting
          ..remove(songId)
          ..insert(0, songId);
      }
      return true;
    }
    final status = await statusStore.read(songId);
    if (status == null) return false;
    if (status.state == AutoLyricsState.none) {
      if (!await statusStore.markPending(songId)) return false;
    } else if (status.state != AutoLyricsState.pending) {
      return false;
    }
    if (_disposed) return false;
    if (runningSongId != songId && !_waiting.contains(songId)) {
      first ? _waiting.insert(0, songId) : _waiting.add(songId);
    }
    _kick();
    return true;
  }

  /// Stops the running job at its next step and holds the queue until
  /// [resume]. Completes when no job is running.
  Future<void> pause() {
    _paused = true;
    return settled;
  }

  /// Goes on after [pause], with the song that was stopped first.
  void resume() {
    if (_disposed) return;
    _paused = false;
    _held = false;
    _kick();
  }

  /// Cancels one song: a waiting song is recorded as cancelled at once; a
  /// running one is asked to stop and recorded as cancelled unless its job
  /// finished with an outcome first. Completes when that is done.
  Future<void> cancel(String songId) async {
    final run = _current;
    if (run != null && run.token.songId == songId) {
      run.token._cancelled = true;
      return run.done.future;
    }
    if (_waiting.remove(songId)) await _recordCancelled(songId);
  }

  /// Stops all work, as when AutoLyrics is turned off: the running job
  /// stops at its next step, and every unfinished song returns to waiting
  /// (`none`) with no outcome recorded, so it can be queued again later.
  /// An outcome a job already recorded is kept.
  Future<void> cancelAll() async {
    final waiting = List.of(_waiting);
    _waiting.clear();
    final run = _current;
    if (run != null) {
      run.token
        .._cancelled = true
        .._release = true;
    }
    for (final songId in waiting) {
      await statusStore.releasePending(songId);
    }
    await run?.done.future;
  }

  /// Stops following [signals] and stops the running job at its next step;
  /// its song stays `pending`. Completes when no job is running.
  Future<void> dispose() async {
    _disposed = true;
    _cooldown?.cancel();
    _cooldown = null;
    await _subscription?.cancel();
    _subscription = null;
    await settled;
  }

  AutoLyricsWorkStop? _stopReason() {
    if (_disposed) return AutoLyricsWorkStop.disposed;
    if (_paused) return AutoLyricsWorkStop.paused;
    if (!decision.isAllowed) return AutoLyricsWorkStop.conditions;
    return null;
  }

  bool get _canWork =>
      _subscription != null &&
      !_held &&
      !isCoolingDown &&
      _waiting.isNotEmpty &&
      _stopReason() == null;

  void _kick() {
    if (_working != null || !_canWork) return;
    _working = _work().whenComplete(() {
      _working = null;
      _kick();
    });
  }

  Future<void> _work() async {
    try {
      while (_canWork) {
        final run = _Run(
          AutoLyricsWorkToken._(this, _waiting.removeAt(0), _now()),
        );
        _current = run;
        try {
          await _runOne(run.token);
        } finally {
          _current = null;
          run.done.complete();
        }
      }
    } catch (error, stackTrace) {
      // The status store failed: hold the queue until resume() or a change
      // of conditions rather than looping.
      _held = true;
      _log('AutoLyrics work stopped', error, stackTrace);
    }
  }

  Future<void> _runOne(AutoLyricsWorkToken token) async {
    final songId = token.songId;
    final status = await statusStore.read(songId);
    // Only a waiting song runs: an outcome is never re-run, and a song
    // that lost its row no longer misses anything.
    if (status == null || status.state != AutoLyricsState.pending) return;
    if (token._cancelled) return _stopCancelled(token);
    final job = _jobs[status.need];
    if (job == null) return;
    if (token.shouldStop) {
      _waiting.insert(0, songId);
      return;
    }

    final AutoLyricsWorkResult result;
    try {
      result = await job.run(songId, token);
    } catch (error, stackTrace) {
      _log('AutoLyrics job failed', error, stackTrace);
      _rest(budget.cooldown);
      return _recordFailed(songId, jobErrorFailureCode);
    }
    final timedOut = token.stopReason == AutoLyricsWorkStop.timeLimit;
    _rest(timedOut ? budget.cooldownAfterTimeLimit : budget.cooldown);
    if (result == AutoLyricsWorkResult.finished) return _settle(songId);
    if (token._cancelled) return _stopCancelled(token);
    if (timedOut && result == AutoLyricsWorkResult.interrupted) {
      return _recordFailed(songId, timeLimitFailureCode);
    }
    _waiting.insert(0, songId);
    if (result == AutoLyricsWorkResult.unavailable) _held = true;
  }

  /// Starts the rest after a job. The queue goes on by itself when it ends.
  void _rest(Duration duration) {
    _cooldown?.cancel();
    _cooldown = null;
    if (_disposed || duration <= Duration.zero) return;
    _cooldown = _timer(duration, () {
      _cooldown = null;
      _kick();
    });
  }

  Future<void> _recordCancelled(String songId) =>
      _recordFailed(songId, cancelledFailureCode);

  Future<void> _stopCancelled(AutoLyricsWorkToken token) async {
    if (token._release) {
      await statusStore.releasePending(token.songId);
    } else {
      await _recordCancelled(token.songId);
    }
  }

  /// A job finished. If it recorded nothing and the song is still waiting,
  /// detection runs again: a song that no longer misses lyrics loses its
  /// row. One that still misses them is recorded once as [noResultFailureCode],
  /// never left to run again in a loop.
  Future<void> _settle(String songId) async {
    final status = await statusStore.read(songId);
    if (status == null || status.state != AutoLyricsState.pending) return;
    await statusStore.detect([songId]);
    await _recordFailed(songId, noResultFailureCode);
  }

  /// Records a waiting song as failed; an outcome a job already recorded
  /// is kept as it is.
  Future<void> _recordFailed(String songId, String failureCode) async {
    final status = await statusStore.read(songId);
    if (status == null || status.state != AutoLyricsState.pending) return;
    await statusStore.recordOutcome(
      songId: songId,
      state: AutoLyricsState.failed,
      need: status.need,
      method: switch (status.need) {
        AutoLyricsNeed.timing => AutoLyricsMethod.alignment,
        AutoLyricsNeed.transcription => AutoLyricsMethod.transcription,
      },
      failureCode: failureCode,
    );
  }

  static void _log(String message, Object error, StackTrace stackTrace) {
    // Only the error's type: an engine error can name the user's files.
    developer.log(
      '$message (${error.runtimeType})',
      name: 'sonus.lyrics.auto_lyrics.work',
      level: 900,
      stackTrace: stackTrace,
    );
  }
}

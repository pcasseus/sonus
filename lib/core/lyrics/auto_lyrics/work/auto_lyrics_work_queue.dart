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
/// "Generate now" (owner decision round 2, 2026-12-15, §8.2):
/// [AutoLyricsWorkQueue.request] keeps a separate, first-in-first-out list
/// of songs the listener asked for. A requested song runs under
/// [AutoLyricsWorkPolicy.decideRequested] (charging and idle not
/// required) and only its own run does: automatic songs keep the full O6
/// policy, before, during and after it. Still one song at a time: a
/// request never preempts the song already running, it waits for it (and
/// for the cool-down after it). Requests run before automatic songs.
/// - Playback defers a request: it waits, or stops at its next step and
///   waits, and goes on when playback stops.
/// - Too warm or battery saver ends a request, waiting or running: it is
///   recorded once as failed ([tooWarmFailureCode],
///   [batterySaverFailureCode]) so the listener sees why; Try again is
///   offered. It is never retried automatically.
/// - The per-song time limit, cancellation and the cool-down are the same
///   as for automatic work.
///
/// Background results (SONUS_1_7_AUTOLYRICS_AL5.md §11):
/// [AutoLyricsWorkQueue.ingest] keeps a third list, of songs the
/// background work already recognised. Using a kept result runs no engine
/// (only the gate, the alignment and the store), so it follows
/// [AutoLyricsWorkPolicy.decideIngest]: AutoLyrics on and nothing playing.
/// It needs no rest before it and starts none after it. It runs after the
/// listener's requests and before automatic songs. A song whose kept
/// result turns out not to be usable leaves the list and waits as an
/// automatic song (its job reports [AutoLyricsWorkResult.unavailable];
/// the queue is not held).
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

/// Which list a run came from.
enum AutoLyricsWorkLane {
  /// The listener asked for it ("Generate now").
  requested,

  /// The background work already recognised it.
  ingest,

  /// Automatic work under O6.
  automatic,
}

/// Handed to a running job: whether it should stop at its next step.
class AutoLyricsWorkToken {
  AutoLyricsWorkToken._(this._queue, this.songId, this._startedAt, this.lane);

  final AutoLyricsWorkQueue _queue;
  final String songId;
  final DateTime _startedAt;

  /// The list this run came from; its policy decides when it stops.
  final AutoLyricsWorkLane lane;

  /// The listener asked for this song ("Generate now"): its run follows
  /// [AutoLyricsWorkPolicy.decideRequested].
  bool get requested => lane == AutoLyricsWorkLane.requested;
  bool _cancelled = false;

  /// Set by [AutoLyricsWorkQueue.cancelAll]: a stopped song returns to
  /// waiting instead of being recorded as cancelled.
  bool _release = false;

  /// Null while the job may go on. Reads the conditions and the clock live.
  AutoLyricsWorkStop? get stopReason {
    if (_cancelled) return AutoLyricsWorkStop.cancelled;
    final reason = _queue._stopReason(lane);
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
    Map<AutoLyricsNeed, AutoLyricsWorkJob> ingestJobs = const {},
    this.policy = const AutoLyricsWorkPolicy(),
    this.budget = const AutoLyricsWorkBudget(),
    DateTime Function()? now,
    Timer Function(Duration, void Function())? timer,
    this._onRecorded,
  }) : _jobs = Map.unmodifiable(jobs),
       _ingestJobs = Map.unmodifiable(ingestJobs),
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

  /// `failure_code` of a requested song ended because the device was too
  /// warm (waiting or running). Retryable on request, never automatically.
  static const String tooWarmFailureCode = 'deviceTooWarm';

  /// `failure_code` of a requested song ended because battery saver was on
  /// (waiting or running). Retryable on request, never automatically.
  static const String batterySaverFailureCode = 'batterySaver';

  final SqliteAutoLyricsStatusStore statusStore;
  final DeviceWorkSignals signals;
  final AutoLyricsWorkPolicy policy;
  final AutoLyricsWorkBudget budget;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function()) _timer;

  /// Told when the queue records an outcome for a song outside a job (a
  /// request ended by the device), so the Lyrics page can follow it.
  final void Function(String songId)? _onRecorded;

  /// The rest after a job; no song starts while it runs.
  Timer? _cooldown;

  /// The job for each need. A need with no job (transcription, until AL3
  /// has an engine) is not run: its song stays `pending`.
  final Map<AutoLyricsNeed, AutoLyricsWorkJob> _jobs;

  /// The job for each need that uses a kept background result and runs no
  /// engine ([ingest]).
  final Map<AutoLyricsNeed, AutoLyricsWorkJob> _ingestJobs;

  final List<String> _waiting = [];

  /// Songs the listener asked for ("Generate now"), in order.
  final List<String> _requested = [];

  /// Songs with a kept background result, in order.
  final List<String> _ingest = [];
  StreamSubscription<AutoLyricsWorkConditions>? _subscription;
  _Run? _current;
  Future<void>? _working;
  bool _paused = false;
  bool _held = false;
  bool _disposed = false;

  /// The policy's answer for the conditions now.
  AutoLyricsWorkDecision get decision => policy.decide(signals.current);

  /// The answer for a requested song ("Generate now") now.
  AutoLyricsWorkDecision get requestDecision =>
      policy.decideRequested(signals.current);

  /// The answer for using a kept background result now.
  AutoLyricsWorkDecision get ingestDecision =>
      policy.decideIngest(signals.current);

  bool get isPaused => _paused;

  /// Whether the queue is resting after a job before the next song.
  bool get isCoolingDown => _cooldown?.isActive ?? false;

  /// The song whose job is running, if any.
  String? get runningSongId => _current?.token.songId;

  /// Songs waiting, in the order they will run.
  List<String> get waiting => List.unmodifiable(_waiting);

  /// Songs the listener asked for that have not started yet (or stopped
  /// for playback), in the order they will run, before [waiting].
  List<String> get requested => List.unmodifiable(_requested);

  /// Songs with a kept background result that wait to be stored, in order.
  List<String> get ingesting => List.unmodifiable(_ingest);

  /// Whether the running song is one the listener asked for.
  bool get runningIsRequested => _current?.token.requested ?? false;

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
    if (runningSongId == songId ||
        _requested.contains(songId) ||
        _ingest.contains(songId)) {
      return true;
    }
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
    if (runningSongId != songId &&
        !_waiting.contains(songId) &&
        !_requested.contains(songId) &&
        !_ingest.contains(songId)) {
      first ? _waiting.insert(0, songId) : _waiting.add(songId);
    }
    _kick();
    return true;
  }

  /// "Generate now": queues [songId] as the listener's request. Waiting
  /// songs become `pending` as in [enqueue]; false for a song with no row
  /// or with an outcome. A requested song runs under
  /// [AutoLyricsWorkPolicy.decideRequested], after the song already
  /// running (never preempting it) and the cool-down, before automatic
  /// songs. A song that is running automatically when it is requested
  /// carries on; if it is stopped before it finishes, it goes on as the
  /// request.
  Future<bool> request(String songId) async {
    if (_disposed) return false;
    if (_requested.contains(songId)) return true;
    if (runningSongId == songId) {
      if (!runningIsRequested) _requested.add(songId);
      return true;
    }
    if (!_waiting.contains(songId) && !_ingest.contains(songId)) {
      final status = await statusStore.read(songId);
      if (status == null) return false;
      if (status.state == AutoLyricsState.none) {
        if (!await statusStore.markPending(songId)) return false;
      } else if (status.state != AutoLyricsState.pending) {
        return false;
      }
      if (_disposed) return false;
    }
    _waiting.remove(songId);
    _ingest.remove(songId);
    if (!_requested.contains(songId)) _requested.add(songId);
    _kick();
    return true;
  }

  /// Queues [songId] to use its kept background result (see the library
  /// comment): waiting songs become `pending` as in [enqueue]; false for a
  /// song with no row or with an outcome. A song already queued
  /// automatically moves to this list; a running or requested song is left
  /// where it is (its own run uses the kept result too).
  Future<bool> ingest(String songId) async {
    if (_disposed) return false;
    if (runningSongId == songId ||
        _requested.contains(songId) ||
        _ingest.contains(songId)) {
      return true;
    }
    if (!_waiting.contains(songId)) {
      final status = await statusStore.read(songId);
      if (status == null) return false;
      if (status.state == AutoLyricsState.none) {
        if (!await statusStore.markPending(songId)) return false;
      } else if (status.state != AutoLyricsState.pending) {
        return false;
      }
      if (_disposed) return false;
      if (runningSongId == songId || _requested.contains(songId)) return true;
    }
    _waiting.remove(songId);
    if (!_ingest.contains(songId)) _ingest.add(songId);
    _kick();
    return true;
  }

  /// Tries again after the engine was busy or unavailable (for example the
  /// background work held it): clears the hold and goes on.
  void wake() {
    if (_disposed) return;
    _held = false;
    _kick();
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
      _requested.remove(songId);
      run.token._cancelled = true;
      return run.done.future;
    }
    final removed =
        _waiting.remove(songId) |
        _requested.remove(songId) |
        _ingest.remove(songId);
    if (removed) await _recordCancelled(songId);
  }

  /// Stops all work, as when AutoLyrics is turned off: the running job
  /// stops at its next step, and every unfinished song returns to waiting
  /// (`none`) with no outcome recorded, so it can be queued again later.
  /// An outcome a job already recorded is kept.
  Future<void> cancelAll() async {
    final waiting = [..._requested, ..._ingest, ..._waiting];
    _waiting.clear();
    _requested.clear();
    _ingest.clear();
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

  /// Returns the automatic songs among [songIds] to waiting (`none`), as
  /// when the listener stops including the existing library: they leave
  /// the queue with no outcome recorded. One of them running automatically
  /// stops at its next step and returns to waiting too. Songs the listener
  /// asked for ([request]) are kept. Completes when that is done.
  Future<void> releaseAutomatic(Set<String> songIds) async {
    final released = [
      for (final id in [..._ingest, ..._waiting])
        if (songIds.contains(id)) id,
    ];
    _waiting.removeWhere(songIds.contains);
    _ingest.removeWhere(songIds.contains);
    final run = _current;
    final stopRunning =
        run != null &&
        !run.token.requested &&
        songIds.contains(run.token.songId) &&
        !_requested.contains(run.token.songId);
    if (stopRunning) {
      run.token
        .._cancelled = true
        .._release = true;
    }
    for (final songId in released) {
      await statusStore.releasePending(songId);
    }
    if (stopRunning) await run.done.future;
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

  AutoLyricsWorkStop? _stopReason(AutoLyricsWorkLane lane) {
    if (_disposed) return AutoLyricsWorkStop.disposed;
    if (_paused) return AutoLyricsWorkStop.paused;
    final allowed = switch (lane) {
      AutoLyricsWorkLane.requested => requestDecision.isAllowed,
      AutoLyricsWorkLane.ingest => ingestDecision.isAllowed,
      AutoLyricsWorkLane.automatic => decision.isAllowed,
    };
    if (!allowed) return AutoLyricsWorkStop.conditions;
    return null;
  }

  /// The failure a request is ended with when the device refuses it now;
  /// null when it may run or only has to wait (playback).
  String? get _requestRefusal => switch (requestDecision.block) {
    AutoLyricsWorkBlock.thermalThrottled => tooWarmFailureCode,
    AutoLyricsWorkBlock.batterySaver => batterySaverFailureCode,
    _ => null,
  };

  bool get _ready => _subscription != null && !_disposed && !_paused && !_held;

  bool get _requestReady =>
      _requested.isNotEmpty &&
      _stopReason(AutoLyricsWorkLane.requested) == null;

  bool get _automaticReady =>
      _waiting.isNotEmpty && _stopReason(AutoLyricsWorkLane.automatic) == null;

  /// A kept result needs no rest: no engine runs.
  bool get _ingestReady =>
      _ingest.isNotEmpty && _stopReason(AutoLyricsWorkLane.ingest) == null;

  /// The list the next run comes from, or null when nothing may start.
  AutoLyricsWorkLane? get _nextLane {
    if (!_ready) return null;
    if (!isCoolingDown && _requestReady) return AutoLyricsWorkLane.requested;
    if (_ingestReady) return AutoLyricsWorkLane.ingest;
    if (!isCoolingDown && _automaticReady) return AutoLyricsWorkLane.automatic;
    return null;
  }

  bool get _canWork => _nextLane != null;

  /// Waiting requests the device refuses are ended even while the queue
  /// rests, so the listener is told at once.
  bool get _requestsRefused =>
      _subscription != null &&
      !_disposed &&
      _requested.isNotEmpty &&
      _requestRefusal != null;

  void _kick() {
    if (_working != null || (!_canWork && !_requestsRefused)) return;
    _working = _work().whenComplete(() {
      _working = null;
      _kick();
    });
  }

  Future<void> _work() async {
    try {
      await _endRefusedRequests();
      for (var lane = _nextLane; lane != null; lane = _nextLane) {
        final songId = switch (lane) {
          AutoLyricsWorkLane.requested => _requested.removeAt(0),
          AutoLyricsWorkLane.ingest => _ingest.removeAt(0),
          AutoLyricsWorkLane.automatic => _waiting.removeAt(0),
        };
        final run = _Run(AutoLyricsWorkToken._(this, songId, _now(), lane));
        _current = run;
        try {
          await _runOne(run.token);
        } finally {
          _current = null;
          run.done.complete();
        }
        await _endRefusedRequests();
      }
    } catch (error, stackTrace) {
      // The status store failed: hold the queue until resume() or a change
      // of conditions rather than looping.
      _held = true;
      _log('AutoLyrics work stopped', error, stackTrace);
    }
  }

  /// Ends every waiting request while the device refuses requests (too
  /// warm, battery saver), recording why.
  Future<void> _endRefusedRequests() async {
    while (_requestsRefused) {
      final code = _requestRefusal!;
      final songId = _requested.removeAt(0);
      await _recordFailed(songId, code);
      _onRecorded?.call(songId);
    }
  }

  /// A stopped song goes back to the front of its own list.
  void _putBack(AutoLyricsWorkToken token) {
    final songId = token.songId;
    if (token.requested || _requested.contains(songId)) {
      if (!_requested.contains(songId)) _requested.insert(0, songId);
    } else if (token.lane == AutoLyricsWorkLane.ingest) {
      _ingest.insert(0, songId);
    } else {
      _waiting.insert(0, songId);
    }
  }

  Future<void> _runOne(AutoLyricsWorkToken token) async {
    final songId = token.songId;
    final status = await statusStore.read(songId);
    // Only a waiting song runs: an outcome is never re-run, and a song
    // that lost its row no longer misses anything.
    if (status == null || status.state != AutoLyricsState.pending) {
      _requested.remove(songId);
      return;
    }
    if (token._cancelled) return _stopCancelled(token);
    final ingesting = token.lane == AutoLyricsWorkLane.ingest;
    final job = ingesting ? _ingestJobs[status.need] : _jobs[status.need];
    if (job == null) {
      // No way to use a kept result for this need: it waits as an
      // automatic song.
      if (ingesting) _waiting.insert(0, songId);
      return;
    }
    if (token.shouldStop) {
      _putBack(token);
      return;
    }

    final AutoLyricsWorkResult result;
    try {
      result = await job.run(songId, token);
    } catch (error, stackTrace) {
      _log('AutoLyrics job failed', error, stackTrace);
      if (!ingesting) _rest(budget.cooldown);
      _requested.remove(songId);
      return _recordFailed(songId, jobErrorFailureCode);
    }
    final timedOut = token.stopReason == AutoLyricsWorkStop.timeLimit;
    if (!ingesting) {
      _rest(timedOut ? budget.cooldownAfterTimeLimit : budget.cooldown);
    }
    if (result == AutoLyricsWorkResult.finished) {
      _requested.remove(songId);
      return _settle(songId);
    }
    if (token._cancelled) return _stopCancelled(token);
    if (timedOut && result == AutoLyricsWorkResult.interrupted) {
      _requested.remove(songId);
      return _recordFailed(songId, timeLimitFailureCode);
    }
    final refusal = _requestRefusal;
    if (token.requested &&
        result == AutoLyricsWorkResult.interrupted &&
        refusal != null) {
      return _recordFailed(songId, refusal);
    }
    if (ingesting && result == AutoLyricsWorkResult.unavailable) {
      // The kept result was not usable: the song waits for a normal run.
      if (!_requested.contains(songId)) _waiting.insert(0, songId);
      return;
    }
    _putBack(token);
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

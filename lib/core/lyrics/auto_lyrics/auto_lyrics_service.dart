/// Sonus 1.7 AutoLyrics AL5: the pieces composed into one feature.
///
/// - **Off by default** (O6). Turning it on records the deferred,
///   resumable inventory of the existing library
///   ([AutoLyricsInventoryScan.begin]) and runs it a page at a time after
///   [scanDelay]; it only reads lyrics rows and never starts a batch.
/// - While it is on and the model is ready, waiting songs are handed to
///   the existing [AutoLyricsWorkQueue] a few at a time ([refillSize]):
///   alignment for songs with unsynchronised lyrics, transcription for
///   songs with none. The queue applies the O6 policy unchanged: charging,
///   idle, not playing, no battery saver, not throttled; one song at a
///   time; the per-song time limit; the cool-down; cooperative cancel.
/// - **Existing library** (owner decision round 2, §8.3): turning
///   AutoLyrics on never starts on the songs that were already in the
///   library. The inventory scan still records their need, but only songs
///   added afterwards are handed to the queue, unless the listener also
///   turns on [includeExisting] (off by default). "Existing" means a song
///   whose library row (`songs.created_at`) is not later than the moment
///   AutoLyrics was first turned on on this device
///   ([AutoLyricsPreferences.existingCutoffKey], written once, never
///   moved). Turning [includeExisting] off returns the existing songs the
///   queue holds to waiting, status kept.
/// - **Generate now** (owner decision round 2, §8.2): [generateNow] and
///   [tryAgain] are explicit one-song requests
///   ([AutoLyricsWorkQueue.request]): they run without charging or idle,
///   for any song, existing or not, but never during playback (they wait
///   for it to stop, [requestWaitOf]), never while the device is too warm
///   or in battery saver ([AutoLyricsRequestResult]), one song at a time,
///   with the same time limit and cancellation.
/// - [regenerate] and [cancel] go through the existing explicit paths
///   (`requestRegeneration`, the queue). Nothing is ever retried
///   automatically, a time limit included.
/// - Turning it off stops all work and returns unfinished songs to
///   waiting; lyrics already made stay.
///
/// - **Background work** (SONUS_1_7_AUTOLYRICS_AL5.md §11): the automatic
///   songs the queue holds are also handed to Android as a plan
///   ([AutoLyricsBackgroundScheduler.updatePlan]), so a WorkManager job can
///   recognise them under the same O6 conditions after Sonus went to the
///   background or was closed. What it recognised is kept on the device
///   and used here ([AutoLyricsWorkQueue.ingest]) through the same gate,
///   alignment and store; nothing is recognised twice. Requests ("Generate
///   now") stay in memory and are never handed over. Turning AutoLyrics off
///   cancels the background work and deletes what it kept.
///
/// **Not verified on a phone:** when Android actually runs the background
/// work (standby buckets, OEM restrictions), and its speed, memory and heat.
library;

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import 'auto_lyrics_inventory_scan.dart';
import 'auto_lyrics_status.dart';
import 'engine/asr_model_controller.dart';
import 'engine/asr_model_store.dart';
import 'settings/auto_lyrics_preferences.dart';
import 'sqlite_auto_lyrics_status_store.dart';
import 'work/auto_lyrics_device_signals.dart';
import 'work/auto_lyrics_work_budget.dart';
import 'work/auto_lyrics_work_policy.dart';
import 'work/auto_lyrics_work_queue.dart';
import 'work/background/auto_lyrics_background_results.dart';
import 'work/background/auto_lyrics_background_scheduler.dart';

/// The answer to "Generate now" or "Try again".
enum AutoLyricsRequestResult {
  /// Accepted: it starts now, or once playback stops or the song before it
  /// is done ([AutoLyricsService.requestWaitOf]).
  accepted,

  /// Refused: the device is too warm. Nothing changed.
  tooWarm,

  /// Refused: battery saver is on. Nothing changed.
  batterySaver,

  /// Not possible for this song now (AutoLyrics off, no model, or the song
  /// no longer waits). Nothing changed.
  unavailable,
}

/// Why a requested song has not started yet.
enum AutoLyricsRequestWait {
  /// Music is playing; it starts when playback stops.
  playback,

  /// Another song is being generated, or comes first.
  otherSong,

  /// The rest between songs.
  rest,

  /// About to start.
  starting,
}

class AutoLyricsService extends ChangeNotifier {
  AutoLyricsService({
    required this.statusStore,
    required this.preferences,
    required this.model,
    required this.scan,
    required this.signals,
    required Map<AutoLyricsNeed, AutoLyricsWorkJob> jobs,
    required this._refreshEngine,
    Map<AutoLyricsNeed, AutoLyricsWorkJob> ingestJobs = const {},
    this.background = const NoAutoLyricsBackgroundScheduler(),
    this.backgroundResults,
    this._backgroundEngine,
    this.budget = const AutoLyricsWorkBudget(),
    this.refillSize = 20,
    this.scanDelay = const Duration(seconds: 10),
    Timer Function(Duration, void Function())? timer,
    DateTime Function()? now,
  }) : _timer = timer ?? Timer.new,
       _now = now ?? DateTime.now {
    queue = AutoLyricsWorkQueue(
      statusStore: statusStore,
      signals: signals,
      budget: budget,
      timer: _timer,
      now: _now,
      onRecorded: _requestEnded,
      jobs: {
        for (final entry in jobs.entries)
          entry.key: _ObservedJob(entry.value, this),
      },
      ingestJobs: {
        for (final entry in ingestJobs.entries)
          entry.key: _ObservedJob(entry.value, this),
      },
    );
    model.addListener(_modelChanged);
  }

  final SqliteAutoLyricsStatusStore statusStore;
  final AutoLyricsPreferences preferences;
  final AsrModelController model;
  final AutoLyricsInventoryScan scan;
  final AutoLyricsDeviceSignals signals;

  /// The Android background work (none in tests unless given).
  final AutoLyricsBackgroundScheduler background;

  /// What the background work kept; null when there is none to use.
  final AutoLyricsBackgroundResults? backgroundResults;

  /// The run budget, also handed to the background work.
  final AutoLyricsWorkBudget budget;

  /// The verified model and settings for the background work; null when
  /// none is ready.
  final Future<AutoLyricsBackgroundEngine?> Function()? _backgroundEngine;

  /// The most songs handed to the background work at once.
  static const int backgroundPlanSize = 50;

  /// Songs handed to the queue at a time.
  final int refillSize;

  /// The wait before the inventory scan runs.
  final Duration scanDelay;

  late final AutoLyricsWorkQueue queue;
  final Future<bool> Function() _refreshEngine;
  final Timer Function(Duration, void Function()) _timer;
  final DateTime Function() _now;

  final _songChanges = StreamController<String>.broadcast();
  StreamSubscription<Object?>? _signalSubscription;
  StreamSubscription<void>? _backgroundSubscription;
  Future<void>? _publishing;
  bool _publishAgain = false;
  bool? _reportedPlaying;
  AutoLyricsBackgroundPlan? _lastPlan;
  Timer? _scanTimer;
  Future<void>? _refilling;
  bool _enabled = false;
  bool _started = false;
  bool _disposed = false;
  bool _modelWasReady = false;
  bool _includeExisting = false;
  String? _existingCutoff;

  /// Whether the listener turned AutoLyrics on.
  bool get enabled => _enabled;

  /// Whether the songs already in the library when AutoLyrics was first
  /// turned on are processed too. Off by default.
  bool get includeExisting => _includeExisting;

  /// The song whose lyrics are being made now, if any.
  String? get runningSongId => queue.runningSongId;

  /// Songs whose AutoLyrics status may have changed (a job started or
  /// ended, or the listener asked for something).
  Stream<String> get songChanges => _songChanges.stream;

  /// Reads the setting and the model, then follows the device. Call once.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _enabled = await _guard(preferences.readEnabled, fallback: false);
    _includeExisting = await _guard(
      preferences.readIncludeExisting,
      fallback: false,
    );
    _existingCutoff = await _guard(
      preferences.readExistingCutoff,
      fallback: null,
    );
    if (_enabled) await _recordExistingCutoff();
    signals.update(enabled: _enabled);
    await model.refresh();
    if (_disposed) return;
    _modelWasReady = model.isReady;
    if (model.isReady) await _guard(_refreshEngine, fallback: false);
    if (_disposed) return;
    _signalSubscription = signals.changes.listen((_) {
      _reportPlaying();
      _refill();
      // A request waiting for playback (or refused by the device) shows
      // why on the Lyrics page.
      if (queue.requested.isNotEmpty) _notify();
    });
    _backgroundSubscription = background.resultsChanged.listen((_) {
      unawaited(_offerResults());
      queue.wake();
    });
    _reportPlaying();
    queue.start();
    if (_enabled) {
      _scheduleScan();
      await _offerResults();
      _refill();
    } else {
      _publishPlan();
    }
    _notify();
  }

  /// Turns AutoLyrics on or off (the Settings switch).
  Future<void> setEnabled(bool enabled) async {
    if (_disposed || enabled == _enabled) return;
    _enabled = enabled;
    signals.update(enabled: enabled);
    _notify();
    if (!enabled) {
      // The background work is stopped before "off" is remembered: if Sonus
      // dies in between, the setting is still on and nothing ran unasked,
      // rather than off with a job WorkManager would restore.
      _lastPlan = null;
      await _guard(background.stopAll, fallback: null);
    }
    await preferences.writeEnabled(enabled);
    if (enabled) {
      await _recordExistingCutoff();
      await _guard(scan.begin, fallback: null);
      _scheduleScan();
      _refill();
    } else {
      _scanTimer?.cancel();
      _scanTimer = null;
      await queue.cancelAll();
    }
  }

  /// Includes the existing library, or stops including it (the Settings
  /// switch). Off: the existing songs the queue holds, waiting or running
  /// automatically, return to waiting with their status kept; songs the
  /// listener asked for carry on.
  Future<void> setIncludeExisting(bool include) async {
    if (_disposed || include == _includeExisting) return;
    _includeExisting = include;
    _notify();
    if (!include) {
      // As for "off": the background plan loses the existing songs before
      // the choice is remembered.
      _publishPlan();
      await planPublished;
    }
    await preferences.writeIncludeExisting(include);
    // A refill that began under the other setting ends first (it stops
    // early when it sees the change).
    await _refilling;
    if (!include) {
      final held = {...queue.waiting, ...queue.ingesting, ?queue.runningSongId};
      final cutoff = _existingCutoff;
      final added = cutoff == null
          ? const <String>{}
          : await _guard(
              () => statusStore.songsAddedAfter(held, cutoff),
              fallback: const <String>{},
            );
      await queue.releaseAutomatic(held.difference(added));
    }
    _refill();
    _publishPlan();
  }

  /// Records when AutoLyrics was first turned on, once. A library scanned
  /// before this was recorded (an earlier build) uses the moment the scan
  /// was requested, which is the same moment.
  Future<void> _recordExistingCutoff() async {
    if (_existingCutoff != null) return;
    final progress = await _guard(scan.progressStore.read, fallback: null);
    final stamp = progress?.startedAt ?? _now().toUtc().toIso8601String();
    _existingCutoff = stamp;
    await _guard(() => preferences.writeExistingCutoff(stamp), fallback: null);
  }

  /// Whether [songId] belongs to the existing library (it was in the
  /// library when AutoLyrics was first turned on). Unknown counts as
  /// existing, so nothing starts on a guess.
  Future<bool> isExistingSong(String songId) async {
    final cutoff = _existingCutoff;
    if (cutoff == null) return true;
    final added = await _guard(
      () => statusStore.songsAddedAfter([songId], cutoff),
      fallback: const <String>{},
    );
    return !added.contains(songId);
  }

  Future<AutoLyricsStatus?> statusOf(String songId) => statusStore.read(songId);

  bool isRunning(String songId) => queue.runningSongId == songId;

  /// Why a song the listener asked for has not started; null when it is
  /// running or was not asked for.
  AutoLyricsRequestWait? requestWaitOf(String songId) {
    if (queue.runningSongId == songId) return null;
    final requested = queue.requested;
    if (!requested.contains(songId)) return null;
    if (queue.requestDecision.block == AutoLyricsWorkBlock.playing) {
      return AutoLyricsRequestWait.playback;
    }
    if (queue.runningSongId != null || requested.first != songId) {
      return AutoLyricsRequestWait.otherSong;
    }
    if (queue.isCoolingDown) return AutoLyricsRequestWait.rest;
    return AutoLyricsRequestWait.starting;
  }

  /// "Generate now": an immediate attempt for one waiting song, existing
  /// or not, without the charging and idle conditions. Refused while the
  /// device is too warm or in battery saver; waits while music plays.
  Future<AutoLyricsRequestResult> generateNow(String songId) async {
    final refusal = _refusal();
    if (refusal != null) return refusal;
    final queued = await queue.request(songId);
    _emit(songId);
    _notify();
    // A requested song is never handed to the background work.
    _publishPlan();
    return queued
        ? AutoLyricsRequestResult.accepted
        : AutoLyricsRequestResult.unavailable;
  }

  AutoLyricsRequestResult? _refusal() {
    if (!_enabled || !model.isReady) return AutoLyricsRequestResult.unavailable;
    return switch (queue.requestDecision.block) {
      AutoLyricsWorkBlock.thermalThrottled => AutoLyricsRequestResult.tooWarm,
      AutoLyricsWorkBlock.batterySaver => AutoLyricsRequestResult.batterySaver,
      AutoLyricsWorkBlock.notEnabled => AutoLyricsRequestResult.unavailable,
      _ => null,
    };
  }

  /// "Cancel": a running or waiting song is recorded as cancelled
  /// ("Generating was stopped."), so it is not started again until the
  /// listener asks.
  Future<void> cancel(String songId) async {
    await _guard(() => background.cancelSong(songId), fallback: null);
    await _discardBackground(songId);
    if (queue.runningSongId == songId ||
        queue.waiting.contains(songId) ||
        queue.ingesting.contains(songId)) {
      await queue.cancel(songId);
    } else {
      final status = await statusStore.read(songId);
      if (status != null && !status.state.isOutcome) {
        await statusStore.recordOutcome(
          songId: songId,
          state: AutoLyricsState.failed,
          need: status.need,
          method: switch (status.need) {
            AutoLyricsNeed.timing => AutoLyricsMethod.alignment,
            AutoLyricsNeed.transcription => AutoLyricsMethod.transcription,
          },
          failureCode: AutoLyricsWorkQueue.cancelledFailureCode,
        );
      }
    }
    _emit(songId);
    _publishPlan();
  }

  /// "Try again" after a failure (a time limit included): the explicit
  /// retry path, then the same immediate attempt as [generateNow]. A
  /// refusal changes nothing, so the failure and its reason stay.
  Future<AutoLyricsRequestResult> tryAgain(String songId) async {
    final refusal = _refusal();
    if (refusal != null) return refusal;
    final retried = await statusStore.requestRetry(songId);
    // Try again means a new run, never a kept one.
    if (retried) await _discardBackground(songId);
    if (!retried) {
      _emit(songId);
      return AutoLyricsRequestResult.unavailable;
    }
    return generateNow(songId);
  }

  /// "Regenerate lyrics" / "Regenerate timing", after the listener
  /// confirmed: removes the generated result and queues the song again.
  /// False when the lyrics are no longer Sonus's own.
  Future<bool> regenerate(String songId) async {
    final requested = await statusStore.requestRegeneration(songId);
    if (requested) await _discardBackground(songId);
    if (requested && _enabled) await queue.enqueue(songId, first: true);
    _emit(songId);
    return requested;
  }

  /// Downloads the model; the listener agreed in the consent dialog.
  Future<AsrModelDownloadResult?> downloadModel({bool allowMetered = false}) =>
      model.download(allowMetered: allowMetered);

  void cancelModelDownload() => model.cancel();

  /// Removes the model: work stops first, and nothing runs until it is
  /// downloaded again. Lyrics already made are kept.
  Future<void> removeModel() async {
    await queue.pause();
    try {
      await model.remove();
    } finally {
      await _guard(_refreshEngine, fallback: false);
      queue.resume();
      _publishPlan();
    }
  }

  void _modelChanged() {
    final ready = model.isReady;
    if (ready == _modelWasReady) return;
    _modelWasReady = ready;
    if (!_started) return;
    if (!ready) {
      _publishPlan();
      return;
    }
    unawaited(() async {
      await _guard(_refreshEngine, fallback: false);
      if (_disposed) return;
      queue.resume();
      await _offerResults();
      _refill();
    }());
  }

  void _scheduleScan() {
    _scanTimer?.cancel();
    _scanTimer = _timer(scanDelay, () {
      _scanTimer = null;
      unawaited(_runScan());
    });
  }

  Future<void> _runScan() async {
    final run = await _guard(
      () => scan.resume(shouldPause: () => !_enabled || _disposed),
      fallback: null,
    );
    if (run?.stop == AutoLyricsScanStop.complete) _refill();
  }

  /// Hands waiting songs to the queue when none wait in it (the running
  /// song, if any, is not queued twice).
  void _refill() {
    if (_refilling != null) return;
    _refilling = _refillOnce().whenComplete(() => _refilling = null);
  }

  Future<void> _refillOnce() async {
    try {
      await _fillQueue();
    } finally {
      _publishPlan();
    }
  }

  Future<void> _fillQueue() async {
    if (_disposed || !_enabled || !model.isReady) return;
    if (queue.waiting.isNotEmpty) return;
    final cutoff = _existingCutoff;
    // Without the existing library, only songs added since AutoLyrics was
    // first turned on; with no recorded moment, none (nothing on a guess).
    if (!_includeExisting && cutoff == null) return;
    final include = _includeExisting;
    final ids = await _guard(
      () => statusStore.waitingSongIds(
        limit: refillSize,
        addedAfter: _includeExisting ? null : cutoff,
      ),
      fallback: const <String>[],
    );
    for (final id in ids) {
      if (_disposed || !_enabled || include != _includeExisting) return;
      await _guard(() => queue.enqueue(id), fallback: false);
    }
  }

  void _requestEnded(String songId) {
    _emit(songId);
    _notify();
  }

  void _jobStarted(String songId) {
    _emit(songId);
    _notify();
    // The queue may have just taken its last song: line up the next ones.
    _refill();
  }

  void _jobEnded(String songId) {
    _emit(songId);
    _notify();
    unawaited(_settleBackground(songId));
    _refill();
  }

  /// Uses what the background work kept: each song with a result that
  /// still waits goes to the queue's ingest list (the existing-library rule
  /// applies as for automatic work); results of songs that no longer wait
  /// are deleted.
  Future<void> _offerResults() async {
    final results = backgroundResults;
    if (results == null || _disposed || !_enabled || !model.isReady) return;
    final ids = await _guard(results.songIds, fallback: const <String>{});
    if (ids.isEmpty) return;
    final cutoff = _existingCutoff;
    final allowed = _includeExisting
        ? ids
        : cutoff == null
        ? const <String>{}
        : await _guard(
            () => statusStore.songsAddedAfter(ids, cutoff),
            fallback: const <String>{},
          );
    for (final id in ids) {
      if (_disposed || !_enabled) return;
      if (!allowed.contains(id)) {
        // An existing song the listener has not included: kept for when
        // it is included or asked for, unless it no longer waits.
        final status = await _guard(() => statusStore.read(id), fallback: null);
        if (status == null || status.state.isOutcome) {
          await _discardBackground(id);
        }
        continue;
      }
      final queued = await _guard(() => queue.ingest(id), fallback: false);
      if (!queued) await _discardBackground(id);
    }
  }

  Future<void> _settleBackground(String songId) async {
    if (backgroundResults != null) {
      final status = await _guard(
        () => statusStore.read(songId),
        fallback: null,
      );
      if (status == null || status.state.isOutcome) {
        await _discardBackground(songId);
      }
    }
    _publishPlan();
  }

  Future<void> _discardBackground(String songId) async {
    final results = backgroundResults;
    if (results == null) return;
    await _guard(() => results.discard(songId), fallback: null);
  }

  void _reportPlaying() {
    final playing = signals.current.playing;
    if (playing == _reportedPlaying) return;
    _reportedPlaying = playing;
    unawaited(_guard(() => background.reportPlaying(playing), fallback: null));
  }

  /// Hands the automatic songs the queue holds (the running one first) to
  /// the background work, or nothing when AutoLyrics is off or no model is
  /// ready. One publish at a time; a change while one runs publishes again.
  void _publishPlan() {
    if (_disposed) return;
    if (_publishing != null) {
      _publishAgain = true;
      return;
    }
    _publishing = _publishPlanOnce().whenComplete(() {
      _publishing = null;
      if (_publishAgain) {
        _publishAgain = false;
        _publishPlan();
      }
    });
  }

  /// Completes when the last plan was handed over (tests).
  @visibleForTesting
  Future<void> get planPublished async {
    while (_publishing != null) {
      await _publishing;
    }
  }

  Future<void> _publishPlanOnce() async {
    final engineOf = _backgroundEngine;
    final engine = _enabled && model.isReady && engineOf != null
        ? await _guard(engineOf, fallback: null)
        : null;
    if (_disposed) return;
    var songs = const <AutoLyricsBackgroundSong>[];
    if (engine != null) {
      final running = queue.runningIsRequested ? null : queue.runningSongId;
      var ids = [?running, ...queue.waiting].take(backgroundPlanSize).toList();
      if (!_includeExisting) {
        // The existing library needs its own opt-in (§8.2): whatever put an
        // existing song in the queue, it is never handed to the background.
        final cutoff = _existingCutoff;
        final added = cutoff == null
            ? const <String>{}
            : await _guard(
                () => statusStore.songsAddedAfter(ids, cutoff),
                fallback: const <String>{},
              );
        ids = [
          for (final id in ids)
            if (added.contains(id)) id,
        ];
      }
      final bindings = await _guard(
        () => statusStore.audioBindings(ids),
        fallback: const <String, AutoLyricsAudioBinding>{},
      );
      songs = [
        for (final id in ids)
          if (bindings[id] case final binding?)
            AutoLyricsBackgroundSong(
              songId: id,
              audioPath: binding.path,
              audioSignature: binding.signature,
            ),
      ];
    }
    final plan = AutoLyricsBackgroundPlan(
      engine: engine,
      songs: songs,
      perSong: budget.perSong,
      cooldown: budget.cooldown,
      cooldownAfterTimeLimit: budget.cooldownAfterTimeLimit,
    );
    if (_disposed || plan == _lastPlan) return;
    _lastPlan = plan;
    await _guard(() => background.updatePlan(plan), fallback: null);
  }

  Future<T> _guard<T>(
    Future<T> Function() action, {
    required T fallback,
  }) async {
    try {
      return await action();
    } on Object catch (error, stackTrace) {
      developer.log(
        'AutoLyrics step failed (${error.runtimeType})',
        name: 'sonus.lyrics.auto_lyrics',
        level: 900,
        stackTrace: stackTrace,
      );
      return fallback;
    }
  }

  void _emit(String songId) {
    if (!_songChanges.isClosed) _songChanges.add(songId);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Stops following the device; a running song stops at its next step
  /// and stays waiting.
  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    _scanTimer?.cancel();
    model.removeListener(_modelChanged);
    await _signalSubscription?.cancel();
    await _backgroundSubscription?.cancel();
    // The background work is left as it is: it goes on after Sonus closes.
    await queue.dispose();
    await signals.dispose();
    await _songChanges.close();
    model.dispose();
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

/// A job that tells the service when it starts and ends, so the Lyrics
/// page can follow the song it shows.
class _ObservedJob implements AutoLyricsWorkJob {
  _ObservedJob(this.inner, this.service);

  final AutoLyricsWorkJob inner;
  final AutoLyricsService service;

  @override
  Future<AutoLyricsWorkResult> run(
    String songId,
    AutoLyricsWorkToken token,
  ) async {
    service._jobStarted(songId);
    try {
      return await inner.run(songId, token);
    } finally {
      service._jobEnded(songId);
    }
  }
}

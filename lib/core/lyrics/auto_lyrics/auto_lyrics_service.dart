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
/// - The listener's requests ([generateNow], [tryAgain], [regenerate],
///   [cancel]) go through the existing explicit paths
///   (`requestRetry`, `requestRegeneration`, the queue). Nothing is ever
///   retried automatically, a time limit included.
/// - Turning it off stops all work and returns unfinished songs to
///   waiting; lyrics already made stay.
///
/// **Not verified on a phone:** whether work runs while Sonus is in the
/// background. Android may suspend a backgrounded app that is not playing,
/// so in practice work may only run while the process is kept alive. No
/// WorkManager job exists. Device QA has to establish this.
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
import 'work/auto_lyrics_work_queue.dart';

class AutoLyricsService extends ChangeNotifier {
  AutoLyricsService({
    required this.statusStore,
    required this.preferences,
    required this.model,
    required this.scan,
    required this.signals,
    required Map<AutoLyricsNeed, AutoLyricsWorkJob> jobs,
    required this._refreshEngine,
    AutoLyricsWorkBudget budget = const AutoLyricsWorkBudget(),
    this.refillSize = 20,
    this.scanDelay = const Duration(seconds: 10),
    Timer Function(Duration, void Function())? timer,
  }) : _timer = timer ?? Timer.new {
    queue = AutoLyricsWorkQueue(
      statusStore: statusStore,
      signals: signals,
      budget: budget,
      timer: _timer,
      jobs: {
        for (final entry in jobs.entries)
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

  /// Songs handed to the queue at a time.
  final int refillSize;

  /// The wait before the inventory scan runs.
  final Duration scanDelay;

  late final AutoLyricsWorkQueue queue;
  final Future<bool> Function() _refreshEngine;
  final Timer Function(Duration, void Function()) _timer;

  final _songChanges = StreamController<String>.broadcast();
  StreamSubscription<Object?>? _signalSubscription;
  Timer? _scanTimer;
  Future<void>? _refilling;
  bool _enabled = false;
  bool _started = false;
  bool _disposed = false;
  bool _modelWasReady = false;

  /// Whether the listener turned AutoLyrics on.
  bool get enabled => _enabled;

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
    signals.update(enabled: _enabled);
    await model.refresh();
    if (_disposed) return;
    _modelWasReady = model.isReady;
    if (model.isReady) await _guard(_refreshEngine, fallback: false);
    if (_disposed) return;
    _signalSubscription = signals.changes.listen((_) => _refill());
    queue.start();
    if (_enabled) {
      _scheduleScan();
      _refill();
    }
    _notify();
  }

  /// Turns AutoLyrics on or off (the Settings switch).
  Future<void> setEnabled(bool enabled) async {
    if (_disposed || enabled == _enabled) return;
    _enabled = enabled;
    signals.update(enabled: enabled);
    _notify();
    await preferences.writeEnabled(enabled);
    if (enabled) {
      await _guard(scan.begin, fallback: null);
      _scheduleScan();
      _refill();
    } else {
      _scanTimer?.cancel();
      _scanTimer = null;
      await queue.cancelAll();
    }
  }

  Future<AutoLyricsStatus?> statusOf(String songId) => statusStore.read(songId);

  bool isRunning(String songId) => queue.runningSongId == songId;

  /// "Generate now": puts a waiting song first. It still runs only when
  /// the O6 conditions hold. False when the song is not waiting.
  Future<bool> generateNow(String songId) async {
    if (!_enabled) return false;
    final queued = await queue.enqueue(songId, first: true);
    _emit(songId);
    return queued;
  }

  /// "Cancel": a running or waiting song is recorded as cancelled
  /// ("Generating was stopped."), so it is not started again until the
  /// listener asks.
  Future<void> cancel(String songId) async {
    if (queue.runningSongId == songId || queue.waiting.contains(songId)) {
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
  }

  /// "Try again" after a failure (a time limit included): the explicit
  /// retry path. False when the song cannot be retried.
  Future<bool> tryAgain(String songId) async {
    final retried = await statusStore.requestRetry(songId);
    if (retried && _enabled) await queue.enqueue(songId, first: true);
    _emit(songId);
    return retried;
  }

  /// "Regenerate lyrics" / "Regenerate timing", after the listener
  /// confirmed: removes the generated result and queues the song again.
  /// False when the lyrics are no longer Sonus's own.
  Future<bool> regenerate(String songId) async {
    final requested = await statusStore.requestRegeneration(songId);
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
    }
  }

  void _modelChanged() {
    final ready = model.isReady;
    if (ready == _modelWasReady) return;
    _modelWasReady = ready;
    if (!ready || !_started) return;
    unawaited(() async {
      await _guard(_refreshEngine, fallback: false);
      if (_disposed) return;
      queue.resume();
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
    if (_disposed || !_enabled || !model.isReady) return;
    if (queue.waiting.isNotEmpty) return;
    final ids = await _guard(
      () => statusStore.waitingSongIds(limit: refillSize),
      fallback: const <String>[],
    );
    for (final id in ids) {
      if (_disposed || !_enabled) return;
      await _guard(() => queue.enqueue(id), fallback: false);
    }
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
    _refill();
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

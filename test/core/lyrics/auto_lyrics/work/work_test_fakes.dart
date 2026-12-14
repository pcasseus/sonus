// Fakes for the AutoLyrics work queue tests: device signals the test sets,
// and a job made of steps that keeps its own checkpoint per song.
import 'dart:async';

import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_policy.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/device_work_signals.dart';

/// Every condition O6 asks for.
const allowedConditions = AutoLyricsWorkConditions(
  enabled: true,
  charging: true,
  idle: true,
);

class FakeDeviceWorkSignals implements DeviceWorkSignals {
  FakeDeviceWorkSignals([this._current = allowedConditions]);

  AutoLyricsWorkConditions _current;
  final _changes = StreamController<AutoLyricsWorkConditions>.broadcast(
    sync: true,
  );

  @override
  AutoLyricsWorkConditions get current => _current;

  @override
  Stream<AutoLyricsWorkConditions> get changes => _changes.stream;

  void set(AutoLyricsWorkConditions conditions) {
    _current = conditions;
    _changes.add(conditions);
  }

  Future<void> close() => _changes.close();
}

/// A job of [steps] steps per song. Between steps it checks the token;
/// its checkpoint survives an interruption, so a run picks up where the
/// last one stopped. On the last step it records [outcome] through the
/// real status store, or throws [error].
class FakeStepJob implements AutoLyricsWorkJob {
  FakeStepJob({
    required this.store,
    this.steps = 3,
    this.outcome = AutoLyricsState.withheld,
    this.error,
    this.onStep,
  });

  final SqliteAutoLyricsStatusStore store;
  final int steps;
  final AutoLyricsState outcome;
  final Object? error;

  /// Called before each step runs, with the song and the step (from 0).
  final FutureOr<void> Function(String songId, int step)? onStep;

  final Map<String, int> checkpoint = {};
  final List<String> runs = [];
  final List<String> stepsDone = [];
  final List<AutoLyricsWorkStop?> stopsSeen = [];
  int _running = 0;
  int maxConcurrent = 0;

  @override
  Future<AutoLyricsWorkResult> run(
    String songId,
    AutoLyricsWorkToken token,
  ) async {
    runs.add(songId);
    _running++;
    if (_running > maxConcurrent) maxConcurrent = _running;
    try {
      var step = checkpoint[songId] ?? 0;
      while (step < steps) {
        await onStep?.call(songId, step);
        // Real work would happen here; give other events a turn.
        await Future<void>.delayed(Duration.zero);
        if (token.shouldStop) {
          stopsSeen.add(token.stopReason);
          return AutoLyricsWorkResult.interrupted;
        }
        step++;
        checkpoint[songId] = step;
        stepsDone.add('$songId:$step');
      }
      if (error != null) throw error!;
      await store.recordOutcome(
        songId: songId,
        state: outcome,
        need: AutoLyricsNeed.timing,
        method: AutoLyricsMethod.alignment,
        failureCode: outcome == AutoLyricsState.failed ? 'fakeFailure' : null,
      );
      return AutoLyricsWorkResult.finished;
    } finally {
      _running--;
    }
  }
}

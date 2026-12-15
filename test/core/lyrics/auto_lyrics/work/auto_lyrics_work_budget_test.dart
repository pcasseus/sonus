// Sonus 1.7 AutoLyrics: the per-song run budget and the cool-down between
// songs, with a controlled clock and controlled timers over the real status
// store. Disposable in-memory databases and invented text only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_budget.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';

import '../../../../support/library_seed.dart';
import 'work_test_fakes.dart';

const _a = 'song-a';
const _b = 'song-b';

const _budget = AutoLyricsWorkBudget(
  perSong: Duration(minutes: 5),
  cooldown: Duration(minutes: 2),
  cooldownAfterTimeLimit: Duration(minutes: 15),
);

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late SqliteAutoLyricsStatusStore store;
  late FakeDeviceWorkSignals signals;
  late AutoLyricsWorkQueue queue;
  // Set only when a test builds a queue, so tear-down always closes the
  // database even for tests that need none.
  AutoLyricsWorkQueue? built;
  late List<_FakeTimer> timers;
  var clock = DateTime.utc(2026, 12, 14, 2);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 14, 2);
    timers = [];
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    // Two songs with legacy plain text: each needs timing.
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    store = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
    await store.detect([_a, _b]);
    signals = FakeDeviceWorkSignals();
  });

  tearDown(() async {
    await built?.dispose();
    built = null;
    await signals.close();
    await app.close();
  });

  AutoLyricsWorkQueue makeQueue(
    FakeStepJob job, {
    AutoLyricsWorkBudget budget = _budget,
  }) => built = queue = AutoLyricsWorkQueue(
    statusStore: store,
    signals: signals,
    jobs: {AutoLyricsNeed.timing: job},
    budget: budget,
    now: () => clock,
    timer: (duration, callback) {
      final timer = _FakeTimer(duration, callback);
      timers.add(timer);
      return timer;
    },
  );

  Future<void> startWith(List<String> songs) async {
    for (final id in songs) {
      expect(await queue.enqueue(id), isTrue, reason: id);
    }
    queue.start();
    await pumpEventQueue();
    await queue.settled;
  }

  Future<void> settle() async {
    await pumpEventQueue();
    await queue.settled;
  }

  /// A job whose every step takes [perStep] of clock time.
  FakeStepJob slowJob({int steps = 3, required Duration perStep}) =>
      FakeStepJob(
        store: store,
        steps: steps,
        onStep: (songId, step) => clock = clock.add(perStep),
      );

  test('the defaults are the conservative D6-A values', () {
    const budget = AutoLyricsWorkBudget();
    expect(budget.perSong, const Duration(minutes: 5));
    expect(budget.cooldown, const Duration(minutes: 2));
    expect(budget.cooldownAfterTimeLimit, const Duration(minutes: 15));
  });

  group('per-song time limit', () {
    test('a job past its budget is stopped at its next step and recorded '
        'once as a time limit, never run again', () async {
      final job = slowJob(steps: 5, perStep: const Duration(minutes: 2));
      makeQueue(job);
      await startWith([_a]);

      expect(job.stopsSeen, [AutoLyricsWorkStop.timeLimit]);
      expect(job.stepsDone, ['$_a:1', '$_a:2']);
      final a = (await store.read(_a))!;
      expect(a.state, AutoLyricsState.failed);
      expect(a.failureCode, AutoLyricsWorkQueue.timeLimitFailureCode);
      expect(a.attempts, 1);

      expect(await queue.enqueue(_a), isFalse);
      for (final timer in List.of(timers)) {
        timer.fire();
      }
      await settle();
      expect(job.runs, [_a]);
    });

    test('a time limit is a distinct, retryable reason, not a '
        'transcription failure, and stores nothing', () async {
      final before = await db.query(DatabaseTables.trackLyrics);
      final job = slowJob(steps: 5, perStep: const Duration(minutes: 2));
      makeQueue(job);
      await startWith([_a]);

      final a = (await store.read(_a))!;
      expect(a.isTimedOut, isTrue);
      expect(a.canRetryOnRequest, isTrue);
      expect(a.confidence, isNull);
      expect(a.qualityTier, isNull);
      expect(await db.query(DatabaseTables.trackLyrics), before);
    });

    test('a timed-out song is never queued again automatically, only on '
        'the listener\'s explicit retry', () async {
      final job = slowJob(steps: 5, perStep: const Duration(minutes: 2));
      makeQueue(job);
      await startWith([_a]);
      expect(await queue.enqueue(_a), isFalse);
      for (final timer in List.of(timers)) {
        timer.fire();
      }
      await settle();
      expect(job.runs, [_a]);

      // The listener asks again.
      expect(await store.requestRetry(_a), isTrue);
      final waiting = (await store.read(_a))!;
      expect(waiting.state, AutoLyricsState.none);
      expect(waiting.failureCode, isNull);
      expect(waiting.attempts, 1);
      expect(await queue.enqueue(_a), isTrue);
      await settle();
      expect(job.runs, [_a, _a]);
    });

    test('an explicit retry is refused for results that are not failures, '
        'and never touches lyrics', () async {
      final before = await db.query(DatabaseTables.trackLyrics);
      for (final state in [
        AutoLyricsState.withheld,
        AutoLyricsState.skippedInstrumental,
      ]) {
        await store.recordOutcome(
          songId: _a,
          state: state,
          need: AutoLyricsNeed.timing,
          method: AutoLyricsMethod.alignment,
        );
        expect(await store.requestRetry(_a), isFalse, reason: state.name);
        expect((await store.read(_a))!.state, state);
      }
      expect(await store.requestRetry(_b), isFalse); // still waiting
      expect(await db.query(DatabaseTables.trackLyrics), before);
    });

    test('an explicit retry of a song that no longer misses lyrics removes '
        'its row instead of queueing it', () async {
      final job = slowJob(steps: 5, perStep: const Duration(minutes: 2));
      makeQueue(job);
      await startWith([_a]);
      await db.update(
        DatabaseTables.trackLyrics,
        {
          'synced_text': '[00:01.00]Invented line',
          'synced_source': 'user',
          'synced_user_edited_at': '2026-12-01T00:00:00.000Z',
        },
        where: 'song_id = ?',
        whereArgs: [_a],
      );
      expect(await store.requestRetry(_a), isFalse);
      expect(await store.read(_a), isNull);
      final lyrics = (await db.query(
        DatabaseTables.trackLyrics,
        where: 'song_id = ?',
        whereArgs: [_a],
      )).single;
      expect(lyrics['synced_source'], 'user');
    });

    test('a job within its budget finishes normally', () async {
      final job = slowJob(perStep: const Duration(minutes: 1));
      makeQueue(job);
      await startWith([_a]);
      expect(job.stopsSeen, isEmpty);
      expect((await store.read(_a))!.state, AutoLyricsState.withheld);
    });

    test('each run has its own budget: a song stopped by the conditions '
        'starts afresh when they return', () async {
      late final FakeStepJob job;
      job = FakeStepJob(
        store: store,
        steps: 3,
        onStep: (id, step) {
          clock = clock.add(const Duration(minutes: 2));
          if (step == 1 && job.runs.length == 1) {
            signals.set(allowedConditions.copyWith(idle: false));
          }
        },
      );
      makeQueue(job);
      await startWith([_a]);
      expect(job.stopsSeen, [AutoLyricsWorkStop.conditions]);
      expect((await store.read(_a))!.state, AutoLyricsState.pending);

      // Later, with the conditions back and the rest over, the remaining
      // steps fit in a fresh budget.
      clock = clock.add(const Duration(hours: 1));
      for (final timer in List.of(timers)) {
        timer.fire();
      }
      signals.set(allowedConditions);
      await settle();
      expect(job.runs, [_a, _a]);
      expect((await store.read(_a))!.state, AutoLyricsState.withheld);
    });
  });

  group('cool-down', () {
    test('after a job the next song waits for the rest to end', () async {
      final job = FakeStepJob(store: store, steps: 1);
      makeQueue(job);
      await startWith([_a, _b]);

      expect(job.runs, [_a]);
      expect(queue.isCoolingDown, isTrue);
      expect(timers.single.duration, const Duration(minutes: 2));
      expect(queue.waiting, [_b]);

      timers.single.fire();
      await settle();
      expect(job.runs, [_a, _b]);
    });

    test('after a time limit the rest is the longer one', () async {
      final job = slowJob(steps: 5, perStep: const Duration(minutes: 3));
      makeQueue(job);
      await startWith([_a, _b]);
      expect(job.runs, [_a]);
      expect(timers.single.duration, const Duration(minutes: 15));
      expect(queue.waiting, [_b]);
    });

    test('a failing job is followed by the rest too', () async {
      final job = FakeStepJob(store: store, steps: 1, error: StateError('x'));
      makeQueue(job);
      await startWith([_a, _b]);
      expect(job.runs, [_a]);
      expect(queue.isCoolingDown, isTrue);
    });

    test('resume does not cut the rest short', () async {
      final job = FakeStepJob(store: store, steps: 1);
      makeQueue(job);
      await startWith([_a, _b]);
      await queue.pause();
      queue.resume();
      await settle();
      expect(job.runs, [_a]);
      expect(queue.isCoolingDown, isTrue);
    });

    test('dispose cancels the rest; nothing starts afterwards', () async {
      final job = FakeStepJob(store: store, steps: 1);
      makeQueue(job);
      await startWith([_a, _b]);
      final rest = timers.single;
      await queue.dispose();
      expect(rest.isActive, isFalse);
      rest.fire();
      await pumpEventQueue();
      expect(job.runs, [_a]);
    });

    test('with no rest configured the next song starts at once', () async {
      final job = FakeStepJob(store: store, steps: 1);
      makeQueue(job, budget: AutoLyricsWorkBudget.unlimitedForTesting);
      await startWith([_a, _b]);
      expect(job.runs, [_a, _b]);
      expect(timers, isEmpty);
    });
  });
}

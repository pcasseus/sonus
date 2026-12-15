// Sonus 1.7 AutoLyrics, owner decisions round 2 (2026-12-15, §8.2, §8.3):
// "Generate now" requests in the work queue (charging and idle not
// required; playback, thermal, battery saver, the time limit, cancellation
// and one-at-a-time kept; automatic work unchanged), and returning the
// existing library's automatic songs to waiting. Fake device signals, a
// fake clock and fake step jobs over the real status store. Disposable
// in-memory databases and invented text only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_budget.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_policy.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';

import '../../../../support/library_seed.dart';
import 'work_test_fakes.dart';

const _a = 'song-a';
const _b = 'song-b';
const _c = 'song-c';

/// The listener is using Sonus on battery: O6 does not allow automatic
/// work, a request may run.
final _inUseOnBattery = allowedConditions.copyWith(
  charging: false,
  idle: false,
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late SqliteAutoLyricsStatusStore store;
  late FakeDeviceWorkSignals signals;
  late AutoLyricsWorkQueue queue;
  // Set only when a test builds a queue, so tear-down always closes the
  // database even for tests that need none.
  AutoLyricsWorkQueue? built;
  late List<String> recorded;
  var clock = DateTime.utc(2026, 12, 15, 2);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 15, 2);
    recorded = [];
    built = null;
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    // Three songs with legacy plain text: each needs timing.
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    await seedConnectedLibrary(db, key: 'c', week: 2);
    store = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
    await store.detect([_a, _b, _c]);
    signals = FakeDeviceWorkSignals(_inUseOnBattery);
  });

  tearDown(() async {
    await built?.dispose();
    await signals.close();
    await app.close();
  });

  AutoLyricsWorkQueue makeQueue(
    AutoLyricsWorkJob job, {
    AutoLyricsWorkBudget budget = AutoLyricsWorkBudget.unlimitedForTesting,
  }) => built = queue = AutoLyricsWorkQueue(
    statusStore: store,
    signals: signals,
    jobs: {AutoLyricsNeed.timing: job},
    budget: budget,
    now: () => clock,
    onRecorded: recorded.add,
  );

  Future<AutoLyricsStatus?> status(String songId) => store.read(songId);

  Future<AutoLyricsState?> state(String songId) async =>
      (await status(songId))?.state;

  /// Waits on conditions, not on a fixed number of rounds: the store's I/O
  /// completes outside the microtask queue.
  Future<void> settle() async {
    String fingerprint() =>
        '${queue.runningSongId}|${queue.waiting}|${queue.requested}';
    var last = '';
    var quiet = 0;
    for (var i = 0; i < 200 && quiet < 3; i++) {
      await pumpEventQueue();
      await queue.settled;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final now = fingerprint();
      quiet = now == last ? quiet + 1 : 0;
      last = now;
    }
  }

  test('the request policy overrides only charging and idle', () {
    const policy = AutoLyricsWorkPolicy();
    expect(policy.decideRequested(_inUseOnBattery).isAllowed, isTrue);
    expect(policy.decide(_inUseOnBattery).isAllowed, isFalse);
    for (final entry in <AutoLyricsWorkBlock, AutoLyricsWorkConditions>{
      AutoLyricsWorkBlock.notEnabled: _inUseOnBattery.copyWith(enabled: false),
      AutoLyricsWorkBlock.playing: _inUseOnBattery.copyWith(playing: true),
      AutoLyricsWorkBlock.batterySaver: _inUseOnBattery.copyWith(
        batterySaver: true,
        playing: true,
      ),
      AutoLyricsWorkBlock.thermalThrottled: _inUseOnBattery.copyWith(
        thermalThrottled: true,
        batterySaver: true,
        playing: true,
      ),
    }.entries) {
      expect(
        policy.decideRequested(entry.value).block,
        entry.key,
        reason: '${entry.value}',
      );
    }
  });

  test('a requested song runs while not charging and not idle; the '
      'automatic songs still wait for O6', () async {
    final job = FakeStepJob(store: store);
    makeQueue(job);
    expect(await queue.enqueue(_a), isTrue);
    expect(await queue.enqueue(_b), isTrue);
    queue.start();
    expect(await queue.request(_c), isTrue);
    await settle();

    expect(job.runs, [_c]);
    expect(await state(_c), AutoLyricsState.withheld);
    expect(queue.waiting, [_a, _b]);
    expect(await state(_a), AutoLyricsState.pending);
    expect(queue.decision.isAllowed, isFalse);

    signals.set(allowedConditions);
    await settle();
    expect(job.runs, [_c, _a, _b]);
  });

  test('a song the automatic queue holds moves to the requests', () async {
    final job = FakeStepJob(store: store);
    makeQueue(job);
    expect(await queue.enqueue(_a), isTrue);
    expect(await queue.enqueue(_b), isTrue);
    queue.start();
    expect(await queue.request(_b), isTrue);
    await settle();
    expect(job.runs, [_b]);
    expect(queue.waiting, [_a]);
  });

  test('during playback a request waits, then starts when playback '
      'stops', () async {
    signals.set(_inUseOnBattery.copyWith(playing: true));
    final job = FakeStepJob(store: store);
    makeQueue(job);
    queue.start();
    expect(await queue.request(_a), isTrue);
    await settle();
    expect(job.runs, isEmpty);
    expect(queue.requested, [_a]);
    expect(queue.requestDecision.block, AutoLyricsWorkBlock.playing);
    expect(await state(_a), AutoLyricsState.pending);

    signals.set(_inUseOnBattery);
    await settle();
    expect(job.runs, [_a]);
    expect(await state(_a), AutoLyricsState.withheld);
  });

  test('playback starting mid-run stops the request at its next step; it '
      'goes on from there when playback stops', () async {
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) {
        if (step == 1 && job.runs.length == 1) {
          signals.set(_inUseOnBattery.copyWith(playing: true));
        }
      },
    );
    makeQueue(job);
    queue.start();
    await queue.request(_a);
    await settle();
    expect(job.stopsSeen, [AutoLyricsWorkStop.conditions]);
    expect(job.stepsDone, ['$_a:1']);
    expect(queue.requested, [_a]);
    expect(await state(_a), AutoLyricsState.pending);

    signals.set(_inUseOnBattery);
    await settle();
    expect(job.runs, [_a, _a]);
    expect(job.stepsDone, ['$_a:1', '$_a:2', '$_a:3']);
    expect(await state(_a), AutoLyricsState.withheld);
  });

  for (final entry in <String, (AutoLyricsWorkConditions, String)>{
    'too warm': (
      _inUseOnBattery.copyWith(thermalThrottled: true),
      AutoLyricsWorkQueue.tooWarmFailureCode,
    ),
    'battery saver': (
      _inUseOnBattery.copyWith(batterySaver: true),
      AutoLyricsWorkQueue.batterySaverFailureCode,
    ),
  }.entries) {
    final (conditions, code) = entry.value;

    test('${entry.key}: a waiting request is ended with its reason, nothing '
        'runs, and it is not retried by itself', () async {
      signals.set(_inUseOnBattery.copyWith(playing: true));
      final job = FakeStepJob(store: store);
      makeQueue(job);
      queue.start();
      await queue.request(_a);
      await settle();
      expect(queue.requested, [_a]);

      signals.set(conditions.copyWith(playing: true));
      await settle();
      expect(job.runs, isEmpty);
      expect(queue.requested, isEmpty);
      final a = (await status(_a))!;
      expect(a.state, AutoLyricsState.failed);
      expect(a.failureCode, code);
      expect(a.canRetryOnRequest, isTrue);
      expect(recorded, [_a]);

      signals.set(allowedConditions);
      await settle();
      expect(job.runs, isEmpty);
      expect(await queue.enqueue(_a), isFalse);
    });

    test('${entry.key}: a running request stops at its next step, with its '
        'reason; automatic songs are not started', () async {
      late final FakeStepJob job;
      job = FakeStepJob(
        store: store,
        onStep: (id, step) {
          if (step == 1) signals.set(conditions);
        },
      );
      makeQueue(job);
      await queue.enqueue(_b);
      queue.start();
      await queue.request(_a);
      await settle();
      expect(job.runs, [_a]);
      expect(job.stopsSeen, [AutoLyricsWorkStop.conditions]);
      final a = (await status(_a))!;
      expect(a.state, AutoLyricsState.failed);
      expect(a.failureCode, code);
      expect(queue.waiting, [_b]);
      expect(await state(_b), AutoLyricsState.pending);
    });
  }

  test('the per-song time limit applies to a request', () async {
    final job = FakeStepJob(
      store: store,
      onStep: (id, step) {
        clock = clock.add(const Duration(minutes: 3));
      },
    );
    makeQueue(
      job,
      budget: const AutoLyricsWorkBudget(
        perSong: Duration(minutes: 5),
        cooldown: Duration.zero,
        cooldownAfterTimeLimit: Duration.zero,
      ),
    );
    queue.start();
    await queue.request(_a);
    await settle();
    expect(job.stopsSeen, [AutoLyricsWorkStop.timeLimit]);
    final a = (await status(_a))!;
    expect(a.state, AutoLyricsState.failed);
    expect(a.isTimedOut, isTrue);
    expect(queue.requested, isEmpty);
  });

  test('Cancel stops a running request at its next step and records it as '
      'stopped', () async {
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) {
        if (step == 1) unawaited(queue.cancel(id));
      },
    );
    makeQueue(job);
    queue.start();
    await queue.request(_a);
    await settle();
    expect(job.stopsSeen, [AutoLyricsWorkStop.cancelled]);
    final a = (await status(_a))!;
    expect(a.state, AutoLyricsState.failed);
    expect(a.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);
    expect(queue.requested, isEmpty);
  });

  test('Cancel of a request waiting for playback records it as stopped at '
      'once', () async {
    signals.set(_inUseOnBattery.copyWith(playing: true));
    final job = FakeStepJob(store: store);
    makeQueue(job);
    queue.start();
    await queue.request(_a);
    await queue.cancel(_a);
    expect(queue.requested, isEmpty);
    expect(
      (await status(_a))!.failureCode,
      AutoLyricsWorkQueue.cancelledFailureCode,
    );
    signals.set(_inUseOnBattery);
    await settle();
    expect(job.runs, isEmpty);
  });

  test('one song at a time: a request waits for the song already running '
      'and never preempts it', () async {
    signals.set(allowedConditions);
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) async {
        if (id == _a && step == 0) await queue.request(_c);
      },
    );
    makeQueue(job);
    await queue.enqueue(_a);
    await queue.enqueue(_b);
    queue.start();
    await settle();
    expect(job.runs, [_a, _c, _b]);
    expect(job.stopsSeen, isEmpty);
    expect(job.maxConcurrent, 1);
  });

  test('a song running automatically when it is requested carries on; if it '
      'is stopped, it goes on as the request', () async {
    signals.set(allowedConditions);
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) async {
        if (id == _a && step == 1 && job.runs.length == 1) {
          await queue.request(_a);
          // The listener opened Sonus: O6 no longer allows automatic work.
          signals.set(_inUseOnBattery);
        }
      },
    );
    makeQueue(job);
    await queue.enqueue(_a);
    await queue.enqueue(_b);
    queue.start();
    await settle();
    expect(job.runs, [_a, _a]);
    expect(await state(_a), AutoLyricsState.withheld);
    expect(queue.waiting, [_b]);
    expect(queue.requested, isEmpty);
  });

  test('a song with an outcome cannot be requested', () async {
    final job = FakeStepJob(store: store);
    makeQueue(job);
    await store.markPending(_a);
    await store.recordOutcome(
      songId: _a,
      state: AutoLyricsState.withheld,
      need: AutoLyricsNeed.timing,
    );
    queue.start();
    expect(await queue.request(_a), isFalse);
    expect(queue.requested, isEmpty);
  });

  test('cancel all returns requests to waiting too', () async {
    signals.set(_inUseOnBattery.copyWith(playing: true));
    makeQueue(FakeStepJob(store: store));
    queue.start();
    await queue.request(_a);
    await queue.enqueue(_b);
    await queue.cancelAll();
    expect(queue.requested, isEmpty);
    expect(queue.waiting, isEmpty);
    expect(await state(_a), AutoLyricsState.none);
    expect(await state(_b), AutoLyricsState.none);
  });

  group('returning automatic songs to waiting (existing library off)', () {
    test('waiting automatic songs named return to waiting with their status '
        'kept; requests and other songs stay', () async {
      final job = FakeStepJob(store: store);
      makeQueue(job);
      await queue.enqueue(_a);
      await queue.enqueue(_b);
      signals.set(_inUseOnBattery.copyWith(playing: true));
      queue.start();
      await queue.request(_c);

      await queue.releaseAutomatic({_a, _c});
      expect(queue.waiting, [_b]);
      expect(queue.requested, [_c]);
      final a = (await status(_a))!;
      expect(a.state, AutoLyricsState.none);
      expect(a.need, AutoLyricsNeed.timing);
      expect(a.attempts, 0);
      expect(await state(_b), AutoLyricsState.pending);
      expect(await state(_c), AutoLyricsState.pending);
    });

    test('a named song running automatically stops at its next step and '
        'returns to waiting; the others go on', () async {
      signals.set(allowedConditions);
      late final FakeStepJob job;
      job = FakeStepJob(
        store: store,
        onStep: (id, step) {
          if (id == _a && step == 1) {
            unawaited(queue.releaseAutomatic({_a}));
          }
        },
      );
      makeQueue(job);
      await queue.enqueue(_a);
      await queue.enqueue(_b);
      queue.start();
      await settle();
      expect(job.runs, [_a, _b]);
      expect(await state(_a), AutoLyricsState.none);
      expect(await state(_b), AutoLyricsState.withheld);
      expect(queue.waiting, isEmpty);
    });
  });
}

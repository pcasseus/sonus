// Sonus 1.7 AutoLyrics, O6: the one-at-a-time work queue, with fake device
// signals, a fake clock and fake step jobs over the real status store.
// Disposable in-memory databases and invented text only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_budget.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_policy.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';

import '../../../../support/library_seed.dart';
import 'work_test_fakes.dart';

/// Finishes without recording anything, as the alignment job does for a
/// song with no audio file or one that no longer needs timing.
class _SilentJob implements AutoLyricsWorkJob {
  _SilentJob({this.onRun});

  final Future<Object?> Function(String songId)? onRun;
  final List<String> runs = [];

  @override
  Future<AutoLyricsWorkResult> run(
    String songId,
    AutoLyricsWorkToken token,
  ) async {
    runs.add(songId);
    await onRun?.call(songId);
    return AutoLyricsWorkResult.finished;
  }
}

const _a = 'song-a';
const _b = 'song-b';
const _c = 'song-c';

class _ThrowingJob implements AutoLyricsWorkJob {
  _ThrowingJob({required this.store, this.recordFirst = false});

  final SqliteAutoLyricsStatusStore store;

  /// Records its own failed outcome before throwing, as the alignment job
  /// does for an engine error.
  final bool recordFirst;
  final runs = <String>[];

  @override
  Future<AutoLyricsWorkResult> run(
    String songId,
    AutoLyricsWorkToken token,
  ) async {
    runs.add(songId);
    if (recordFirst) {
      await store.recordOutcome(
        songId: songId,
        state: AutoLyricsState.failed,
        need: AutoLyricsNeed.timing,
        failureCode: 'engineError',
      );
    }
    throw StateError('fake engine crash');
  }
}

class _UnavailableJob implements AutoLyricsWorkJob {
  final runs = <String>[];

  @override
  Future<AutoLyricsWorkResult> run(
    String songId,
    AutoLyricsWorkToken token,
  ) async {
    runs.add(songId);
    return AutoLyricsWorkResult.unavailable;
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late SqliteAutoLyricsStatusStore store;
  late FakeDeviceWorkSignals signals;
  late AutoLyricsWorkQueue queue;
  var clock = DateTime.utc(2026, 12, 14, 2);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 14, 2);
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    // Three songs with legacy plain text: each needs timing.
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    await seedConnectedLibrary(db, key: 'c', week: 2);
    store = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
    await store.detect([_a, _b, _c]);
    signals = FakeDeviceWorkSignals();
  });

  tearDown(() async {
    await queue.dispose();
    await signals.close();
    await app.close();
  });

  AutoLyricsWorkQueue makeQueue(AutoLyricsWorkJob job) =>
      queue = AutoLyricsWorkQueue(
        statusStore: store,
        signals: signals,
        jobs: {AutoLyricsNeed.timing: job},
        // The budget has its own tests (auto_lyrics_work_budget_test.dart).
        budget: AutoLyricsWorkBudget.unlimitedForTesting,
      );

  Future<AutoLyricsStatus?> status(String songId) => store.read(songId);

  Future<AutoLyricsState?> state(String songId) async =>
      (await status(songId))?.state;

  /// Queues [songs] before the queue starts, so their order is exact.
  Future<void> startWith(List<String> songs) async {
    for (final id in songs) {
      expect(await queue.enqueue(id), isTrue, reason: id);
    }
    queue.start();
    await queue.settled;
  }

  /// Lets the queue run whatever it may, then waits for it to stop.
  Future<void> settle() async {
    await pumpEventQueue();
    await queue.settled;
  }

  group('nothing runs unless every O6 condition holds', () {
    for (final blocked in <String, AutoLyricsWorkConditions>{
      'not enabled': allowedConditions.copyWith(enabled: false),
      'not charging': allowedConditions.copyWith(charging: false),
      'not idle': allowedConditions.copyWith(idle: false),
      'battery saver on': allowedConditions.copyWith(batterySaver: true),
      'playing': allowedConditions.copyWith(playing: true),
      'thermally throttled': allowedConditions.copyWith(thermalThrottled: true),
      'nothing reported yet': AutoLyricsWorkConditions.unknown,
    }.entries) {
      test(blocked.key, () async {
        signals.set(blocked.value);
        final job = FakeStepJob(store: store);
        makeQueue(job);
        await startWith([_a, _b]);
        await settle();

        expect(job.runs, isEmpty);
        expect(queue.decision.isAllowed, isFalse);
        expect(queue.waiting, [_a, _b]);
        expect(await state(_a), AutoLyricsState.pending);
        expect(await state(_b), AutoLyricsState.pending);
      });
    }

    test('a queue that was never started runs nothing', () async {
      final job = FakeStepJob(store: store);
      makeQueue(job);
      expect(await queue.enqueue(_a), isTrue);
      await settle();
      expect(job.runs, isEmpty);
      expect(await state(_a), AutoLyricsState.pending);
    });

    test('work starts as soon as the conditions hold', () async {
      signals.set(allowedConditions.copyWith(enabled: false));
      final job = FakeStepJob(store: store);
      makeQueue(job);
      await startWith([_a]);
      expect(job.runs, isEmpty);

      signals.set(allowedConditions);
      await settle();
      expect(job.runs, [_a]);
      expect(await state(_a), AutoLyricsState.withheld);
    });
  });

  test('songs run one at a time, in order, each to its outcome', () async {
    final job = FakeStepJob(store: store);
    makeQueue(job);
    await startWith([_a, _b, _c]);

    expect(job.runs, [_a, _b, _c]);
    expect(job.maxConcurrent, 1);
    expect(job.stepsDone, [
      for (final id in [_a, _b, _c]) ...['$id:1', '$id:2', '$id:3'],
    ]);
    for (final id in [_a, _b, _c]) {
      final s = await status(id);
      expect(s!.state, AutoLyricsState.withheld);
      expect(s.attempts, 1);
      expect(s.processedAt, clock.toIso8601String());
    }
    expect(queue.waiting, isEmpty);
    expect(queue.runningSongId, isNull);
  });

  test('a song the listener asks for goes to the front of the waiting '
      'songs, and still waits for the O6 conditions', () async {
    signals.set(allowedConditions.copyWith(charging: false));
    final job = FakeStepJob(store: store);
    makeQueue(job);
    await startWith([_a, _b]);
    expect(await queue.enqueue(_c, first: true), isTrue);
    expect(queue.waiting, [_c, _a, _b]);
    expect(await queue.enqueue(_b, first: true), isTrue);
    expect(queue.waiting, [_b, _c, _a]);
    await settle();
    expect(job.runs, isEmpty, reason: 'not charging: nothing runs');

    signals.set(allowedConditions);
    await settle();
    expect(job.runs, [_b, _c, _a]);
  });

  test('songs queued while one runs wait for it', () async {
    final job = FakeStepJob(store: store);
    makeQueue(job);
    queue.start();
    await Future.wait([queue.enqueue(_a), queue.enqueue(_b)]);
    await queue.enqueue(_c);
    await settle();
    expect(job.runs.toSet(), {_a, _b, _c});
    expect(job.runs, hasLength(3));
    expect(job.maxConcurrent, 1);
  });

  for (final lost in <String, AutoLyricsWorkConditions>{
    'unplugging': allowedConditions.copyWith(charging: false),
    'losing idle': allowedConditions.copyWith(idle: false),
    'playback starting': allowedConditions.copyWith(playing: true),
  }.entries) {
    test('${lost.key} mid-job stops it at the next step; it goes on from '
        'there when the conditions return', () async {
      late final FakeStepJob job;
      job = FakeStepJob(
        store: store,
        onStep: (id, step) {
          if (id == _a && step == 1 && job.runs.length == 1) {
            signals.set(lost.value);
          }
        },
      );
      makeQueue(job);
      await startWith([_a, _b, _c]);

      expect(job.runs, [_a]);
      expect(job.stepsDone, ['$_a:1']);
      expect(job.stopsSeen, [AutoLyricsWorkStop.conditions]);
      expect(queue.waiting, [_a, _b, _c]);
      expect(queue.runningSongId, isNull);
      for (final id in [_a, _b, _c]) {
        expect(await state(id), AutoLyricsState.pending);
      }

      // Still blocked: a repeated report changes nothing.
      signals.set(lost.value);
      await settle();
      expect(job.runs, [_a]);

      clock = clock.add(const Duration(hours: 1));
      signals.set(allowedConditions);
      await settle();
      expect(job.runs, [_a, _a, _b, _c]);
      expect(job.stepsDone.where((s) => s.startsWith(_a)), [
        '$_a:1',
        '$_a:2',
        '$_a:3',
      ]);
      final a = await status(_a);
      expect(a!.state, AutoLyricsState.withheld);
      expect(a.attempts, 1);
      expect(a.processedAt, clock.toIso8601String());
    });
  }

  test('pause stops at the next step and holds the queue, even when the '
      'conditions change; resume goes on where it stopped', () async {
    var pausedOnce = false;
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) {
        if (id == _b && step == 2 && !pausedOnce) {
          pausedOnce = true;
          unawaited(queue.pause());
        }
      },
    );
    makeQueue(job);
    await startWith([_a, _b, _c]);

    expect(queue.isPaused, isTrue);
    expect(job.runs, [_a, _b]);
    expect(job.stopsSeen, [AutoLyricsWorkStop.paused]);
    expect(job.checkpoint[_b], 2);
    expect(await state(_a), AutoLyricsState.withheld);
    expect(await state(_b), AutoLyricsState.pending);
    expect(queue.waiting, [_b, _c]);

    signals.set(allowedConditions.copyWith(idle: false));
    signals.set(allowedConditions);
    await settle();
    expect(job.runs, [_a, _b]);

    queue.resume();
    await settle();
    expect(queue.isPaused, isFalse);
    expect(job.runs, [_a, _b, _b, _c]);
    expect(job.stepsDone.where((s) => s.startsWith(_b)), [
      '$_b:1',
      '$_b:2',
      '$_b:3',
    ]);
    expect(await state(_b), AutoLyricsState.withheld);
    expect(await state(_c), AutoLyricsState.withheld);
  });

  test('pausing an idle queue holds it until resume', () async {
    final job = FakeStepJob(store: store);
    makeQueue(job);
    await queue.pause();
    await startWith([_a]);
    expect(job.runs, isEmpty);
    queue.resume();
    await settle();
    expect(job.runs, [_a]);
  });

  test('cancelling a waiting song records it as cancelled; the others '
      'run', () async {
    signals.set(allowedConditions.copyWith(charging: false));
    final job = FakeStepJob(store: store);
    makeQueue(job);
    await startWith([_a, _b, _c]);

    await queue.cancel(_b);
    final b = await status(_b);
    expect(b!.state, AutoLyricsState.failed);
    expect(b.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);
    expect(b.method, AutoLyricsMethod.alignment);
    expect(b.attempts, 1);
    expect(queue.waiting, [_a, _c]);

    signals.set(allowedConditions);
    await settle();
    expect(job.runs, [_a, _c]);
    expect(await state(_b), AutoLyricsState.failed);
  });

  test('cancelling the running song stops it at the next step and records '
      'it as cancelled; the next song runs', () async {
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) {
        if (id == _a && step == 1) unawaited(queue.cancel(_a));
      },
    );
    makeQueue(job);
    await startWith([_a, _b, _c]);
    await settle();

    expect(job.stopsSeen, [AutoLyricsWorkStop.cancelled]);
    expect(job.runs, [_a, _b, _c]);
    final a = await status(_a);
    expect(a!.state, AutoLyricsState.failed);
    expect(a.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);
    expect(a.attempts, 1);
    expect(await state(_b), AutoLyricsState.withheld);
    expect(await state(_c), AutoLyricsState.withheld);
  });

  test('a cancel that arrives after the job recorded its outcome keeps '
      'that outcome', () async {
    final job = FakeStepJob(store: store, steps: 1);
    makeQueue(job);
    await startWith([_a]);
    await queue.cancel(_a);
    final a = await status(_a);
    expect(a!.state, AutoLyricsState.withheld);
    expect(a.failureCode, isNull);
  });

  test('cancel all stops the running song and returns every unfinished '
      'song to waiting, with no outcome', () async {
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) {
        if (id == _a && step == 1) unawaited(queue.cancelAll());
      },
    );
    makeQueue(job);
    await startWith([_a, _b, _c]);
    await settle();

    expect(job.runs, [_a]);
    expect(queue.waiting, isEmpty);
    for (final id in [_a, _b, _c]) {
      final s = await status(id);
      expect(s!.state, AutoLyricsState.none, reason: id);
      expect(s.failureCode, isNull);
      expect(s.attempts, 0);
    }

    // Nothing restarts on its own, but the songs can be queued again.
    signals.set(allowedConditions);
    await settle();
    expect(job.runs, [_a]);
    expect(await queue.enqueue(_b), isTrue);
    await settle();
    expect(job.runs, [_a, _b]);
    expect(await state(_b), AutoLyricsState.withheld);
  });

  test(
    'cancel all keeps an outcome the running job already recorded',
    () async {
      final job = FakeStepJob(store: store, steps: 1);
      makeQueue(job);
      await startWith([_a]);
      await queue.cancelAll();
      expect(await state(_a), AutoLyricsState.withheld);
    },
  );

  group('a job that finishes without recording an outcome', () {
    test('a song that still misses lyrics is recorded once as no result, '
        'and never run again', () async {
      final job = _SilentJob();
      makeQueue(job);
      await startWith([_a]);
      final a = await status(_a);
      expect(a!.state, AutoLyricsState.failed);
      expect(a.failureCode, AutoLyricsWorkQueue.noResultFailureCode);
      expect(a.attempts, 1);
      expect(await queue.enqueue(_a), isFalse);
      await settle();
      expect(job.runs, [_a]);
    });

    test('a song that no longer misses lyrics loses its row', () async {
      final job = _SilentJob(
        onRun: (id) => db.update(
          DatabaseTables.trackLyrics,
          {
            'synced_text': '[00:01.00]Invented line',
            'synced_source': 'user',
            'synced_user_edited_at': '2026-12-01T00:00:00.000Z',
          },
          where: 'song_id = ?',
          whereArgs: [id],
        ),
      );
      makeQueue(job);
      await startWith([_a]);
      expect(await status(_a), isNull);
    });
  });

  group('outcomes are never re-run', () {
    for (final outcome in [
      AutoLyricsState.withheld,
      AutoLyricsState.skippedInstrumental,
    ]) {
      test('a ${outcome.name} song is not queued', () async {
        await store.recordOutcome(
          songId: _a,
          state: outcome,
          need: AutoLyricsNeed.timing,
        );
        final job = FakeStepJob(store: store);
        makeQueue(job);
        expect(await queue.enqueue(_a), isFalse);
        queue.start();
        await settle();
        expect(job.runs, isEmpty);
        expect(await state(_a), outcome);
      });
    }

    test('a generated or failed row is not queued', () async {
      await db.update(
        DatabaseTables.autoLyricsStatus,
        {
          'state': AutoLyricsState.generated.name,
          'method': AutoLyricsMethod.alignment.name,
          'quality_tier': 2,
          'confidence': 0.8,
          'processed_at': clock.toIso8601String(),
        },
        where: 'song_id = ?',
        whereArgs: [_a],
      );
      await store.recordOutcome(
        songId: _b,
        state: AutoLyricsState.failed,
        need: AutoLyricsNeed.timing,
        failureCode: 'engineError',
      );
      final job = FakeStepJob(store: store);
      makeQueue(job);
      expect(await queue.enqueue(_a), isFalse);
      expect(await queue.enqueue(_b), isFalse);
      queue.start();
      await settle();
      expect(job.runs, isEmpty);
    });

    test('an outcome recorded while the song waited is not run', () async {
      signals.set(allowedConditions.copyWith(idle: false));
      final job = FakeStepJob(store: store);
      makeQueue(job);
      await startWith([_a, _b]);
      await store.recordOutcome(
        songId: _a,
        state: AutoLyricsState.withheld,
        need: AutoLyricsNeed.timing,
      );

      signals.set(allowedConditions);
      await settle();
      expect(job.runs, [_b]);
      expect((await status(_a))!.attempts, 1);
    });

    test('a finished song queued again is refused', () async {
      final job = FakeStepJob(store: store);
      makeQueue(job);
      await startWith([_a]);
      expect(await queue.enqueue(_a), isFalse);
      signals.set(allowedConditions);
      await settle();
      expect(job.runs, [_a]);
      expect((await status(_a))!.attempts, 1);
    });
  });

  group('a failure is recorded once and not retried', () {
    test('a job that throws is recorded as failed once', () async {
      final job = _ThrowingJob(store: store);
      makeQueue(job);
      await startWith([_a, _b]);

      expect(job.runs, [_a, _b]);
      final a = await status(_a);
      expect(a!.state, AutoLyricsState.failed);
      expect(a.failureCode, AutoLyricsWorkQueue.jobErrorFailureCode);
      expect(a.method, AutoLyricsMethod.alignment);
      expect(a.attempts, 1);

      expect(await queue.enqueue(_a), isFalse);
      signals.set(allowedConditions.copyWith(charging: false));
      signals.set(allowedConditions);
      queue.resume();
      await settle();
      expect(job.runs, [_a, _b]);
      expect((await status(_a))!.attempts, 1);
    });

    test('a job that recorded its own failure keeps it, not a second '
        'one', () async {
      final job = _ThrowingJob(store: store, recordFirst: true);
      makeQueue(job);
      await startWith([_a]);
      final a = await status(_a);
      expect(a!.failureCode, 'engineError');
      expect(a.attempts, 1);
    });

    test('a failed outcome the job records is final', () async {
      final job = FakeStepJob(store: store, outcome: AutoLyricsState.failed);
      makeQueue(job);
      await startWith([_a]);
      expect((await status(_a))!.failureCode, 'fakeFailure');
      expect(await queue.enqueue(_a), isFalse);
      await settle();
      expect(job.runs, [_a]);
    });
  });

  group('songs detection does not hand to AutoLyrics are never run', () {
    Future<void> setLyrics(String songId, Map<String, Object?> values) async {
      await db.update(
        DatabaseTables.trackLyrics,
        values,
        where: 'song_id = ?',
        whereArgs: [songId],
      );
      await store.detect([songId]);
    }

    test('the listener\'s synchronised lyrics, provider text and lyrics the '
        'listener cleared', () async {
      await setLyrics(_a, {
        'synced_text': '[00:01.00]Mine',
        'synced_source': 'user',
        'synced_user_edited_at': '2026-12-01T00:00:00.000Z',
      });
      await setLyrics(_b, {
        'plain_text': 'Licensed',
        'plain_source': 'provider',
      });
      await setLyrics(_c, {
        'plain_text': null,
        'plain_source': 'user',
        'plain_user_edited_at': '2026-12-01T00:00:00.000Z',
      });
      final before = await db.query(DatabaseTables.trackLyrics);

      final job = FakeStepJob(store: store);
      makeQueue(job);
      queue.start();
      for (final id in [_a, _b, _c]) {
        expect(await status(id), isNull, reason: id);
        expect(await queue.enqueue(id), isFalse, reason: id);
      }
      await settle();
      expect(job.runs, isEmpty);
      expect(await db.query(DatabaseTables.trackLyrics), before);
    });

    test('a song whose need changed to nothing while it waited is not '
        'run', () async {
      signals.set(allowedConditions.copyWith(enabled: false));
      final job = FakeStepJob(store: store);
      makeQueue(job);
      await startWith([_a]);
      await setLyrics(_a, {
        'synced_text': '[00:01.00]Mine',
        'synced_source': 'user',
        'synced_user_edited_at': '2026-12-01T00:00:00.000Z',
      });

      signals.set(allowedConditions);
      await settle();
      expect(job.runs, isEmpty);
    });

    test('a need with no job (transcription until AL3) stays pending and is '
        'not run', () async {
      await db.delete(
        DatabaseTables.trackLyrics,
        where: 'song_id = ?',
        whereArgs: [_c],
      );
      await store.detect([_c]);
      final job = FakeStepJob(store: store);
      makeQueue(job);
      await startWith([_c, _a]);
      expect(job.runs, [_a]);
      final c = await status(_c);
      expect(c!.need, AutoLyricsNeed.transcription);
      expect(c.state, AutoLyricsState.pending);
    });
  });

  test('an unavailable engine holds the queue with nothing recorded until '
      'resume', () async {
    final job = _UnavailableJob();
    makeQueue(job);
    await startWith([_a, _b]);
    expect(job.runs, [_a]);
    expect(queue.waiting, [_a, _b]);
    expect(await state(_a), AutoLyricsState.pending);
    expect((await status(_a))!.attempts, 0);

    queue.resume();
    await settle();
    expect(job.runs, [_a, _a]);
    expect(await state(_a), AutoLyricsState.pending);
  });

  test('dispose stops the running job at its next step; the song stays '
      'pending', () async {
    late final FakeStepJob job;
    job = FakeStepJob(
      store: store,
      onStep: (id, step) {
        if (id == _a && step == 1) unawaited(queue.dispose());
      },
    );
    makeQueue(job);
    await startWith([_a, _b]);
    await settle();
    expect(job.stopsSeen, [AutoLyricsWorkStop.disposed]);
    expect(job.runs, [_a]);
    expect(await state(_a), AutoLyricsState.pending);
    expect(await queue.enqueue(_b), isFalse);
  });
}

// Sonus 1.7 AutoLyrics: the work queue's ingest list, for songs the
// background work already recognised (SONUS_1_7_AUTOLYRICS_AL5.md §11).
// Using a kept result runs no engine, so only "on" and "not playing" are
// required; automatic work keeps the full O6 policy. Fake device signals
// and fake step jobs over the real status store. Disposable in-memory
// databases and invented text only.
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

/// The listener uses Sonus on battery: no automatic work.
final _inUseOnBattery = allowedConditions.copyWith(
  charging: false,
  idle: false,
);

/// A rest that never ends by itself.
class _HeldTimer implements Timer {
  bool _active = true;

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

/// Reports [AutoLyricsWorkResult.unavailable], as a job whose kept result
/// is not usable does.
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
  late SqliteAutoLyricsStatusStore store;
  late FakeDeviceWorkSignals signals;
  late AutoLyricsWorkQueue queue;
  AutoLyricsWorkQueue? built;
  late List<Duration> rests;

  setUp(() async {
    built = null;
    rests = [];
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    await seedConnectedLibrary(db, key: 'c', week: 2);
    store = SqliteAutoLyricsStatusStore(appDatabase: app);
    await store.detect([_a, _b, _c]);
    signals = FakeDeviceWorkSignals(_inUseOnBattery);
  });

  tearDown(() async {
    await built?.dispose();
    await signals.close();
    await app.close();
  });

  AutoLyricsWorkQueue makeQueue({
    required AutoLyricsWorkJob job,
    required AutoLyricsWorkJob ingestJob,
    AutoLyricsWorkBudget budget = AutoLyricsWorkBudget.unlimitedForTesting,
  }) => built = queue = AutoLyricsWorkQueue(
    statusStore: store,
    signals: signals,
    jobs: {AutoLyricsNeed.timing: job},
    ingestJobs: {AutoLyricsNeed.timing: ingestJob},
    budget: budget,
    timer: (duration, _) {
      rests.add(duration);
      return _HeldTimer();
    },
  );

  Future<AutoLyricsState?> state(String songId) async =>
      (await store.read(songId))?.state;

  Future<void> settle() async {
    String fingerprint() =>
        '${queue.runningSongId}|${queue.waiting}|${queue.requested}|'
        '${queue.ingesting}';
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

  test('the ingest policy needs only AutoLyrics on and nothing playing', () {
    const policy = AutoLyricsWorkPolicy();
    expect(policy.decideIngest(_inUseOnBattery).isAllowed, isTrue);
    expect(
      policy
          .decideIngest(
            _inUseOnBattery.copyWith(
              batterySaver: true,
              thermalThrottled: true,
            ),
          )
          .isAllowed,
      isTrue,
    );
    expect(
      policy.decideIngest(_inUseOnBattery.copyWith(playing: true)).block,
      AutoLyricsWorkBlock.playing,
    );
    expect(
      policy
          .decideIngest(_inUseOnBattery.copyWith(enabled: false, playing: true))
          .block,
      AutoLyricsWorkBlock.notEnabled,
    );
    // Automatic work is unchanged.
    expect(policy.decide(_inUseOnBattery).isAllowed, isFalse);
  });

  test('a kept result is stored while not charging and not idle; the '
      'automatic songs still wait for O6', () async {
    final job = FakeStepJob(store: store, steps: 1);
    final ingest = FakeStepJob(store: store, steps: 1);
    makeQueue(job: job, ingestJob: ingest);
    expect(await queue.enqueue(_a), isTrue);
    expect(await queue.enqueue(_b), isTrue);
    queue.start();
    // _b was queued automatically: it moves to the ingest list.
    expect(await queue.ingest(_b), isTrue);
    expect(await queue.ingest(_c), isTrue);
    await settle();

    expect(ingest.runs, [_b, _c]);
    expect(job.runs, isEmpty);
    expect(await state(_b), AutoLyricsState.withheld);
    expect(await state(_c), AutoLyricsState.withheld);
    expect(queue.waiting, [_a]);
    expect(await state(_a), AutoLyricsState.pending);
  });

  test('no rest before or after a kept result, while the engine '
      'rests', () async {
    final job = FakeStepJob(store: store, steps: 1);
    final ingest = FakeStepJob(store: store, steps: 1);
    makeQueue(
      job: job,
      ingestJob: ingest,
      budget: const AutoLyricsWorkBudget(),
    );
    signals.set(allowedConditions);
    queue.start();
    await queue.enqueue(_a);
    await settle();
    expect(job.runs, [_a]);
    expect(rests, [const Duration(minutes: 2)]);
    expect(queue.isCoolingDown, isTrue);

    await queue.ingest(_b);
    await queue.ingest(_c);
    await settle();
    expect(ingest.runs, [_b, _c]);
    // No new rest was started, and the engine still rests.
    expect(rests, hasLength(1));
    expect(queue.isCoolingDown, isTrue);
  });

  test('waits while Sonus plays and goes on when it stops', () async {
    signals.set(_inUseOnBattery.copyWith(playing: true));
    final ingest = FakeStepJob(store: store, steps: 1);
    makeQueue(
      job: FakeStepJob(store: store),
      ingestJob: ingest,
    );
    queue.start();
    await queue.ingest(_a);
    await settle();
    expect(ingest.runs, isEmpty);
    expect(queue.ingesting, [_a]);

    signals.set(_inUseOnBattery);
    await settle();
    expect(ingest.runs, [_a]);
  });

  test('playback starting mid-run stops it at its next step; it goes on '
      'when playback stops', () async {
    late final FakeStepJob ingest;
    ingest = FakeStepJob(
      store: store,
      onStep: (id, step) {
        if (step == 1 && ingest.runs.length == 1) {
          signals.set(_inUseOnBattery.copyWith(playing: true));
        }
      },
    );
    makeQueue(
      job: FakeStepJob(store: store),
      ingestJob: ingest,
    );
    queue.start();
    await queue.ingest(_a);
    await settle();
    expect(ingest.stopsSeen, [AutoLyricsWorkStop.conditions]);
    expect(queue.ingesting, [_a]);
    expect(await state(_a), AutoLyricsState.pending);

    signals.set(_inUseOnBattery);
    await settle();
    expect(ingest.runs, [_a, _a]);
    expect(await state(_a), AutoLyricsState.withheld);
  });

  test('a kept result that is not usable sends the song back to automatic '
      'work without holding the queue', () async {
    final job = FakeStepJob(store: store, steps: 1);
    final ingest = _UnavailableJob();
    makeQueue(job: job, ingestJob: ingest);
    queue.start();
    await queue.ingest(_a);
    await queue.ingest(_b);
    await settle();
    expect(ingest.runs, [_a, _b]);
    expect(queue.ingesting, isEmpty);
    expect(queue.waiting, unorderedEquals([_a, _b]));
    expect(await state(_a), AutoLyricsState.pending);

    signals.set(allowedConditions);
    await settle();
    expect(job.runs.toSet(), {_a, _b});
  });

  test('requests come first; a requested song is not moved', () async {
    final job = FakeStepJob(store: store, steps: 1);
    final ingest = FakeStepJob(store: store, steps: 1);
    makeQueue(job: job, ingestJob: ingest);
    await queue.request(_a);
    expect(await queue.ingest(_a), isTrue);
    expect(queue.ingesting, isEmpty);
    await queue.ingest(_b);
    queue.start();
    await settle();
    expect(job.runs, [_a]);
    expect(ingest.runs, [_b]);
  });

  test('a request for a song in the ingest list runs as a request', () async {
    final job = FakeStepJob(store: store, steps: 1);
    final ingest = FakeStepJob(store: store, steps: 1);
    makeQueue(job: job, ingestJob: ingest);
    await queue.ingest(_a);
    await queue.request(_a);
    expect(queue.ingesting, isEmpty);
    expect(queue.requested, [_a]);
  });

  test('songs with an outcome or without a row are never ingested', () async {
    makeQueue(
      job: FakeStepJob(store: store),
      ingestJob: FakeStepJob(store: store),
    );
    await store.recordOutcome(
      songId: _a,
      state: AutoLyricsState.withheld,
      need: AutoLyricsNeed.timing,
    );
    expect(await queue.ingest(_a), isFalse);
    expect(await queue.ingest('song-unknown'), isFalse);
    expect(queue.ingesting, isEmpty);
    // Enqueueing a song already in the ingest list keeps it there.
    expect(await queue.ingest(_b), isTrue);
    expect(await queue.enqueue(_b), isTrue);
    expect(queue.waiting, isEmpty);
    expect(queue.ingesting, [_b]);
  });

  test('cancel and cancel all include the ingest list', () async {
    makeQueue(
      job: FakeStepJob(store: store),
      ingestJob: FakeStepJob(store: store),
    );
    await queue.ingest(_a);
    await queue.ingest(_b);
    await queue.cancel(_a);
    final cancelled = await store.read(_a);
    expect(cancelled!.state, AutoLyricsState.failed);
    expect(cancelled.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);

    await queue.cancelAll();
    expect(queue.ingesting, isEmpty);
    expect(await state(_b), AutoLyricsState.none);
  });

  test('releasing automatic songs includes the ingest list', () async {
    makeQueue(
      job: FakeStepJob(store: store),
      ingestJob: FakeStepJob(store: store),
    );
    signals.set(_inUseOnBattery.copyWith(playing: true));
    queue.start();
    await queue.ingest(_a);
    await queue.ingest(_b);
    await queue.releaseAutomatic({_a});
    expect(queue.ingesting, [_b]);
    expect(await state(_a), AutoLyricsState.none);
  });

  test('wake goes on after the engine was unavailable', () async {
    final unavailable = _UnavailableJob();
    makeQueue(
      job: unavailable,
      ingestJob: FakeStepJob(store: store),
    );
    signals.set(allowedConditions);
    queue.start();
    await queue.enqueue(_a);
    await queue.enqueue(_b);
    await settle();
    expect(unavailable.runs, [_a]);
    // Held: nothing more until something changes.
    await settle();
    expect(unavailable.runs, [_a]);

    queue.wake();
    await settle();
    expect(unavailable.runs, [_a, _a]);
  });
}

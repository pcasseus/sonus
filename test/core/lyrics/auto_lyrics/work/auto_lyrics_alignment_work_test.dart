// Sonus 1.7 AutoLyrics: AL2 alignment run through the O6 work queue, with
// a fake engine and fake device signals. Disposable in-memory databases
// and invented text only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/auto_lyrics_alignment_job.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_alignment_work.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_budget.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';

import '../../../../support/library_seed.dart';
import 'work_test_fakes.dart';

const _song = 'song-one';
const _lines = [
  'Copper kettles humming in the quiet kitchen light',
  'Paper boats are sailing down the gutter after rain',
  'Every lantern on the harbour wall is burning bright',
  'I will walk the long way home and never feel the same',
];
final _text = _lines.join('\n');

List<AsrWord> _sung() => [
  for (final (l, line) in _lines.indexed)
    for (final (w, word) in line.split(' ').indexed)
      AsrWord(
        text: word,
        start: Duration(milliseconds: 10000 + l * 4000 + w * 350),
        probability: 0.8,
      ),
];

class _FakeAsr implements AsrWordTimestampProvider {
  _FakeAsr({this.onTranscribe, this.error, this.cooperative = false});

  final void Function()? onTranscribe;
  final Object? error;

  /// Checks [AsrRequest.shouldStop] after its work, as a real engine does
  /// between windows, and stops with [AsrCancelled].
  final bool cooperative;
  int calls = 0;
  AsrRequest? lastRequest;

  @override
  bool get isAvailable => true;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) async {
    calls++;
    lastRequest = request;
    onTranscribe?.call();
    if (cooperative && (request.shouldStop?.call() ?? false)) {
      throw const AsrCancelled();
    }
    if (error != null) throw error!;
    return AsrTranscript(words: _sung(), engine: 'fake-engine test-model');
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late SqliteAutoLyricsStatusStore store;
  late FakeDeviceWorkSignals signals;
  AutoLyricsWorkQueue? queue;
  var clock = DateTime.utc(2026, 12, 14, 3);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 14, 3);
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    await seedConnectedLibrary(db, key: 'one');
    await seedMediaBinding(db, key: 'one');
    await db.update(
      DatabaseTables.trackLyrics,
      {'plain_text': _text, 'plain_source': 'embedded'},
      where: 'song_id = ?',
      whereArgs: [_song],
    );
    store = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
    await store.detect([_song]);
    signals = FakeDeviceWorkSignals();
  });

  tearDown(() async {
    await queue?.dispose();
    queue = null;
    await signals.close();
    await app.close();
  });

  Future<void> run(
    AsrWordTimestampProvider asr, {
    AutoLyricsWorkBudget budget = AutoLyricsWorkBudget.unlimitedForTesting,
  }) async {
    final q = queue = AutoLyricsWorkQueue(
      statusStore: store,
      signals: signals,
      budget: budget,
      now: () => clock,
      jobs: {
        AutoLyricsNeed.timing: AutoLyricsAlignmentWork(
          AutoLyricsAlignmentJob(appDatabase: app, asr: asr, now: () => clock),
        ),
      },
    );
    expect(await q.enqueue(_song), isTrue);
    q.start();
    await q.settled;
  }

  Future<Map<String, Object?>> lyrics() async =>
      (await db.query(DatabaseTables.trackLyrics)).single;

  test('an allowed run stores the timing; the trusted text is kept', () async {
    await run(_FakeAsr());
    final row = await lyrics();
    expect(row['plain_text'], _text);
    expect(row['plain_source'], 'embedded');
    expect(row['synced_source'], 'generated');
    expect((await store.read(_song))!.state, AutoLyricsState.generated);
  });

  test('unplugged during recognition: nothing is stored, the song stays '
      'pending, and it runs again once charging returns', () async {
    final before = await lyrics();
    var first = true;
    final asr = _FakeAsr(
      onTranscribe: () {
        if (first) {
          first = false;
          signals.set(allowedConditions.copyWith(charging: false));
        }
      },
    );
    await run(asr);
    expect(asr.calls, 1);
    expect(await lyrics(), before);
    final waiting = (await store.read(_song))!;
    expect(waiting.state, AutoLyricsState.pending);
    expect(waiting.attempts, 0);
    expect(queue!.waiting, [_song]);

    signals.set(allowedConditions);
    await queue!.settled;
    expect(asr.calls, 2);
    final done = (await store.read(_song))!;
    expect(done.state, AutoLyricsState.generated);
    expect(done.attempts, 1);
  });

  test('with the production binding nothing is read or recorded, and the '
      'queue waits', () async {
    final before = await lyrics();
    await run(const UnavailableAsrWordTimestampProvider());
    expect(await lyrics(), before);
    expect((await store.read(_song))!.state, AutoLyricsState.pending);
    expect(queue!.waiting, [_song]);
  });

  test('an engine error is recorded as failed once and not retried', () async {
    final asr = _FakeAsr(error: StateError('fake engine crash'));
    await run(asr);
    final failed = (await store.read(_song))!;
    expect(failed.state, AutoLyricsState.failed);
    expect(failed.failureCode, 'engineError');
    expect(failed.attempts, 1);

    expect(await queue!.enqueue(_song), isFalse);
    signals.set(allowedConditions);
    queue!.resume();
    await queue!.settled;
    expect(asr.calls, 1);
    expect((await store.read(_song))!.attempts, 1);
  });

  test('the job alone: asked to stop, it records nothing', () async {
    final before = await lyrics();
    final asr = _FakeAsr();
    final outcome = await AutoLyricsAlignmentJob(
      appDatabase: app,
      asr: asr,
      now: () => clock,
    ).run(_song, shouldStop: () => true);
    expect(outcome, AutoLyricsAlignmentOutcome.interrupted);
    expect(asr.calls, 0);
    expect(await lyrics(), before);
    expect((await store.read(_song))!.state, AutoLyricsState.none);
  });

  group('cooperative cancellation reaches the engine', () {
    test('the engine is handed the stop check; losing a condition during '
        'recognition stops it with nothing stored', () async {
      final before = await lyrics();
      final asr = _FakeAsr(
        cooperative: true,
        onTranscribe: () =>
            signals.set(allowedConditions.copyWith(charging: false)),
      );
      await run(asr);
      expect(asr.lastRequest!.shouldStop, isNotNull);
      expect(await lyrics(), before);
      final waiting = (await store.read(_song))!;
      expect(waiting.state, AutoLyricsState.pending);
      expect(waiting.attempts, 0);
    });

    test('a song that uses up its time during recognition is stopped by '
        'the engine and recorded once as a time limit', () async {
      final before = await lyrics();
      final asr = _FakeAsr(
        cooperative: true,
        onTranscribe: () => clock = clock.add(const Duration(minutes: 6)),
      );
      await run(
        asr,
        budget: const AutoLyricsWorkBudget(
          perSong: Duration(minutes: 5),
          cooldown: Duration.zero,
          cooldownAfterTimeLimit: Duration.zero,
        ),
      );
      expect(await lyrics(), before);
      final status = (await store.read(_song))!;
      expect(status.state, AutoLyricsState.failed);
      expect(status.failureCode, AutoLyricsWorkQueue.timeLimitFailureCode);
      expect(status.attempts, 1);
      expect(await queue!.enqueue(_song), isFalse);
      expect(asr.calls, 1);
    });

    test('the job alone: a stop during recognition records nothing', () async {
      final before = await lyrics();
      var stop = false;
      final asr = _FakeAsr(cooperative: true, onTranscribe: () => stop = true);
      final outcome = await AutoLyricsAlignmentJob(
        appDatabase: app,
        asr: asr,
        now: () => clock,
      ).run(_song, shouldStop: () => stop);
      expect(outcome, AutoLyricsAlignmentOutcome.interrupted);
      expect(asr.calls, 1);
      expect(await lyrics(), before);
      expect((await store.read(_song))!.state, AutoLyricsState.none);
    });
  });
}

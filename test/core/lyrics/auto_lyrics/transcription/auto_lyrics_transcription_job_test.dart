// Sonus 1.7 AutoLyrics, AL3: storing draft transcription with its status,
// directly and through the O6 work queue. Disposable in-memory databases,
// a fake engine and invented words only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/transcription/auto_lyrics_transcription_job.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/transcription/transcribed_lyrics_text.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/transcription/transcription_gate.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_transcription_work.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_budget.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';
import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';

import '../../../../support/library_seed.dart';
import '../work/work_test_fakes.dart';

const _song = 'song-one';
const _stamps = {
  'created_at': '2026-12-15T00:00:00.000Z',
  'updated_at': '2026-12-15T00:00:00.000Z',
};
const _phrases = [
  'Copper kettles humming in the kitchen',
  'Paper boats are sailing down the gutter',
  'Every lantern on the wall is burning',
  'I will walk the long way home tonight',
];

List<AsrSegment> _sung({double p = 0.93}) => [
  for (final (i, text) in _phrases.indexed)
    AsrSegment(
      start: Duration(milliseconds: 10000 + i * 4000),
      end: Duration(milliseconds: 13500 + i * 4000),
      text: text,
      words: [
        for (final (w, word) in text.split(' ').indexed)
          AsrWord(
            text: word,
            start: Duration(milliseconds: 10000 + i * 4000 + w * 300),
            probability: p,
          ),
      ],
    ),
];

class _FakeAsr implements AsrWordTimestampProvider {
  _FakeAsr({
    List<AsrSegment>? segments,
    this.error,
    this.onTranscribe,
    this.cooperative = false,
  }) : segments = segments ?? _sung();

  final List<AsrSegment> segments;
  final Object? error;
  final Future<void> Function()? onTranscribe;
  final bool cooperative;
  int calls = 0;
  AsrRequest? lastRequest;

  @override
  bool get isAvailable => true;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) async {
    calls++;
    lastRequest = request;
    await onTranscribe?.call();
    if (cooperative && (request.shouldStop?.call() ?? false)) {
      throw const AsrCancelled();
    }
    if (error != null) throw error!;
    return AsrTranscript(
      words: [for (final s in segments) ...s.words],
      segments: segments,
      engine: 'whisper.cpp v1.9.6 small.en q5_1',
    );
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  var clock = DateTime.utc(2026, 12, 15, 3);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 15, 3);
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    await seedConnectedLibrary(db, key: 'one');
    await seedMediaBinding(db, key: 'one');
    await db.update(DatabaseTables.mediaFileBindings, {
      'audio_signature': 'v1:5000:abc',
    });
    // No lyrics at all: the song needs transcription.
    await db.delete(DatabaseTables.trackLyrics);
  });

  tearDown(() => app.close());

  Future<Map<String, Object?>?> lyrics() async =>
      (await db.query(DatabaseTables.trackLyrics)).firstOrNull;

  Future<AutoLyricsStatus?> status() =>
      SqliteAutoLyricsStatusStore(appDatabase: app).read(_song);

  AutoLyricsTranscriptionJob job(AsrWordTimestampProvider asr) =>
      AutoLyricsTranscriptionJob(appDatabase: app, asr: asr, now: () => clock);

  test('with no engine nothing is read, run or recorded', () async {
    final outcome = await job(
      const UnavailableAsrWordTimestampProvider(),
    ).run(_song);
    expect(outcome, AutoLyricsTranscriptionOutcome.engineUnavailable);
    expect(await lyrics(), isNull);
    expect(await status(), isNull);
  });

  test('an accepted transcription is stored as generated draft text, '
      'marked experimental, with provenance and confidence', () async {
    final outcome = await job(_FakeAsr()).run(_song);
    expect(outcome, AutoLyricsTranscriptionOutcome.generated);

    final row = (await lyrics())!;
    final plain = LyricsText.fromRow(row, LyricsTextKind.plain);
    final synced = LyricsText.fromRow(row, LyricsTextKind.synced);
    expect(plain.text, _phrases.join('\n'));
    expect(plain.source, LyricsSource.generated);
    expect(synced.source, LyricsSource.generated);
    expect(TranscribedLyricsText.isTranscribed(synced.text), isTrue);
    expect(synced.text, startsWith('[sonus-transcribed:v1]\n[00:10.00]'));
    expect(plain.confidence, closeTo(0.93, 1e-9));
    expect(synced.confidence, closeTo(0.93, 1e-9));
    expect(LyricsRows.isDeviceLocal(row, LyricsTextKind.synced), isTrue);

    final s = (await status())!;
    expect(s.state, AutoLyricsState.generated);
    expect(s.need, AutoLyricsNeed.transcription);
    expect(s.method, AutoLyricsMethod.transcription);
    expect(s.qualityTier, AutoLyricsQualityTier.experimentalTranscription);
    expect(s.engine, 'whisper.cpp v1.9.6 small.en q5_1');
    expect(s.algorithmVersion, TranscriptionGate.algorithmVersion);
    expect(s.linesTotal, 4);
    expect(s.linesTimed, 4);
    expect(s.audioSignature, 'v1:5000:abc');
    expect(s.attempts, 1);
  });

  test('a withheld transcription stores no text, only its status', () async {
    final outcome = await job(_FakeAsr(segments: _sung(p: 0.6))).run(_song);
    expect(outcome, AutoLyricsTranscriptionOutcome.withheld);
    expect(await lyrics(), isNull);
    final s = (await status())!;
    expect(s.state, AutoLyricsState.withheld);
    expect(s.method, AutoLyricsMethod.transcription);
    expect(s.linesTimed, 0);
  });

  test('no singing is recorded as instrumental with no text', () async {
    final tag = AsrSegment(
      start: Duration.zero,
      end: const Duration(seconds: 30),
      text: '[MUSIC]',
      words: const [AsrWord(text: '[MUSIC]', start: Duration.zero)],
    );
    final outcome = await job(_FakeAsr(segments: [tag])).run(_song);
    expect(outcome, AutoLyricsTranscriptionOutcome.instrumental);
    expect(await lyrics(), isNull);
    expect((await status())!.state, AutoLyricsState.skippedInstrumental);
  });

  test('songs with trusted text are timed (AL2), never transcribed', () async {
    await db.insert(DatabaseTables.trackLyrics, {
      ..._stamps,
      'song_id': _song,
      'plain_text': 'Some words',
      'plain_source': 'embedded',
    });
    final asr = _FakeAsr();
    expect(await job(asr).run(_song), AutoLyricsTranscriptionOutcome.notNeeded);
    expect(asr.calls, 0);
  });

  test('provider text and text the listener cleared are left alone', () async {
    await db.insert(DatabaseTables.trackLyrics, {
      ..._stamps,
      'song_id': _song,
      'plain_text': 'Licensed words',
      'plain_source': 'provider',
    });
    expect(
      await job(_FakeAsr()).run(_song),
      AutoLyricsTranscriptionOutcome.notNeeded,
    );
  });

  test(
    'lyrics that arrive while the engine runs win: nothing is stored',
    () async {
      final asr = _FakeAsr(
        onTranscribe: () => db.insert(DatabaseTables.trackLyrics, {
          ..._stamps,
          'song_id': _song,
          'plain_text': 'Found in a sidecar',
          'plain_source': 'sidecarTxt',
        }),
      );
      expect(
        await job(asr).run(_song),
        AutoLyricsTranscriptionOutcome.superseded,
      );
      final row = (await lyrics())!;
      expect(row['plain_text'], 'Found in a sidecar');
      expect(row['synced_text'], isNull);
    },
  );

  test('an unreadable recording is recorded as failed with its reason, '
      'and can be retried only on request', () async {
    final asr = _FakeAsr(error: const AsrEngineFailure('audioTooLong'));
    expect(await job(asr).run(_song), AutoLyricsTranscriptionOutcome.failed);
    final s = (await status())!;
    expect(s.state, AutoLyricsState.failed);
    expect(s.failureCode, 'audioTooLong');
    expect(s.method, AutoLyricsMethod.transcription);
    expect(s.canRetryOnRequest, isTrue);
    expect(await lyrics(), isNull);
  });

  test('an unexpected engine error is recorded and reported', () async {
    final asr = _FakeAsr(error: StateError('crashed'));
    await expectLater(job(asr).run(_song), throwsStateError);
    expect((await status())!.failureCode, 'engineError');
    expect(await lyrics(), isNull);
  });

  test('a run asked to stop during recognition stores nothing and records '
      'nothing', () async {
    var stop = false;
    final asr = _FakeAsr(
      cooperative: true,
      onTranscribe: () async => stop = true,
    );
    final outcome = await job(asr).run(_song, shouldStop: () => stop);
    expect(outcome, AutoLyricsTranscriptionOutcome.interrupted);
    expect(asr.lastRequest!.shouldStop, isNotNull);
    expect(await lyrics(), isNull);
    expect(await status(), isNull);
  });

  test('a stop asked after the engine returned still stores nothing', () async {
    var stop = false;
    final asr = _FakeAsr(onTranscribe: () async => stop = true);
    final outcome = await job(asr).run(_song, shouldStop: () => stop);
    expect(outcome, AutoLyricsTranscriptionOutcome.interrupted);
    expect(await lyrics(), isNull);
  });

  group('through the work queue', () {
    late SqliteAutoLyricsStatusStore store;
    late FakeDeviceWorkSignals signals;
    AutoLyricsWorkQueue? queue;

    setUp(() async {
      store = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
      await store.detect([_song]);
      signals = FakeDeviceWorkSignals();
    });

    tearDown(() async {
      await queue?.dispose();
      queue = null;
      await signals.close();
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
          AutoLyricsNeed.transcription: AutoLyricsTranscriptionWork(job(asr)),
        },
      );
      expect(await q.enqueue(_song), isTrue);
      q.start();
      await q.settled;
    }

    test('detection asks for transcription and an allowed run stores the '
        'draft', () async {
      expect((await store.read(_song))!.need, AutoLyricsNeed.transcription);
      await run(_FakeAsr());
      expect((await status())!.state, AutoLyricsState.generated);
      expect(await lyrics(), isNotNull);
    });

    test(
      'a song that uses up its time is stopped in the engine and '
      'recorded once as a retryable time limit, with nothing stored',
      () async {
        final asr = _FakeAsr(
          cooperative: true,
          onTranscribe: () async =>
              clock = clock.add(const Duration(minutes: 6)),
        );
        await run(
          asr,
          budget: const AutoLyricsWorkBudget(
            perSong: Duration(minutes: 5),
            cooldown: Duration.zero,
            cooldownAfterTimeLimit: Duration.zero,
          ),
        );
        expect(await lyrics(), isNull);
        final s = (await store.read(_song))!;
        expect(s.state, AutoLyricsState.failed);
        expect(s.isTimedOut, isTrue);
        expect(s.attempts, 1);
        expect(await queue!.enqueue(_song), isFalse);
        expect(asr.calls, 1);
      },
    );

    test(
      'unplugged during recognition: nothing stored, the song waits',
      () async {
        final asr = _FakeAsr(
          cooperative: true,
          onTranscribe: () async =>
              signals.set(allowedConditions.copyWith(charging: false)),
        );
        await run(asr);
        expect(await lyrics(), isNull);
        final s = (await store.read(_song))!;
        expect(s.state, AutoLyricsState.pending);
        expect(s.attempts, 0);
      },
    );
  });
}

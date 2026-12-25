// Sonus 1.7 AutoLyrics: saving a result the background work kept
// (owner decision 2026-12-24): whenever AutoLyrics is on and nothing plays,
// through the real transcription job and the queue's ingest list, so every
// existing guard applies at the moment of the write. Disposable in-memory
// databases, a temporary results folder and invented words only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/transcription/auto_lyrics_transcription_job.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/transcription/transcribed_lyrics_text.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_transcription_work.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_budget.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/auto_lyrics_background_results.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/auto_lyrics_background_scheduler.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/background_transcript_provider.dart';
import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';

import '../../../../../support/library_seed.dart';
import '../work_test_fakes.dart';

const _song = 'song-one';
const _signature = 'v1:5000:abc';
const _stamp = '2026-12-15T00:00:00.000Z';
const _phrases = [
  'Copper kettles humming in the kitchen',
  'Paper boats are sailing down the gutter',
  'Every lantern on the wall is burning',
  'I will walk the long way home tonight',
];

const _engine = AutoLyricsBackgroundEngine(
  modelPath: '/models/m.bin',
  modelSizeBytes: 10,
  modelSha256:
      'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
  modelLabel: 'small.en q5_1',
  threads: 4,
  language: 'en',
  dtwPreset: 'small.en',
  beamSize: 5,
);

/// The engine's transcript JSON (sonus_asr.cpp) for the four phrases.
String _transcript({double p = 0.93}) => jsonEncode({
  'segments': [
    for (final (i, text) in _phrases.indexed)
      {
        'startMs': 10000 + i * 4000,
        'endMs': 13500 + i * 4000,
        'noSpeech': 0.01,
        'text': ' $text',
        'words': [
          for (final (w, word) in text.split(' ').indexed)
            {'text': ' $word', 'startMs': 10000 + i * 4000 + w * 300, 'p': p},
        ],
      },
  ],
});

/// The listener is using Sonus on battery, nothing playing.
final _inUseOnBattery = allowedConditions.copyWith(
  charging: false,
  idle: false,
);

/// Runs [after] once the kept result was read, before the job commits.
class _ThenProvider implements AsrWordTimestampProvider {
  _ThenProvider(this.inner, this.after);

  final AsrWordTimestampProvider inner;
  void Function() after;

  @override
  bool get isAvailable => inner.isAvailable;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) async {
    final transcript = await inner.transcribe(request);
    after();
    return transcript;
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late Directory root;
  late SqliteAutoLyricsStatusStore store;
  late FakeDeviceWorkSignals signals;
  late AutoLyricsBackgroundResults results;
  late _ThenProvider provider;
  AutoLyricsWorkQueue? built;
  late AutoLyricsWorkQueue queue;

  setUp(() async {
    built = null;
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    await seedConnectedLibrary(db, key: 'one');
    await seedMediaBinding(db, key: 'one');
    await db.update(DatabaseTables.mediaFileBindings, {
      'audio_signature': _signature,
    });
    // No lyrics at all: the song needs transcription.
    await db.delete(DatabaseTables.trackLyrics);
    store = SqliteAutoLyricsStatusStore(appDatabase: app);
    await store.detect([_song]);
    root = await Directory.systemTemp.createTemp('sonus_al_bg_save');
    results = AutoLyricsBackgroundResults(directory: () async => root.path);
    provider = _ThenProvider(
      BackgroundTranscriptProvider(
        results: results,
        engine: () async => _engine,
      ),
      () {},
    );
    signals = FakeDeviceWorkSignals(_inUseOnBattery);
    built = queue = AutoLyricsWorkQueue(
      statusStore: store,
      signals: signals,
      budget: AutoLyricsWorkBudget.unlimitedForTesting,
      jobs: const {},
      ingestJobs: {
        AutoLyricsNeed.transcription: AutoLyricsTranscriptionWork(
          AutoLyricsTranscriptionJob(appDatabase: app, asr: provider),
        ),
      },
    );
  });

  tearDown(() async {
    await built?.dispose();
    await signals.close();
    await app.close();
    await root.delete(recursive: true);
  });

  /// A result as the Kotlin worker writes it.
  Future<void> keep({String? transcript, String? failure}) {
    final body = <String, Object?>{
      'version': 1,
      'songId': _song,
      'audioPath': '/device/music/one.mp3',
      'audioSignature': _signature,
      'modelSha256': _engine.modelSha256,
      'optionsKey': _engine.optionsKey,
      'engine': 'whisper.cpp v1.9.6 small.en q5_1',
      'createdAtMs': 1,
    };
    if (failure != null) {
      body
        ..['status'] = 'failed'
        ..['code'] = failure;
    } else {
      final text = transcript ?? _transcript();
      body
        ..['status'] = 'ok'
        ..['transcriptSha256'] = sha256.convert(utf8.encode(text)).toString()
        ..['transcript'] = text;
    }
    return File('${root.path}/k.json').writeAsString(jsonEncode(body));
  }

  Future<void> settle() async {
    String fingerprint() =>
        '${queue.runningSongId}|${queue.waiting}|${queue.ingesting}';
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

  Future<Map<String, Object?>?> lyrics() async =>
      (await db.query(DatabaseTables.trackLyrics)).firstOrNull;

  Future<void> ingest() async {
    queue.start();
    expect(await queue.ingest(_song), isTrue);
    await settle();
  }

  test('a kept transcription is saved on battery with Sonus open, as draft '
      'text with its confidence, its marker and its status', () async {
    await keep();
    await ingest();

    final row = (await lyrics())!;
    final plain = LyricsText.fromRow(row, LyricsTextKind.plain);
    final synced = LyricsText.fromRow(row, LyricsTextKind.synced);
    expect(plain.text, _phrases.join('\n'));
    expect(plain.source, LyricsSource.generated);
    expect(synced.source, LyricsSource.generated);
    expect(TranscribedLyricsText.isTranscribed(synced.text), isTrue);
    expect(plain.confidence, closeTo(0.93, 1e-9));
    final status = (await store.read(_song))!;
    expect(status.state, AutoLyricsState.generated);
    expect(status.qualityTier, AutoLyricsQualityTier.experimentalTranscription);
    expect(status.engine, 'whisper.cpp v1.9.6 small.en q5_1');
    expect(status.audioSignature, _signature);
  });

  test('an unreliable kept transcription is withheld: no text is shown as '
      'completed', () async {
    await keep(transcript: _transcript(p: 0.6));
    await ingest();
    expect(await lyrics(), isNull);
    expect((await store.read(_song))!.state, AutoLyricsState.withheld);
  });

  test('a kept failure is recorded as failed, with no text', () async {
    await keep(failure: 'time_limit');
    await ingest();
    expect(await lyrics(), isNull);
    final status = (await store.read(_song))!;
    expect(status.isTimedOut, isTrue);
  });

  test('lyrics the listener wrote after the background run are never '
      'overwritten', () async {
    await keep();
    // Ownership is checked again at the moment of the write.
    provider.after = () => unawaited(
      db.insert(DatabaseTables.trackLyrics, {
        'song_id': _song,
        'plain_text': 'My own words',
        'plain_source': 'user',
        'plain_user_edited_at': _stamp,
        'created_at': _stamp,
        'updated_at': _stamp,
      }),
    );
    await ingest();
    final row = (await lyrics())!;
    expect(row['plain_text'], 'My own words');
    expect(row['plain_source'], 'user');
    expect(row['synced_text'], isNull);
    expect((await store.read(_song))?.state, isNot(AutoLyricsState.generated));
  });

  for (final (name, row) in [
    (
      'provider lyrics',
      {'plain_text': 'Licensed words', 'plain_source': 'provider'},
    ),
    (
      'a deliberate removal',
      {
        'plain_text': null,
        'plain_source': 'user',
        'plain_user_edited_at': _stamp,
      },
    ),
  ]) {
    test('$name arriving after the background run is never replaced', () async {
      await keep();
      provider.after = () => unawaited(
        db.insert(DatabaseTables.trackLyrics, {
          ...row,
          'song_id': _song,
          'created_at': _stamp,
          'updated_at': _stamp,
        }),
      );
      await ingest();
      final stored = (await lyrics())!;
      expect(stored['plain_text'], row['plain_text']);
      expect(stored['plain_source'], row['plain_source']);
      expect(stored['synced_text'], isNull);
      expect(
        (await store.read(_song))?.state,
        isNot(AutoLyricsState.generated),
      );
    });
  }

  test('playback starting during the save defers it and keeps the result; '
      'it is saved when playback stops', () async {
    await keep();
    provider.after = () => signals.set(_inUseOnBattery.copyWith(playing: true));
    await ingest();
    expect(await lyrics(), isNull);
    expect((await store.read(_song))!.state, AutoLyricsState.pending);
    expect(queue.ingesting, [_song]);
    expect(await results.songIds(), {_song});

    provider.after = () {};
    signals.set(_inUseOnBattery);
    await settle();
    expect((await store.read(_song))!.state, AutoLyricsState.generated);
  });

  test('AutoLyrics turned off during the save stores nothing', () async {
    await keep();
    provider.after = () =>
        signals.set(_inUseOnBattery.copyWith(enabled: false));
    await ingest();
    expect(await lyrics(), isNull);
    expect((await store.read(_song))!.state, AutoLyricsState.pending);
  });

  test(
    'Cancel during the save stores nothing and records the cancel',
    () async {
      await keep();
      provider.after = () => unawaited(queue.cancel(_song));
      await ingest();
      expect(await lyrics(), isNull);
      final status = (await store.read(_song))!;
      expect(status.state, AutoLyricsState.failed);
      expect(status.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);
    },
  );

  test('a damaged kept file is never saved; the song waits for a normal '
      'run', () async {
    await File(
      '${root.path}/k.json',
    ).writeAsString('{"version":1,"songId":"song-one","sta');
    await ingest();
    expect(await lyrics(), isNull);
    expect((await store.read(_song))!.state, AutoLyricsState.pending);
    expect(queue.waiting, [_song]);
  });
}

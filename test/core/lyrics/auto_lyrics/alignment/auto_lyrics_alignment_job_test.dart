// Sonus 1.7 AutoLyrics, AL2: storing an alignment as generated
// synchronised lyrics with its status, through the precedence rule.
// Disposable in-memory databases, a fake engine and invented text only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/aligned_lyrics_text.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/auto_lyrics_alignment_job.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/lyrics_aligner.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';

import '../../../../support/library_seed.dart';

const _lines = [
  'Copper kettles humming in the quiet kitchen light',
  'Paper boats are sailing down the gutter after rain',
  'Every lantern on the harbour wall is burning bright',
  'I will walk the long way home and never feel the same',
  'Seven sparrows gather on the wire above the lane',
  'Morning trains are rattling through the valley floor',
];
final _text = _lines.join('\n');

List<AsrWord> _sung({double p = 0.8}) => [
  for (final (l, line) in _lines.indexed)
    for (final (w, word) in line.split(' ').indexed)
      AsrWord(
        text: word,
        start: Duration(milliseconds: 10000 + l * 4000 + w * 350),
        probability: p,
      ),
];

class _FakeAsr implements AsrWordTimestampProvider {
  _FakeAsr(this.words, {this.onTranscribe, this.error});

  final List<AsrWord> words;
  final Future<void> Function()? onTranscribe;
  final Object? error;
  final requests = <AsrRequest>[];

  @override
  bool get isAvailable => true;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) async {
    requests.add(request);
    await onTranscribe?.call();
    if (error != null) throw error!;
    return AsrTranscript(words: words, engine: 'fake-engine test-model');
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  final clock = DateTime.utc(2026, 12, 14, 12);

  Future<void> setLyrics(Map<String, Object?> values) => db.update(
    DatabaseTables.trackLyrics,
    values,
    where: 'song_id = ?',
    whereArgs: ['song-one'],
  );

  setUp(() async {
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
    await setLyrics({'plain_text': _text, 'plain_source': 'embedded'});
  });

  tearDown(() => app.close());

  Future<Map<String, Object?>> lyrics() async =>
      (await db.query(DatabaseTables.trackLyrics)).single;

  AutoLyricsAlignmentJob job(AsrWordTimestampProvider asr) =>
      AutoLyricsAlignmentJob(appDatabase: app, asr: asr, now: () => clock);

  Future<AutoLyricsStatus?> status() =>
      SqliteAutoLyricsStatusStore(appDatabase: app).read('song-one');

  test(
    'with the production binding nothing is read, run or recorded',
    () async {
      final before = await lyrics();
      final outcome = await job(
        const UnavailableAsrWordTimestampProvider(),
      ).run('song-one');
      expect(outcome, AutoLyricsAlignmentOutcome.engineUnavailable);
      expect(await lyrics(), before);
      expect(await db.query(DatabaseTables.autoLyricsStatus), isEmpty);
    },
  );

  test('an accepted alignment is stored as generated synchronised text, '
      'tier 2, with its status; the trusted text is untouched', () async {
    final asr = _FakeAsr(_sung());
    final outcome = await job(asr).run('song-one');

    expect(outcome, AutoLyricsAlignmentOutcome.generated);
    expect(asr.requests.single.audioPath, '/device/music/one.mp3');
    final row = await lyrics();
    expect(row['plain_text'], _text);
    expect(row['plain_source'], 'embedded');
    expect(row['synced_source'], 'generated');
    expect(row['synced_confidence'], closeTo(0.8, 1e-9));
    final stored = (row['synced_text']! as String).split('\n');
    // The header names the timed lines of the trusted text it was aligned
    // to, so uncertain lines stay visible without a time.
    expect(
      stored.first,
      startsWith('[sonus-aligned:v1/${AlignedLyricsText.fingerprint(_text)}/'),
    );
    expect(stored[1], '[00:10.00]${_lines.first}');
    // Generated text stays on this device (O5).
    expect(LyricsRows.hasDeviceLocal(row), isTrue);

    final s = (await status())!;
    expect(s.state, AutoLyricsState.generated);
    expect(s.method, AutoLyricsMethod.alignment);
    expect(s.qualityTier, AutoLyricsQualityTier.functionalSynchronisation);
    expect(s.confidence, closeTo(0.8, 1e-9));
    expect(s.linesTotal, 6);
    expect(s.linesTimed, 6);
    expect(s.engine, 'fake-engine test-model');
    expect(s.algorithmVersion, LyricsAligner.algorithmVersion);
    expect(s.audioSignature, 'v1:5000:abc');
    expect(s.sourceTextHash, SqliteAutoLyricsStatusStore.textHash(_text));
    expect(s.attempts, 1);
    expect(
      (await db.query(DatabaseTables.autoLyricsStatus)).single['quality_tier'],
      2,
    );
  });

  test('a gated result stores no text, only its withheld status', () async {
    final phantom = [
      for (var i = 0; i < 10; i++)
        for (final word in 'the world is a fan'.split(' '))
          AsrWord(
            text: word,
            start: Duration(seconds: 20 + i),
            probability: 0.98,
          ),
    ];
    final outcome = await job(_FakeAsr(phantom)).run('song-one');
    expect(outcome, AutoLyricsAlignmentOutcome.withheld);
    final row = await lyrics();
    expect(row['synced_text'], isNull);
    final s = (await status())!;
    expect(s.state, AutoLyricsState.withheld);
    expect(s.qualityTier, isNull);
    expect(s.linesTimed, 0);
  });

  test('never replaces better synchronised text: an embedded text without '
      'timestamps is kept', () async {
    await setLyrics({
      'synced_text': 'untimed words from the tag',
      'synced_source': 'embedded',
    });
    final before = await lyrics();
    final outcome = await job(_FakeAsr(_sung())).run('song-one');
    expect(outcome, AutoLyricsAlignmentOutcome.superseded);
    expect(await lyrics(), before);
  });

  test("never runs over the listener's own synchronised text", () async {
    await setLyrics({
      'synced_text': '[00:01.00]Mine',
      'synced_source': 'user',
      'synced_user_edited_at': '2026-12-01T00:00:00.000Z',
    });
    final asr = _FakeAsr(_sung());
    expect(
      await job(asr).run('song-one'),
      AutoLyricsAlignmentOutcome.notNeeded,
    );
    expect(asr.requests, isEmpty);
  });

  test('provider text and songs without text are not aligned', () async {
    await setLyrics({'plain_source': 'provider'});
    final asr = _FakeAsr(_sung());
    expect(
      await job(asr).run('song-one'),
      AutoLyricsAlignmentOutcome.notNeeded,
    );
    await setLyrics({'plain_text': null, 'plain_source': null});
    expect(
      await job(asr).run('song-one'),
      AutoLyricsAlignmentOutcome.notNeeded,
    );
    expect(asr.requests, isEmpty);
  });

  test('text that changes while the engine runs is never timed with the '
      'old timing', () async {
    final asr = _FakeAsr(
      _sung(),
      onTranscribe: () => setLyrics({
        'plain_text': 'Different words now',
        'plain_source': 'user',
        'plain_user_edited_at': '2026-12-14T11:00:00.000Z',
      }),
    );
    final outcome = await job(asr).run('song-one');
    expect(outcome, AutoLyricsAlignmentOutcome.superseded);
    final row = await lyrics();
    expect(row['synced_text'], isNull);
    expect((await status())!.state, AutoLyricsState.none);
  });

  test(
    'a song without available audio is left for later, unrecorded',
    () async {
      await db.update(DatabaseTables.mediaFileBindings, {'is_available': 0});
      expect(
        await job(_FakeAsr(_sung())).run('song-one'),
        AutoLyricsAlignmentOutcome.noAudio,
      );
      expect(await status(), isNull);
    },
  );

  test('an engine error is recorded as failed and reported', () async {
    final asr = _FakeAsr(_sung(), error: StateError('decoder crashed'));
    await expectLater(job(asr).run('song-one'), throwsStateError);
    final s = (await status())!;
    expect(s.state, AutoLyricsState.failed);
    expect(s.failureCode, 'engineError');
    expect(s.qualityTier, isNull);
    expect((await lyrics())['synced_text'], isNull);
  });

  test('a recording the engine cannot read is recorded as failed with the '
      "engine's reason, without throwing", () async {
    final asr = _FakeAsr(
      _sung(),
      error: const AsrEngineFailure('audioUndecodable'),
    );
    expect(await job(asr).run('song-one'), AutoLyricsAlignmentOutcome.failed);
    final s = (await status())!;
    expect(s.state, AutoLyricsState.failed);
    expect(s.failureCode, 'audioUndecodable');
    expect(s.isTimedOut, isFalse);
    expect(s.canRetryOnRequest, isTrue);
    expect((await lyrics())['synced_text'], isNull);
  });

  test('running again replaces only its own generated text', () async {
    await job(_FakeAsr(_sung(p: 0.6))).run('song-one');
    final outcome = await job(_FakeAsr(_sung(p: 0.9))).run('song-one');
    expect(outcome, AutoLyricsAlignmentOutcome.generated);
    expect((await lyrics())['synced_confidence'], closeTo(0.9, 1e-9));
    expect((await status())!.attempts, 2);
  });
}

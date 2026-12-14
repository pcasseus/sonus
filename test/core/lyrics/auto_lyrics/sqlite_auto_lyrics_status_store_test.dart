// Sonus 1.7 AutoLyrics, AL1: the device-local status store and
// missing-lyrics detection at import and for the library. Disposable
// in-memory databases and invented text only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';

import '../../../support/library_seed.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late SqliteAutoLyricsStatusStore store;
  var clock = DateTime.utc(2026, 12, 14, 9);

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    // song-plain: legacy plain text; song-timed: usable synchronised text;
    // song-bare: no lyrics row.
    await seedConnectedLibrary(db, key: 'plain');
    await seedConnectedLibrary(db, key: 'timed', week: 1);
    await seedConnectedLibrary(db, key: 'bare', week: 2);
    await db.update(
      DatabaseTables.trackLyrics,
      {'synced_text': '[00:01.00]Lantern', 'synced_source': 'sidecarLrc'},
      where: 'song_id = ?',
      whereArgs: ['song-timed'],
    );
    await db.delete(
      DatabaseTables.trackLyrics,
      where: 'song_id = ?',
      whereArgs: ['song-bare'],
    );
    store = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
  });

  tearDown(() => app.close());

  Future<Map<String, AutoLyricsStatus>> all() async => {
    for (final row in await db.query(DatabaseTables.autoLyricsStatus))
      row['song_id']! as String: AutoLyricsStatus.fromRow(row)!,
  };

  test(
    'the library pass records each song missing lyrics, with its need',
    () async {
      final summary = await store.detectLibrary();
      expect(summary.examined, 3);
      expect(summary.recorded, 2);
      final rows = await all();
      expect(rows.keys, {'song-plain', 'song-bare'});
      expect(rows['song-plain']!.state, AutoLyricsState.none);
      expect(rows['song-plain']!.need, AutoLyricsNeed.timing);
      expect(rows['song-bare']!.need, AutoLyricsNeed.transcription);
      expect(rows['song-bare']!.qualityTier, isNull);
      expect(rows['song-bare']!.detectedAt, '2026-12-14T09:00:00.000Z');
    },
  );

  test('detection at import looks only at the given songs, and skips songs '
      'that do not exist', () async {
    final summary = await store.detect(['song-bare', 'song-unknown']);
    expect(summary.examined, 1);
    expect((await all()).keys, {'song-bare'});
  });

  test('running again changes nothing; a changed need is updated', () async {
    await store.detectLibrary();
    final first = await all();
    clock = clock.add(const Duration(hours: 1));
    final again = await store.detectLibrary();
    expect(again.recorded + again.updated + again.cleared, 0);
    expect(
      (await all()).map((k, v) => MapEntry(k, v.toRow())),
      first.map((k, v) => MapEntry(k, v.toRow())),
    );

    // A sidecar with plain text arrives for song-bare.
    await db.insert(DatabaseTables.trackLyrics, {
      'song_id': 'song-bare',
      'plain_text': 'Found words',
      'plain_source': 'sidecarTxt',
      'created_at': fixtureTimestamp,
      'updated_at': fixtureTimestamp,
    });
    final changed = await store.detect(['song-bare']);
    expect(changed.updated, 1);
    final bare = (await all())['song-bare']!;
    expect(bare.need, AutoLyricsNeed.timing);
    expect(bare.detectedAt, '2026-12-14T09:00:00.000Z');
    expect(bare.updatedAt, '2026-12-14T10:00:00.000Z');
  });

  test('a waiting song that gains usable lyrics loses its row', () async {
    await store.detectLibrary();
    await store.markPending('song-plain');
    await db.update(
      DatabaseTables.trackLyrics,
      {'synced_text': '[00:02.00]Lantern', 'synced_source': 'embedded'},
      where: 'song_id = ?',
      whereArgs: ['song-plain'],
    );
    final summary = await store.detect(['song-plain']);
    expect(summary.cleared, 1);
    expect((await all()).keys, {'song-bare'});
  });

  test('outcomes are kept as they are, so nothing retries in a loop', () async {
    await store.detectLibrary();
    await store.recordOutcome(
      songId: 'song-bare',
      state: AutoLyricsState.skippedInstrumental,
      need: AutoLyricsNeed.transcription,
      method: AutoLyricsMethod.transcription,
      engine: 'test-engine',
    );
    await store.recordOutcome(
      songId: 'song-plain',
      state: AutoLyricsState.failed,
      need: AutoLyricsNeed.timing,
      failureCode: 'engineUnavailable',
    );
    final before = await all();
    expect(before['song-bare']!.attempts, 1);
    expect(before['song-plain']!.failureCode, 'engineUnavailable');
    expect(before['song-plain']!.processedAt, isNotNull);

    await store.detectLibrary();
    expect(
      (await all()).map((k, v) => MapEntry(k, v.toRow())),
      before.map((k, v) => MapEntry(k, v.toRow())),
    );
    expect(await store.markPending('song-bare'), isFalse);
  });

  test('pending only from waiting', () async {
    expect(await store.markPending('song-plain'), isFalse, reason: 'no row');
    await store.detectLibrary();
    expect(await store.markPending('song-plain'), isTrue);
    expect((await store.read('song-plain'))!.state, AutoLyricsState.pending);
  });

  test('outcome arguments are checked', () async {
    expect(
      () => store.recordOutcome(
        songId: 'song-bare',
        state: AutoLyricsState.generated,
        need: AutoLyricsNeed.transcription,
      ),
      throwsArgumentError,
    );
    expect(
      () => store.recordOutcome(
        songId: 'song-bare',
        state: AutoLyricsState.failed,
        need: AutoLyricsNeed.transcription,
      ),
      throwsArgumentError,
    );
    expect(
      () => store.recordOutcome(
        songId: 'song-bare',
        state: AutoLyricsState.withheld,
        need: AutoLyricsNeed.transcription,
        failureCode: 'x',
      ),
      throwsArgumentError,
    );
  });

  test('a row this version cannot read is replaced by detection, never '
      'guessed', () async {
    await db.execute('PRAGMA ignore_check_constraints = ON');
    await db.insert(DatabaseTables.autoLyricsStatus, {
      'song_id': 'song-bare',
      'state': 'fromTheFuture',
      'need': 'transcription',
      'detected_at': fixtureTimestamp,
      'updated_at': fixtureTimestamp,
    });
    await db.execute('PRAGMA ignore_check_constraints = OFF');
    expect(await store.read('song-bare'), isNull);
    await store.detect(['song-bare']);
    expect((await store.read('song-bare'))!.state, AutoLyricsState.none);
  });

  test('the text hash is a stable SHA-256 of the text', () {
    expect(
      SqliteAutoLyricsStatusStore.textHash('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });
}

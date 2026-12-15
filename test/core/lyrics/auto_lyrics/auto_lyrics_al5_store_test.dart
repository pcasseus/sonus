// Sonus 1.7 AutoLyrics AL5: the store operations behind the Lyrics page's
// actions (waiting songs, Regenerate) and the rule that editing draft
// lyrics makes them the listener's. Disposable in-memory databases and
// invented text only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';
import 'package:sonus_next/core/lyrics/sqlite_lyrics_provenance_store.dart';

import '../../../support/library_seed.dart';

const _transcribedSynced = '[sonus-transcribed:v1]\n[00:01.00]Paper moon';
const _alignedSynced =
    '[sonus-aligned:v1/0123456789abcdef/0]\n[00:01.00]Lantern';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late SqliteAutoLyricsStatusStore store;
  late SqliteLyricsProvenanceStore lyrics;
  var clock = DateTime.utc(2026, 12, 15, 9);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 15, 9);
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    await seedConnectedLibrary(db, key: 'c', week: 2);
    store = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
    lyrics = SqliteLyricsProvenanceStore(appDatabase: app, now: () => clock);
  });

  tearDown(() => app.close());

  Future<Map<String, Object?>> lyricsRow(String songId) async =>
      (await SqliteLyricsProvenanceStore.readIn(db, songId))!;

  Future<void> setLyrics(String songId, Map<String, Object?> values) =>
      db.update(
        DatabaseTables.trackLyrics,
        values,
        where: 'song_id = ?',
        whereArgs: [songId],
      );

  /// A stored draft transcription, as the AL3 job leaves it.
  Future<void> storeTranscription(String songId) async {
    await setLyrics(songId, {
      'plain_text': 'Paper moon',
      'plain_source': 'generated',
      'plain_confidence': 0.9,
      'synced_text': _transcribedSynced,
      'synced_source': 'generated',
      'synced_confidence': 0.9,
    });
    await store.detect([songId]);
    await SqliteAutoLyricsStatusStore.writeIn(
      db,
      AutoLyricsStatus(
        songId: songId,
        state: AutoLyricsState.generated,
        need: AutoLyricsNeed.transcription,
        method: AutoLyricsMethod.transcription,
        confidence: 0.9,
        attempts: 2,
        detectedAt: '2026-12-01T00:00:00.000Z',
        processedAt: '2026-12-01T00:00:00.000Z',
        updatedAt: '2026-12-01T00:00:00.000Z',
      ),
    );
  }

  /// Stored generated timing of the song's own (trusted) plain text.
  Future<void> storeAlignment(String songId) async {
    await setLyrics(songId, {
      'plain_text': 'Lantern',
      'plain_source': 'embedded',
      'synced_text': _alignedSynced,
      'synced_source': 'generated',
      'synced_confidence': 0.8,
    });
    await SqliteAutoLyricsStatusStore.writeIn(
      db,
      AutoLyricsStatus(
        songId: songId,
        state: AutoLyricsState.generated,
        need: AutoLyricsNeed.timing,
        method: AutoLyricsMethod.alignment,
        confidence: 0.8,
        attempts: 1,
        detectedAt: '2026-12-01T00:00:00.000Z',
        processedAt: '2026-12-01T00:00:00.000Z',
        updatedAt: '2026-12-01T00:00:00.000Z',
      ),
    );
  }

  group('waiting songs', () {
    test('lists queued songs first, then the most recently detected; '
        'never an outcome', () async {
      await store.detect(['song-a']);
      clock = clock.add(const Duration(minutes: 1));
      await store.detect(['song-b']);
      clock = clock.add(const Duration(minutes: 1));
      await store.detect(['song-c']);
      expect(await store.waitingSongIds(limit: 10), [
        'song-c',
        'song-b',
        'song-a',
      ]);

      await store.markPending('song-a');
      await store.recordOutcome(
        songId: 'song-c',
        state: AutoLyricsState.withheld,
        need: AutoLyricsNeed.timing,
      );
      expect(await store.waitingSongIds(limit: 10), ['song-a', 'song-b']);
      expect(await store.waitingSongIds(limit: 1), ['song-a']);
    });

    // Owner decision round 2 (§8.3): only songs added after AutoLyrics was
    // first turned on, unless the existing library is included.
    test('can list only songs added to the library after a moment', () async {
      const cutoff = '2026-12-10T00:00:00.000Z';
      await db.update(
        DatabaseTables.songs,
        {'created_at': '2026-12-11T08:00:00.000Z'},
        where: 'id = ?',
        whereArgs: ['song-b'],
      );
      await db.update(
        DatabaseTables.songs,
        {'created_at': cutoff},
        where: 'id = ?',
        whereArgs: ['song-c'],
      );
      await store.detect(['song-a', 'song-b', 'song-c']);
      await store.markPending('song-a');

      expect(await store.waitingSongIds(limit: 10, addedAfter: cutoff), [
        'song-b',
      ]);
      expect(await store.waitingSongIds(limit: 10), hasLength(3));
      expect(
        await store.songsAddedAfter([
          'song-a',
          'song-b',
          'song-c',
          'x',
        ], cutoff),
        {'song-b'},
      );
      expect(await store.songsAddedAfter(const [], cutoff), isEmpty);
    });
  });

  group('regeneration (listener request only)', () {
    test('removes a draft transcription and returns the song to waiting, '
        'keeping its attempts', () async {
      await storeTranscription('song-a');

      expect(await store.requestRegeneration('song-a'), isTrue);

      final row = await lyricsRow('song-a');
      for (final kind in LyricsTextKind.values) {
        expect(row[kind.textColumn], isNull);
        expect(row[kind.sourceColumn], isNull);
        expect(row[kind.userEditedAtColumn], isNull, reason: 'not a clear');
      }
      final status = (await store.read('song-a'))!;
      expect(status.state, AutoLyricsState.none);
      expect(status.need, AutoLyricsNeed.transcription);
      expect(status.attempts, 2);
      expect(status.detectedAt, '2026-12-01T00:00:00.000Z');
    });

    test('removes only the generated timing of trusted text', () async {
      await storeAlignment('song-a');

      expect(await store.requestRegeneration('song-a'), isTrue);

      final row = await lyricsRow('song-a');
      expect(row['plain_text'], 'Lantern');
      expect(row['plain_source'], 'embedded');
      expect(row['synced_text'], isNull);
      final status = (await store.read('song-a'))!;
      expect(status.state, AutoLyricsState.none);
      expect(status.need, AutoLyricsNeed.timing);
    });

    test('is refused once the listener edited or cleared the lyrics', () async {
      await storeTranscription('song-a');
      await lyrics.saveUserEdit(
        songId: 'song-a',
        kind: LyricsTextKind.plain,
        text: 'Paper moon, corrected',
      );
      await storeAlignment('song-b');
      await lyrics.saveUserEdit(
        songId: 'song-b',
        kind: LyricsTextKind.synced,
        text: null,
      );

      for (final id in ['song-a', 'song-b']) {
        final before = await lyricsRow(id);
        expect(await store.requestRegeneration(id), isFalse, reason: id);
        expect(await lyricsRow(id), before, reason: id);
        expect((await store.read(id))!.state, AutoLyricsState.generated);
      }
    });

    test('is refused for anything but a generated result', () async {
      await store.detect(['song-a']);
      await store.recordOutcome(
        songId: 'song-b',
        state: AutoLyricsState.failed,
        need: AutoLyricsNeed.timing,
        failureCode: 'timeLimit',
      );
      for (final id in ['song-a', 'song-b', 'song-c']) {
        final before = await lyricsRow(id);
        expect(await store.requestRegeneration(id), isFalse, reason: id);
        expect(await lyricsRow(id), before, reason: id);
      }
    });
  });

  group('editing draft lyrics makes them the listener\'s', () {
    test('editing the plain text of a draft removes the draft timing, '
        'not as a clear', () async {
      await storeTranscription('song-a');

      await lyrics.saveUserEdit(
        songId: 'song-a',
        kind: LyricsTextKind.plain,
        text: 'Paper moon, corrected',
      );

      final row = await lyricsRow('song-a');
      expect(row['plain_text'], 'Paper moon, corrected');
      expect(row['plain_source'], 'user');
      expect(row['synced_text'], isNull);
      expect(row['synced_source'], isNull);
      expect(row['synced_user_edited_at'], isNull);
    });

    test(
      'editing the synced text of a draft removes the draft plain text',
      () async {
        await storeTranscription('song-a');

        await lyrics.saveUserEdit(
          songId: 'song-a',
          kind: LyricsTextKind.synced,
          text: '[00:01.00]Paper moon, corrected',
        );

        final row = await lyricsRow('song-a');
        expect(row['synced_source'], 'user');
        expect(row['plain_text'], isNull);
        expect(row['plain_source'], isNull);
      },
    );

    test('generated timing of trusted text is kept when its plain text is '
        'edited, and trusted text is kept when the timing is edited', () async {
      await storeAlignment('song-a');
      await lyrics.saveUserEdit(
        songId: 'song-a',
        kind: LyricsTextKind.plain,
        text: 'Lantern, corrected',
      );
      var row = await lyricsRow('song-a');
      expect(row['synced_text'], _alignedSynced);
      expect(row['synced_source'], 'generated');

      await storeAlignment('song-b');
      await lyrics.saveUserEdit(
        songId: 'song-b',
        kind: LyricsTextKind.synced,
        text: '[00:02.00]Lantern',
      );
      row = await lyricsRow('song-b');
      expect(row['plain_text'], 'Lantern');
      expect(row['plain_source'], 'embedded');
    });
  });
}

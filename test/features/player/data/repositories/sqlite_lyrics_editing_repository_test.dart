// App Update 1.7 Track L: the listener's lyrics changes, on a real database.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';
import 'package:sonus_next/core/lyrics/sqlite_lyrics_provenance_store.dart';
import 'package:sonus_next/features/player/data/daos/track_lyrics_dao.dart';
import 'package:sonus_next/features/player/data/repositories/sqlite_lyrics_editing_repository.dart';
import 'package:sonus_next/features/player/domain/models/editable_lyrics.dart';

import '../../../../support/recovery_fixtures.dart';

void main() {
  sqfliteFfiInit();

  late Directory root;
  late AppDatabase app;
  late SqliteLyricsProvenanceStore store;
  late SqliteLyricsEditingRepository repository;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_lyrics_editing_');
    app = fileAppDatabase(root, 'editing.db');
    await seedConnectedLibrary(await app.database, key: 'a');
    await (await app.database).delete(DatabaseTables.trackLyrics);
    store = SqliteLyricsProvenanceStore(appDatabase: app);
    repository = SqliteLyricsEditingRepository(store);
  });

  tearDown(() async {
    await app.close();
    await root.delete(recursive: true);
  });

  test('a timing change is stored as the listener\'s offset and shown on '
      'read', () async {
    await (await app.database).insert(DatabaseTables.trackLyrics, {
      'song_id': 'song-a',
      'synced_text': '[00:10.00]Line',
      'created_at': fixtureTimestamp,
      'updated_at': fixtureTimestamp,
    });

    await repository.setOffset('song-a', const Duration(milliseconds: -400));

    final row = (await store.read('song-a'))!;
    expect(row['offset_ms'], -400);
    expect(row['offset_user_edited_at'], isNotNull);
    expect(row['synced_text'], '[00:10.00]Line');
    final lyrics = await TrackLyricsDao(
      await app.database,
    ).findBySongId('song-a');
    expect(
      lyrics!.syncedLines.single.timestamp,
      const Duration(milliseconds: 10400),
    );
  });

  Future<void> insert(Map<String, Object?> columns) async =>
      (await app.database).insert(DatabaseTables.trackLyrics, {
        'song_id': 'song-a',
        'created_at': fixtureTimestamp,
        'updated_at': fixtureTimestamp,
        ...columns,
      });

  Future<LyricsWriteResult> automatic({String? plain, String? synced}) =>
      store.saveAutomatic(
        songId: 'song-a',
        plain: plain == null
            ? null
            : LyricsCandidate(text: plain, source: LyricsSource.sidecarTxt),
        synced: synced == null
            ? null
            : LyricsCandidate(text: synced, source: LyricsSource.embedded),
      );

  test('saved text is the listener\'s edit and no automatic source '
      'replaces it', () async {
    await insert({'plain_text': 'Legacy', 'synced_text': '[00:01.00]Old'});

    await repository.saveText(
      'song-a',
      LyricsTextKind.synced,
      '  [00:02.00]Mine\n',
    );

    var row = (await store.read('song-a'))!;
    expect(row['synced_text'], '[00:02.00]Mine');
    expect(row['synced_source'], 'user');
    expect(row['synced_user_edited_at'], isNotNull);
    expect(row['plain_text'], 'Legacy');

    final result = await automatic(synced: '[00:01.00]Rescan');
    expect(result.synced, isFalse);
    row = (await store.read('song-a'))!;
    expect(row['synced_text'], '[00:02.00]Mine');
  });

  test('blank text clears that kind and it stays cleared', () async {
    await insert({'plain_text': 'Words', 'synced_text': '[00:01.00]Line'});

    await repository.saveText('song-a', LyricsTextKind.plain, '   ');
    await automatic(plain: 'Sidecar words');

    final row = (await store.read('song-a'))!;
    expect(row['plain_text'], isNull);
    expect(row['plain_source'], 'user');
    expect(row['synced_text'], '[00:01.00]Line');
    expect((await repository.read('song-a')).plain, isNull);
  });

  test(
    'reads the stored texts, withholding display-only provider text',
    () async {
      expect((await repository.read('song-a')).plain, isNull);

      await insert({
        'plain_text': 'Licensed words',
        'plain_source': 'provider',
        'provider': 'p',
        'provider_licence': 'displayOnly',
        'synced_text': '[00:01.00]Mine',
        'synced_source': 'sidecarLrc',
      });

      final lyrics = await repository.read('song-a');
      expect(lyrics.plain, isNull);
      expect(lyrics.synced, '[00:01.00]Mine');
    },
  );

  test('text over the limit is refused and nothing is written', () async {
    await expectLater(
      repository.saveText(
        'song-a',
        LyricsTextKind.plain,
        'a' * (LyricsLimits.maxLength + 1),
      ),
      throwsArgumentError,
    );
    expect(await store.read('song-a'), isNull);
  });
}

// App Update 1.7 Track L: the listener's lyrics changes, on a real database.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/sqlite_lyrics_provenance_store.dart';
import 'package:sonus_next/features/player/data/daos/track_lyrics_dao.dart';
import 'package:sonus_next/features/player/data/repositories/sqlite_lyrics_editing_repository.dart';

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
}

// Sonus 1.7 AutoLyrics (owner decision 2026-12-14): when AutoLyrics is
// first enabled, a deferred, resumable inventory of existing songs missing
// lyrics. It records needs only and never starts any transcription.
// Disposable in-memory databases and invented text only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_inventory_scan.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';

import '../../../support/library_seed.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late SqliteAutoLyricsStatusStore status;
  late Map<String, String> prefs;
  late AutoLyricsScanProgressStore progress;
  final clock = DateTime.utc(2026, 12, 14, 9);

  AutoLyricsInventoryScan scan({int pageSize = 2}) => AutoLyricsInventoryScan(
    statusStore: status,
    progressStore: progress,
    pageSize: pageSize,
    now: () => clock,
  );

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    // Five songs: song-a and song-c keep plain text (timing needed),
    // song-b has usable synced text, song-d and song-e have no lyrics.
    for (final (i, key) in ['a', 'b', 'c', 'd', 'e'].indexed) {
      await seedConnectedLibrary(db, key: key, week: i);
    }
    await db.update(
      DatabaseTables.trackLyrics,
      {'synced_text': '[00:01.00]Lantern', 'synced_source': 'sidecarLrc'},
      where: 'song_id = ?',
      whereArgs: ['song-b'],
    );
    await db.delete(
      DatabaseTables.trackLyrics,
      where: 'song_id IN (?, ?)',
      whereArgs: ['song-d', 'song-e'],
    );
    status = SqliteAutoLyricsStatusStore(appDatabase: app, now: () => clock);
    prefs = {};
    progress = AutoLyricsScanProgressStore.forTesting(
      getString: (key) async => prefs[key],
      setString: (key, value) async => prefs[key] = value,
    );
  });

  tearDown(() => app.close());

  Future<Map<String, AutoLyricsStatus>> rows() async => {
    for (final row in await db.query(DatabaseTables.autoLyricsStatus))
      row['song_id']! as String: AutoLyricsStatus.fromRow(row)!,
  };

  test('nothing is scanned until the scan is requested', () async {
    final run = await scan().resume();
    expect(run.stop, AutoLyricsScanStop.notRequested);
    expect(await rows(), isEmpty);
  });

  test('requesting the scan does not scan', () async {
    final started = await scan().begin();
    expect(started.startedAt, '2026-12-14T09:00:00.000Z');
    expect(started.isComplete, isFalse);
    expect(await rows(), isEmpty);
  });

  test('a full run records every song missing lyrics, page by page', () async {
    await scan().begin();
    final run = await scan().resume();
    expect(run.stop, AutoLyricsScanStop.complete);
    expect(run.summary.examined, 5);
    expect(run.progress!.examined, 5);
    expect(run.progress!.isComplete, isTrue);
    final recorded = await rows();
    expect(recorded.keys, {'song-a', 'song-c', 'song-d', 'song-e'});
    expect(recorded['song-a']!.need, AutoLyricsNeed.timing);
    expect(recorded['song-d']!.need, AutoLyricsNeed.transcription);
    // A need only: nothing is pending, nothing was transcribed.
    expect(recorded.values.map((s) => s.state).toSet(), {AutoLyricsState.none});
  });

  test('a paused scan resumes where it stopped, even in a new session, and '
      'examines every song exactly once', () async {
    await scan().begin();
    var pages = 0;
    final first = await scan().resume(shouldPause: () => pages++ >= 1);
    expect(first.stop, AutoLyricsScanStop.paused);
    expect(first.progress!.examined, 2);
    expect(first.progress!.afterSongId, 'song-b');
    expect((await rows()).keys, {'song-a'});

    // A new scan object reads the saved place (as after a restart).
    final second = await scan().resume();
    expect(second.stop, AutoLyricsScanStop.complete);
    expect(second.summary.examined, 3);
    expect(second.progress!.examined, 5);
    expect((await rows()).keys, {'song-a', 'song-c', 'song-d', 'song-e'});
  });

  test('a finished scan is not repeated, and enabling again never restarts '
      'it', () async {
    await scan().begin();
    await scan().resume();
    final again = await scan().begin();
    expect(again.isComplete, isTrue);
    final run = await scan().resume();
    expect(run.stop, AutoLyricsScanStop.complete);
    expect(run.summary.examined, 0);
  });

  test('a page size that divides the library still finishes', () async {
    await scan(pageSize: 5).begin();
    final run = await scan(pageSize: 5).resume();
    expect(run.stop, AutoLyricsScanStop.complete);
    expect(run.progress!.examined, 5);
  });

  test('unreadable progress is reported, never taken as finished', () async {
    prefs[AutoLyricsScanProgressStore.key] = '{"version": 99}';
    expect(scan().resume(), throwsFormatException);
    prefs[AutoLyricsScanProgressStore.key] = 'not json';
    expect(scan().resume(), throwsFormatException);
  });
}

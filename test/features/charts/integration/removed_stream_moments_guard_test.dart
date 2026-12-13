// 1.6 production polish (owner-approved 2026-12-12): permanently deleting
// removed streams never lets a recalculated past be told as news.
//
// The Moments guard tells a story only if it could have been observed
// live: it replays history as it stood before each removal, reading the
// removed plays back. The Dec 12 cleanup deleted those plays, the read-back
// found nothing, the past it replayed became the corrected one, and 18
// back-dated Moments the guard had withheld until then were published. The
// guard now rebuilds deleted plays from the removal's audit rows.
//
// The scenario has the shape of that cleanup, on synthetic songs and
// disposable databases only: 44 sessions across four removals (29 + 13 + 1
// + 1), made before permanent removal began and deleted on confirmation,
// with a song the corrected history makes #1 in the past. Real SQLite
// throughout: plays, sessions, ledger, effects, Moments, purge and sync.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/data/repositories/official_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_correction_effect_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_removed_play_archive.dart';
import 'package:sonus_next/features/charts/data/services/removed_stream_purge.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_deletion_journal_reader.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/sync/application/services/cloud_archive_sync_service.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

import '../../../support/in_memory_cloud_archive.dart';

const _user = 'user_1';
final _seeded = DateTime.utc(2026, 11, 1).toIso8601String();

/// Synthetic songs: (id, artist).
const _songs = [
  ('doses', 'flo'),
  ('fth', 'dimez'),
  ('fifteen', 'madison'),
  ('baby', 'madison'),
  ('fresh', 'tinashe'),
];

/// The #1 the corrected history implies for "baby" on Dec 6: only the
/// removal of the 29 "doses" sessions makes it, so it is never news.
const _babyNumberOne = 'alltime|songs|numberOne|song-baby|';

/// The removals, made before permanent removal began (as on Dec 10-11).
final _removals = [
  ('r-doses', 'doses', DateTime.utc(2026, 12, 10, 20, 2)),
  ('r-fth', 'fth', DateTime.utc(2026, 12, 10, 20, 4)),
  ('r-fth-2', 'fth', DateTime.utc(2026, 12, 10, 20, 5)),
  ('r-fifteen', 'fifteen', DateTime.utc(2026, 12, 11, 14, 21)),
];

/// When the build with permanent removal first ran, and the cleanup.
final _firstRun = DateTime.utc(2026, 12, 12, 12, 20);
final _cleanup = DateTime.utc(2026, 12, 12, 12, 43);

class _Device {
  _Device(this.name, this.dir, this.cloud);

  final String name;
  final Directory dir;
  final InMemoryCloudArchive cloud;
  final _Library library = _Library();
  DateTime now = DateTime.utc(2026, 11, 1);
  int purges = 0;

  /// Whether this device runs the build with permanent removal; before
  /// it, removals were only excluded (the passes before Dec 12).
  bool permanentRemoval = false;

  /// Told what each pass told and withheld, by provenance.
  void Function(ProvenanceReport report)? onProvenance;

  late AppDatabase database = _open();

  AppDatabase _open() => AppDatabase(
    databaseFactory: databaseFactoryFfi,
    databasePath: p.join(dir.path, '$name.db'),
  );

  /// Closes and opens the database again, as an app restart does.
  Future<void> restart() async {
    await database.close();
    database = _open();
    await database.database;
  }

  Future<Database> get db => database.database;

  SqliteChartCorrectionStore get corrections =>
      SqliteChartCorrectionStore(database, nowUtc: () => now);

  SqliteCorrectionEffectStore get effects =>
      SqliteCorrectionEffectStore(database, nowUtc: () => now);

  RemovedStreamPurge get purge =>
      RemovedStreamPurge(database, nowUtc: () => now);

  /// The all-time Moments recorder, wired as ChartsScope wires it.
  AllTimeMomentService service(Database open) => AllTimeMomentService(
    qualifiedPlays: SqliteQualifiedPlayRepository(
      QualifiedPlayDao(open),
      appDatabase: database,
    ),
    library: library,
    moments: SqliteChartMomentRepository(database),
    activationUtc: DateTime.utc(2026, 10, 25),
    now: () => now,
    momentsCutoff: SqliteDeletionJournalReader(
      () => database.database,
    ).momentsCutoff,
    corrections: corrections,
    correctionLedger: corrections,
    correctionEffects: effects,
    publishedMoments: SqlitePublishedAllTimeMoments(database),
    onProvenance: onProvenance,
    removedPlays: permanentRemoval ? SqliteRemovedPlayArchive(database) : null,
    afterCorrectionEffects: permanentRemoval
        ? () async => purges += (await purge.purgeAutomatic()).sessions
        : null,
  );

  /// A Moments pass at [at], as the Charts tab runs it.
  Future<List<ChartMomentEvent>> recordAt(DateTime at) async {
    now = at;
    return service(await db).record(referenceLocal: at.toLocal());
  }

  Future<CloudArchiveSyncReport> syncAt(DateTime at) {
    now = at;
    return CloudArchiveSyncService(
      gateway: cloud,
      store: SqliteCloudArchiveStore(
        appDatabase: database,
        changes: LibraryChangeSignal(),
        now: () => now,
      ),
      queueArtworkUpload: ({required userId, required artworkId}) async {},
    ).synchronize(_user);
  }

  /// Every all-time Moment stored: id -> occurred at.
  Future<Map<String, DateTime>> stored() async => {
    for (final row in await (await db).query(
      DatabaseTables.chartMomentEvents,
      columns: ['id', 'occurred_at'],
      where: 'scope = ?',
      whereArgs: [ChartMomentScope.allTime.name],
    ))
      row['id']! as String: DateTime.parse(row['occurred_at']! as String),
  };

  Future<int> count(String table, [String where = '1']) async =>
      (await (await db).rawQuery(
            'SELECT COUNT(*) AS n FROM $table WHERE $where',
          )).single['n']!
          as int;

  Future<void> seedLibrary() async {
    final d = await db;
    for (final (song, artist) in _songs) {
      library.add(song, artist);
      await d.insert(DatabaseTables.artists, {
        'id': 'artist-$artist',
        'name': artist,
        'canonical_name': artist,
        'created_at': _seeded,
        'updated_at': _seeded,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await d.insert(DatabaseTables.albums, {
        'id': 'album-$song',
        'artist_id': 'artist-$artist',
        'title': song,
        'canonical_title': song,
        'created_at': _seeded,
        'updated_at': _seeded,
      });
      await d.insert(DatabaseTables.albumEditions, {
        'id': 'edition-$song',
        'album_id': 'album-$song',
        'title': song,
        'type': 'standard',
        'is_primary': 1,
        'created_at': _seeded,
        'updated_at': _seeded,
      });
      await d.insert(DatabaseTables.songs, {
        'id': 'song-$song',
        'artist_id': 'artist-$artist',
        'album_id': 'album-$song',
        'album_edition_id': 'edition-$song',
        'title': song,
        'canonical_title': song,
        'track_number': 1,
        'duration_seconds': 150,
        'created_at': _seeded,
        'updated_at': _seeded,
      });
    }
  }

  var _n = 0;
  final Map<String, List<String>> playsOf = {};

  /// [count] plays of [song], 150 s apart from [from].
  Future<void> play(String song, DateTime from, int count) async {
    final d = await db;
    final artist = _songs.firstWhere((s) => s.$1 == song).$2;
    for (var i = 0; i < count; i++) {
      final n = ++_n;
      final at = from.add(Duration(seconds: 150 * i)).toUtc();
      final stamp = at.toIso8601String();
      final end = at.add(const Duration(seconds: 150)).toIso8601String();
      await d.insert(DatabaseTables.playbackSessions, {
        'id': 'session-$name-$n',
        'song_id': 'song-$song',
        'artist_id': 'artist-$artist',
        'album_id': 'album-$song',
        'album_edition_id': 'edition-$song',
        'song_title': song,
        'artist_name': artist,
        'album_title': song,
        'album_edition_title': song,
        'started_at': stamp,
        'ended_at': end,
        'listened_duration_ms': 150000,
        'track_duration_ms': 150000,
        'final_position_ms': 150000,
        'end_reason': 'completed',
        'source_context': 'library',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await d.insert(DatabaseTables.playbackListeningSegments, {
        'id': 'segment-$name-$n',
        'playback_session_id': 'session-$name-$n',
        'started_at': stamp,
        'ended_at': end,
        'listened_duration_ms': 150000,
        'created_at': stamp,
        'updated_at': stamp,
      });
      await d.insert(DatabaseTables.qualifiedPlays, {
        'id': 'play-$name-$n',
        'playback_session_id': 'session-$name-$n',
        'song_id': 'song-$song',
        'artist_id': 'artist-$artist',
        'album_id': 'album-$song',
        'album_edition_id': 'edition-$song',
        'qualified_at': stamp,
        'listened_duration_ms': 150000,
        'track_duration_ms': 150000,
        'created_at': stamp,
      });
      (playsOf[song] ??= []).add('play-$name-$n');
    }
  }

  Future<void> close() => database.close();
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late InMemoryCloudArchive cloud;
  late _Device a;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sonus_purge_moments_');
    cloud = InMemoryCloudArchive()
      ..supportsDeletion = true
      ..supportsCorrections = true;
    a = _Device('a', dir, cloud);
    await a.seedLibrary();
  });

  tearDown(() async {
    await a.close();
    await dir.delete(recursive: true);
  });

  /// The listening, the passes and the removals, as before the cleanup:
  /// 29 accidental "doses" sessions on Nov 15 hold #1 all along; "baby"
  /// (20 plays, Dec 6) is #2 until those sessions are removed.
  Future<void> beforeTheCleanup(
    _Device device, {
    Future<void> Function()? beforeTheRemovals,
  }) async {
    await device.play('doses', DateTime.utc(2026, 11, 15, 12, 42), 29);
    await device.play('baby', DateTime.utc(2026, 12, 6, 5), 20);
    await device.play('fth', DateTime.utc(2026, 12, 8, 21, 41), 13);
    await device.play('fth', DateTime.utc(2026, 12, 10, 13, 9), 1);
    await device.play('fifteen', DateTime.utc(2026, 12, 11, 14, 13), 1);
    await device.play('fth', DateTime.utc(2026, 12, 11, 21, 24), 1);
    await device.recordAt(DateTime.utc(2026, 12, 9, 20));
    expect(
      (await device.stored()).keys.where((k) => k.startsWith(_babyNumberOne)),
      isEmpty,
      reason: 'baby was never #1 as heard',
    );
    await beforeTheRemovals?.call();

    final fth = device.playsOf['fth']!;
    final removed = {
      'r-doses': device.playsOf['doses']!,
      'r-fth': fth.take(13).toList(),
      'r-fth-2': [fth[13]],
      'r-fifteen': device.playsOf['fifteen']!,
    };
    for (final (id, song, at) in _removals) {
      device.now = at;
      await device.corrections.apply(
        RemoveSessionsRequest(
          id: id,
          song: ChartCorrectionSong(
            songId: 'song-$song',
            title: song,
            artistName: song,
          ),
          playIds: removed[id]!,
        ),
      );
      // The removals' effects were worked out by the passes after them.
      await device.recordAt(at.add(const Duration(minutes: 30)));
    }
  }

  /// The ids stored before [cutoff] that were not stored in [before]:
  /// stories about the past told after it was recalculated.
  Future<List<String>> backDated(
    _Device device,
    Map<String, DateTime> before,
    DateTime cutoff,
  ) async => [
    for (final MapEntry(key: id, value: at) in (await device.stored()).entries)
      if (!before.containsKey(id) && at.isBefore(cutoff)) id,
  ];

  group('the Dec 12 cleanup, reproduced', () {
    setUp(() async {
      await beforeTheCleanup(a);
      // The new build runs; the removals are earlier ones, still stored.
      a.permanentRemoval = true;
      await a.recordAt(_firstRun);
      expect(a.purges, 0);
    });

    test('baby\'s #1 is implied by the recalculation, recognised and never '
        'told, before and after the 44 sessions are deleted', () async {
      final recognised = [
        for (final e in await a.effects.effects())
          if (e.kind == CorrectionEffectKind.recognised &&
              e.key.startsWith(_babyNumberOne))
            e,
      ];
      expect(recognised.single.causeId, 'r-doses');
      final before = await a.stored();

      a.now = _cleanup;
      final purged = await a.purge.purgeEarlier(expectedSessions: 44);
      expect((purged.sessions, purged.segments), (44, 44));
      expect(await a.count(DatabaseTables.qualifiedPlays), 21);

      final told = await a.recordAt(_cleanup.add(const Duration(seconds: 2)));
      expect(told, isEmpty, reason: 'nothing new was heard');
      expect(await a.stored(), before);
      expect(await backDated(a, before, _cleanup), isEmpty);
    });

    test('later passes, repeated purges and a restart publish nothing about '
        'the past', () async {
      final before = await a.stored();
      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      for (var i = 1; i <= 3; i++) {
        a.now = _cleanup.add(Duration(minutes: i));
        expect((await a.purge.purgeEarlier(expectedSessions: 0)).sessions, 0);
        expect((await a.purge.purgeAutomatic()).sessions, 0);
        await a.recordAt(a.now);
      }
      await a.restart();
      await a.recordAt(_cleanup.add(const Duration(hours: 1)));
      await a.recordAt(DateTime.utc(2026, 12, 13, 9));
      expect(await backDated(a, before, _cleanup), isEmpty);
      expect(await a.count(DatabaseTables.qualifiedPlays), 21);
    });

    test('genuine listening after the cleanup is still told', () async {
      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      final before = await a.stored();
      // 25 plays of a new song pass baby's 20 on Dec 12: a real #1.
      await a.play('fresh', DateTime.utc(2026, 12, 12, 14), 25);
      final told = await a.recordAt(DateTime.utc(2026, 12, 12, 16));

      expect(
        told.map((e) => e.id),
        contains(startsWith('alltime|songs|numberOne|song-fresh|')),
      );
      for (final event in told) {
        expect(
          event.occurredAt.toUtc().isBefore(DateTime.utc(2026, 12, 12, 14)),
          isFalse,
          reason: '${event.id} is about the past',
        );
      }
      expect(await backDated(a, before, _cleanup), isEmpty);
    });

    test('a removal made after permanent removal began is deleted after its '
        'effects, and tells nothing about the past either', () async {
      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      await a.play('fresh', DateTime.utc(2026, 12, 12, 14), 25);
      await a.recordAt(DateTime.utc(2026, 12, 12, 16));
      final before = await a.stored();

      // 10 of fresh's plays were accidental: baby is #1 again in the past.
      final removedAt = DateTime.utc(2026, 12, 12, 18);
      a.now = removedAt;
      await a.corrections.apply(
        RemoveSessionsRequest(
          id: 'r-fresh',
          song: const ChartCorrectionSong(
            songId: 'song-fresh',
            title: 'fresh',
            artistName: 'tinashe',
          ),
          playIds: a.playsOf['fresh']!.take(10),
        ),
      );
      await a.recordAt(removedAt.add(const Duration(minutes: 1)));
      expect(a.purges, 10, reason: 'deleted once its effects were recorded');
      for (var i = 2; i <= 4; i++) {
        await a.recordAt(removedAt.add(Duration(minutes: i)));
      }
      expect(await backDated(a, before, removedAt), isEmpty);

      final journal = (await (await a.db).query(
        DatabaseTables.libraryDeletionJournal,
        where: 'target_id = ?',
        whereArgs: ['r-fresh'],
      )).single;
      final plays = RemovedStreamPurge.playsIn(
        jsonDecode(journal['summary']! as String),
      );
      expect(plays.keys, a.playsOf['fresh']!.take(10));
      expect(plays.values.first.albumEditionId, 'edition-fresh');
    });
  });

  group('the audit is enough to replay the past exactly', () {
    setUp(() async {
      await beforeTheCleanup(a);
      a.permanentRemoval = true;
      await a.recordAt(_firstRun);
    });

    test('purges record each play\'s ids; the archive rebuilds every '
        'deleted play as it was stored', () async {
      final d = await a.db;
      final ids = [
        for (final (id, _, _) in _removals)
          for (final row in await d.query(
            DatabaseTables.chartCorrectionPlays,
            where: 'correction_id = ?',
            whereArgs: [id],
          ))
            row['play_id']! as String,
      ];
      final original = {
        for (final id in ids)
          id: (await d.query(
            DatabaseTables.qualifiedPlays,
            where: 'id = ?',
            whereArgs: [id],
          )).single,
      };

      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      final rebuilt = await SqliteRemovedPlayArchive(
        a.database,
      ).readBack(ids.toSet());

      expect(rebuilt.unresolvedBeforeUtc, isNull);
      expect(rebuilt.plays, hasLength(44));
      for (final play in rebuilt.plays) {
        final row = original[play.id]!;
        expect(
          [
            play.playbackSessionId,
            play.songId,
            play.artistId,
            play.albumId,
            play.albumEditionId,
            play.qualifiedAt.toUtc().toIso8601String(),
          ],
          [
            row['playback_session_id'],
            row['song_id'],
            row['artist_id'],
            row['album_id'],
            row['album_edition_id'],
            DateTime.parse(row['qualified_at']! as String).toIso8601String(),
          ],
        );
      }
    });

    test('a purge recorded before plays were (the production cleanup) '
        'replays from the songs still stored', () async {
      final before = await a.stored();
      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      await (await a.db).update(DatabaseTables.libraryDeletionJournal, {
        'summary': '{}',
      });

      await a.recordAt(_cleanup.add(const Duration(minutes: 1)));
      await a.restart();
      await a.recordAt(DateTime.utc(2026, 12, 13, 9));
      expect(await backDated(a, before, _cleanup), isEmpty);
    });

    test('a play that can no longer be rebuilt is never guessed: stories '
        'before its removal are held back, later ones told', () async {
      final before = await a.stored();
      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      final d = await a.db;
      await d.update(DatabaseTables.libraryDeletionJournal, {'summary': '{}'});
      await d.delete(
        DatabaseTables.songs,
        where: 'id = ?',
        whereArgs: ['song-doses'],
      );

      await a.play('fresh', DateTime.utc(2026, 12, 12, 14), 25);
      final told = await a.recordAt(DateTime.utc(2026, 12, 12, 16));
      expect(await backDated(a, before, _cleanup), isEmpty);
      expect(
        told.map((e) => e.id),
        contains(startsWith('alltime|songs|numberOne|song-fresh|')),
      );
    });

    test('effects worked out again after a restore that lacked them (they '
        'are cleared) are the same as without the deletion, and tell '
        'nothing', () async {
      // The same device, had the 44 sessions never been deleted.
      final kept = _Device('kept', dir, cloud);
      await kept.seedLibrary();
      await beforeTheCleanup(kept);
      kept.permanentRemoval = true;
      await kept.recordAt(_firstRun);
      addTearDown(kept.close);

      Future<List<String>> rederived(_Device device) async {
        final d = await device.db;
        await d.delete(DatabaseTables.chartCorrectionEffects);
        await d.delete(DatabaseTables.chartCorrectionEffectMarks);
        await device.restart();
        await device.recordAt(_cleanup.add(const Duration(hours: 1)));
        return [
          for (final e in await device.effects.effects())
            '${e.causeId} ${e.kind.name} ${e.key}',
        ]..sort();
      }

      final before = await a.stored();
      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);

      final purged = await rederived(a);
      expect(purged, await rederived(kept));
      expect(
        purged,
        contains(startsWith('r-doses recognised $_babyNumberOne')),
      );
      expect(await backDated(a, before, _cleanup), isEmpty);
    });
  });

  group('another device', () {
    late _Device b;

    setUp(() async {
      b = _Device('b', dir, cloud);
      await b.seedLibrary();
    });

    tearDown(() => b.close());

    test('receives the deleted plays\' ids with the deletion, and tells '
        'nothing about the past, even when it learns of the removals and '
        'their deletion in the same sync', () async {
      // B had all the listening, and had told its stories, before Dec 10.
      late Map<String, DateTime> before;
      await beforeTheCleanup(
        a,
        beforeTheRemovals: () async {
          await a.syncAt(DateTime.utc(2026, 12, 9, 19));
          await b.syncAt(DateTime.utc(2026, 12, 9, 19, 30));
          await b.recordAt(DateTime.utc(2026, 12, 9, 20));
          expect(await b.count(DatabaseTables.qualifiedPlays), 65);
          before = await b.stored();
        },
      );
      a.permanentRemoval = true;
      b.permanentRemoval = true;
      await a.recordAt(_firstRun);
      await a.syncAt(_firstRun);

      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      await a.syncAt(_cleanup);
      final deletion = cloud
          .rowsFor(_user)
          .values
          .where(
            (r) =>
                r.kind == CloudArchiveKind.libraryDeletion &&
                r.payload['targetId'] == 'r-doses',
          )
          .single;
      expect((deletion.payload['plays']! as Map).length, 29);

      // ... and comes back after the cleanup: one sync brings all of it.
      await b.syncAt(_cleanup.add(const Duration(minutes: 5)));
      expect(await b.count(DatabaseTables.qualifiedPlays), 21);
      await b.recordAt(_cleanup.add(const Duration(minutes: 6)));
      await b.restart();
      await b.recordAt(DateTime.utc(2026, 12, 13, 9));

      // B tells only what B or A observed live; never baby's #1.
      await a.recordAt(DateTime.utc(2026, 12, 13, 9));
      final toldLive = {...before.keys, ...(await a.stored()).keys};
      expect(
        (await b.stored()).keys.where((id) => !toldLive.contains(id)),
        isEmpty,
      );
      expect(
        (await b.stored()).keys.where((k) => k.startsWith(_babyNumberOne)),
        isEmpty,
      );
      final journal = (await (await b.db).query(
        DatabaseTables.libraryDeletionJournal,
        where: 'target_id = ?',
        whereArgs: ['r-doses'],
      )).single;
      expect(
        RemovedStreamPurge.playsIn(jsonDecode(journal['summary']! as String)),
        hasLength(29),
      );
    });
  });

  // 1.6 production polish (owner-approved 2026-12-13): the back-dated
  // Moments the faulty Dec 12 build published are retracted by the
  // correction that recognised them, and stay retracted.
  group('the back-dated Moments the Dec 12 cleanup published', () {
    late Map<String, DateTime> toldLive;
    late Set<String> retractedBefore;
    late Set<String> backdated;

    Future<Set<String>> retractedIds(_Device device) async =>
        OfficialMomentState.of(await device.effects.effects()).retractedIds;

    /// The all-time Moments official surfaces show.
    Future<Set<String>> official(_Device device) async {
      final retracted = await retractedIds(device);
      return {
        for (final id in (await device.stored()).keys)
          if (!retracted.contains(id)) id,
      };
    }

    List<CloudArchiveRecord> cloudRetractions() => [
      for (final r in cloud.rowsFor(_user).values)
        if (r.kind == CloudArchiveKind.chartCorrectionEffect &&
            r.payload['kind'] == CorrectionEffectKind.retracted.name &&
            backdated.contains(r.payload['moment_id']))
          r,
    ];

    setUp(() async {
      await beforeTheCleanup(a);
      a.permanentRemoval = true;
      await a.recordAt(_firstRun);
      toldLive = await a.stored();
      retractedBefore = await retractedIds(a);

      a.now = _cleanup;
      await a.purge.purgeEarlier(expectedSessions: 44);
      // What the guard withholds as corrected history is exactly what the
      // faulty build told: store it as that build did (production state).
      final withheld = <ChartMomentEvent>[];
      a.onProvenance = (report) => withheld.addAll(report.withheld);
      await a.recordAt(_cleanup.add(const Duration(seconds: 2)));
      a.onProvenance = null;
      await SqliteChartMomentRepository(a.database).saveAll(withheld);
      backdated = {for (final e in withheld) e.id};

      expect(backdated, contains(startsWith(_babyNumberOne)));
      expect(
        await backDated(a, toldLive, _cleanup),
        unorderedEquals(backdated),
      );
      expect(await official(a), containsAll(backdated), reason: 'shown');
    });

    test('the next pass retracts exactly them, by the removal that '
        'recognised each; rows and recognitions stay, every other Moment '
        'stays official', () async {
      await a.recordAt(_cleanup.add(const Duration(hours: 1)));

      final effects = await a.effects.effects();
      final repairs = [
        for (final e in effects)
          if (e.kind == CorrectionEffectKind.retracted &&
              !retractedBefore.contains(e.momentId))
            e,
      ];
      expect(repairs.map((e) => e.momentId), unorderedEquals(backdated));
      final state = OfficialMomentState.of(effects);
      for (final e in repairs) {
        final recognition = state.recognition(e.key)!;
        expect(e.causeId, recognition.causeId);
        expect(e.previous!.sameOccurrence(recognition.corrected!), isTrue);
      }

      expect((await a.stored()).keys, containsAll(backdated), reason: 'audit');
      expect(
        await official(a),
        toldLive.keys.toSet().difference(retractedBefore),
      );
      expect(await retractedIds(a), {...retractedBefore, ...backdated});

      final officialRepo = OfficialChartMomentRepository(
        SqliteChartMomentRepository(a.database),
        state: OfficialMomentStateCache(a.effects).read,
      );
      for (final id in backdated) {
        expect(await officialRepo.getById(id), isNull, reason: id);
      }
    });

    test('later passes, a restart, a later removal and its deletion never '
        'bring them back or tell anything new about the past', () async {
      await a.recordAt(_cleanup.add(const Duration(hours: 1)));
      final afterRepair = await a.effects.effects();

      await a.recordAt(_cleanup.add(const Duration(hours: 2)));
      await a.restart();
      await a.recordAt(_cleanup.add(const Duration(hours: 3)));

      // Genuine listening, then a later removal of some of it (deleted
      // automatically after its effects).
      await a.play('fresh', DateTime.utc(2026, 12, 12, 14), 25);
      await a.recordAt(DateTime.utc(2026, 12, 12, 16));
      final removedAt = DateTime.utc(2026, 12, 12, 18);
      a.now = removedAt;
      await a.corrections.apply(
        RemoveSessionsRequest(
          id: 'r-fresh',
          song: const ChartCorrectionSong(
            songId: 'song-fresh',
            title: 'fresh',
            artistName: 'tinashe',
          ),
          playIds: a.playsOf['fresh']!.take(10),
        ),
      );
      for (var i = 1; i <= 3; i++) {
        await a.recordAt(removedAt.add(Duration(minutes: i)));
      }
      expect(a.purges, 10);

      final effects = await a.effects.effects();
      expect(await retractedIds(a), containsAll(backdated));
      expect(
        effects.where(
          (e) =>
              e.kind == CorrectionEffectKind.reinstated &&
              backdated.contains(e.momentId),
        ),
        isEmpty,
      );
      final ids = effects.map((e) => e.id).toList();
      expect(ids.toSet(), hasLength(ids.length), reason: 'no duplicates');
      expect(
        effects.where(
          (e) =>
              e.kind == CorrectionEffectKind.retracted &&
              backdated.contains(e.momentId),
        ),
        hasLength(backdated.length),
      );
      expect(
        afterRepair.map((e) => e.id),
        everyElement(isIn(ids)),
        reason: 'nothing recorded is lost',
      );
      // Nothing about the past was told again, under any identity.
      final stored = (await a.stored()).keys;
      expect(
        stored.where(
          (id) =>
              backdated.contains(achievementKeyOf(id)) &&
              !backdated.contains(id),
        ),
        isEmpty,
      );
      expect(
        await backDated(a, toldLive, _cleanup),
        unorderedEquals(backdated),
        reason: 'no new back-dated Moment from the deleted streams',
      );
    });

    test('a restored backup without the retractions works them out again '
        'with the same ids', () async {
      await a.recordAt(_cleanup.add(const Duration(hours: 1)));
      final repaired = [
        for (final e in await a.effects.effects())
          if (backdated.contains(e.momentId) &&
              e.kind == CorrectionEffectKind.retracted)
            e.id,
      ]..sort();

      // As restored from a backup taken before the repair.
      await (await a.db).delete(
        DatabaseTables.chartCorrectionEffects,
        where:
            'kind = ? AND moment_id IN (${backdated.map((_) => '?').join(',')})',
        whereArgs: [CorrectionEffectKind.retracted.name, ...backdated],
      );
      await a.restart();
      expect(await official(a), containsAll(backdated));

      await a.recordAt(_cleanup.add(const Duration(hours: 2)));
      expect(
        [
          for (final e in await a.effects.effects())
            if (backdated.contains(e.momentId) &&
                e.kind == CorrectionEffectKind.retracted)
              e.id,
        ]..sort(),
        repaired,
      );
      expect(await official(a), isNot(containsAll(backdated)));
      expect((await official(a)).intersection(backdated), isEmpty);
    });

    test('the retractions reach the cloud once, and another device that had '
        'the back-dated Moments hides them after a delayed sync', () async {
      // As in production: the back-dated Moments were uploaded first.
      await a.syncAt(_cleanup.add(const Duration(minutes: 5)));
      final b = _Device('b', dir, cloud);
      await b.seedLibrary();
      b.permanentRemoval = true;
      addTearDown(b.close);
      await b.syncAt(_cleanup.add(const Duration(minutes: 10)));
      expect(await official(b), containsAll(backdated));

      await a.recordAt(_cleanup.add(const Duration(hours: 1)));
      await a.syncAt(_cleanup.add(const Duration(hours: 1, minutes: 1)));
      expect(
        cloudRetractions().map((r) => r.payload['moment_id']),
        unorderedEquals(backdated),
      );

      // B syncs only later; it also works the retractions out itself.
      await b.syncAt(DateTime.utc(2026, 12, 13, 9));
      expect((await official(b)).intersection(backdated), isEmpty);
      await b.recordAt(DateTime.utc(2026, 12, 13, 9, 1));
      await b.syncAt(DateTime.utc(2026, 12, 13, 9, 2));
      await b.restart();
      await b.recordAt(DateTime.utc(2026, 12, 13, 10));
      await a.syncAt(DateTime.utc(2026, 12, 13, 10, 1));
      await a.recordAt(DateTime.utc(2026, 12, 13, 10, 2));

      expect(cloudRetractions(), hasLength(backdated.length));
      expect((await official(b)).intersection(backdated), isEmpty);
      expect((await official(a)).intersection(backdated), isEmpty);
      expect(await official(b), await official(a));
    });
  });
}

class _Library implements LibraryQueryRepository {
  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];

  void add(String song, String artist) {
    tracks.add(
      LibraryTrack(
        songId: 'song-$song',
        title: song,
        artistId: 'artist-$artist',
        artistName: artist,
        albumId: 'album-$song',
        albumTitle: song,
        albumEditionId: 'edition-$song',
        albumEditionTitle: song,
        albumEditionType: AlbumEditionType.standard,
        trackNumber: 1,
        durationSeconds: 150,
        isSingle: false,
        featuredArtists: const [],
        dateAdded: DateTime.utc(2026, 9, 1),
        isAvailable: true,
        isSongBlocked: false,
      ),
    );
    albums.add(
      LibraryAlbum(
        albumId: 'album-$song',
        title: song,
        artistId: 'artist-$artist',
        artistName: artist,
        trackCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
    );
  }

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => tracks;

  @override
  Future<List<LibraryAlbum>> getAlbums() async => albums;

  @override
  Future<List<LibraryArtist>> getArtists() async => [
    for (final track in tracks)
      LibraryArtist(
        artistId: track.artistId,
        name: track.artistName,
        albumCount: 1,
        songCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

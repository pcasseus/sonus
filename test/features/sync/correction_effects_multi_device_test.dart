// CHART-ADMIN PHASE 3 (owner-authorised 2026-12-10): every device of an
// account agrees on what each correction did to the Moments, through the
// durable effects synced with their corrections. Two and three devices,
// each with its own disposable database, one in-memory cloud, synthetic
// listening only. Proved here:
// - a correction's effects reach every device once, with their ids,
//   arrival and provenance; replaying or syncing again changes nothing;
// - a correction that reaches a device late, or out of order with
//   another, ends in the same effects and the same official Moments
//   everywhere: the first copy in the cloud stands, and a device whose
//   own derivation differed adopts it;
// - Undo made on another device reinstates on every device;
// - a device restored from a backup without the effects gets the cloud's
//   back (never a re-derived, different copy);
// - no achievement is ever official twice (an original and its re-earned
//   row), and nothing is published twice.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/data/repositories/official_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_correction_effect_store.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/sync/application/services/cloud_archive_sync_service.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

import '../../support/in_memory_cloud_archive.dart';

const _user = 'user_1';

/// Week of Sunday 2026-10-18 (local); stories are told from 2026-10-11.
final _monday = DateTime(2026, 10, 19, 9);
final _tuesday = DateTime(2026, 10, 20, 9);
final _tuesdayEvening = DateTime(2026, 10, 20, 20);
final _wednesday = DateTime(2026, 10, 21, 9);
final _wednesdayLater = DateTime(2026, 10, 21, 12);
final _thursday = DateTime(2026, 10, 22, 9);
final _thursdayLater = DateTime(2026, 10, 22, 12);
final _friday = DateTime(2026, 10, 23, 9);
final _saturday = DateTime(2026, 10, 24, 9);

const _aNumberOne = 'alltime|songs|numberOne|song-a|';

/// The listening every device of the account has (listening sync is
/// proved elsewhere).
class _Listening {
  final List<QualifiedPlay> all = [];
  final Map<String, List<String>> _bySong = {};

  void many(String song, DateTime fromLocal, int count) {
    for (var i = 0; i < count; i++) {
      final id = 'play-${all.length + 1}';
      final at = fromLocal.add(Duration(minutes: i)).toUtc();
      _bySong.putIfAbsent(song, () => []).add(id);
      all.add(
        QualifiedPlay(
          id: id,
          playbackSessionId: 'session-$id',
          songId: 'song-$song',
          artistId: 'artist-$song',
          albumId: 'album-$song',
          albumEditionId: 'edition-$song',
          qualifiedAt: at,
          listenedDuration: const Duration(minutes: 2),
          trackDuration: const Duration(minutes: 3),
          createdAt: at,
        ),
      );
    }
  }

  String idOf(String song, int index) => _bySong[song]![index];
}

/// The listening as one device counts it: its own ledger's removals left
/// out.
class _Plays implements QualifiedPlayRepository {
  _Plays(this._listening, this._ledger);

  final _Listening _listening;
  final SqliteChartCorrectionStore _ledger;

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async {
    final removed = (await _ledger.ledger()).removedPlayIds;
    return [
      for (final play in _listening.all)
        if (!removed.contains(play.id)) play,
    ]..sort((a, b) => a.qualifiedAt.compareTo(b.qualifiedAt));
  }

  @override
  Future<QualifiedPlay?> getById(String id) async {
    for (final play in _listening.all) {
      if (play.id == id) return play;
    }
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Device {
  _Device(this.name, this.dir, this.cloud, this.listening);

  final String name;
  final Directory dir;
  final InMemoryCloudArchive cloud;
  final _Listening listening;
  final _Library library = _Library();
  DateTime now = _monday;

  late final AppDatabase database = AppDatabase(
    databaseFactory: databaseFactoryFfi,
    databasePath: p.join(dir.path, '$name.db'),
  );
  late final SqliteChartCorrectionStore corrections =
      SqliteChartCorrectionStore(database, nowUtc: () => now.toUtc());
  late final SqliteCorrectionEffectStore effects = SqliteCorrectionEffectStore(
    database,
    nowUtc: () => now.toUtc(),
  );
  late final SqliteChartMomentRepository moments = SqliteChartMomentRepository(
    database,
  );

  Future<Database> get db => database.database;

  AllTimeMomentService get service => AllTimeMomentService(
    qualifiedPlays: _Plays(listening, corrections),
    library: library,
    moments: moments,
    activationUtc: DateTime.utc(2026, 1, 1),
    now: () => now,
    correctionLedger: corrections,
    correctionEffects: effects,
    publishedMoments: SqlitePublishedAllTimeMoments(database),
  );

  /// The all-time Moments pass, as the Charts tab runs it at [at].
  Future<List<ChartMomentEvent>> recordAt(DateTime at) {
    now = at;
    return service.record(referenceLocal: at);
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

  /// A correction made on this device at [at] (as the Chart Administration
  /// service writes it): [plays] of song A removed.
  Future<void> removePlays(String id, DateTime at, List<String> plays) async {
    final d = await db;
    final stamp = at.toUtc().toIso8601String();
    await d.insert(DatabaseTables.chartCorrections, {
      'id': id,
      'song_id': 'song-a',
      'kind': 'removeSessions',
      'count_delta': 0,
      'play_count': plays.length,
      'previous_total': 12,
      'resulting_total': 12 - plays.length,
      'song_title': 'Song a',
      'artist_name': 'Artist a',
      'created_at_utc': stamp,
    });
    for (final play in plays) {
      final fact = listening.all.singleWhere((e) => e.id == play);
      await d.insert(DatabaseTables.chartCorrectionPlays, {
        'correction_id': id,
        'play_id': play,
        'song_id': fact.songId,
        'qualified_at': fact.qualifiedAt.toUtc().toIso8601String(),
      });
    }
  }

  Future<void> undo(String id, String reverses, DateTime at) async {
    await (await db).insert(DatabaseTables.chartCorrections, {
      'id': id,
      'song_id': 'song-a',
      'kind': 'undo',
      'count_delta': 0,
      'reverses_id': reverses,
      'previous_total': 5,
      'resulting_total': 12,
      'song_title': 'Song a',
      'artist_name': 'Artist a',
      'created_at_utc': at.toUtc().toIso8601String(),
    });
  }

  /// Every stored effect, exactly as recorded.
  Future<List<Map<String, Object?>>> effectRows() async =>
      (await db).query(DatabaseTables.chartCorrectionEffects, orderBy: 'id');

  /// What official surfaces show: id -> (occurred at, source play).
  Future<Map<String, String>> official() async {
    final view = OfficialChartMomentRepository(
      moments,
      state: OfficialMomentStateCache(effects).read,
    );
    return {
      for (final event in await view.getPage(limit: 500))
        if (event.scope == ChartMomentScope.allTime)
          event.id:
              '${event.occurredAt.toUtc().toIso8601String()} '
              '${event.sourceId}',
    };
  }

  /// The achievements with an official row (each must have one at most).
  Future<List<String>> officialKeys() async => [
    for (final id in (await official()).keys) achievementKeyOf(id),
  ];

  Future<Set<String>> storedIds() async => {
    for (final event in await moments.getRecent(limit: 500))
      if (event.scope == ChartMomentScope.allTime) event.id,
  };

  Future<void> close() => database.close();
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late InMemoryCloudArchive cloud;
  late _Listening listening;
  late _Device a;
  late _Device b;
  late _Device c;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sonus_effects_sync_');
    cloud = InMemoryCloudArchive()
      ..supportsDeletion = true
      ..supportsCorrections = true;
    listening = _Listening();
    a = _Device('a', dir, cloud, listening);
    b = _Device('b', dir, cloud, listening);
    c = _Device('c', dir, cloud, listening);
    for (final device in [a, b, c]) {
      for (final id in ['a', 'b']) {
        device.library.add(id);
      }
    }
  });

  tearDown(() async {
    await a.close();
    await b.close();
    await c.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// A passes B on Tuesday at its 11th play and is told #1 on device A;
  /// every device has the story.
  Future<void> toldNumberOneEverywhere(List<_Device> devices) async {
    listening.many('b', _monday, 10);
    listening.many('a', _tuesday, 12);
    final told = await a.recordAt(_tuesdayEvening);
    expect(told.map((e) => e.id), contains(_aNumberOne));
    await a.syncAt(_tuesdayEvening);
    for (final device in devices) {
      if (identical(device, a)) continue;
      await device.syncAt(_tuesdayEvening);
      // Their own pass stores nothing new: the same Moments, once each.
      await device.recordAt(_tuesdayEvening);
      expect(await device.storedIds(), await a.storedIds());
    }
  }

  List<String> removedA() => [
    for (var i = 5; i < 12; i++) listening.idOf('a', i),
  ];

  /// Syncs every device until nothing changes (at most [rounds] passes).
  Future<void> settle(
    List<_Device> devices,
    DateTime at, {
    int rounds = 4,
  }) async {
    for (var round = 0; round < rounds; round++) {
      for (final device in devices) {
        await device.recordAt(at);
        await device.syncAt(at);
      }
    }
  }

  Future<void> expectAgreement(List<_Device> devices) async {
    final rows = await devices.first.effectRows();
    final official = await devices.first.official();
    final stored = await devices.first.storedIds();
    expect(rows, isNotEmpty);
    for (final device in devices.skip(1)) {
      expect(await device.effectRows(), rows, reason: device.name);
      expect(await device.official(), official, reason: device.name);
      expect(await device.storedIds(), stored, reason: device.name);
    }
    for (final device in devices) {
      final keys = await device.officialKeys();
      expect(
        keys.toSet().length,
        keys.length,
        reason: '${device.name}: an achievement is official at most once',
      );
    }
  }

  test('a correction\'s effects reach the other device once, with their '
      'ids, arrival and provenance; syncing again changes nothing', () async {
    await toldNumberOneEverywhere([a, b]);
    await a.removePlays('c1', _wednesday, removedA());
    await a.recordAt(_wednesdayLater);
    final made = await a.effectRows();
    expect(
      made.where((r) => r['id'] == 'c1|m:$_aNumberOne').single['kind'],
      'retracted',
    );
    await a.syncAt(_wednesdayLater);

    await b.syncAt(_thursday);
    expect(await b.effectRows(), made, reason: 'adopted as made on A');
    // B's own pass works the correction out too; what the cloud holds
    // stands, and nothing is added.
    await b.recordAt(_thursdayLater);
    await b.syncAt(_thursdayLater);
    await a.syncAt(_thursdayLater);
    expect(await b.effectRows(), made);
    expect(await a.effectRows(), made);
    expect(await b.official(), await a.official());
    expect(
      (await b.official()).containsKey(_aNumberOne),
      isFalse,
      reason: 'retracted on both devices',
    );
    final uploads = cloud.writes;
    await settle([a, b], _thursdayLater, rounds: 2);
    expect(cloud.writes, uploads, reason: 'nothing more is written');
    await expectAgreement([a, b]);
  });

  test('a device whose own derivation differs (the correction reached it '
      'later) adopts the first cloud copy; one official row per '
      'achievement', () async {
    await toldNumberOneEverywhere([a, b]);
    // A makes c1 and uploads it before its Moments pass runs.
    await a.removePlays('c1', _wednesday, removedA());
    await a.syncAt(_wednesday);
    // Thursday: six more plays of A put it back on top.
    listening.many('a', _thursday, 6);
    // B is offline until Friday: c1 arrives there after Thursday's
    // listening, so B judges the #1 REVISED (reached again before c1
    // arrived) and uploads that first.
    await b.syncAt(_friday);
    await b.recordAt(_friday);
    await b.syncAt(_friday);
    final first = (await b.effectRows())
        .where((r) => r['id'] == 'c1|m:$_aNumberOne')
        .single;
    expect(first['kind'], 'revised');
    // A judges it RETRACTED (c1 arrived there Wednesday) and tells the
    // re-earned #1; its sync then meets B's copy and adopts it.
    await a.recordAt(_thursdayLater);
    await a.syncAt(_thursdayLater);
    await settle([a, b], _saturday);
    expect(
      (await a.effectRows())
          .where((r) => r['id'] == 'c1|m:$_aNumberOne')
          .single,
      first,
    );
    await expectAgreement([a, b]);
    // The re-earned row A told stays stored (never deleted), but the
    // achievement is official once: the revised original.
    final official = await a.official();
    expect(official.containsKey(_aNumberOne), isTrue);
    expect(official.containsKey(reearnedMomentId(_aNumberOne, 'c1')), isFalse);
  });

  test('three devices, two corrections arriving in different orders: the '
      'same effects and official Moments everywhere', () async {
    await toldNumberOneEverywhere([a, b, c]);
    // A removes most of A's Tuesday plays; B, offline, removes one of B's
    // Monday plays.
    await a.removePlays('c1', _wednesday, removedA());
    await b.removePlays('c2', _wednesdayLater, [listening.idOf('b', 0)]);
    await a.recordAt(_wednesdayLater);
    await b.recordAt(_wednesdayLater);
    // C hears of c2 first, then of c1.
    await b.syncAt(_thursday);
    await c.syncAt(_thursday);
    await c.recordAt(_thursday);
    await a.syncAt(_thursdayLater);
    await c.syncAt(_friday);
    await settle([a, b, c], _saturday);
    await expectAgreement([a, b, c]);
  });

  test('Undo made on another device reinstates on every device', () async {
    await toldNumberOneEverywhere([a, b]);
    await a.removePlays('c1', _wednesday, removedA());
    await a.recordAt(_wednesdayLater);
    await a.syncAt(_wednesdayLater);
    await b.syncAt(_thursday);
    await b.recordAt(_thursday);
    expect((await b.official()).containsKey(_aNumberOne), isFalse);

    await b.undo('u1', 'c1', _thursdayLater);
    await b.recordAt(_thursdayLater);
    await b.syncAt(_thursdayLater);
    await a.syncAt(_friday);
    await settle([a, b], _friday);
    await expectAgreement([a, b]);
    final reinstated = (await a.effectRows())
        .where((r) => r['cause_id'] == 'u1')
        .map((r) => r['kind']);
    expect(reinstated, contains('reinstated'));
    expect((await a.official()).containsKey(_aNumberOne), isTrue);
  });

  test('a device restored from a backup without the effects gets the '
      'cloud\'s back, never a different, re-derived copy', () async {
    await toldNumberOneEverywhere([a, b]);
    await a.removePlays('c1', _wednesday, removedA());
    await a.recordAt(_wednesdayLater);
    await a.syncAt(_wednesdayLater);
    await b.syncAt(_thursday);
    await b.recordAt(_thursday);
    final agreed = await a.effectRows();
    expect(await b.effectRows(), agreed);

    // As restoring a backup from before version 53 leaves B: the ledger
    // kept, its effects and marks cleared, to be worked out again.
    final d = await b.db;
    await d.delete(DatabaseTables.chartCorrectionEffects);
    await d.delete(DatabaseTables.chartCorrectionEffectMarks);
    // B's next pass re-derives (new recording instants), then syncs.
    await b.recordAt(_saturday);
    await b.syncAt(_saturday);
    expect(await b.effectRows(), agreed);
    await settle([a, b], _saturday, rounds: 2);
    await expectAgreement([a, b]);
  });

  test('the correction kinds are sent only to a server with chart '
      'corrections, under the v2 name', () async {
    expect(CloudArchiveKind.chartCorrection.wireName, 'chart_correction_v2');
    expect(CloudArchiveKind.chartCorrections, {
      CloudArchiveKind.chartCorrection,
      CloudArchiveKind.chartCorrectionEffect,
      CloudArchiveKind.chartAuditStanding,
    });
    await toldNumberOneEverywhere([a, b]);
    await a.removePlays('c1', _wednesday, removedA());
    await a.recordAt(_wednesdayLater);
    cloud.supportsCorrections = false;
    await a.syncAt(_wednesdayLater);
    expect(
      cloud
          .rowsFor(_user)
          .values
          .where((r) => CloudArchiveKind.chartCorrections.contains(r.kind)),
      isEmpty,
    );
  });
}

class _Library implements LibraryQueryRepository {
  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];

  void add(String id) {
    tracks.add(
      LibraryTrack(
        songId: 'song-$id',
        title: 'Song $id',
        artistId: 'artist-$id',
        artistName: 'Artist $id',
        albumId: 'album-$id',
        albumTitle: 'Album $id',
        albumEditionId: 'edition-$id',
        albumEditionTitle: 'Album $id',
        albumEditionType: AlbumEditionType.standard,
        trackNumber: 1,
        durationSeconds: 180,
        isSingle: false,
        featuredArtists: const [],
        dateAdded: DateTime.utc(2026, 9, 1),
        isAvailable: true,
        isSongBlocked: false,
      ),
    );
    albums.add(
      LibraryAlbum(
        albumId: 'album-$id',
        title: 'Album $id',
        artistId: 'artist-$id',
        artistName: 'Artist $id',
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

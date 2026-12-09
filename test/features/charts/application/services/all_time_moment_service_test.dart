import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/library_mutation_coordinator.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/milestone_record_fact.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

import '../../support/all_time_chart_fakes.dart';

/// Tuesday 2026-10-27, mid-morning in the test's local zone.
final _today = DateTime(2026, 10, 27, 10);

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late SqliteChartMomentRepository moments;
  late _Plays plays;
  late _Library library;
  var restoreGeneration = 0;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.database;
    moments = SqliteChartMomentRepository(database);
    plays = _Plays();
    library = _Library();
    restoreGeneration = 0;
  });

  tearDown(() => database.close());

  AllTimeMomentService service({DateTime? activation}) => AllTimeMomentService(
    qualifiedPlays: plays,
    library: library,
    moments: moments,
    activationUtc: activation ?? DateTime.utc(2026, 1, 1),
    now: () => _today,
    restoreGeneration: () => restoreGeneration,
  );

  Future<List<ChartMomentEvent>> saved() => moments.getRecent();

  test('a play that takes #1 is a Moment right away', () async {
    library.add('a');
    library.add('b');
    plays.add('a', _today.subtract(const Duration(hours: 2)));
    plays.add('b', _today.subtract(const Duration(hours: 1)));
    plays.add('b', _today.subtract(const Duration(minutes: 30)));

    await service().record(referenceLocal: _today);

    final songs = (await saved())
        .where((e) => e.chartType == ChartType.songs)
        .toList();
    final bTakesTop = songs.singleWhere(
      (e) =>
          e.entity.entityId == 'song-b' &&
          e.eventType == ChartMomentEventType.firstNumberOne,
    );
    expect(bTakesTop.scope, ChartMomentScope.allTime);
    expect(bTakesTop.currentRank, 1);
    expect(bTakesTop.previousRank, 2);
    expect(bTakesTop.threshold, 1);
    expect(bTakesTop.qualifiedStreamCount, 2);
    expect(bTakesTop.entity.title, 'Song b');
    expect(bTakesTop.sourceId, plays.all.last.id);
  });

  test('no play before a permanent deletion creates a story (D5)', () async {
    // After a deletion, "b" overtakes what is left; those plays came before
    // the deletion, so nothing is told. A later play still is.
    library.add('b');
    library.add('c');
    plays.add('c', _today.subtract(const Duration(hours: 3)));
    plays.add('b', _today.subtract(const Duration(hours: 2)));
    plays.add('b', _today.subtract(const Duration(hours: 2, minutes: -5)));
    final deletedAt = _today.subtract(const Duration(hours: 1));

    AllTimeMomentService withCutoff() => AllTimeMomentService(
      qualifiedPlays: plays,
      library: library,
      moments: moments,
      activationUtc: DateTime.utc(2026, 1, 1),
      now: () => _today,
      momentsCutoff: () async => deletedAt,
    );

    expect(await withCutoff().record(referenceLocal: _today), isEmpty);
    expect(await saved(), isEmpty);

    plays.add('c', _today.subtract(const Duration(minutes: 20)));
    plays.add('c', _today.subtract(const Duration(minutes: 10)));
    final told = await withCutoff().record(referenceLocal: _today);
    expect(told, isNotEmpty);
    expect(told.every((e) => !e.occurredAt.isBefore(deletedAt)), isTrue);
  });

  test('both all-time charts are covered', () async {
    library.add('a');
    plays.add('a', _today.subtract(const Duration(hours: 1)));

    await service().record(referenceLocal: _today);

    final charts = {for (final e in await saved()) e.chartType};
    expect(charts, {ChartType.songs, ChartType.albums});
  });

  test('recording again, or after restarting, adds nothing', () async {
    library.add('a');
    library.add('b');
    plays.add('a', _today.subtract(const Duration(hours: 3)));
    plays.add('b', _today.subtract(const Duration(hours: 2)));
    plays.add('b', _today.subtract(const Duration(hours: 1)));

    await service().record(referenceLocal: _today);
    final first = await saved();

    await service().record(referenceLocal: _today);
    await service().record(
      referenceLocal: _today.add(const Duration(hours: 1)),
    );

    final again = await saved();
    expect(again.map((e) => e.id), first.map((e) => e.id));
    expect(first, isNotEmpty);
  });

  // SN-50 complete coverage: from the device-polish start every climb is
  // recorded, on both charts, once, whatever is replayed.
  test('every climb from the device-polish start, once', () async {
    library.add('a');
    library.add('b');
    library.add('c');
    final early = _today.subtract(const Duration(hours: 5));
    plays.add('a', early);
    plays.add('a', early.add(const Duration(minutes: 1)));
    plays.add('b', early.add(const Duration(minutes: 2)));
    plays.add('b', early.add(const Duration(minutes: 3)));
    plays.add('c', early.add(const Duration(minutes: 4)));
    // c: #3 -> #3 (tied on 2, reached later), then 3 streams: #3 -> #1.
    plays.add('c', _today.subtract(const Duration(hours: 2)));
    plays.add('c', _today.subtract(const Duration(hours: 1)));

    final rules = ChartMomentRules(
      devicePolishFromUtc: _today.subtract(const Duration(hours: 3)).toUtc(),
    );
    await service().record(referenceLocal: _today, rules: rules);
    final first = await saved();
    final climbs = [
      for (final e in first)
        if (e.eventType == ChartMomentEventType.rankRise) e,
    ];
    expect(
      climbs.map((e) => (e.chartType, e.previousRank, e.currentRank)).toSet(),
      {(ChartType.songs, 3, 1), (ChartType.albums, 3, 1)},
    );

    // Refreshing or restarting records nothing again.
    await service().record(referenceLocal: _today, rules: rules);
    await service().record(
      referenceLocal: _today.add(const Duration(minutes: 5)),
      rules: rules,
    );
    expect((await saved()).map((e) => e.id), first.map((e) => e.id));
  });

  test(
    'without the device-polish start, small climbs are not recorded',
    () async {
      library.add('a');
      library.add('b');
      plays.add('a', _today.subtract(const Duration(hours: 5)));
      plays.add('a', _today.subtract(const Duration(hours: 4)));
      plays.add('b', _today.subtract(const Duration(hours: 3)));
      plays.add('b', _today.subtract(const Duration(hours: 2)));
      plays.add('b', _today.subtract(const Duration(hours: 1)));

      await service().record(referenceLocal: _today);
      expect(
        (await saved()).where(
          (e) =>
              e.eventType == ChartMomentEventType.rankRise &&
              (e.previousRank! - e.currentRank!) < 15,
        ),
        isEmpty,
      );
    },
  );

  test('a new play adds only what it achieved', () async {
    library.add('a');
    library.add('b');
    plays.add('a', _today.subtract(const Duration(hours: 3)));
    plays.add('a', _today.subtract(const Duration(hours: 2)));
    plays.add('b', _today.subtract(const Duration(hours: 1)));
    await service().record(referenceLocal: _today);
    final before = (await saved()).length;

    plays.add('b', _today.subtract(const Duration(minutes: 10)));
    plays.add('b', _today.subtract(const Duration(minutes: 5)));
    final added = await service().record(referenceLocal: _today);

    final newIds = (await saved()).length - before;
    expect(newIds, greaterThan(0));
    expect(
      added.where(
        (e) =>
            e.entity.entityId == 'song-b' &&
            e.eventType == ChartMomentEventType.firstNumberOne,
      ),
      isNotEmpty,
    );
  });

  test('the past is not replayed as news', () async {
    library.add('old');
    library.add('new');
    plays.add('old', _today.subtract(const Duration(days: 30)));
    plays.add('new', _today.subtract(const Duration(hours: 1)));

    await service().record(referenceLocal: _today);

    final entities = {for (final e in await saved()) e.entity.entityId};
    expect(entities, isNot(contains('song-old')));
    expect(entities, contains('song-new'));
  });

  test('nothing before activation is news', () async {
    library.add('a');
    plays.add('a', _today.subtract(const Duration(hours: 5)));

    await service(
      activation: _today.subtract(const Duration(hours: 1)).toUtc(),
    ).record(referenceLocal: _today);

    expect(await saved(), isEmpty);
  });

  test('blocked songs are not stories, but their albums still are', () async {
    library.add('hidden', blocked: true);
    plays.add('hidden', _today.subtract(const Duration(hours: 1)));

    await service().record(referenceLocal: _today);

    final events = await saved();
    expect(events.where((e) => e.chartType == ChartType.songs), isEmpty);
    expect(events.where((e) => e.chartType == ChartType.albums), isNotEmpty);
  });

  test('SN-45: a debut outside the Top 100 is a Bubbling Under debut at its '
      'real position; reaching the Top 100 later is a breakthrough', () async {
    for (var i = 0; i < 100; i++) {
      final id = 'f${i.toString().padLeft(3, '0')}';
      library.add(id);
      plays.add(id, _today.subtract(Duration(minutes: 400 - i)));
      plays.add(id, _today.subtract(Duration(minutes: 300 - i)));
      if (i < 20) {
        for (var extra = 0; extra < 3; extra++) {
          plays.add(id, _today.subtract(Duration(minutes: 200 - i)));
        }
      }
    }
    library.add('late');
    plays.add('late', _today.subtract(const Duration(minutes: 20)));

    await service().record(referenceLocal: _today);
    final debut = (await saved()).singleWhere(
      (e) =>
          e.entity.entityId == 'song-late' &&
          e.eventType == ChartMomentEventType.debut,
    );
    expect(debut.currentRank, 101, reason: '#101, never "#1"');

    plays.add('late', _today.subtract(const Duration(minutes: 10)));
    plays.add('late', _today.subtract(const Duration(minutes: 5)));
    await service().record(referenceLocal: _today);

    final late = (await saved())
        .where(
          (e) =>
              e.entity.entityId == 'song-late' &&
              e.chartType == ChartType.songs &&
              e.eventType != ChartMomentEventType.lifetimeStreamMilestone,
        )
        .toList();
    expect(late.map((e) => e.eventType).toSet(), {
      ChartMomentEventType.debut,
      ChartMomentEventType.firstThresholdEntry,
      // Its artist's first song in the Top 100.
      ChartMomentEventType.artistFirstThresholdSong,
    });
    final breakthrough = late.singleWhere(
      (e) => e.eventType == ChartMomentEventType.firstThresholdEntry,
    );
    expect(breakthrough.threshold, 100);
    expect(breakthrough.previousRank, greaterThan(100));
    expect(
      late.where((e) => e.eventType == ChartMomentEventType.debut),
      hasLength(1),
      reason: 'entering the Hot 100 is not a new debut',
    );
  });

  test('weekly Moments are left alone', () async {
    library.add('a');
    plays.add('a', _today.subtract(const Duration(hours: 1)));
    await service().record(referenceLocal: _today);

    await moments.publishFinalizedForWeek(
      chartType: ChartType.songs,
      weekStartUtc: DateTime.utc(2026, 10, 18, 4),
      events: const [],
    );

    expect(await saved(), isNotEmpty);
    expect(
      (await saved()).every((e) => e.scope == ChartMomentScope.allTime),
      isTrue,
    );
  });

  group('SN-50 R1: music missing from the library', () {
    AllTimeMomentService withSessions() => AllTimeMomentService(
      qualifiedPlays: plays,
      library: library,
      moments: moments,
      playbackSessions: FakePlaybackSessions(plays.all),
      activationUtc: DateTime.utc(2026, 1, 1),
      now: () => _today,
    );

    Iterable<ChartMomentEvent> about(
      List<ChartMomentEvent> events,
      String entityId,
    ) => events.where((event) => event.entity.entityId == entityId);

    test('under the new rules it gets its stories as it was heard; blocked '
        'songs still do not', () async {
      library.add('kept');
      library.add('hidden', blocked: true);
      plays.add('gone', _today.subtract(const Duration(hours: 2)));
      plays.add('hidden', _today.subtract(const Duration(hours: 1)));
      plays.add('kept', _today.subtract(const Duration(minutes: 30)));

      await withSessions().record(
        referenceLocal: _today,
        rules: ChartMomentRules(
          activatedAtUtc: _today.subtract(const Duration(days: 1)).toUtc(),
        ),
      );

      final events = await saved();
      final gone = about(events, 'song-gone');
      expect(gone, isNotEmpty);
      expect(gone.map((event) => event.entity.title).toSet(), {
        'Heard song-gone',
      });
      expect(gone.first.entity.artistName, 'Heard artist-gone');
      expect(
        about(events, 'album-gone').first.entity.title,
        'Heard album-gone',
      );
      expect(about(events, 'song-hidden'), isEmpty);
      expect(about(events, 'song-kept'), isNotEmpty);
    });

    test('before activation, or without one, it stays left out', () async {
      library.add('kept');
      plays.add('gone', _today.subtract(const Duration(hours: 2)));
      plays.add('kept', _today.subtract(const Duration(minutes: 30)));

      await withSessions().record(referenceLocal: _today);
      await withSessions().record(
        referenceLocal: _today,
        rules: ChartMomentRules(
          activatedAtUtc: _today.subtract(const Duration(hours: 1)).toUtc(),
        ),
      );

      final events = await saved();
      expect(about(events, 'song-gone'), isEmpty);
      expect(about(events, 'album-gone'), isEmpty);
      expect(about(events, 'song-kept'), isNotEmpty);
    });
  });

  test('a pass that spans a restore writes nothing', () async {
    library.add('a');
    plays.add('a', _today.subtract(const Duration(hours: 1)));
    plays.onRead = () => restoreGeneration++;

    await expectLater(
      service().record(referenceLocal: _today),
      throwsA(isA<LibraryMutationUnavailable>()),
    );
    expect(await saved(), isEmpty);
  });

  // App Update 1.1: everything the chronicle records must stay readable by
  // Sonus 1.0, which decodes stored event types strictly by name.
  group('compatibility with Sonus 1.0', () {
    /// The event type names Sonus 1.0 (484f384) knows, frozen.
    const sonus10Types = {
      'rankRise',
      'rankFall',
      'rankSame',
      'debut',
      'reentry',
      'chartExit',
      'newPeak',
      'peakMatch',
      'firstThresholdEntry',
      'thresholdReturn',
      'thresholdExit',
      'firstNumberOne',
      'returnToNumberOne',
      'losesNumberOne',
      'consecutiveWeeksMilestone',
      'totalWeeksMilestone',
      'consecutiveThresholdWeeksMilestone',
      'totalThresholdWeeksMilestone',
      'lifetimeStreamMilestone',
      'artistFirstThresholdSong',
      'artistFirstThresholdAlbum',
      'artistNthThresholdSong',
      'artistNthThresholdAlbum',
      'artistHighestChartingSong',
      'artistHighestChartingAlbum',
      'artistFirstNumberOneSong',
      'artistFirstNumberOneAlbum',
      'artistNthNumberOneSong',
      'artistNthNumberOneAlbum',
      'artistReturnsToNumberOneSong',
      'artistReturnsToNumberOneAlbum',
      'artistSimultaneousThresholdSongs',
      'artistSimultaneousThresholdAlbums',
      'artistBecomesTopArtist',
      'artistStreamMilestone',
    };

    test('no event type is added beyond those Sonus 1.0 reads, except the '
        'App Update 1.5 milestone records, which never leave the device', () {
      // Owner approval 2026-12-09 (MOMENTS_MILESTONES.md): three new types,
      // skipped by App Update 1.1 and later (tryFromRow) and kept out of
      // the cloud archive, so a Sonus 1.0 build never reads one
      // (milestone_record_archive_test).
      expect(ChartMomentEventType.values.map((type) => type.name).toSet(), {
        ...sonus10Types,
        'editionTrackMilestone',
        'editionComplete',
        'artistFastestToStreams',
      });
      expect(
        {for (final type in MilestoneRecordFact.localOnlyTypes) type.name},
        {'editionTrackMilestone', 'editionComplete', 'artistFastestToStreams'},
      );
    });

    test(
      'a recorded daily #1 hold is a rankSame row any build can read',
      () async {
        library
          ..add('a')
          ..add('b');
        final yesterday = _today.subtract(const Duration(days: 1));
        for (var i = 0; i < 3; i++) {
          plays.add('a', yesterday.add(Duration(minutes: i)));
        }
        plays.add('b', yesterday.add(const Duration(minutes: 9)));

        await service().record(
          referenceLocal: _today,
          rules: ChartMomentRules(chronicleFromUtc: DateTime.utc(2026, 10, 19)),
        );
        // Twice: replaying never duplicates the day's hold.
        await service().record(
          referenceLocal: _today,
          rules: ChartMomentRules(chronicleFromUtc: DateTime.utc(2026, 10, 19)),
        );

        final holds = [
          for (final event in await saved())
            if (event.isDailyNumberOneHold) event,
        ];
        expect(holds, hasLength(2), reason: 'one per chart: songs and albums');
        final song = holds.firstWhere((e) => e.chartType == ChartType.songs);
        expect(song.entity.entityId, 'song-a');
        expect(song.eventType, ChartMomentEventType.rankSame);
        expect(song.sourceId, startsWith('day:'));
        expect(song.milestoneValue, 1);

        // Every stored row decodes with the strict reader Sonus 1.0 uses.
        final db = await database.database;
        final rows = await db.rawQuery('SELECT * FROM chart_moment_events');
        expect(rows, isNotEmpty);
        for (final row in rows) {
          expect(sonus10Types, contains(row['event_type']));
        }
      },
    );
  });
}

class _Plays implements QualifiedPlayRepository {
  final List<QualifiedPlay> all = [];
  void Function()? onRead;

  void add(String song, DateTime atLocal) {
    final id = 'play-${all.length + 1}';
    all.add(
      QualifiedPlay(
        id: id,
        playbackSessionId: 'session-$id',
        songId: 'song-$song',
        artistId: 'artist-$song',
        albumId: 'album-$song',
        albumEditionId: 'edition-$song',
        qualifiedAt: atLocal.toUtc(),
        listenedDuration: const Duration(minutes: 2),
        trackDuration: const Duration(minutes: 3),
        createdAt: atLocal.toUtc(),
      ),
    );
  }

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async {
    onRead?.call();
    return List.of(all);
  }

  @override
  Future<void> create(QualifiedPlay play) => throw UnimplementedError();

  @override
  Future<QualifiedPlay?> getById(String id) => throw UnimplementedError();

  @override
  Future<QualifiedPlay?> getByPlaybackSessionId(String playbackSessionId) =>
      throw UnimplementedError();

  @override
  Future<List<QualifiedPlay>> getByPlaybackSessionIds(
    Iterable<String> playbackSessionIds,
  ) => throw UnimplementedError();

  @override
  Future<void> save(QualifiedPlay play) => throw UnimplementedError();
}

class _Library implements LibraryQueryRepository {
  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];

  void add(String id, {bool blocked = false}) {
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
        isSongBlocked: blocked,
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

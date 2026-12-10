// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): "Correct the past.
// Preserve the record of the correction." A correction never fabricates
// listening, and what it newly implies about the past (class 3, corrected
// history) is never told as a back-dated story or uploaded as an immutable
// all-time Moment. Stories after the latest correction (class 4) are told
// as they happen; a key already told is never told twice.
//
// Synthetic data only: fake plays (a session removal is modelled the way
// the database applies it, by leaving the removed plays out of every
// read) on an in-memory database.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

/// Week of Sunday 2026-10-18 (local); stories are told from the start of
/// last week (2026-10-11).
final _monday = DateTime(2026, 10, 19, 9);
final _tuesday = DateTime(2026, 10, 20, 9);

/// The first pass, before any correction.
final _beforeCorrection = DateTime(2026, 10, 21, 10);

/// The correction is applied here.
final _correctedAt = DateTime(2026, 10, 22, 9);

/// Passes after it.
final _afterCorrection = DateTime(2026, 10, 22, 10);
final _later = DateTime(2026, 10, 22, 11);

const _aNumberOne = 'alltime|songs|numberOne|song-a|';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late SqliteChartMomentRepository moments;
  late _Plays plays;
  late _Library library;
  late List<ChartCorrectionStamp> stamps;
  late List<CorrectionGuardReport> reports;
  late DateTime now;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.database;
    moments = SqliteChartMomentRepository(database);
    plays = _Plays();
    library = _Library();
    for (final id in ['a', 'b', 'c', 'd', 'e']) {
      library.add(id);
    }
    stamps = [];
    reports = [];
    now = _beforeCorrection;
  });

  tearDown(() => database.close());

  AllTimeMomentService service({bool guarded = true}) => AllTimeMomentService(
    qualifiedPlays: plays,
    library: library,
    moments: moments,
    activationUtc: DateTime.utc(2026, 1, 1),
    now: () => now,
    correctionStamps: guarded ? () async => List.of(stamps) : null,
    onCorrectionGuard: reports.add,
  );

  Future<List<ChartMomentEvent>> recordAt(
    DateTime at, {
    bool guarded = true,
  }) {
    now = at;
    return service(guarded: guarded).record(referenceLocal: at);
  }

  Future<Map<String, ChartMomentEvent>> stored() async => {
    for (final event in await moments.getRecent()) event.id: event,
  };

  void correct(String id, ChartCorrectionKind kind, DateTime at) =>
      stamps.add(
        ChartCorrectionStamp(id: id, kind: kind, appliedAtUtc: at.toUtc()),
      );

  /// B leads all Monday; A, heard Tuesday, never passes it.
  Future<void> leadThenRemove({bool guarded = true}) async {
    plays.many('b', _monday, 10);
    plays.many('a', _tuesday, 8);
    await recordAt(_beforeCorrection, guarded: guarded);
    expect((await stored()).containsKey(_aNumberOne), isFalse);

    // Six of B's Monday sessions removed: in the corrected history A
    // passes B on Tuesday, before the correction was made.
    plays.exclude([for (var i = 4; i < 10; i++) plays.idOf('b', i)]);
    correct('correction-1', ChartCorrectionKind.removeSessions, _correctedAt);
  }

  group('back-dated stories', () {
    test('the 1.5 recorder without the guard tells a #1 dated before the '
        'correction (the defect)', () async {
      await leadThenRemove(guarded: false);
      final saved = await recordAt(_afterCorrection, guarded: false);
      final story = saved.singleWhere((event) => event.id == _aNumberOne);
      expect(story.occurredAt.isBefore(_correctedAt.toUtc()), isTrue);
      expect(story.createdAt.isAfter(_correctedAt.toUtc()), isTrue);
    });

    test('with the guard, corrected history is classified (class 3) with '
        'its provenance and never saved', () async {
      await leadThenRemove();
      final saved = await recordAt(_afterCorrection);

      expect(saved.where((event) => event.id == _aNumberOne), isEmpty);
      expect((await stored()).containsKey(_aNumberOne), isFalse);
      for (final event in saved) {
        expect(
          event.occurredAt.isBefore(_correctedAt.toUtc()),
          isFalse,
          reason: '${event.id} is told before the correction',
        );
      }

      final report = reports.single;
      expect(report.cutoffUtc, _correctedAt.toUtc());
      expect(report.latestCorrectionId, 'correction-1');
      final numberOne = report.correctedHistory.singleWhere(
        (moment) => moment.key == _aNumberOne,
      );
      expect(numberOne.momentClass.number, 3);
      expect(numberOne.correctionId, 'correction-1');
      expect(numberOne.correctionAppliedAtUtc, _correctedAt.toUtc());
      // Its own instant is the play's, kept as a fact, never as when it was
      // observed: it was not observed.
      expect(numberOne.recalculated!.occurredAtUtc.isBefore(_correctedAt), isTrue);
      expect(numberOne.published, isNull);

      // The replay itself still implies it: the guard, not the history,
      // keeps it from the feed.
      final implied = await service().recalculate(
        referenceLocal: _afterCorrection,
        fromUtc: DateTime.utc(2026, 1, 1),
      );
      expect(implied.map((event) => event.id), contains(_aNumberOne));
    });

    test('nothing held back reaches the cloud: no all-time Moment record for '
        'class 3', () async {
      await leadThenRemove();
      await recordAt(_afterCorrection);
      final records = await SqliteCloudArchiveStore(
        appDatabase: database,
        changes: LibraryChangeSignal(),
      ).collect();
      final keys = {
        for (final record in records)
          if (record.kind == CloudArchiveKind.allTimeMoment) record.key,
      };
      expect(keys, isNotEmpty);
      expect(keys, isNot(contains(_aNumberOne)));
      expect(keys, (await stored()).keys.toSet());
    });

    test('the same pass without the guard would have uploaded it', () async {
      await leadThenRemove(guarded: false);
      await recordAt(_afterCorrection, guarded: false);
      final records = await SqliteCloudArchiveStore(
        appDatabase: database,
        changes: LibraryChangeSignal(),
      ).collect();
      expect(
        [
          for (final record in records)
            if (record.kind == CloudArchiveKind.allTimeMoment) record.key,
        ],
        contains(_aNumberOne),
      );
    });
  });

  test('idempotent: passes after the correction add nothing new and change '
      'nothing told', () async {
    await leadThenRemove();
    await recordAt(_afterCorrection);
    final once = await stored();
    await recordAt(_afterCorrection);
    await recordAt(_afterCorrection.add(const Duration(minutes: 30)));
    final again = await stored();
    expect(again.keys.toSet(), once.keys.toSet());
    for (final MapEntry(:key, :value) in once.entries) {
      expect(again[key]!.occurredAt, value.occurredAt, reason: key);
      expect(again[key]!.createdAt, value.createdAt, reason: key);
    }
  });

  test('class 4: listening after the correction is told as it happens',
      () async {
    await leadThenRemove();
    await recordAt(_afterCorrection);
    plays.many('c', _later, 1);
    final saved = await recordAt(_later.add(const Duration(minutes: 5)));
    final debut = saved.singleWhere(
      (event) => event.id == 'alltime|songs|debut|song-c|',
    );
    expect(debut.occurredAt, _later.toUtc());
    expect(debut.occurredAt.isAfter(_correctedAt.toUtc()), isTrue);
  });

  test('threshold reversal: a milestone the correction takes back is not '
      'told again when it is reached again; one Moment, as told', () async {
    plays.many('d', _monday, 25);
    await recordAt(_beforeCorrection);
    const key = 'alltime|songs|streamMilestone|song-d|25';
    final told = (await stored())[key]!;
    expect(told.occurredAt, _monday.add(const Duration(minutes: 24)).toUtc());

    // Five removed: 20 streams, below 25.
    plays.exclude([for (var i = 20; i < 25; i++) plays.idOf('d', i)]);
    correct('correction-1', ChartCorrectionKind.removeSessions, _correctedAt);
    await recordAt(_afterCorrection);
    expect((await stored())[key]!.occurredAt, told.occurredAt);

    // Reached again after the correction: the key is told already.
    plays.many('d', _later, 5);
    final saved = await recordAt(_later.add(const Duration(minutes: 10)));
    expect(saved.where((event) => event.id == key), hasLength(1));
    final all = await moments.getRecent();
    expect(all.where((event) => event.deduplicationKey == key), hasLength(1));
    final kept = (await stored())[key]!;
    expect(kept.occurredAt, told.occurredAt);
    expect(kept.sourceId, told.sourceId);
    expect(kept.createdAt, told.createdAt);

    // As classified: the told one is invalid (revised details: the 25th
    // stream is now a later play), the recalculated one is class 4 and
    // not publishable, because the key is told.
    final guard = CorrectionMomentGuard(stamps);
    final recalculated = await service().recalculate(
      referenceLocal: _later.add(const Duration(minutes: 10)),
      fromUtc: DateTime.utc(2026, 1, 1),
    );
    final fact = recalculated.singleWhere((event) => event.id == key);
    final classified = guard
        .classify(
          published: [
            MomentFact(
              key: key,
              occurredAtUtc: told.occurredAt,
              sourceId: told.sourceId,
            ),
          ],
          recalculated: [
            MomentFact(
              key: key,
              occurredAtUtc: fact.occurredAt,
              sourceId: fact.sourceId,
            ),
          ],
        )
        .single;
    expect(classified.momentClass, CorrectionMomentClass.invalid);
    expect(classified.revised, isTrue);
    expect(classified.publishable, isFalse);
    expect(classified.correctionId, isNull, reason: 'earned after it');
  });

  test('re-entry: a song whose every session was removed, heard again, is '
      'not told as a second debut nor a back-dated return', () async {
    // E debuts below B (a debut at #1 is told as the #1).
    plays.many('b', _monday, 10);
    plays.many('e', _tuesday, 3);
    await recordAt(_beforeCorrection);
    const debut = 'alltime|songs|debut|song-e|';
    final told = (await stored())[debut]!;

    plays.exclude([for (var i = 0; i < 3; i++) plays.idOf('e', i)]);
    correct('correction-1', ChartCorrectionKind.removeSessions, _correctedAt);
    await recordAt(_afterCorrection);
    plays.many('e', _later, 2);
    await recordAt(_later.add(const Duration(minutes: 5)));

    final all = await moments.getRecent();
    final debuts = all.where((event) => event.deduplicationKey == debut);
    expect(debuts, hasLength(1));
    expect(debuts.single.occurredAt, told.occurredAt);
    for (final event in all) {
      if (event.entity.entityId != 'song-e') continue;
      expect(
        event.occurredAt.isBefore(_beforeCorrection.toUtc()) ||
            event.occurredAt.isAfter(_correctedAt.toUtc()),
        isTrue,
        reason: '${event.id} sits between the first pass and the correction',
      );
    }
  });

  test('undo: the told Moments come back without duplicates, and nothing '
      'is back-dated before the undo either', () async {
    await leadThenRemove();
    await recordAt(_afterCorrection);
    final withCorrection = await stored();

    // Undo: B's sessions count again, history is recalculated again.
    plays.restoreAll();
    final undoneAt = DateTime(2026, 10, 22, 12);
    correct('undo-1', ChartCorrectionKind.undo, undoneAt);
    await recordAt(undoneAt.add(const Duration(minutes: 5)));
    final afterUndo = await stored();

    expect(afterUndo.keys.toSet(), withCorrection.keys.toSet());
    expect(afterUndo.containsKey(_aNumberOne), isFalse);
    expect(reports.last.cutoffUtc, undoneAt.toUtc());
    expect(reports.last.latestCorrectionId, 'undo-1');
  });

  test('a correction older than last week no longer holds anything back',
      () async {
    plays.many('b', _monday, 10);
    plays.many('a', _tuesday, 8);
    plays.exclude([for (var i = 4; i < 10; i++) plays.idOf('b', i)]);
    correct(
      'old-correction',
      ChartCorrectionKind.removeSessions,
      DateTime(2026, 10, 1, 9),
    );
    final saved = await recordAt(_afterCorrection);
    expect(saved.map((event) => event.id), contains(_aNumberOne));
    expect(reports, isEmpty);
  });
}

class _Plays implements QualifiedPlayRepository {
  final List<QualifiedPlay> all = [];
  final Set<String> excluded = {};
  final Map<String, List<String>> _bySong = {};

  /// [count] plays of [song], a minute apart from [fromLocal].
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

  void exclude(Iterable<String> ids) => excluded.addAll(ids);

  void restoreAll() => excluded.clear();

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => [
    for (final play in all)
      if (!excluded.contains(play.id)) play,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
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

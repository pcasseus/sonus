// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): the provenance guard
// and durable correction effects, which replace Phase 1's global cutoff.
//
// Proved here, on synthetic plays only:
// - genuine listening keeps its stories after a correction, including ones
//   Phase 1's cutoff withheld;
// - a recalculation never produces a back-dated publication: what only the
//   corrected history implies is RECOGNISED, with its provenance, never told;
// - published Moments the corrected history no longer supports are
//   RETRACTED (the stored row stays, for the audit trail), and official
//   reads leave them out; revised ones show their corrected facts;
// - an achievement reached again after the correction arrived is told as a
//   new, re-earned Moment, never a duplicate;
// - Undo reinstates, withdraws and supersedes, with no duplicate rows;
// - a correction that arrives later by sync is judged by its arrival here;
// - every pass is idempotent.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/data/repositories/official_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_effect_store.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_ledger.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

/// Week of Sunday 2026-10-18 (local); stories are told from 2026-10-11.
final _monday = DateTime(2026, 10, 19, 9);
final _tuesday = DateTime(2026, 10, 20, 9);
final _tuesdayEvening = DateTime(2026, 10, 20, 20);
final _wednesday = DateTime(2026, 10, 21, 9);
final _wednesdayLater = DateTime(2026, 10, 21, 12);
final _thursday = DateTime(2026, 10, 22, 9);
final _thursdayLater = DateTime(2026, 10, 22, 12);
final _friday = DateTime(2026, 10, 23, 9);

const _aNumberOne = 'alltime|songs|numberOne|song-a|';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late SqliteChartMomentRepository moments;
  late _Plays plays;
  late _Library library;
  late _Ledger ledger;
  late CorrectionEffectStore effects;
  late List<ProvenanceReport> reports;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.database;
    moments = SqliteChartMomentRepository(database);
    ledger = _Ledger();
    plays = _Plays(ledger);
    library = _Library();
    for (final id in ['a', 'b', 'c', 'd', 'e']) {
      library.add(id);
    }
    effects = InMemoryCorrectionEffectStore();
    reports = [];
  });

  tearDown(() => database.close());

  AllTimeMomentService service(DateTime now, {bool phase1 = false}) =>
      AllTimeMomentService(
        qualifiedPlays: plays,
        library: library,
        moments: moments,
        activationUtc: DateTime.utc(2026, 1, 1),
        now: () => now,
        correctionStamps: phase1
            ? () async => [
                for (final e in ledger.entries)
                  ChartCorrectionStamp(
                    id: e.id,
                    kind: e.kind,
                    appliedAtUtc: e.createdAtUtc,
                  ),
              ]
            : null,
        correctionLedger: phase1 ? null : ledger,
        correctionEffects: phase1 ? null : effects,
        publishedMoments: phase1
            ? null
            : SqlitePublishedAllTimeMoments(database),
        onProvenance: reports.add,
      );

  Future<List<ChartMomentEvent>> recordAt(DateTime at, {bool phase1 = false}) =>
      service(at, phase1: phase1).record(referenceLocal: at);

  Future<Map<String, ChartMomentEvent>> stored() async => {
    for (final event in await moments.getRecent()) event.id: event,
  };

  Future<OfficialChartMomentRepository> official() async {
    final cache = OfficialMomentStateCache(effects);
    return OfficialChartMomentRepository(moments, state: cache.read);
  }

  Future<List<CorrectionEffect>> effectsOf(String cause) async => [
    for (final e in await effects.effects())
      if (e.causeId == cause) e,
  ];

  /// Every story told on a pass at [at] was observable live: never one
  /// the provenance guard recognised as corrected history.
  void expectNoBackDatedStory(List<ChartMomentEvent> told) {
    for (final report in reports) {
      final withheldIds = {for (final e in report.withheld) e.id};
      for (final event in told) {
        expect(withheldIds, isNot(contains(event.id)));
      }
    }
  }

  group('genuine listening keeps its stories', () {
    test('a story heard before an unrelated correction is told when the '
        'recorder runs after it (Phase 1 withheld it)', () async {
      plays.many('b', _monday, 3);
      await recordAt(_monday.add(const Duration(hours: 1)));
      // E is heard Tuesday 09:00; the recorder has not run since.
      plays.many('e', _tuesday, 2);
      // An unrelated correction (one of B's plays) arrives at 10:00.
      ledger.add(
        id: 'unrelated',
        kind: ChartCorrectionKind.removeSessions,
        created: _tuesday.add(const Duration(hours: 1)),
        plays: [plays.idOf('b', 0)],
      );
      final at = _tuesday.add(const Duration(hours: 2));

      final phase2 = await recordAt(at);
      final eStories = [
        for (final e in phase2)
          if (e.entity.entityId == 'song-e') e,
      ];
      expect(eStories, isNotEmpty, reason: 'E debuted on Tuesday 09:00');
      for (final e in eStories) {
        expect(
          e.occurredAt.isBefore(ledger.entries.single.receivedAtUtc),
          isTrue,
        );
      }
      expectNoBackDatedStory(phase2);
    });

    test(
      'control: Phase 1\'s global cutoff withholds that same story',
      () async {
        plays.many('b', _monday, 3);
        await recordAt(_monday.add(const Duration(hours: 1)), phase1: true);
        plays.many('e', _tuesday, 2);
        ledger.add(
          id: 'unrelated',
          kind: ChartCorrectionKind.removeSessions,
          created: _tuesday.add(const Duration(hours: 1)),
          plays: [plays.idOf('b', 0)],
        );
        final told = await recordAt(
          _tuesday.add(const Duration(hours: 2)),
          phase1: true,
        );
        expect(told.where((e) => e.entity.entityId == 'song-e'), isEmpty);
      },
    );
  });

  group('a recalculation never produces a back-dated publication', () {
    /// B leads all Monday; A, heard Tuesday, never passes it, until six of
    /// B's sessions are removed (arriving Wednesday 09:00).
    Future<void> impliedNumberOne() async {
      plays.many('b', _monday, 10);
      plays.many('a', _tuesday, 8);
      await recordAt(_tuesdayEvening);
      expect((await stored()).containsKey(_aNumberOne), isFalse);
      ledger.add(
        id: 'c1',
        kind: ChartCorrectionKind.removeSessions,
        created: _wednesday,
        plays: [for (var i = 4; i < 10; i++) plays.idOf('b', i)],
      );
    }

    test('A\'s implied #1 is recognised with its provenance, never told, '
        'saved or uploaded', () async {
      await impliedNumberOne();
      final told = await recordAt(_wednesdayLater);

      expect(told.map((e) => e.id), isNot(contains(_aNumberOne)));
      expect((await stored()).containsKey(_aNumberOne), isFalse);
      final recognised = (await effectsOf('c1')).singleWhere(
        (e) =>
            e.kind == CorrectionEffectKind.recognised && e.key == _aNumberOne,
      );
      expect(
        recognised.corrected!.occurredAtUtc.isBefore(_wednesday.toUtc()),
        isTrue,
      );
      expect(recognised.causeCreatedAtUtc, _wednesday.toUtc());
      expect(recognised.causeReceivedAtUtc, _wednesday.toUtc());
      expect(recognised.momentId, isNull, reason: 'no fabricated row');
      expectNoBackDatedStory(told);
    });

    test('passes are idempotent: the same effects, no new rows', () async {
      await impliedNumberOne();
      await recordAt(_wednesdayLater);
      final rows = (await stored()).keys.toSet();
      final first = [for (final e in await effects.effects()) e.id];
      await recordAt(_wednesdayLater.add(const Duration(minutes: 5)));
      await recordAt(_wednesdayLater.add(const Duration(minutes: 10)));
      expect((await stored()).keys.toSet(), rows);
      expect([for (final e in await effects.effects()) e.id], first);
    });
  });

  group('corrected history is authoritative', () {
    /// A passes B on Tuesday at its 11th play and is told #1.
    Future<ChartMomentEvent> toldNumberOne() async {
      plays.many('b', _monday, 10);
      plays.many('a', _tuesday, 12);
      final told = await recordAt(_tuesdayEvening);
      return told.singleWhere((e) => e.id == _aNumberOne);
    }

    test('a #1 the correction removes is retracted: the row stays for the '
        'audit, official reads leave it out', () async {
      final story = await toldNumberOne();
      ledger.add(
        id: 'c1',
        kind: ChartCorrectionKind.removeSessions,
        created: _wednesday,
        plays: [for (var i = 5; i < 12; i++) plays.idOf('a', i)],
      );
      await recordAt(_wednesdayLater);

      final retracted = (await effectsOf('c1')).singleWhere(
        (e) => e.kind == CorrectionEffectKind.retracted && e.key == _aNumberOne,
      );
      expect(retracted.momentId, _aNumberOne);
      expect(retracted.previous!.occurredAtUtc, story.occurredAt.toUtc());
      expect((await stored()).containsKey(_aNumberOne), isTrue);
      final view = await official();
      expect(await view.getById(_aNumberOne), isNull);
      expect(
        (await view.getPage(limit: 50)).map((e) => e.id),
        isNot(contains(_aNumberOne)),
      );
    });

    test('a #1 reached earlier in the corrected history is revised: '
        'official reads show the corrected instant and play', () async {
      final story = await toldNumberOne();
      // One of B's plays removed: A passes B at its 10th play instead.
      ledger.add(
        id: 'c1',
        kind: ChartCorrectionKind.removeSessions,
        created: _wednesday,
        plays: [plays.idOf('b', 0)],
      );
      await recordAt(_wednesdayLater);

      final revised = (await effectsOf('c1')).singleWhere(
        (e) => e.kind == CorrectionEffectKind.revised && e.key == _aNumberOne,
      );
      expect(revised.corrected!.sourceId, plays.idOf('a', 9));
      expect(
        revised.corrected!.occurredAtUtc.isBefore(story.occurredAt.toUtc()),
        isTrue,
      );
      final shown = await (await official()).getById(_aNumberOne);
      expect(shown!.occurredAt.toUtc(), revised.corrected!.occurredAtUtc);
      expect(shown.sourceId, plays.idOf('a', 9));
      // The stored row is untouched.
      expect((await stored())[_aNumberOne]!.occurredAt, story.occurredAt);
    });

    test('reached again by listening after the correction arrived: told '
        'as a new, re-earned Moment, once', () async {
      await toldNumberOne();
      ledger.add(
        id: 'c1',
        kind: ChartCorrectionKind.removeSessions,
        created: _wednesday,
        plays: [for (var i = 5; i < 12; i++) plays.idOf('a', i)],
      );
      await recordAt(_wednesdayLater);
      // A: 5 counted, B: 10. Six more A plays on Thursday pass B again.
      plays.many('a', _thursday, 6);
      final told = await recordAt(_thursdayLater);
      final reearnedId = reearnedMomentId(_aNumberOne, 'c1');
      final again = told.singleWhere((e) => e.id == reearnedId);
      expect(again.occurredAt.isBefore(_thursday.toUtc()), isFalse);
      expect(
        await recordAt(_thursdayLater.add(const Duration(minutes: 5))),
        isEmpty,
      );
      final view = await official();
      expect(await view.getById(reearnedId), isNotNull);
      expect(await view.getById(_aNumberOne), isNull);
    });

    test('a re-earned Moment stays official when its original row no '
        'longer exists, or this device never had it (EXPR-1.5-FINAL, '
        'owner-approved integration 2026-12-10)', () async {
      await toldNumberOne();
      ledger.add(
        id: 'c1',
        kind: ChartCorrectionKind.removeSessions,
        created: _wednesday,
        plays: [for (var i = 5; i < 12; i++) plays.idOf('a', i)],
      );
      await recordAt(_wednesdayLater);
      plays.many('a', _thursday, 6);
      await recordAt(_thursdayLater);
      final reearnedId = reearnedMomentId(_aNumberOne, 'c1');

      // The original row is gone (for example permanently deleted).
      final db = await database.database;
      expect(
        await db.delete(
          'chart_moment_events',
          where: 'id = ?',
          whereArgs: [_aNumberOne],
        ),
        1,
      );
      final view = await official();
      expect(await view.getById(reearnedId), isNotNull);
      expect((await view.getRecent()).map((e) => e.id), contains(reearnedId));

      // A device that only ever had the re-earned row (no effect about the
      // original at all) shows it as official too.
      final bare = OfficialChartMomentRepository(
        moments,
        state: () async => OfficialMomentState.none,
      );
      expect(await bare.getById(reearnedId), isNotNull);
    });

    test('Undo reinstates the original, supersedes the re-earned one and '
        'withdraws what it implied, with no duplicate rows', () async {
      await toldNumberOne();
      ledger.add(
        id: 'c1',
        kind: ChartCorrectionKind.removeSessions,
        created: _wednesday,
        plays: [for (var i = 5; i < 12; i++) plays.idOf('a', i)],
      );
      await recordAt(_wednesdayLater);
      plays.many('a', _thursday, 6);
      await recordAt(_thursdayLater);
      final rowsBeforeUndo = (await stored()).keys.toSet();

      ledger.add(
        id: 'undo-1',
        kind: ChartCorrectionKind.undo,
        created: _friday,
        reverses: 'c1',
      );
      await recordAt(_friday.add(const Duration(hours: 1)));
      final undo = await effectsOf('undo-1');
      expect(
        undo
            .where(
              (e) =>
                  e.kind == CorrectionEffectKind.reinstated &&
                  e.key == _aNumberOne,
            )
            .single
            .momentId,
        _aNumberOne,
      );
      expect(
        undo
            .where(
              (e) =>
                  e.kind == CorrectionEffectKind.retracted &&
                  e.key == _aNumberOne,
            )
            .single
            .momentId,
        reearnedMomentId(_aNumberOne, 'c1'),
      );
      expect((await stored()).keys.toSet(), rowsBeforeUndo);
      final view = await official();
      expect(await view.getById(_aNumberOne), isNotNull);
      expect(await view.getById(reearnedMomentId(_aNumberOne, 'c1')), isNull);
    });

    test(
      'Undo withdraws an achievement the correction had recognised',
      () async {
        plays.many('b', _monday, 10);
        plays.many('a', _tuesday, 8);
        await recordAt(_tuesdayEvening);
        ledger.add(
          id: 'c1',
          kind: ChartCorrectionKind.removeSessions,
          created: _wednesday,
          plays: [for (var i = 4; i < 10; i++) plays.idOf('b', i)],
        );
        await recordAt(_wednesdayLater);
        ledger.add(
          id: 'undo-1',
          kind: ChartCorrectionKind.undo,
          created: _thursday,
          reverses: 'c1',
        );
        await recordAt(_thursdayLater);
        expect(
          (await effectsOf('undo-1')).where(
            (e) =>
                e.kind == CorrectionEffectKind.withdrawn &&
                e.key == _aNumberOne,
          ),
          hasLength(1),
        );
        final state = OfficialMomentState.of(await effects.effects());
        expect(state.recognition(_aNumberOne), isNull);
      },
    );
  });

  group('a correction that arrives later by sync', () {
    test('is judged by its arrival here: a story already told is retracted '
        '(with both instants), and what it implies before arriving is '
        'recognised, never told', () async {
      plays.many('b', _monday, 10);
      plays.many('a', _tuesday, 12);
      // Told here on Tuesday evening.
      await recordAt(_tuesdayEvening);
      expect((await stored()).containsKey(_aNumberOne), isTrue);

      // Made on another device on Tuesday 08:00, received here Thursday.
      ledger.add(
        id: 'synced',
        kind: ChartCorrectionKind.removeSessions,
        created: _tuesday.subtract(const Duration(hours: 1)),
        received: _thursday,
        plays: [for (var i = 0; i < 9; i++) plays.idOf('b', i)],
      );
      final told = await recordAt(_thursdayLater);
      final synced = await effectsOf('synced');
      final revisedOrRetracted = synced.singleWhere(
        (e) => e.key == _aNumberOne,
      );
      // In the corrected history A leads from its 2nd play: the #1 told
      // on Tuesday evening is revised to that instant, before arrival.
      expect(revisedOrRetracted.kind, CorrectionEffectKind.revised);
      expect(
        revisedOrRetracted.causeCreatedAtUtc,
        ledger.entries.single.createdAtUtc,
      );
      expect(revisedOrRetracted.causeReceivedAtUtc, _thursday.toUtc());
      for (final event in told) {
        expect(event.occurredAt.isBefore(_thursday.toUtc()), isFalse);
      }
      expectNoBackDatedStory(told);
    });

    test('genuine listening between its creation and its arrival is still '
        'told when the corrected history has it identically', () async {
      plays.many('b', _monday, 3);
      await recordAt(_monday.add(const Duration(hours: 1)));
      ledger.add(
        id: 'synced',
        kind: ChartCorrectionKind.removeSessions,
        created: _tuesday,
        received: _wednesday,
        plays: [plays.idOf('b', 0)],
      );
      // E heard Tuesday 12:00, after the correction was made elsewhere and
      // before it arrived here; the recorder runs Wednesday.
      plays.many('e', _tuesday.add(const Duration(hours: 3)), 2);
      final told = await recordAt(_wednesdayLater);
      expect(told.where((e) => e.entity.entityId == 'song-e'), isNotEmpty);
    });
  });
}

class _Ledger implements CorrectionLedgerSource {
  final List<CorrectionLedgerEntry> entries = [];

  void add({
    required String id,
    required ChartCorrectionKind kind,
    required DateTime created,
    DateTime? received,
    Iterable<String> plays = const [],
    String? reverses,
  }) => entries.add(
    CorrectionLedgerEntry(
      id: id,
      kind: kind,
      songId: 'song-x',
      createdAtUtc: created.toUtc(),
      receivedAtUtc: received?.toUtc(),
      removedPlayIds: plays,
      reversesId: reverses,
    ),
  );

  @override
  Future<CorrectionLedger> ledger() async => CorrectionLedger(entries);

  @override
  Future<List<ChartCountCorrection>> everyCountCorrection() async => const [];
}

class _Plays implements QualifiedPlayRepository {
  _Plays(this._ledger);

  final _Ledger _ledger;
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

  /// As the database counts them: the removals in force left out.
  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async {
    final removed = CorrectionLedger(_ledger.entries).removedPlayIds;
    return [
      for (final play in all)
        if (!removed.contains(play.id)) play,
    ]..sort((a, b) => a.qualifiedAt.compareTo(b.qualifiedAt));
  }

  @override
  Future<QualifiedPlay?> getById(String id) async {
    for (final play in all) {
      if (play.id == id) return play;
    }
    return null;
  }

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

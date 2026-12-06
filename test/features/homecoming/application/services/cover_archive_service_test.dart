// App Update 1.4: the Sonus Cover Archive service. It begins the first
// time it runs (no backfill), decides each Monday-to-Sunday week once it
// has ended, publishes only verified facts, stores weeks without enough
// listening as unpublished, never decides a week twice and never writes a
// chart or a play.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/homecoming/application/models/cover_archive.dart';
import 'package:sonus_next/features/homecoming/application/services/cover_archive_service.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/data/sqlite_cover_archive_repository.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/cover_headline_library.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/homecoming_chart_fixtures.dart';
import '../../support/homecoming_fakes.dart';

class _Charts implements FinalizedChartWeeksReader {
  _Charts(this.hot100);
  final List<ChartSnapshot> hot100;
  int reads = 0;

  @override
  Future<FinalizedChartWeeks> read() async {
    reads++;
    return FinalizedChartWeeks(hot100: hot100);
  }
}

void main() {
  sqfliteFfiInit();
  late AppDatabase app;
  late SqliteCoverArchiveRepository store;
  late WriteLog writes;
  late DateTime now;

  // The archive begins on Wednesday 9 December 2026.
  final began = DateTime(2026, 12, 9, 12);
  final firstWeek = CoverArchiveWeek.containing(began); // Mon 7 Dec

  setUp(() {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    store = SqliteCoverArchiveRepository(app);
    writes = WriteLog();
    now = began;
  });
  tearDown(() => app.close());

  CoverArchiveService service({
    List<dynamic> plays = const [],
    List<dynamic> artists = const [],
    List<dynamic> tracks = const [],
    List<dynamic> sessions = const [],
    List<ChartSnapshot> charts = const [],
  }) => CoverArchiveService(
    store: store,
    library: FakeLibrary(artists: artists.cast(), tracks: tracks.cast()),
    qualifiedPlays: FakeQualifiedPlays(writes, plays.cast()),
    playbackSessions: FakeSessions(writes, sessions.cast()),
    listeningSegments: FakeSegments(writes),
    chartWeeks: _Charts(charts),
    now: () => now,
  );

  test(
    'begins on first use; the week it begins in is its first; nothing '
    'is decided before a week ends; earlier weeks are never backfilled',
    () async {
      final archive = service(
        // Plenty of listening the week before the archive began.
        plays: plays(
          'song-old',
          30,
          DateTime(2026, 12, 1, 10),
          artistId: 'artist-old',
        ),
        artists: [artist('artist-old', name: 'Before Time')],
        tracks: [track('song-old', artistId: 'artist-old')],
      );
      expect(await archive.finalizeDue(), isEmpty);
      final state = (await store.readState())!;
      expect(state.firstWeek, firstWeek);
      expect(state.firstWeek.id, '2026-12-07');

      now = DateTime(2027, 1, 5, 9);
      final decided = await archive.finalizeDue();
      expect(decided.first.week, firstWeek);
      expect(decided.map((i) => i.week.id), [
        '2026-12-07',
        '2026-12-14',
        '2026-12-21',
        '2026-12-28',
      ]);
      expect(
        decided.every((i) => i.artistName != 'Before Time'),
        isTrue,
        reason: 'the week of 30 November is before the archive began',
      );
      expect(writes.attempts, isEmpty);
    },
  );

  test('a published issue holds only verified facts, and a headline true '
      'of a past week', () async {
    final week = DateTime(2026, 12, 8, 20); // Tue in the first week
    final archive = service(
      plays: [
        ...plays('song-x', 5, week, artistId: 'artist-3'),
        ...plays(
          'song-y',
          1,
          week.add(const Duration(days: 1)),
          artistId: 'artist-3',
        ),
        ...plays('song-z', 2, week, artistId: 'artist-9'),
        // The following week (in progress): never counted.
        ...plays('song-z', 40, DateTime(2026, 12, 15, 9), artistId: 'artist-9'),
      ],
      artists: [
        artist(
          'artist-3',
          name: 'Okoye',
          topArtistsArtworkPath: 'Z:/okoye.png',
        ),
        artist('artist-9', name: 'Juniper Atlas'),
      ],
      tracks: [
        track('song-x', artistId: 'artist-3', title: 'Glass Hour'),
        track('song-y', artistId: 'artist-3', title: 'Overpass'),
        track('song-z', artistId: 'artist-9'),
      ],
      // Finalized Hot 100 week ending inside the issue week: rank 4 is
      // artist-3 ("Overpass", song-4) in the fixture.
      charts: [chartWeek(DateTime.utc(2026, 12, 6))],
    );
    await archive.finalizeDue();
    now = DateTime(2026, 12, 16, 8);
    final issue = (await archive.finalizeDue()).single;

    expect(issue.week, firstWeek);
    expect(issue.isPublished, isTrue);
    expect(issue.issueNumber, 1);
    expect(issue.artistId, 'artist-3');
    expect(issue.artistName, 'Okoye');
    expect(issue.artworkPath, 'Z:/okoye.png');
    expect(issue.streams, 6);
    expect(issue.isOutrightLeader, isTrue);
    expect(issue.topSongTitle, 'Glass Hour');
    expect(issue.topSongStreams, 5);
    expect(issue.chart?.rank, 4);
    expect(issue.chart?.songTitle, 'Overpass');
    expect(issue.finalizedAtUtc, now.toUtc());
    final line = CoverHeadlineLibrary.artist.firstWhere(
      (l) => l.id == issue.headlineId,
    );
    expect(
      line.text,
      isNot(matches(RegExp(r'month|\bnow\b|so far', caseSensitive: false))),
    );
    expect(issue.headline, isNot(contains('{')));

    // Read back exactly as decided.
    expect((await archive.read()).issues.single, issue);
  });

  test('weeks without enough listening are stored as unpublished, with '
      'their reason, and take no issue number', () async {
    final archive = service(
      plays: [
        // First week: no plays. Second: below the threshold. Third: enough.
        ...plays('song-a', 2, DateTime(2026, 12, 15, 9), artistId: 'artist-a'),
        ...plays('song-a', 3, DateTime(2026, 12, 22, 9), artistId: 'artist-a'),
      ],
      artists: [artist('artist-a', name: 'Ines Vale')],
      tracks: [track('song-a', artistId: 'artist-a')],
    );
    await archive.finalizeDue();
    now = DateTime(2026, 12, 29, 9);
    final decided = await archive.finalizeDue();
    expect(decided.map((i) => i.unpublishedReason), [
      CoverArchiveUnpublishedReason.noListening,
      CoverArchiveUnpublishedReason.belowThreshold,
      null,
    ]);
    expect(decided.map((i) => i.issueNumber), [null, null, 1]);
  });

  test('a removed artist is named from listening history; with no reliable '
      'name the week is unpublished', () async {
    final archive = service(
      plays: [
        ...plays('song-a', 4, DateTime(2026, 12, 8, 9), artistId: 'gone'),
        ...plays('song-b', 4, DateTime(2026, 12, 15, 9), artistId: 'nameless'),
      ],
      sessions: [
        session(
          's1',
          'song-a',
          startedLocal: DateTime(2026, 12, 8, 9),
          artistId: 'gone',
          artistName: 'Lune Harbour',
        ),
      ],
    );
    await archive.finalizeDue();
    now = DateTime(2026, 12, 22, 9);
    final decided = await archive.finalizeDue();
    expect(decided.first.artistName, 'Lune Harbour');
    expect(decided.first.topSongTitle, isNull, reason: 'not in the library');
    expect(
      decided.last.unpublishedReason,
      CoverArchiveUnpublishedReason.noReliableName,
    );
  });

  test('never decides a week twice: reruns, concurrent runs and later runs '
      'keep every issue as it was', () async {
    final archive = service(
      plays: plays('song-a', 4, DateTime(2026, 12, 8, 9), artistId: 'artist-a'),
      artists: [artist('artist-a', name: 'Teo Marlowe')],
      tracks: [track('song-a', artistId: 'artist-a')],
    );
    await archive.finalizeDue();
    now = DateTime(2026, 12, 15, 9);
    final (a, b) = (archive.finalizeDue(), archive.finalizeDue());
    final first = await a;
    expect(await b, same(first), reason: 'a call while one runs joins it');
    expect(first, hasLength(1));
    expect(await archive.finalizeDue(), isEmpty);
    now = DateTime(2026, 12, 15, 23);
    expect(await archive.finalizeDue(), isEmpty);
    final stored = (await archive.read()).issues;
    expect(stored.single, first.single);
  });

  test('after a long absence, at most 26 weeks per run, oldest first; the '
      'rest follow', () async {
    final archive = service();
    await archive.finalizeDue();
    now = DateTime(2027, 12, 1, 9);
    final run1 = await archive.finalizeDue();
    expect(run1, hasLength(CoverArchiveService.maxWeeksPerRun));
    expect(run1.first.week, firstWeek);
    final run2 = await archive.finalizeDue();
    expect(run2.first.week, run1.last.week.next);
  });

  test('a failure decides nothing and never throws', () async {
    final broken = CoverArchiveService(
      store: store,
      library: FakeLibrary(),
      qualifiedPlays: _ThrowingPlays(writes),
      playbackSessions: FakeSessions(writes),
      listeningSegments: FakeSegments(writes),
      now: () => now,
    );
    await broken.finalizeDue();
    now = DateTime(2026, 12, 15, 9);
    expect(await broken.finalizeDue(), isEmpty);
    expect((await store.readState())!.decidedThrough, isNull);
  });
}

class _ThrowingPlays extends FakeQualifiedPlays {
  _ThrowingPlays(super.writes);

  @override
  Future<List<Never>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => throw StateError('disk');
}

// EXPR-1.5-ACCEPTANCE item 8: Home's "This Week's Top 10" reads the weekly
// Songs charts (streams qualified in the chart week, resetting each week):
// the week in progress, or last week's final chart while the week has too
// few songs. It replaced B7's lifetime Sonus 100 week close (B7-11, B7H-5;
// this file was lifetime_bulletin_source_test.dart, which pinned that).
// Covers still cite the finalized weekly charts, unchanged.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/this_week_chart_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_repository.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_week.dart';
import 'package:sonus_next/features/charts/domain/models/sonus100_week.dart';
import 'package:sonus_next/features/homecoming/application/models/hot100_bulletin.dart';
import 'package:sonus_next/features/homecoming/application/services/hot100_bulletin_adapter.dart';
import 'package:sonus_next/features/homecoming/application/sources/current_chart_week.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';

import '../../../charts/support/qualified_play_fixtures.dart';
import '../../../library/support/fixture_library.dart';
import '../../support/homecoming_chart_fixtures.dart';
import '../../support/homecoming_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';

final DateTime _lastWeekStart = DateTime.utc(2026, 11, 22);
final DateTime _thisWeekStart = DateTime.utc(2026, 11, 29);

CurrentChartWeek _current({int? songs, bool previousWeekHadListening = true}) =>
    CurrentChartWeek(
      week: ChartWeek(
        startUtc: _thisWeekStart,
        endUtc: _thisWeekStart.add(const Duration(days: 7)),
      ),
      snapshot: songs == null
          ? null
          : chartWeek(_thisWeekStart, ranks: songs, live: true, offset: 20),
      previousWeekHadListening: previousWeekHadListening,
    );

/// The lifetime Sonus 100 at a week's close (B7), which the section must
/// never show.
ChartSnapshot _lifetimeWeek(DateTime start) => Sonus100Week(
  chartType: ChartType.songs,
  weekStartUtc: start,
  weekEndUtc: start.add(const Duration(days: 7)),
  source: Sonus100WeekSource.recorded,
  recordedAtUtc: start.add(const Duration(days: 7, hours: 1)),
  entries: [
    for (var rank = 1; rank <= 7; rank++)
      Sonus100WeekEntry(
        rank: rank,
        entity: ChartEntitySnapshot(
          entityId: 'lifetime-$rank',
          title: 'Lifetime $rank',
          artistName: 'Artist $rank',
        ),
        lifetimeStreams: 500 - rank,
        previousRank: rank,
        movement: ChartMovement.same,
        peakRank: rank,
        weeksOnChart: 12,
      ),
  ],
).toChartSnapshot();

/// Every song has artwork; each lookup is recorded.
class _ArtworkLibrary extends FakeLibrary {
  final List<String> lookups = [];

  @override
  Future<LibraryTrack?> getTrackById(String songId) async {
    lookups.add(songId);
    return homeTrack(songId, 'Title $songId', artworkPath: '/art/$songId.png');
  }
}

void main() {
  group('which week is shown', () {
    final lastWeek = chartWeek(_lastWeekStart);

    test('the week in progress once it fills the Top 5, labelled this week '
        'so far', () {
      final bulletin = Hot100BulletinAdapter.weeklyTopTen([
        lastWeek,
      ], current: _current(songs: 5))!;
      expect(bulletin.basis, WeeklyTopTenBasis.thisWeekSoFar);
      expect(bulletin.isFinal, isFalse);
      expect(bulletin.finalizedAt, isNull);
      expect(bulletin.weekStartUtc, _thisWeekStart);
      expect(bulletin.rows.first.songId, 'song-21');
      expect(bulletin.showsMovement, isTrue);
    });

    test('one to four songs this week: exactly those songs, this week '
        '(EXPR-1.5-ACCEPTANCE-CLOSURE item 7, no five-song minimum)', () {
      for (final songs in [1, 2, 3, 4]) {
        final bulletin = Hot100BulletinAdapter.weeklyTopTen([
          lastWeek,
        ], current: _current(songs: songs))!;
        expect(
          bulletin.basis,
          WeeklyTopTenBasis.thisWeekSoFar,
          reason: '$songs',
        );
        expect(bulletin.weekStartUtc, _thisWeekStart);
        expect(bulletin.rows, hasLength(songs), reason: '$songs');
        // Never last week's ranking under this week's label.
        expect(bulletin.finalizedAt, isNull, reason: '$songs');
      }
    });

    test("no song this week yet: last week's final chart, labelled last "
        'week', () {
      for (final songs in [null, 0]) {
        final bulletin = Hot100BulletinAdapter.weeklyTopTen([
          lastWeek,
        ], current: _current(songs: songs))!;
        expect(bulletin.basis, WeeklyTopTenBasis.lastWeek, reason: '$songs');
        expect(bulletin.weekStartUtc, _lastWeekStart);
        expect(bulletin.finalizedAt, lastWeek.finalizedAt);
        expect(bulletin.rows, hasLength(10));
        expect(bulletin.rows.first.qualifiedStreams, 57);
        expect(bulletin.showsMovement, isTrue);
      }
    });

    test('no final chart for last week: the songs this week has, or '
        'nothing', () {
      final older = chartWeek(_lastWeekStart.subtract(const Duration(days: 7)));
      final partial = Hot100BulletinAdapter.weeklyTopTen([
        older,
      ], current: _current(songs: 3))!;
      expect(partial.basis, WeeklyTopTenBasis.thisWeekSoFar);
      expect(partial.rows, hasLength(3));
      // An older week is never passed off as last week.
      expect(
        Hot100BulletinAdapter.weeklyTopTen([older], current: _current()),
        isNull,
      );
      expect(
        Hot100BulletinAdapter.weeklyTopTen([], current: _current(songs: 0)),
        isNull,
      );
    });

    test('movement in the week in progress is shown only when the '
        'previous week is defined', () {
      // Last week finalized: compared with it.
      expect(
        Hot100BulletinAdapter.weeklyTopTen([
          lastWeek,
        ], current: _current(songs: 6))!.showsMovement,
        isTrue,
      );
      // Last week had listening but is not finalized yet: not defined.
      expect(
        Hot100BulletinAdapter.weeklyTopTen(
          const [],
          current: _current(songs: 6),
        )!.showsMovement,
        isFalse,
      );
      // Last week had no listening: no chart to compare with, so every
      // song is new or back, truthfully.
      expect(
        Hot100BulletinAdapter.weeklyTopTen(
          const [],
          current: _current(songs: 6, previousWeekHadListening: false),
        )!.showsMovement,
        isTrue,
      );
    });

    test('the lifetime Sonus 100 is never shown, whatever is passed', () {
      final lifetime = _lifetimeWeek(_lastWeekStart);
      expect(Hot100BulletinAdapter.latest([lifetime]), isNull);
      expect(
        Hot100BulletinAdapter.weeklyTopTen([
          lifetime,
        ], current: _current(songs: 2))!.basis,
        WeeklyTopTenBasis.thisWeekSoFar,
      );
      expect(
        Hot100BulletinAdapter.latest([lifetime, lastWeek])!.snapshotId,
        lastWeek.id,
      );
    });

    test('without a current-week source: the latest final week, by its '
        'dates', () {
      final bulletin = Hot100BulletinAdapter.weeklyTopTen([lastWeek])!;
      expect(bulletin.basis, WeeklyTopTenBasis.finalWeek);
      expect(bulletin.isFinal, isTrue);
    });
  });

  group('the reader', () {
    late ReadOnlyChartStore store;

    setUp(() {
      store = ReadOnlyChartStore([
        chartWeek(_lastWeekStart),
        chartWeek(_lastWeekStart, type: ChartType.albums),
      ]);
    });

    test('reads the week in progress beside the finalized weeks; covers '
        'keep only the finalized weeks', () async {
      final weeks = await RepositoryFinalizedChartWeeksReader(
        store,
        currentWeek: () async => _current(songs: 7),
      ).read();
      expect(weeks.hot100.single.weekStartUtc, _lastWeekStart);
      expect(weeks.forCovers.hot100, weeks.hot100);
      expect(weeks.currentWeek!.snapshot!.isLive, isTrue);
      final bulletin = Hot100BulletinAdapter.weeklyTopTen(
        weeks.hot100,
        current: weeks.currentWeek,
      )!;
      expect(bulletin.basis, WeeklyTopTenBasis.thisWeekSoFar);
      expect(bulletin.rows, hasLength(7));
    });

    test('a failed read of the week in progress falls back to last '
        'week', () async {
      final weeks = await RepositoryFinalizedChartWeeksReader(
        store,
        currentWeek: () async => throw StateError('database unavailable'),
      ).read();
      expect(weeks.currentWeek, isNull);
      expect(weeks.hot100, hasLength(1));
      expect(
        Hot100BulletinAdapter.weeklyTopTen(
          weeks.hot100,
          current: weeks.currentWeek,
        )!.weekStartUtc,
        _lastWeekStart,
      );
    });

    test('artwork is looked up for the songs of the week shown', () async {
      final library = _ArtworkLibrary();
      final weeks = await RepositoryFinalizedChartWeeksReader(
        store,
        library: library,
        currentWeek: () async => _current(songs: 6),
      ).read();
      expect(library.lookups.toSet(), {
        for (var i = 21; i <= 26; i++) 'song-$i',
      });
      expect(weeks.bulletinArtwork['song-21'], '/art/song-21.png');
    });

    test('reads only: the chart store is only read', () async {
      await RepositoryFinalizedChartWeeksReader(
        store,
        currentWeek: () async => _current(songs: 7),
      ).read();
      // ReadOnlyChartStore fails any write.
      expect(store.reads.map((read) => read.$1).toSet(), {
        ChartType.songs,
        ChartType.albums,
      });
    });
  });

  group('the week in progress, from qualified plays (SQLite)', () {
    late AppDatabase database;
    late CurrentChartWeekReader Function(DateTime now) reader;
    var number = 0;

    setUp(() async {
      database = fixtureDatabase();
      final db = await database.database;
      final qualifiedPlays = SqliteQualifiedPlayRepository(
        QualifiedPlayDao(db),
      );
      reader = (now) => CurrentChartWeekReader(
        thisWeek: ThisWeekChartService.fromStores(
          qualifiedPlays: qualifiedPlays,
          library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
          charts: SqliteChartRepository(database),
          playbackSessions: SqlitePlaybackSessionRepository(
            PlaybackSessionDao(db),
          ),
        ),
        qualifiedPlays: qualifiedPlays,
        nowLocal: () => now,
      );
    });

    tearDown(() => database.close());

    Future<void> plays(String song, int count, DateTime firstLocal) async {
      final db = await database.database;
      for (var i = 0; i < count; i++) {
        await insertQualifiedPlay(
          db,
          songId: song,
          at: firstLocal.add(Duration(minutes: i * 10)),
          number: ++number,
          songTitle: 'Title $song',
          artistName: 'Artist $song',
        );
      }
    }

    Future<int> rows(String table) async =>
        (await (await database.database).query(table)).length;

    test("ranks by the week's streams and resets the next week; nothing "
        'is stored and no Moment is made', () async {
      // Sunday 29 November 2026 to Saturday 5 December, local.
      final sunday = DateTime(2026, 11, 29, 9);
      // The lifetime leader: many plays the week before, one this week.
      await plays('veteran', 30, DateTime(2026, 11, 23, 9));
      await plays('veteran', 1, sunday);
      await plays('riser', 4, sunday.add(const Duration(days: 1)));
      await plays('steady', 3, sunday.add(const Duration(days: 2)));
      await plays('tie-early', 2, sunday.add(const Duration(days: 3)));
      await plays('tie-late', 2, sunday.add(const Duration(days: 3, hours: 5)));

      final thisWeek = await reader(DateTime(2026, 12, 4, 20)).read();
      expect(thisWeek.week.startUtc, DateTime(2026, 11, 29).toUtc());
      expect(thisWeek.week.endUtc, DateTime(2026, 12, 6).toUtc());
      expect(thisWeek.previousWeekHadListening, isTrue);
      final bulletin = Hot100BulletinAdapter.weeklyTopTen(
        const [],
        current: thisWeek,
      )!;
      expect(bulletin.basis, WeeklyTopTenBasis.thisWeekSoFar);
      // Week streams, then the most recent play: never lifetime totals.
      expect(
        [for (final row in bulletin.rows) row.songId],
        ['riser', 'steady', 'tie-late', 'tie-early', 'veteran'],
      );
      expect(
        [for (final row in bulletin.rows) row.qualifiedStreams],
        [4, 3, 2, 2, 1],
      );
      // Last week had listening but is not finalized: no movement claimed.
      expect(bulletin.showsMovement, isFalse);

      // The next week starts at zero: Sunday 6 December, nothing yet.
      final nextWeek = await reader(DateTime(2026, 12, 6, 0, 30)).read();
      expect(nextWeek.week.startUtc, DateTime(2026, 12, 6).toUtc());
      expect(nextWeek.snapshot!.entries, isEmpty);
      expect(nextWeek.previousWeekHadListening, isTrue);
      expect(
        Hot100BulletinAdapter.weeklyTopTen(const [], current: nextWeek),
        isNull,
      );
      // One play on Sunday: that song alone, with its one stream.
      await plays('fresh', 1, DateTime(2026, 12, 6, 0, 10));
      final sundayMorning = await reader(DateTime(2026, 12, 6, 0, 30)).read();
      expect(
        [
          for (final entry in sundayMorning.snapshot!.entries)
            (entry.entity.entityId, entry.qualifiedStreamCount),
        ],
        [('fresh', 1)],
      );

      expect(await rows(DatabaseTables.chartSnapshots), 0);
      expect(await rows(DatabaseTables.chartEntries), 0);
      expect(await rows(DatabaseTables.chartMomentEvents), 0);
    });

    test('a week after one without listening compares truthfully', () async {
      await plays('only', 2, DateTime(2026, 11, 30, 9));
      final thisWeek = await reader(DateTime(2026, 12, 1, 9)).read();
      expect(thisWeek.previousWeekHadListening, isFalse);
      expect(
        Hot100BulletinAdapter.weeklyTopTen(
          const [],
          current: thisWeek,
        )!.showsMovement,
        isTrue,
      );
    });
  });
}

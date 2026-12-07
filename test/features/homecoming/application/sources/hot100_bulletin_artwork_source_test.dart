// App Update 1.4 Homecoming, refinement 3: the Hot 100 Bulletin's song
// artwork. It is looked up read-only from the library, only for the songs
// the Bulletin shows, and a missing song, a missing picture, a failed or a
// slow lookup only leaves the placeholder: the chart facts never change and
// the Bulletin always loads.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/homecoming/application/services/hot100_bulletin_adapter.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';

import '../../support/homecoming_chart_fixtures.dart';
import '../../support/homecoming_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';

/// Records every lookup; [failing] ids throw and [held] ids never answer.
class _LookupLibrary extends FakeLibrary {
  _LookupLibrary({super.tracks, this.failing = const {}, this.held = const {}});

  final Set<String> failing;
  final Set<String> held;
  final List<String> lookups = [];

  @override
  Future<LibraryTrack?> getTrackById(String songId) {
    lookups.add(songId);
    if (failing.contains(songId)) {
      return Future.error(StateError('library unavailable'));
    }
    if (held.contains(songId)) return Completer<LibraryTrack?>().future;
    return super.getTrackById(songId);
  }
}

LibraryTrack _track(String songId, {String? art}) =>
    homeTrack(songId, 'Title $songId', artworkPath: art);

void main() {
  group('Hot 100 Bulletin adapter: artwork', () {
    final history = [
      chartWeek(DateTime.utc(2026, 11, 15)),
      chartWeek(DateTime.utc(2026, 11, 22)),
      chartWeek(DateTime.utc(2026, 11, 29), live: true),
    ];

    test('each row carries its song artwork; the facts are unchanged', () {
      final plain = Hot100BulletinAdapter.latest(history)!;
      final drawn = Hot100BulletinAdapter.latest(
        history,
        artwork: const {'song-1': '/art/one.png', 'song-3': '/art/three.png'},
      )!;
      expect(drawn.snapshotId, plain.snapshotId);
      expect(drawn.rows, hasLength(plain.rows.length));
      for (final (i, row) in drawn.rows.indexed) {
        final before = plain.rows[i];
        expect(row.rank, before.rank);
        expect(row.songId, before.songId);
        expect(row.title, before.title);
        expect(row.artistName, before.artistName);
        expect(row.qualifiedStreams, before.qualifiedStreams);
        expect(row.movement, before.movement);
        expect(row.previousRank, before.previousRank);
        expect(row.peakRank, before.peakRank);
        expect(row.weeksOnChart, before.weeksOnChart);
        expect(before.artworkPath, isNull);
      }
      expect(
        [for (final row in drawn.rows) row.artworkPath],
        [
          '/art/one.png',
          null,
          '/art/three.png',
          for (var i = 4; i <= 10; i++) null,
        ],
      );
    });

    test('the songs shown: the latest final week\'s Top 10, in rank order', () {
      expect(Hot100BulletinAdapter.shownSongIds(history), [
        for (var i = 1; i <= 10; i++) 'song-$i',
      ]);
      expect(Hot100BulletinAdapter.shownSongIds(history), [
        for (final row in Hot100BulletinAdapter.latest(history)!.rows)
          row.songId,
      ]);
      expect(
        Hot100BulletinAdapter.shownSongIds([
          chartWeek(DateTime.utc(2026, 11, 29), live: true),
          chartWeek(DateTime.utc(2026, 11, 22), type: ChartType.albums),
        ]),
        isEmpty,
      );
      expect(Hot100BulletinAdapter.shownSongIds(const []), isEmpty);
    });
  });

  group('finalized chart weeks reader: Bulletin artwork', () {
    ReadOnlyChartStore store() => ReadOnlyChartStore([
      chartWeek(DateTime.utc(2026, 11, 15), offset: 20),
      chartWeek(DateTime.utc(2026, 11, 22)),
      chartWeek(DateTime.utc(2026, 11, 22), type: ChartType.albums),
    ]);

    test('the shown songs\' artwork, looked up once each, read-only', () async {
      final library = _LookupLibrary(
        tracks: [
          _track('song-1', art: '/art/one.png'),
          _track('song-2', art: '  /art/two.png  '),
          // A song without artwork, and one with a blank path.
          _track('song-3'),
          _track('song-4', art: '   '),
          // song-5 is no longer in the library.
          _track('song-6', art: '/art/six.png'),
          // Charted, but outside the Top 10: never looked up.
          _track('song-11', art: '/art/eleven.png'),
        ],
      );
      final charts = store();
      final weeks = await RepositoryFinalizedChartWeeksReader(
        charts,
        library: library,
      ).read();
      expect(weeks.bulletinArtwork, {
        'song-1': '/art/one.png',
        'song-2': '/art/two.png',
        'song-6': '/art/six.png',
      });
      expect(library.lookups, [for (var i = 1; i <= 10; i++) 'song-$i']);
      // The chart reads are unchanged (and the store fails any write).
      expect(charts.reads, [(ChartType.songs, 12), (ChartType.albums, 12)]);
      expect(weeks.hot100, hasLength(2));
      expect(weeks.albums, hasLength(1));
      expect(
        () => weeks.bulletinArtwork['song-9'] = '/x.png',
        throwsUnsupportedError,
      );

      final bulletin = Hot100BulletinAdapter.latest(
        weeks.hot100,
        artwork: weeks.bulletinArtwork,
      )!;
      expect(bulletin.rows[0].artworkPath, '/art/one.png');
      expect(bulletin.rows[2].artworkPath, isNull);
      expect(bulletin.rows[4].artworkPath, isNull);
    });

    test('a failed lookup leaves only its own song without artwork', () async {
      final library = _LookupLibrary(
        tracks: [
          _track('song-1', art: '/art/one.png'),
          _track('song-2', art: '/art/two.png'),
        ],
        failing: {'song-2'},
      );
      final weeks = await RepositoryFinalizedChartWeeksReader(
        store(),
        library: library,
      ).read();
      expect(weeks.bulletinArtwork, {'song-1': '/art/one.png'});
      expect(weeks.hot100, hasLength(2));
    });

    test('every lookup failing: no artwork, the weeks still read', () async {
      final library = _LookupLibrary(
        tracks: [_track('song-1', art: '/art/one.png')],
        failing: {for (var i = 1; i <= 10; i++) 'song-$i'},
      );
      final weeks = await RepositoryFinalizedChartWeeksReader(
        store(),
        library: library,
      ).read();
      expect(weeks.bulletinArtwork, isEmpty);
      expect(weeks.hot100, hasLength(2));
      expect(Hot100BulletinAdapter.latest(weeks.hot100), isNotNull);
    });

    testWidgets('a lookup that never answers is given up after the limit', (
      tester,
    ) async {
      final library = _LookupLibrary(
        tracks: [_track('song-1', art: '/art/one.png')],
        held: {'song-4'},
      );
      FinalizedChartWeeks? weeks;
      unawaited(
        RepositoryFinalizedChartWeeksReader(
          store(),
          library: library,
        ).read().then((value) => weeks = value),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(weeks, isNull);
      await tester.pump(
        RepositoryFinalizedChartWeeksReader.bulletinArtworkTimeout,
      );
      expect(weeks, isNotNull);
      expect(weeks!.bulletinArtwork, isEmpty);
      expect(weeks!.hot100, hasLength(2));
    });

    test(
      'without a library, or without a final week, nothing is looked up',
      () async {
        final weeks = await RepositoryFinalizedChartWeeksReader(store()).read();
        expect(weeks.bulletinArtwork, isEmpty);

        final library = _LookupLibrary();
        final none = await RepositoryFinalizedChartWeeksReader(
          ReadOnlyChartStore([
            chartWeek(DateTime.utc(2026, 11, 29), live: true),
          ]),
          library: library,
        ).read();
        expect(none.bulletinArtwork, isEmpty);
        expect(library.lookups, isEmpty);
      },
    );

    test('a failed chart read still fails as before', () async {
      final charts = store()..failWith = StateError('chart store');
      await expectLater(
        RepositoryFinalizedChartWeeksReader(
          charts,
          library: _LookupLibrary(),
        ).read(),
        throwsStateError,
      );
    });
  });
}

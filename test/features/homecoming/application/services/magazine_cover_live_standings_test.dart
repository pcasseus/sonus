// App Update 1.4 final release: covers cite the current charts (the career
// standings the Charts page opens on), read with every cover load: the Song
// on the Hot 100, the release on Albums & EPs, and for the Artist (Sonus
// has no artist chart) their highest-placed song on the Hot 100. Off the
// chart, or with no standings, nothing is cited; a failed read changes
// nothing else.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/services/magazine_cover_service.dart';
import 'package:sonus_next/features/homecoming/application/sources/live_chart_standings.dart';

import '../../support/homecoming_fakes.dart';

final DateTime _now = DateTime(2026, 12, 10, 12);

ChartEntry _entry(String id, int rank, {String? artistId}) => ChartEntry(
  entity: ChartEntitySnapshot(
    entityId: id,
    title: 'Chart $id',
    artistName: 'Chart artist',
    artistId: artistId,
  ),
  rank: rank,
  qualifiedStreamCount: 10,
  lastQualifiedAt: DateTime.utc(2026, 12, 1),
  peakRank: rank,
  peakAchievedAt: DateTime.utc(2026, 12, 1),
  weeksOnChart: 1,
  movement: ChartMovement.newEntry,
);

class _Reader implements LiveChartStandingsReader {
  _Reader(this.standings, {this.fail = false});
  final LiveChartStandings standings;
  final bool fail;
  int reads = 0;

  @override
  Future<LiveChartStandings> read({required DateTime referenceLocal}) async {
    reads++;
    if (fail) throw StateError('unavailable');
    return standings;
  }
}

Future<MagazineIssueSnapshot> _load(LiveChartStandingsReader? reader) {
  final writes = WriteLog();
  final ids = ['a', 'b'];
  final service = MagazineCoverService(
    library: FakeLibrary(
      tracks: [for (final id in ids) track(id)],
      albums: [for (final id in ids) album('album-$id')],
      artists: [for (final id in ids) artist('artist-$id')],
    ),
    qualifiedPlays: FakeQualifiedPlays(writes, [
      ...plays('a', 5, DateTime(2026, 12, 2, 10)),
      ...plays('b', 1, DateTime(2026, 12, 3, 10)),
    ]),
    playbackSessions: FakeSessions(writes),
    listeningSegments: FakeSegments(writes),
    releaseEligibility: FakeReleaseEligibility(const {}),
    standings: reader,
  );
  return service.load(referenceLocal: _now);
}

RankedMagazineCover _cover(
  MagazineIssueSnapshot issue,
  MagazineCoverTemplate template,
) => issue.covers.cast<RankedMagazineCover>().firstWhere(
  (c) => c.template == template,
);

MagazineCoverFact? _fact(RankedMagazineCover cover, MagazineFactKind kind) =>
    cover.facts.where((f) => f.kind == kind).firstOrNull;

void main() {
  test('Song, Album and Artist cite their current positions', () async {
    final reader = _Reader(
      LiveChartStandings(
        hot100: [
          _entry('z', 1, artistId: 'artist-z'),
          _entry('a', 3, artistId: 'artist-a'),
        ],
        albums: [_entry('album-a', 2)],
        readAt: _now.toUtc(),
      ),
    );
    final issue = await _load(reader);
    expect(reader.reads, 1);

    final song = _fact(
      _cover(issue, MagazineCoverTemplate.song),
      MagazineFactKind.hot100Standing,
    )!;
    expect(song.count, 3);
    expect(song.source, MagazineFactSource.currentHot100);

    final album = _fact(
      _cover(issue, MagazineCoverTemplate.album),
      MagazineFactKind.albumsStanding,
    )!;
    expect(album.count, 2);
    expect(album.source, MagazineFactSource.currentAlbumsChart);

    final artist = _fact(
      _cover(issue, MagazineCoverTemplate.artist),
      MagazineFactKind.artistHot100Standing,
    )!;
    expect(artist.count, 3);
    expect(artist.subject!.entityId, 'a', reason: 'the charted song');
    expect(artist.subject!.title, 'Chart a');
  });

  test('off the chart (or beyond #100): no position is cited', () async {
    final issue = await _load(
      _Reader(
        LiveChartStandings(
          hot100: [_entry('a', 140, artistId: 'artist-a')],
          albums: const [],
          readAt: _now.toUtc(),
        ),
      ),
    );
    for (final cover in issue.covers.cast<RankedMagazineCover>()) {
      for (final kind in [
        MagazineFactKind.hot100Standing,
        MagazineFactKind.albumsStanding,
        MagazineFactKind.artistHot100Standing,
      ]) {
        expect(_fact(cover, kind), isNull, reason: '${cover.template} $kind');
      }
    }
  });

  test('a failed read cites nothing and the covers still load', () async {
    final issue = await _load(_Reader(LiveChartStandings.none, fail: true));
    expect(issue.covers, hasLength(3));
    expect(
      _fact(
        _cover(issue, MagazineCoverTemplate.song),
        MagazineFactKind.hot100Standing,
      ),
      isNull,
    );
  });

  test('without a reader nothing is cited', () async {
    final issue = await _load(null);
    expect(
      _fact(
        _cover(issue, MagazineCoverTemplate.song),
        MagazineFactKind.hot100Standing,
      ),
      isNull,
    );
  });

  test('LiveChartStandings: top 100 only; the artist\'s best-placed song', () {
    final standings = LiveChartStandings(
      hot100: [
        _entry('s2', 9, artistId: 'x'),
        _entry('s1', 4, artistId: 'x'),
        _entry('s3', 101, artistId: 'y'),
      ],
      albums: [_entry('r', 150)],
      readAt: _now.toUtc(),
    );
    expect(standings.hot100Rank('s1'), 4);
    expect(standings.hot100Rank('s3'), isNull);
    expect(standings.albumsRank('r'), isNull);
    expect(standings.bestHot100SongBy('x')!.entity.entityId, 's1');
    expect(standings.bestHot100SongBy('y'), isNull);
  });
}

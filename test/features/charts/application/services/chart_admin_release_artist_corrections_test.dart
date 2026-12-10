// Chart Administration (owner-authorised 2026-12-10), step 5 of the path:
// a confirmed count correction updates the album (release) and artist
// figures, not only the song's. Synthetic data only.
//
// The rule: a correction of -N at T takes the song's N most recent counted
// plays at or before T; each taken play's release and artist lose one
// stream at T. A session removal never removes listening time.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/application/models/analytics_period.dart';
import 'package:sonus_next/features/analytics/application/models/analytics_time_window.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period_data.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_summary_service.dart';
import 'package:sonus_next/features/analytics/application/services/pulse/pulse_insights_service.dart';
import 'package:sonus_next/features/analytics/application/services/pulse/pulse_listening_records.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_corrections.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/domain/corrections/release_count_corrections.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';

QualifiedPlay _play(
  String id,
  String song,
  String album,
  DateTime local, {
  String artist = 'artist-1',
}) => QualifiedPlay(
  id: id,
  playbackSessionId: 'session-$id',
  songId: song,
  artistId: artist,
  albumId: album,
  albumEditionId: 'edition-$album',
  qualifiedAt: local.toUtc(),
  listenedDuration: const Duration(minutes: 3),
  trackDuration: const Duration(minutes: 3),
  createdAt: local.toUtc(),
);

class _Plays implements QualifiedPlayRepository, AllQualifiedPlays {
  _Plays(this.counted, [List<QualifiedPlay>? all]) : all = all ?? counted;

  final List<QualifiedPlay> counted;
  final List<QualifiedPlay> all;

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => counted;

  @override
  Future<List<QualifiedPlay>> getAllQualified({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => all;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Corrections implements ChartCorrectionReader {
  _Corrections(this.corrections);

  final List<ChartCountCorrection> corrections;

  @override
  Future<List<ChartCountCorrection>> countCorrections() async => corrections;
}

class _Library implements LibraryQueryRepository {
  @override
  Future<List<LibraryAlbum>> getAlbums() async => [
    for (final id in ['album-a', 'album-b'])
      LibraryAlbum(
        albumId: id,
        title: id,
        artistId: 'artist-1',
        artistName: 'Artist',
        trackCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
  ];

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _PulseRecords implements PulseListeningRecords {
  _PulseRecords(this.plays);

  final List<QualifiedPlay> plays;

  @override
  Future<List<PulsePlayRecord>> qualifiedPlays(
    AnalyticsTimeWindow window,
  ) async => [
    for (final p in plays)
      PulsePlayRecord(
        at: p.qualifiedAt,
        songId: p.songId,
        artistId: p.artistId,
        albumId: p.albumId,
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  // Album A: song-a five times on Nov 3. Album B: song-b three times.
  final plays = [
    for (var i = 0; i < 5; i++)
      _play('a$i', 'song-a', 'album-a', DateTime(2026, 11, 3, 9, i)),
    for (var i = 0; i < 3; i++)
      _play(
        'b$i',
        'song-b',
        'album-b',
        DateTime(2026, 11, 3, 10, i),
        artist: 'artist-2',
      ),
  ];
  final minusFour = ChartCountCorrection(
    id: 'adjust-1',
    songId: 'song-a',
    atUtc: DateTime(2026, 11, 4, 9).toUtc(),
    countDelta: -4,
  );

  test('a correction is attributed to the song\'s latest plays before it, '
      'by release and by artist', () {
    final later = _play('a9', 'song-a', 'album-x', DateTime(2026, 11, 5, 9));
    final releases = releaseCountCorrections([minusFour], [...plays, later]);
    // The play after the correction is never taken.
    expect(
      [for (final c in releases) (c.songId, c.countDelta)],
      [('album-a', -4)],
    );
    final artists = entityCountCorrections(
      [minusFour],
      plays,
      (p) => p.artistId,
    );
    expect(
      [for (final c in artists) (c.songId, c.countDelta)],
      [('artist-1', -4)],
    );
    // Singles are left out of the release chart.
    expect(
      releaseCountCorrections([minusFour], plays, excluded: {'album-a'}),
      isEmpty,
    );
  });

  test('the all-time release chart uses the corrected totals', () async {
    AllTimeChartService service(List<ChartCountCorrection> applied) =>
        AllTimeChartService(
          qualifiedPlays: _Plays(plays),
          library: _Library(),
          corrections: _Corrections(applied),
        );
    final now = DateTime(2026, 11, 6, 12);
    final before = await service(
      const [],
    ).load(chartType: ChartType.albums, referenceLocal: now);
    expect(before.entries.map((e) => e.entity.entityId), [
      'album-a',
      'album-b',
    ]);

    final after = await service([
      minusFour,
    ]).load(chartType: ChartType.albums, referenceLocal: now);
    expect(after.entries.map((e) => e.entity.entityId), ['album-b', 'album-a']);
    final albumAEntry = after.entries.singleWhere(
      (e) => e.entity.entityId == 'album-a',
    );
    expect(albumAEntry.qualifiedStreamCount, 1);
    expect(albumAEntry.peakRank, 1, reason: 'its peak before stays');
    final inputs = await service([minusFour]).inputs(ChartType.albums);
    final albumA = inputs.events
        .where((e) => e.entityId == 'album-a')
        .fold<int>(0, (sum, e) => sum + (e.isCorrection ? e.countDelta : 1));
    expect(albumA, 1);
  });

  test('Pulse lifetime totals are the corrected ones (song, release, '
      'artist), never below zero', () async {
    PulseInsightsService pulse(Map<String, int> adjustments) =>
        PulseInsightsService(
          records: _PulseRecords(plays),
          lifetimeAdjustments: () async => adjustments,
        );
    expect(
      await pulse(const {}).lifetimeStreams(PulseEntityKind.track, 'song-a'),
      5,
    );
    final corrected = pulse({'song-a': -4});
    expect(await corrected.lifetimeStreams(PulseEntityKind.track, 'song-a'), 1);
    expect(
      await corrected.lifetimeStreams(PulseEntityKind.release, 'album-a'),
      1,
    );
    expect(
      await corrected.lifetimeStreams(PulseEntityKind.artist, 'artist-1'),
      1,
    );
    expect(
      await corrected.lifetimeStreams(PulseEntityKind.release, 'album-b'),
      3,
    );
    expect(
      await pulse({
        'song-a': -9,
      }).lifetimeStreams(PulseEntityKind.track, 'song-a'),
      0,
    );
  });

  test('a session removal lowers streams but keeps listening time in the '
      'Insights summary', () async {
    // Two of song-a's plays removed by a session removal: not counted.
    final counted = [
      for (final p in plays)
        if (p.id != 'a0' && p.id != 'a1') p,
    ];
    final summary =
        await AnalyticsSummaryService(
          qualifiedPlays: _Plays(counted, plays),
        ).load(
          period: AnalyticsPeriod.lifetime,
          referenceLocal: DateTime(2026, 11, 6, 12),
        );
    expect(summary.qualifiedStreamCount, 6);
    expect(summary.qualifiedListeningDuration, const Duration(minutes: 24));
  });
}

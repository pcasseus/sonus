// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): the Chart Journey
// applies Chart Administration's adjustments and resets exactly as the
// Sonus 100 does (Phase 0 finding: it ignored them). Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/moment_chart_journey_service.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';

class _Plays implements QualifiedPlayRepository {
  _Plays(this.plays);

  final List<QualifiedPlay> plays;

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => List.unmodifiable(plays);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Corrections implements ChartCorrectionReader {
  _Corrections(this.corrections);

  final List<ChartCountCorrection> corrections;

  @override
  Future<List<ChartCountCorrection>> countCorrections() async => corrections;
}

QualifiedPlay _play(String id, String song, DateTime local) => QualifiedPlay(
  id: id,
  playbackSessionId: 'session-$id',
  songId: song,
  artistId: 'artist',
  albumId: 'album-$song',
  albumEditionId: 'edition-$song',
  qualifiedAt: local.toUtc(),
  listenedDuration: const Duration(minutes: 3),
  trackDuration: const Duration(minutes: 3),
  createdAt: local.toUtc(),
);

void main() {
  // Nov 3: A five times, B three times. A leads.
  final plays = [
    for (var i = 0; i < 5; i++)
      _play('a$i', 'song-a', DateTime(2026, 11, 3, 9, i)),
    for (var i = 0; i < 3; i++)
      _play('b$i', 'song-b', DateTime(2026, 11, 3, 10, i)),
  ];
  final now = DateTime(2026, 11, 6, 12);

  MomentChartJourneyService journeys({List<ChartCountCorrection>? applied}) =>
      MomentChartJourneyService(
        qualifiedPlays: _Plays(plays),
        corrections: applied == null ? null : _Corrections(applied),
        now: () => now,
      );

  test('without corrections A is #1 now', () async {
    final journey = await journeys().load(
      chartType: ChartType.songs,
      entityId: 'song-a',
    );
    expect(journey!.currentRank, 1);
  });

  test('an adjustment of -4 on Nov 4 puts A behind B from then on, as the '
      'Sonus 100 ranks it', () async {
    final journey = await journeys(
      applied: [
        ChartCountCorrection(
          id: 'adjust-1',
          songId: 'song-a',
          atUtc: DateTime(2026, 11, 4, 9).toUtc(),
          countDelta: -4,
        ),
      ],
    ).load(chartType: ChartType.songs, entityId: 'song-a');
    expect(journey!.currentRank, 2);
    // The peak it reached before the adjustment stays its peak: the
    // adjustment applies at its instant, not to the past.
    expect(journey.peakRank, 1);
  });

  test('an adjustment of A takes its streams from release A too: the '
      'release journey moves as the corrected release chart does '
      '(Chart Administration, owner-authorised 2026-12-10)', () async {
    final journey = await journeys(
      applied: [
        ChartCountCorrection(
          id: 'adjust-1',
          songId: 'song-a',
          atUtc: DateTime(2026, 11, 4, 9).toUtc(),
          countDelta: -4,
        ),
      ],
    ).load(chartType: ChartType.albums, entityId: 'album-song-a');
    expect(journey!.currentRank, 2);
    expect(journey.peakRank, 1);
  });

  test('an adjustment of another song never moves a release journey', () async {
    final journey = await journeys(
      applied: [
        ChartCountCorrection(
          id: 'adjust-1',
          songId: 'song-b',
          atUtc: DateTime(2026, 11, 4, 9).toUtc(),
          countDelta: -1,
        ),
      ],
    ).load(chartType: ChartType.albums, entityId: 'album-song-a');
    expect(journey!.currentRank, 1);
  });
}

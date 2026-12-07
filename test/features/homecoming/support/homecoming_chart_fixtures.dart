// Finalized chart weeks and composed Moments stories for the Homecoming
// Phase 3 tests. Every name and number is the fixture's own.
import 'package:sonus_next/features/charts/application/models/chart_moment_feed_item.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/repositories/chart_repository.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_facts.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_visuals.dart';

const List<String> bulletinTitles = [
  'Glass Hour',
  'Low Tide Letters',
  'Paper Satellites',
  'Overpass',
  'Saltwater Static',
  'Night Bus Home',
  'Velvet Hours',
  'Quiet Parade',
  'Northbound',
  'Lantern Season',
  'Afterimage',
  'Wild Geometry',
];

const List<String> bulletinArtists = [
  'Mira Solenne',
  'The Velvet Cartographers',
  'Okoye',
  'Lune Harbour',
  'Ines Vale',
  'Mira Solenne',
  'Teo Marlowe',
  'Okoye',
  'Juniper Atlas',
  'Ines Vale',
  'Lune Harbour',
  'Teo Marlowe',
];

/// A weekly chart starting [startUtc] with [ranks] entries.
ChartSnapshot chartWeek(
  DateTime startUtc, {
  int ranks = 12,
  ChartType type = ChartType.songs,
  bool live = false,
  int offset = 0,
  List<ChartMovement>? movements,
}) {
  final end = startUtc.add(const Duration(days: 7));
  final entries = [
    for (var i = 1; i <= ranks; i++)
      ChartEntry(
        entity: ChartEntitySnapshot(
          entityId:
              '${type == ChartType.songs ? 'song' : 'album'}-${i + offset}',
          title: bulletinTitles[(i + offset - 1) % bulletinTitles.length],
          artistName:
              bulletinArtists[(i + offset - 1) % bulletinArtists.length],
          artistId: 'artist-${(i + offset - 1) % bulletinArtists.length}',
        ),
        rank: i + offset,
        qualifiedStreamCount: 60 - i * 3,
        lastQualifiedAt: startUtc,
        previousFinalRank: switch (movements?[(i - 1) % movements.length]) {
          ChartMovement.newEntry || ChartMovement.reentry => null,
          ChartMovement.down => i + offset - 2 < 1 ? null : i + offset - 2,
          ChartMovement.same => i + offset,
          _ => i + offset + 2,
        },
        peakRank: i + offset,
        peakAchievedAt: startUtc,
        weeksOnChart: 1 + (i % 5),
        movement: movements?[(i - 1) % movements.length] ?? ChartMovement.up,
      ),
  ];
  return ChartSnapshot(
    id: '${type.name}-${startUtc.toIso8601String()}',
    chartType: type,
    weekStartUtc: startUtc,
    weekEndUtc: end,
    finalizedAt: live ? null : end,
    provenance: ChartSnapshotProvenance.original,
    entries: entries,
  );
}

/// A composed story, as the shared Moments feed would hold it.
MomentStory momentStory(
  String id,
  String headline, {
  MomentPublisher publisher = MomentPublisher.sonusDaily,
  String kicker = 'SONUS HOT 100',
  DateTime? at,
}) {
  final when = at ?? DateTime.utc(2026, 12, 3, 9);
  const entity = ChartEntitySnapshot(
    entityId: 'song-1',
    title: 'Glass Hour',
    artistName: 'Mira Solenne',
    artistId: 'artist-0',
  );
  return MomentStory(
    item: ChartMomentFeedItem(
      id: id,
      subjectType: ChartMomentFeedSubjectType.entity,
      chartType: ChartType.songs,
      scope: ChartMomentScope.finalized,
      weekStartUtc: when,
      weekEndUtc: when.add(const Duration(days: 7)),
      occurredAt: when,
      entity: entity,
      events: const [],
      dominantEventType: ChartMomentEventType.values.first,
    ),
    family: MomentFamily.values.first,
    facts: const MomentFacts(
      chartType: ChartType.songs,
      weekly: true,
      title: 'Glass Hour',
      artist: 'Mira Solenne',
    ),
    publisher: publisher,
    variantId: 'v1',
    headline: headline,
    kicker: kicker,
    status: 'status',
    visual: const MomentVisual(
      layout: MomentVisualLayout.songAndArtist,
      left: MomentImage(kind: MomentImageKind.cover, entityId: 'song-1'),
    ),
  );
}

/// A chart store that serves [weeks] and fails any write.
class ReadOnlyChartStore implements ChartRepository {
  ReadOnlyChartStore(this.weeks);

  List<ChartSnapshot> weeks;
  final List<(ChartType, int?)> reads = [];
  Object? failWith;

  @override
  Future<List<ChartSnapshot>> getHistory(
    ChartType chartType, {
    int? limit,
  }) async {
    reads.add((chartType, limit));
    if (failWith case final error?) throw error;
    final matching = [
      for (final week in weeks)
        if (week.chartType == chartType && week.isFinalized) week,
    ]..sort((a, b) => b.weekStartUtc.compareTo(a.weekStartUtc));
    return limit == null ? matching : matching.take(limit).toList();
  }

  @override
  Future<ChartSnapshot?> getById(String id) async =>
      throw StateError('Home reads history only');

  @override
  Future<ChartSnapshot?> getForWeek({
    required ChartType chartType,
    required DateTime weekStartUtc,
  }) async => throw StateError('Home reads history only');

  @override
  Future<void> replaceSnapshot(ChartSnapshot snapshot) async =>
      throw StateError('Home must never write a chart');
}

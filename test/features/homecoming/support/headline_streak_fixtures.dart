// App Update 1.4 Music Headlines: composed Moments stories with the stored
// facts the Home streak filter and chart qualifier read (scope, family,
// daily #1 hold events, chart week). Every name and number is the
// fixture's own, modelled on a run of daily #1 holds.
import 'package:sonus_next/features/charts/application/models/chart_moment_feed_item.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_facts.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_visuals.dart';

/// The story-building core: a story about [entityId] on [chartType].
MomentStory streakFixtureStory({
  required String id,
  required String headline,
  required MomentFamily family,
  required ChartMomentScope scope,
  required DateTime at,
  String entityId = 'song-glass-hour',
  String title = 'Glass Hour',
  String artist = 'Mira Solenne',
  ChartType chartType = ChartType.songs,
  MomentPublisher publisher = MomentPublisher.sonusDaily,
  String? kicker,
  DateTime? weekStartUtc,
  DateTime? weekEndUtc,
  List<ChartMomentEvent> events = const [],
}) {
  final entity = ChartEntitySnapshot(
    entityId: entityId,
    title: title,
    artistName: artist,
    artistId: 'artist-${artist.toLowerCase().replaceAll(' ', '-')}',
  );
  final weekly = scope == ChartMomentScope.finalized;
  final chartName = chartType == ChartType.songs
      ? 'Sonus Hot 100'
      : 'Sonus Albums & EPs';
  final start = weekStartUtc ?? DateTime.utc(2026, 11, 22);
  return MomentStory(
    item: ChartMomentFeedItem(
      id: id,
      subjectType: ChartMomentFeedSubjectType.entity,
      chartType: chartType,
      scope: scope,
      weekStartUtc: start,
      weekEndUtc: weekEndUtc ?? start.add(const Duration(days: 7)),
      occurredAt: at,
      entity: entity,
      events: events,
      dominantEventType: events.isEmpty
          ? ChartMomentEventType.values.first
          : events.first.eventType,
    ),
    family: family,
    facts: MomentFacts(
      chartType: chartType,
      weekly: weekly,
      title: title,
      artist: artist,
    ),
    publisher: publisher,
    variantId: 'v1',
    headline: headline,
    kicker: kicker ?? (weekly ? 'Weekly $chartName' : chartName),
    status: 'status',
    visual: MomentVisual(
      layout: MomentVisualLayout.songAndArtist,
      left: MomentImage(kind: MomentImageKind.cover, entityId: entityId),
    ),
  );
}

/// A completed chart day finished at #1 on the career chart, as stored
/// (ChartMomentEvent.isDailyNumberOneHold): rankSame from #1 to #1, the
/// day as its source (`day:YYYY-MM-DD`) and its consecutive days at #1.
ChartMomentEvent dailyHoldEvent({
  required String entityId,
  required DateTime day,
  required int days,
  String title = 'Glass Hour',
  String artist = 'Mira Solenne',
  ChartType chartType = ChartType.songs,
}) {
  final key =
      '${ChartMomentEvent.dailyHoldSourcePrefix}'
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
  final closedAt = DateTime.utc(day.year, day.month, day.day + 1, 5);
  return ChartMomentEvent(
    id: 'hold-$entityId-$key',
    deduplicationKey: 'hold|$entityId|$key',
    chartType: chartType,
    scope: ChartMomentScope.allTime,
    eventType: ChartMomentEventType.rankSame,
    entity: ChartEntitySnapshot(
      entityId: entityId,
      title: title,
      artistName: artist,
    ),
    weekStartUtc: DateTime.utc(day.year, day.month, day.day),
    weekEndUtc: DateTime.utc(day.year, day.month, day.day + 7),
    occurredAt: closedAt,
    createdAt: closedAt,
    sourceId: key,
    previousRank: 1,
    currentRank: 1,
    threshold: 1,
    previousPeakRank: 1,
    currentPeakRank: 1,
    milestoneValue: days,
  );
}

/// A Sonus Daily daily-#1-hold story: [days] straight days at #1 ending on
/// [day] (a local calendar day).
MomentStory holdStory(
  String id, {
  required DateTime day,
  required int days,
  String entityId = 'song-glass-hour',
  String title = 'Glass Hour',
  String artist = 'Mira Solenne',
  ChartType chartType = ChartType.songs,
  DateTime? at,
}) {
  final chart = chartType == ChartType.songs
      ? 'the Sonus Hot 100'
      : 'the Sonus Albums & EPs chart';
  final subject = chartType == ChartType.songs
      ? '"$title" by $artist'
      : '$title by $artist';
  return streakFixtureStory(
    id: id,
    headline: '$subject holds #1 on $chart for day $days.',
    family: chartType == ChartType.songs
        ? MomentFamily.songNumberOneHold
        : MomentFamily.releaseNumberOneHold,
    scope: ChartMomentScope.allTime,
    at: at ?? DateTime.utc(day.year, day.month, day.day + 1, 5),
    entityId: entityId,
    title: title,
    artist: artist,
    chartType: chartType,
    events: [
      dailyHoldEvent(
        entityId: entityId,
        day: day,
        days: days,
        title: title,
        artist: artist,
        chartType: chartType,
      ),
    ],
  );
}

/// A story that is not a streak (a weekly debut by default).
MomentStory plainStory(
  String id,
  String headline, {
  required DateTime at,
  MomentPublisher publisher = MomentPublisher.sonusDaily,
  MomentFamily family = MomentFamily.songDebut,
  ChartMomentScope scope = ChartMomentScope.finalized,
  String entityId = 'song-paper-satellites',
  String? kicker,
  DateTime? weekStartUtc,
  DateTime? weekEndUtc,
}) => streakFixtureStory(
  id: id,
  headline: headline,
  family: family,
  scope: scope,
  at: at,
  publisher: publisher,
  entityId: entityId,
  kicker: kicker,
  weekStartUtc: weekStartUtc,
  weekEndUtc: weekEndUtc,
);

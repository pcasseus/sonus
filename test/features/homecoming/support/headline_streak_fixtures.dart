// App Update 1.4 Music Headlines: composed Moments stories with the stored
// facts the Home streak filter and chart qualifier read (scope, family,
// daily #1 hold events, weekly run events and facts, chart week). Every
// name and number is the fixture's own, modelled on runs of daily #1
// holds and of finalized chart weeks.
import 'package:sonus_next/features/charts/application/models/chart_moment_feed_item.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_artist_dominance.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/presentation/editorial/chart_jump_facts.dart';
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
  ChartMomentFeedSubjectType subjectType = ChartMomentFeedSubjectType.entity,
  int? threshold,
  int? weeks,
  bool consecutive = false,
  ChartJumpFacts? jump,
  ArtistDominance? dominance,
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
      subjectType: subjectType,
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
      threshold: threshold,
      weeks: weeks,
      consecutive: consecutive,
      jump: jump,
      dominance: dominance,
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

/// A finalized chart week's longevity milestone as the milestone detector
/// stores it: [type] (consecutive or total weeks), the zone [threshold]
/// (null for the whole chart) and [weeks] as its milestone value, on the
/// week starting [weekStart] (local Sunday midnight).
ChartMomentEvent weeksEvent({
  required String entityId,
  required DateTime weekStart,
  required int weeks,
  ChartMomentEventType type =
      ChartMomentEventType.consecutiveThresholdWeeksMilestone,
  int? threshold = 1,
  String title = 'Glass Hour',
  String artist = 'Mira Solenne',
  ChartType chartType = ChartType.songs,
  int rank = 1,
}) {
  final key =
      'moment:finalized:${chartType.name}:'
      '${weekStart.millisecondsSinceEpoch}:$entityId:${type.name}:'
      '${threshold ?? '-'}:$weeks';
  final finalized = weekStart.add(const Duration(days: 7, hours: 1));
  return ChartMomentEvent(
    id: key,
    deduplicationKey: key,
    sourceId: 'snapshot-${chartType.name}-${weekStart.millisecondsSinceEpoch}',
    chartType: chartType,
    scope: ChartMomentScope.finalized,
    eventType: type,
    entity: ChartEntitySnapshot(
      entityId: entityId,
      title: title,
      artistName: artist,
    ),
    weekStartUtc: weekStart,
    weekEndUtc: weekStart.add(const Duration(days: 7)),
    occurredAt: finalized,
    createdAt: finalized,
    previousRank: rank,
    currentRank: rank,
    threshold: threshold,
    milestoneValue: weeks,
  );
}

/// A weekly longevity story (songWeeksMilestone or releaseWeeksMilestone)
/// telling [weeks] weeks [type] in the zone [threshold], on the week
/// starting [weekStart]. Its facts say what the event says, as
/// MomentFacts reads them.
MomentStory weeksStory(
  String id, {
  required DateTime weekStart,
  required int weeks,
  ChartMomentEventType type =
      ChartMomentEventType.consecutiveThresholdWeeksMilestone,
  int? threshold = 1,
  String entityId = 'song-glass-hour',
  String title = 'Glass Hour',
  String artist = 'Mira Solenne',
  ChartType chartType = ChartType.songs,
  MomentPublisher publisher = MomentPublisher.sonusDaily,
  List<ChartMomentEvent> extraEvents = const [],
}) {
  final consecutive =
      type == ChartMomentEventType.consecutiveWeeksMilestone ||
      type == ChartMomentEventType.consecutiveThresholdWeeksMilestone;
  final place = switch (threshold) {
    null => 'on the weekly chart',
    1 => 'at #1',
    final zone => 'in the Top $zone',
  };
  final event = weeksEvent(
    entityId: entityId,
    weekStart: weekStart,
    weeks: weeks,
    type: type,
    threshold: threshold,
    title: title,
    artist: artist,
    chartType: chartType,
  );
  return streakFixtureStory(
    id: id,
    headline: consecutive
        ? '$title spends week $weeks in a row $place.'
        : '$title has now spent $weeks weeks $place.',
    family: chartType == ChartType.songs
        ? MomentFamily.songWeeksMilestone
        : MomentFamily.releaseWeeksMilestone,
    scope: ChartMomentScope.finalized,
    at: event.occurredAt,
    entityId: entityId,
    title: title,
    artist: artist,
    chartType: chartType,
    publisher: publisher,
    weekStartUtc: event.weekStartUtc,
    weekEndUtc: event.weekEndUtc,
    events: [event, ...extraEvents],
    threshold: threshold,
    weeks: weeks,
    consecutive: consecutive,
  );
}

/// A songHot100ClimbRun story: [weeks] straight weekly climbs within the
/// Hot 100 ending at [toRank] on the week starting [weekStart].
MomentStory climbRunStory(
  String id, {
  required DateTime weekStart,
  required int weeks,
  int toRank = 12,
  int fromRank = 70,
  String entityId = 'song-paper-satellites',
  String title = 'Paper Satellites',
  String artist = 'Okoye',
}) {
  final finalized = weekStart.add(const Duration(days: 7, hours: 1));
  final rise = ChartMomentEvent(
    id: 'rise-$entityId-${weekStart.millisecondsSinceEpoch}',
    deduplicationKey: 'rise|$entityId|${weekStart.millisecondsSinceEpoch}',
    sourceId: 'snapshot-songs-${weekStart.millisecondsSinceEpoch}',
    chartType: ChartType.songs,
    scope: ChartMomentScope.finalized,
    eventType: ChartMomentEventType.rankRise,
    entity: ChartEntitySnapshot(
      entityId: entityId,
      title: title,
      artistName: artist,
    ),
    weekStartUtc: weekStart,
    weekEndUtc: weekStart.add(const Duration(days: 7)),
    occurredAt: finalized,
    createdAt: finalized,
    previousRank: toRank + 8,
    currentRank: toRank,
  );
  return streakFixtureStory(
    id: id,
    headline: '"$title" climbs for week $weeks in a row, to #$toRank.',
    family: MomentFamily.songHot100ClimbRun,
    scope: ChartMomentScope.finalized,
    at: finalized,
    entityId: entityId,
    title: title,
    artist: artist,
    publisher: MomentPublisher.pulsePop,
    weekStartUtc: rise.weekStartUtc,
    weekEndUtc: rise.weekEndUtc,
    events: [rise],
    jump: ChartJumpFacts(fromRank: fromRank, toRank: toRank, weeks: weeks),
  );
}

/// An artistChartSweep story: [artistId] sweeps #1 to #[tier], told as the
/// [weeks]th straight week when [weeks] is 2 or more (a new sweep, with no
/// streak, otherwise), on the week starting [weekStart].
MomentStory sweepStory(
  String id, {
  required DateTime weekStart,
  required int weeks,
  int tier = 3,
  String artistId = 'artist-mira-solenne',
  String artist = 'Mira Solenne',
  String leadSongId = 'song-glass-hour',
}) {
  final context = weeks >= 2
      ? DominanceContext(DominanceContextKind.streak, weeks)
      : DominanceContext.none;
  final finalized = weekStart.add(const Duration(days: 7, hours: 1));
  final key =
      'moment:finalized:songs:${weekStart.millisecondsSinceEpoch}:'
      '$artistId:dominance:sweep:$tier';
  final event = ChartMomentEvent(
    id: key,
    deduplicationKey: key,
    sourceId: ArtistDominance.sourceIdFor(
      ArtistDominanceKind.sweep,
      tier,
      context,
      'snapshot-songs-${weekStart.millisecondsSinceEpoch}',
    ),
    chartType: ChartType.songs,
    scope: ChartMomentScope.finalized,
    eventType: ChartMomentEventType.artistSimultaneousThresholdSongs,
    entity: ChartEntitySnapshot(
      entityId: leadSongId,
      title: 'Lead song',
      artistName: artist,
      artistId: artistId,
    ),
    weekStartUtc: weekStart,
    weekEndUtc: weekStart.add(const Duration(days: 7)),
    occurredAt: finalized,
    createdAt: finalized,
    currentRank: 1,
    threshold: tier,
    milestoneValue: tier,
  );
  return streakFixtureStory(
    id: id,
    headline: weeks >= 2
        ? '$artist holds #1 to #$tier for week $weeks.'
        : '$artist sweeps #1 to #$tier.',
    family: MomentFamily.artistChartSweep,
    scope: ChartMomentScope.finalized,
    at: finalized,
    entityId: leadSongId,
    artist: artist,
    weekStartUtc: event.weekStartUtc,
    weekEndUtc: event.weekEndUtc,
    events: [event],
    subjectType: ChartMomentFeedSubjectType.artist,
    dominance: ArtistDominance.of(event),
  );
}

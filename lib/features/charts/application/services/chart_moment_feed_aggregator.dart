import '../models/chart_moment_feed_item.dart';
import '../../domain/moments/chart_moment_artist_dominance.dart';
import '../../domain/moments/chart_moment_artist_joint_control.dart';
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/chart_moment_event_type.dart';
import '../../domain/moments/chart_moment_scope.dart';
import '../../domain/moments/milestone_record_fact.dart';

class ChartMomentFeedAggregator {
  const ChartMomentFeedAggregator();

  List<ChartMomentFeedItem> aggregate(Iterable<ChartMomentEvent> source) {
    final groups = <String, List<ChartMomentEvent>>{};

    for (final event in source) {
      final key = _groupKey(event);

      groups.putIfAbsent(key, () => <ChartMomentEvent>[]).add(event);
    }

    final items = <ChartMomentFeedItem>[
      for (final group in groups.entries)
        _buildItem(id: 'moment-feed:${group.key}', events: group.value),
    ];

    items.sort(_compareFeedItems);

    return List<ChartMomentFeedItem>.unmodifiable(items);
  }

  /// One story of several told from the same group (SN-50): [events] are
  /// the facts it tells, ordered and summarized like a whole group.
  static ChartMomentFeedItem storyItem({
    required String id,
    required List<ChartMomentEvent> events,
  }) => _buildItem(id: id, events: events);

  static ChartMomentFeedItem _buildItem({
    required String id,
    required List<ChartMomentEvent> events,
  }) {
    if (events.isEmpty) {
      throw ArgumentError.value(
        events,
        'events',
        'Feed group cannot be empty.',
      );
    }

    final ordered = List<ChartMomentEvent>.of(events)
      ..sort(_compareEventsWithinStory);

    final dominant = ordered.first;

    final occurredAt = events
        .map((event) => event.occurredAt.toUtc())
        .reduce((a, b) => a.isAfter(b) ? a : b);

    // App Update 1.5: a milestone record's related entity (an edition, or
    // the song whose record it broke) belongs to its own story, which the
    // desk tells apart; the play's other stories keep theirs.
    final relatedEntity = ordered
        .where(
          (event) =>
              event.relatedEntity != null &&
              (!MilestoneRecordFact.isRecord(event) ||
                  ordered.every(MilestoneRecordFact.isRecord)),
        )
        .map((event) => event.relatedEntity!)
        .cast()
        .firstOrNull;

    final artistLevel = events.any(_isArtistLevelCatalogEvent);

    return ChartMomentFeedItem(
      id: id,
      subjectType: artistLevel
          ? ChartMomentFeedSubjectType.artist
          : ChartMomentFeedSubjectType.entity,
      chartType: dominant.chartType,
      scope: dominant.scope,
      weekStartUtc: dominant.weekStartUtc.toUtc(),
      weekEndUtc: dominant.weekEndUtc.toUtc(),
      occurredAt: occurredAt,
      entity: dominant.entity,
      relatedEntity: relatedEntity,
      artistId: artistLevel ? dominant.entity.artistId : null,
      events: List<ChartMomentEvent>.unmodifiable(ordered),
      dominantEventType: dominant.eventType,
    );
  }

  static String _groupKey(ChartMomentEvent event) {
    final base =
        '${event.scope.name}:'
        '${event.chartType.name}:'
        '${event.weekStartUtc.toUtc().millisecondsSinceEpoch}:';

    if (_isArtistLevelCatalogEvent(event)) {
      final artistId = event.entity.artistId?.trim();

      if (artistId != null && artistId.isNotEmpty) {
        return '${base}artist:$artistId';
      }
    }

    final entityKey = 'entity:${event.entity.entityId}';

    if (event.scope == ChartMomentScope.finalized) {
      return '$base$entityKey';
    }

    final sourceId = event.sourceId?.trim();

    // Everything one play achieved on one chart is one story: the song's
    // achievement, its artist's career fact, the artist ranking.
    if (event.scope == ChartMomentScope.allTime &&
        sourceId != null &&
        sourceId.isNotEmpty) {
      return '${base}source:$sourceId';
    }

    final transitionKey = sourceId != null && sourceId.isNotEmpty
        ? 'source:$sourceId'
        : 'occurred:${event.occurredAt.toUtc().microsecondsSinceEpoch}';

    return '$base$entityKey:$transitionKey';
  }

  static bool _isArtistLevelCatalogEvent(ChartMomentEvent event) {
    return switch (event.eventType) {
      ChartMomentEventType.artistSimultaneousThresholdSongs ||
      ChartMomentEventType.artistSimultaneousThresholdAlbums => true,
      _ => false,
    };
  }

  static int _compareFeedItems(ChartMomentFeedItem a, ChartMomentFeedItem b) {
    final occurred = b.occurredAt.compareTo(a.occurredAt);

    if (occurred != 0) {
      return occurred;
    }

    return a.id.compareTo(b.id);
  }

  static int _compareEventsWithinStory(ChartMomentEvent a, ChartMomentEvent b) {
    final priority = _priority(b.eventType).compareTo(_priority(a.eventType));

    if (priority != 0) {
      return priority;
    }

    final thresholdA = a.threshold ?? 1 << 30;
    final thresholdB = b.threshold ?? 1 << 30;

    final threshold = thresholdA.compareTo(thresholdB);

    if (threshold != 0) {
      return threshold;
    }

    // App Update 1.2 (REF-19): an artist-dominance or joint control row
    // repeats the same "N songs in the Top T" as the row recorded beside
    // it; that row leads, so stories told without them keep their facts
    // and words.
    final dominance = (_isDominanceRow(a) ? 1 : 0).compareTo(
      _isDominanceRow(b) ? 1 : 0,
    );
    if (dominance != 0) {
      return dominance;
    }

    return a.id.compareTo(b.id);
  }

  static bool _isDominanceRow(ChartMomentEvent event) =>
      ArtistDominance.of(event) != null || ArtistJointControl.of(event) != null;

  static int _priority(ChartMomentEventType type) {
    return switch (type) {
      ChartMomentEventType.firstNumberOne => 1000,
      ChartMomentEventType.returnToNumberOne => 990,
      ChartMomentEventType.artistReturnsToNumberOneSong ||
      ChartMomentEventType.artistReturnsToNumberOneAlbum => 980,
      ChartMomentEventType.artistFirstNumberOneSong ||
      ChartMomentEventType.artistFirstNumberOneAlbum => 970,
      ChartMomentEventType.artistNthNumberOneSong ||
      ChartMomentEventType.artistNthNumberOneAlbum => 960,

      ChartMomentEventType.artistBecomesTopArtist => 920,
      ChartMomentEventType.newPeak => 900,
      ChartMomentEventType.artistHighestChartingSong ||
      ChartMomentEventType.artistHighestChartingAlbum => 890,

      ChartMomentEventType.debut => 850,
      ChartMomentEventType.reentry => 840,

      ChartMomentEventType.rankRise => 800,
      ChartMomentEventType.rankFall => 790,
      ChartMomentEventType.rankSame => 780,

      ChartMomentEventType.firstThresholdEntry => 750,
      ChartMomentEventType.thresholdReturn => 740,

      ChartMomentEventType.artistFirstThresholdSong ||
      ChartMomentEventType.artistFirstThresholdAlbum => 730,
      ChartMomentEventType.artistNthThresholdSong ||
      ChartMomentEventType.artistNthThresholdAlbum => 720,

      ChartMomentEventType.artistSimultaneousThresholdSongs ||
      ChartMomentEventType.artistSimultaneousThresholdAlbums => 700,

      ChartMomentEventType.lifetimeStreamMilestone => 650,
      ChartMomentEventType.artistStreamMilestone => 645,
      ChartMomentEventType.consecutiveWeeksMilestone => 640,
      ChartMomentEventType.totalWeeksMilestone => 630,
      ChartMomentEventType.consecutiveThresholdWeeksMilestone => 620,
      ChartMomentEventType.totalThresholdWeeksMilestone => 610,

      ChartMomentEventType.peakMatch => 500,

      ChartMomentEventType.losesNumberOne => 400,
      ChartMomentEventType.thresholdExit => 390,
      ChartMomentEventType.chartExit => 380,

      // App Update 1.5 milestone records: always after every earlier fact,
      // so a play's other story keeps its lead fact (the desk tells these
      // as stories of their own).
      ChartMomentEventType.artistFastestToStreams => 120,
      ChartMomentEventType.editionComplete => 110,
      ChartMomentEventType.editionTrackMilestone => 100,
    };
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;

    if (!iterator.moveNext()) {
      return null;
    }

    return iterator.current;
  }
}

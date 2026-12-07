import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/application/models/chart_moment_feed_item.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_facts.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_visuals.dart';
import 'package:sonus_next/features/homecoming/application/models/hot100_bulletin.dart';
import 'package:sonus_next/features/homecoming/application/services/home_headlines_adapter.dart';
import 'package:sonus_next/features/homecoming/application/services/hot100_bulletin_adapter.dart';

void main() {
  group('Hot 100 Bulletin', () {
    test('the latest finalized Hot 100, official Top 10 in rank order', () {
      final bulletin = Hot100BulletinAdapter.latest([
        _week(DateTime.utc(2026, 11, 22), ranks: 30),
        _week(DateTime.utc(2026, 12, 6), ranks: 150, shuffled: true),
        _week(DateTime.utc(2026, 11, 29), ranks: 30),
      ])!;

      expect(bulletin.weekStartUtc, DateTime.utc(2026, 12, 6));
      expect(bulletin.finalizedAt, DateTime.utc(2026, 12, 13));
      expect(bulletin.provenance, ChartSnapshotProvenance.original);
      expect(
        [for (final r in bulletin.rows) r.rank],
        [for (var i = 1; i <= 10; i++) i],
      );
      expect([for (final r in bulletin.topFive) r.rank], [1, 2, 3, 4, 5]);
      expect(bulletin.topTen, hasLength(Hot100Bulletin.expandedLength));
      expect(bulletin.canExpand, isTrue);

      final first = bulletin.rows.first;
      expect(first.songId, 'song-1');
      expect(first.title, 'Title 1');
      expect(first.artistName, 'Artist 1');
      expect(first.artistId, 'artist-1');
      expect(first.qualifiedStreams, 99);
      expect(first.movement, ChartMovement.up);
      expect(first.previousRank, 3);
      expect(first.peakRank, 1);
      expect(first.weeksOnChart, 4);
    });

    test('live weeks and the Albums chart are ignored', () {
      final bulletin = Hot100BulletinAdapter.latest([
        _week(DateTime.utc(2026, 11, 29), ranks: 5),
        _week(DateTime.utc(2026, 12, 6), ranks: 5, live: true),
        _week(DateTime.utc(2026, 12, 13), ranks: 5, type: ChartType.albums),
      ])!;
      expect(bulletin.weekStartUtc, DateTime.utc(2026, 11, 29));
    });

    test('Bubbling Under never fills the bulletin', () {
      final bulletin = Hot100BulletinAdapter.latest([
        _week(DateTime.utc(2026, 12, 6), ranks: 3, offset: 100),
      ])!;
      expect(bulletin.rows, isEmpty);
    });

    test('a short chart cannot expand', () {
      final bulletin = Hot100BulletinAdapter.latest([
        _week(DateTime.utc(2026, 12, 6), ranks: 4),
      ])!;
      expect(bulletin.rows, hasLength(4));
      expect(bulletin.canExpand, isFalse);
    });

    test('no finalized chart yet gives no bulletin', () {
      expect(Hot100BulletinAdapter.latest(const []), isNull);
      expect(
        Hot100BulletinAdapter.latest([
          _week(DateTime.utc(2026, 12, 6), ranks: 5, live: true),
        ]),
        isNull,
      );
    });
  });

  group('Headlines', () {
    final stories = [
      _story('m3', 'Third headline', MomentPublisher.pulsePop),
      _story('m2', 'Second headline', MomentPublisher.sonusDaily),
      _story('m1', 'First headline', MomentPublisher.sonusDaily),
      _story('m0', 'Oldest headline', MomentPublisher.pulsePop),
    ];

    test('the first stories of the shared list, in order, word for word', () {
      final headlines = HomeHeadlinesAdapter.headlines(stories);
      expect(headlines, hasLength(HomeHeadlinesAdapter.defaultLimit));
      expect([for (final h in headlines) h.id], ['m3', 'm2', 'm1']);
      for (final (i, h) in headlines.indexed) {
        expect(identical(h.story, stories[i]), isTrue);
        expect(h.headline, stories[i].headline);
        expect(h.kicker, stories[i].kicker);
        expect(h.publisher, stories[i].publisher);
        expect(h.occurredAt, stories[i].occurredAt);
      }
    });

    test('idempotent: mapping again gives the same headlines', () {
      final first = HomeHeadlinesAdapter.headlines(stories, limit: 4);
      final second = HomeHeadlinesAdapter.headlines(stories, limit: 4);
      expect(
        [for (final h in first) (h.id, h.headline)],
        [for (final h in second) (h.id, h.headline)],
      );
      expect(stories, hasLength(4), reason: 'the shared list is untouched');
    });

    test('fewer stories than the limit, or none', () {
      expect(
        HomeHeadlinesAdapter.headlines(stories.take(1).toList()),
        hasLength(1),
      );
      expect(HomeHeadlinesAdapter.headlines(const []), isEmpty);
    });

    test('a non-positive limit is rejected', () {
      expect(
        () => HomeHeadlinesAdapter.headlines(stories, limit: 0),
        throwsArgumentError,
      );
    });
  });
}

ChartSnapshot _week(
  DateTime startUtc, {
  required int ranks,
  ChartType type = ChartType.songs,
  bool live = false,
  bool shuffled = false,
  int offset = 0,
}) {
  final end = startUtc.add(const Duration(days: 7));
  final entries = [
    for (var i = 1; i <= ranks; i++)
      ChartEntry(
        entity: ChartEntitySnapshot(
          entityId: 'song-${i + offset}',
          title: 'Title ${i + offset}',
          artistName: 'Artist ${i + offset}',
          artistId: 'artist-${i + offset}',
        ),
        rank: i + offset,
        qualifiedStreamCount: 100 - i,
        lastQualifiedAt: startUtc,
        previousFinalRank: i + 2,
        peakRank: i,
        peakAchievedAt: startUtc,
        weeksOnChart: 5 - i.clamp(0, 4),
        movement: ChartMovement.up,
      ),
  ];
  return ChartSnapshot(
    id: '${type.name}-$startUtc',
    chartType: type,
    weekStartUtc: startUtc,
    weekEndUtc: end,
    finalizedAt: live ? null : end,
    provenance: ChartSnapshotProvenance.original,
    entries: shuffled ? entries.reversed.toList() : entries,
  );
}

MomentStory _story(String id, String headline, MomentPublisher publisher) {
  final at = DateTime.utc(2026, 12, 6);
  const entity = ChartEntitySnapshot(
    entityId: 'song-x',
    title: 'Song X',
    artistName: 'Artist X',
  );
  return MomentStory(
    item: ChartMomentFeedItem(
      id: id,
      subjectType: ChartMomentFeedSubjectType.entity,
      chartType: ChartType.songs,
      scope: ChartMomentScope.finalized,
      weekStartUtc: at,
      weekEndUtc: at.add(const Duration(days: 7)),
      occurredAt: at,
      entity: entity,
      events: const [],
      dominantEventType: ChartMomentEventType.values.first,
    ),
    family: MomentFamily.values.first,
    facts: const MomentFacts(
      chartType: ChartType.songs,
      weekly: true,
      title: 'Song X',
      artist: 'Artist X',
    ),
    publisher: publisher,
    variantId: 'v1',
    headline: headline,
    kicker: 'SONUS HOT 100',
    status: 'status',
    visual: const MomentVisual(
      layout: MomentVisualLayout.songAndArtist,
      left: MomentImage(kind: MomentImageKind.cover, entityId: 'song-x'),
    ),
  );
}

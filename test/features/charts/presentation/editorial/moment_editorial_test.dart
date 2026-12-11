// SN-45 Sonus Moments editorial engine: the headline library, the desk's
// choices (stable, varied, truthful, not spam) and the image matrix.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/application/models/chart_moment_feed_item.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_facts.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_story_planner.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_headlines.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_visuals.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

/// Library lookups for fictional entities.
class FakeLookups implements MomentLookups {
  FakeLookups({
    this.artists = const {},
    this.formats = const {},
    this.songFormats = const {},
    this.featured = const {},
    this.guests = const {},
    this.covers = const {},
    this.portraits = const {},
    this.currentCovers = const {},
  });

  final Map<String, String> artists;
  final Map<String, ReleaseFormat?> formats;

  /// The format of each song's release; Album when missing.
  final Map<String, ReleaseFormat?> songFormats;
  final Map<String, List<String>> featured;

  /// Guest credits (role guest), never featured.
  final Map<String, List<String>> guests;
  final Map<String, String> covers;
  final Map<String, String> portraits;

  /// Covers that SN-50 stories show instead, where they differ.
  final Map<String, String> currentCovers;

  @override
  String? artistName(String artistId) => artists[artistId];

  @override
  ReleaseFormat? formatOf(String albumId) =>
      formats.containsKey(albumId) ? formats[albumId] : ReleaseFormat.album;

  @override
  ReleaseFormat? songReleaseFormat(String songId) =>
      songFormats.containsKey(songId)
      ? songFormats[songId]
      : ReleaseFormat.album;

  @override
  List<String> guestsOf(String songId) => guests[songId] ?? const [];

  @override
  List<String> featuredOf(String songId) => featured[songId] ?? const [];

  @override
  String? artistIdNamed(String name) {
    for (final MapEntry(key: id, value: artist) in artists.entries) {
      if (artist == name) return id;
    }
    return null;
  }

  @override
  String? songCover(String songId) => covers[songId];

  @override
  String? releaseCover(String albumId) => covers[albumId];

  @override
  String? currentSongCover(String songId) =>
      currentCovers[songId] ?? songCover(songId);

  @override
  String? currentReleaseCover(String albumId) =>
      currentCovers[albumId] ?? releaseCover(albumId);

  @override
  String? artistPortrait(String artistId) => portraits[artistId];
}

ChartEntitySnapshot song(String id, {String artist = 'artist-a'}) =>
    ChartEntitySnapshot(
      entityId: id,
      title: 'Song $id',
      artistId: artist,
      artistName: 'Name $artist',
      albumTitle: 'Album of $id',
    );

ChartEntitySnapshot release(String id, {String artist = 'artist-a'}) =>
    ChartEntitySnapshot(
      entityId: id,
      title: 'Release $id',
      artistId: artist,
      artistName: 'Name $artist',
    );

ChartEntitySnapshot artistEntity(String id) => ChartEntitySnapshot(
  entityId: id,
  title: 'Name $id',
  artistId: id,
  artistName: 'Name $id',
);

final _week = DateTime.utc(2026, 10, 25);

ChartMomentEvent event(
  ChartMomentEventType type, {
  required ChartEntitySnapshot entity,
  ChartType chartType = ChartType.songs,
  ChartMomentScope scope = ChartMomentScope.allTime,
  String source = 'play-1',
  DateTime? at,
  int? rank,
  int? previousRank,
  int? previousPeak,
  int? threshold,
  int? streams,
  int? milestone,
  ChartEntitySnapshot? related,
}) {
  final key = '${scope.name}|${type.name}|${entity.entityId}|$source';
  return ChartMomentEvent(
    id: key,
    deduplicationKey: key,
    sourceId: source,
    chartType: chartType,
    scope: scope,
    eventType: type,
    entity: entity,
    relatedEntity: related,
    weekStartUtc: _week,
    weekEndUtc: _week.add(const Duration(days: 7)),
    occurredAt: at ?? DateTime.utc(2026, 10, 26, 12),
    createdAt: DateTime.utc(2026, 10, 26, 12),
    currentRank: rank,
    previousRank: previousRank,
    previousPeakRank: previousPeak,
    threshold: threshold,
    qualifiedStreamCount: streams,
    milestoneValue: milestone,
  );
}

List<ChartMomentFeedItem> items(List<ChartMomentEvent> events) =>
    const ChartMomentFeedAggregator().aggregate(events);

/// Families added by SN-50 for new event pathways.
const sn50Families = {
  MomentFamily.songSelfReplacement,
  MomentFamily.songFirstThreshold,
  MomentFamily.songThresholds,
  MomentFamily.artistRepeatNumberOne,
  MomentFamily.releaseSelfReplacement,
  MomentFamily.releaseFirstThreshold,
  MomentFamily.releaseThresholds,
  MomentFamily.artistRepeatNumberOneRelease,
  MomentFamily.artistSimultaneousReleases,
};

/// The SN-50 draft families still held by the approved-family guard; each
/// editorial batch that approves a family removes it here.
/// App Update 1.2 (REF-19): artist sweeps and presence were approved on
/// 2026-11-12 and joint chart control on 2026-11-13; none is held now.
const stillDraftFamilies = <MomentFamily>{};

/// SN-50 chart-jump families, approved line by line (CJ-001 to CJ-031).
const chartJumpFamilies = {
  MomentFamily.songHot100MajorJump,
  MomentFamily.songHot100ClimbRun,
};

/// Families added for the refined rules only (BUG-04 falls and exits):
/// no catalog lines; their lines are refined additions, validated in
/// refined_catalog_validation_test.dart.
/// Families added by the SN-50 device polish: their lines are in
/// ClimbHeadlines (moment_climb.dart), validated in
/// moment_developing_stories_test.dart, never in a published catalog.
const devicePolishFamilies = {MomentFamily.releaseClimb};

const refinedOnlyFamilies = {
  MomentFamily.songBubblingUnderFall,
  MomentFamily.songHot100Exit,
  // App Update 1.2 (REF-19): artist dominance.
  MomentFamily.artistChartSweep,
  MomentFamily.artistTop10Presence,
  MomentFamily.artistHot100Presence,
  MomentFamily.artistJointControl,
};

/// Every fact a family can use, so every headline renders.
MomentFacts fullFacts(MomentFamily family) {
  final release = family.isRelease;
  final numberOne =
      family.isNumberOne || family == MomentFamily.artistTopArtist;
  final rank = switch (family) {
    _ when numberOne => 1,
    MomentFamily.songBubblingUnderDebut => 106,
    MomentFamily.songHot100Breakthrough => 94,
    _ => 7,
  };
  return MomentFacts(
    chartType: release ? ChartType.albums : ChartType.songs,
    weekly: false,
    title:
        family == MomentFamily.artistTopArtist ||
            family == MomentFamily.artistStreamMilestone
        ? 'Flo Milli'
        : 'Never Lose Me',
    artist: 'Flo Milli',
    ownerName: 'Fine Ho, Stay Cast',
    album: 'Fine Ho, Stay',
    format: release ? ReleaseFormat.ep : null,
    rank: rank,
    previousRank: switch (family) {
      MomentFamily.songHot100Breakthrough => 106,
      _ => rank + 23,
    },
    previousPeak: rank + 2,
    streams: 57,
    milestone: 100,
    ordinal: 3,
    threshold: family == MomentFamily.artistSimultaneous ? 10 : 10,
    weeks: 5,
    rivalTitle: family == MomentFamily.artistTopArtist ? 'ILLIT' : 'Magnetic',
    rivalArtist: family == MomentFamily.artistTopArtist ? null : 'ILLIT',
    featured: 'Kehlani',
    consecutive: true,
    count: 3,
    thresholds: const [75, 50, 40],
    jump: ChartJumpFacts(
      fromRank: rank + 40,
      toRank: rank,
      weeks: 3,
      weekStreams: 245,
      previousWeekStreams: 235,
    ),
  );
}

void main() {
  group('the headline library', () {
    test('every family has twelve distinct headlines, six per publisher', () {
      final ids = <String>{};
      for (final family in MomentFamily.values) {
        // App Update 1.1: MomentChronicle writes the chronicle families;
        // App Update 1.5: MilestoneRecordStories the milestone records
        // (their approved lines: milestone_record_stories_test);
        // App Update 1.6: Sonus Base its own published posts.
        if (refinedOnlyFamilies.contains(family) ||
            devicePolishFamilies.contains(family) ||
            family.isChronicle ||
            family.isMilestoneRecord ||
            family == MomentFamily.sonusBase) {
          expect(MomentHeadlines.of(family), isEmpty);
          continue;
        }
        final variants = MomentHeadlines.of(family);
        // SN-50 families carry only the approved-direction drafts so far.
        final drafted = sn50Families.contains(family);
        expect(
          variants.length,
          greaterThanOrEqualTo(drafted ? 2 : 12),
          reason: '$family',
        );
        for (final publisher in MomentPublisher.chartDesks) {
          expect(
            variants.where((v) => v.publisher == publisher).length,
            greaterThanOrEqualTo(drafted ? 1 : 6),
            reason: '$family ${publisher.label}',
          );
        }
        for (final variant in variants) {
          expect(
            ids.add(variant.id),
            isTrue,
            reason: 'duplicate ${variant.id}',
          );
        }
        final facts = fullFacts(family);
        final texts = {for (final v in variants) v.build(facts)};
        expect(texts.length, variants.length, reason: '$family repeats itself');
      }
    });

    test('the SN-45 catalog keeps its 384 headlines, 192 per publisher', () {
      final legacy = [
        for (final family in MomentFamily.values)
          if (!sn50Families.contains(family) &&
              !chartJumpFamilies.contains(family))
            ...MomentHeadlines.of(family),
      ];
      expect(legacy, hasLength(384));
      expect(
        legacy.where((v) => v.publisher == MomentPublisher.sonusDaily),
        hasLength(192),
      );
    });

    test('SN-50 headlines never call a finished week "this week"', () {
      for (final family in sn50Families) {
        for (final variant in MomentHeadlines.of(family)) {
          final facts = MomentFacts(
            chartType: family.isRelease ? ChartType.albums : ChartType.songs,
            weekly: true,
            refined: true,
            title: 'Paper Lanterns',
            artist: 'Mira Vale',
            rank: family.isNumberOne ? 1 : 7,
            ordinal: 2,
            threshold: 10,
            count: 2,
            rivalTitle: 'Low Tide',
            rivalArtist: 'Mira Vale',
            thresholds: const [50, 40],
          );
          final text = variant.build(facts);
          expect(text, isNot(contains("this week's")), reason: text);
          expect(text, isNot(contains('this stream')), reason: text);
          expect(text, isNot(contains(' its ')), reason: text);
          expect(text.toLowerCase(), isNot(contains('all time')));
        }
      }
    });

    test('no headline uses banned or vague wording, and #1 says #1', () {
      const banned = [
        'lifetime',
        'summit',
        'all-time leader',
        'another chart cycle',
        'steady movement',
        'null',
        'points',
      ];
      for (final family in MomentFamily.values) {
        final facts = fullFacts(family);
        for (final variant in MomentHeadlines.of(family)) {
          final text = variant.build(facts);
          for (final word in banned) {
            expect(
              text.toLowerCase(),
              isNot(contains(word)),
              reason: '${variant.id}: $text',
            );
          }
          expect(text, isNot(contains('  ')), reason: variant.id);
          expect(text, matches(RegExp(r'[.!]$')), reason: variant.id);
          if (family.isNumberOne || family == MomentFamily.artistTopArtist) {
            expect(text, contains('#1'), reason: '${variant.id}: $text');
          }
        }
      }
    });

    test('SN-50 chart jumps: six distinct approved lines per publisher, '
        'weekly wording, approved publisher', () {
      final facts = MomentFacts(
        chartType: ChartType.songs,
        weekly: true,
        refined: true,
        title: 'Paper Moon',
        artist: 'Mira Vale',
        rank: 48,
        previousRank: 80,
        jump: const ChartJumpFacts(fromRank: 90, toRank: 48, weeks: 3),
      );
      for (final family in chartJumpFamilies) {
        expect(MomentHeadlines.approvedFamilies, contains(family));
        final variants = MomentHeadlines.of(family);
        for (final publisher in MomentPublisher.chartDesks) {
          final lines = {
            for (final v in variants)
              if (v.publisher == publisher) v.build(facts),
          };
          expect(lines, hasLength(6), reason: '$family ${publisher.label}');
        }
        for (final variant in variants) {
          final text = variant.build(facts);
          expect(text, isNot(contains("this week's")), reason: text);
          expect(text, isNot(contains('this stream')), reason: text);
          expect(text, isNot(contains('stream')), reason: text);
          expect(text, isNot(contains('null')), reason: text);
          // CJ-026 tells the run's places without the rank.
          expect(text, anyOf(contains('#48'), contains('42 places')));
          expect(text, matches(RegExp(r'[.!]$')), reason: text);
        }
      }
      expect(
        MomentEditorialDesk.publisherFor(MomentFamily.songHot100MajorJump),
        MomentPublisher.pulsePop,
      );
      expect(
        MomentEditorialDesk.publisherFor(MomentFamily.songHot100ClimbRun),
        MomentPublisher.sonusDaily,
      );
    });

    test('SN-50 chart jumps: the approved revisions render exactly', () {
      final facts = MomentFacts(
        chartType: ChartType.songs,
        weekly: true,
        refined: true,
        title: 'Paper Moon',
        artist: 'Mira Vale',
        rank: 48,
        previousRank: 80,
        jump: const ChartJumpFacts(fromRank: 90, toRank: 48, weeks: 3),
      );
      String line(MomentFamily family, String id) => MomentHeadlines.of(
        family,
      ).singleWhere((v) => v.id == id).build(facts);

      // CJ-010 and CJ-011.
      expect(
        line(MomentFamily.songHot100MajorJump, 'song-jump-p4'),
        '"Paper Moon" by Mira Vale soars 32 places to #48 on the Sonus '
        'Hot 100.',
      );
      expect(
        line(MomentFamily.songHot100MajorJump, 'song-jump-p5'),
        'From #80 to #48: "Paper Moon" makes a major jump on the Sonus '
        'Hot 100.',
      );
      // CJ-001 and CJ-006, as approved.
      expect(
        line(MomentFamily.songHot100MajorJump, 'song-jump-d1'),
        '"Paper Moon" by Mira Vale jumps 32 places on the weekly Sonus Hot '
        '100, from #80 to #48.',
      );
      expect(
        line(MomentFamily.songHot100MajorJump, 'song-jump-d6'),
        'Mira Vale\'s "Paper Moon" gains 32 places on the weekly Sonus Hot '
        '100 and reaches #48.',
      );
      // CJ-028, and the run facts of CJ-020.
      expect(
        line(MomentFamily.songHot100ClimbRun, 'song-run-p3'),
        'Up, up, up! "Paper Moon" by Mira Vale climbs for 3 straight weeks, '
        'reaching #48 on the Sonus Hot 100.',
      );
      expect(
        line(MomentFamily.songHot100ClimbRun, 'song-run-d1'),
        '"Paper Moon" by Mira Vale has climbed the weekly Sonus Hot 100 for 3 '
        'weeks in a row, from #90 to #48.',
      );
    });

    test('SN-50 release safety: only approved families can publish', () {
      expect(
        MomentHeadlines.approvedFamilies,
        // App Update 1.1 chronicle families are written by MomentChronicle,
        // never from the catalog, and are approved with the update.
        // App Update 1.6: Sonus Base tells its own published posts, never
        // from the catalog.
        MomentFamily.values
            .where(
              (family) =>
                  !family.isChronicle && family != MomentFamily.sonusBase,
            )
            .toSet()
            .difference(stillDraftFamilies),
      );
      expect(MomentHeadlines.approvedFamilies, containsAll(chartJumpFamilies));
    });

    test('Bubbling Under keeps its real position: #106, never #6', () {
      final facts = fullFacts(MomentFamily.songBubblingUnderDebut);
      for (final variant in MomentHeadlines.of(
        MomentFamily.songBubblingUnderDebut,
      )) {
        final text = variant.build(facts);
        expect(text, contains('#106'), reason: text);
        expect(text, contains('Sonus Bubbling Under'), reason: text);
        expect(text, isNot(contains('#6 ')));
      }
    });

    test('singular and plural streams', () {
      expect(MomentFacts.streamCount(1), '1 stream');
      expect(MomentFacts.streamCount(2), '2 streams');
      expect(MomentFacts.streamCount(25000), '25,000 streams');
      expect(MomentFacts.ordinalWord(3), 'third');
      expect(MomentFacts.ordinalWord(21), '21st');
      expect(MomentFacts.ordinalWord(12), '12th');
    });
  });

  group('the desk', () {
    final lookups = FakeLookups(
      artists: {'artist-a': 'Name artist-a', 'artist-b': 'Name artist-b'},
    );
    MomentEditorialDesk desk({int minor = 3}) =>
        MomentEditorialDesk(lookups: lookups, minorStoriesPerDay: minor);

    test('a headline that needs a fact is never chosen without it', () {
      // No previous rank, no rival, no streams: only plain headlines fit.
      final stories = desk().compose(
        items([
          event(
            ChartMomentEventType.firstNumberOne,
            entity: song('s1'),
            rank: 1,
            threshold: 1,
          ),
        ]),
      );
      final story = stories.single;
      final variant = MomentHeadlines.of(
        story.family,
      ).firstWhere((v) => v.id == story.variantId);
      expect(variant.requires, isNot(contains(MomentFact.rival)));
      expect(variant.requires, isNot(contains(MomentFact.previousRank)));
      expect(variant.requires, isNot(contains(MomentFact.streams)));
      expect(story.headline, contains('#1'));
    });

    test('the same feed composes to the same stories, every time', () {
      final feed = items([
        for (var i = 0; i < 6; i++)
          event(
            ChartMomentEventType.debut,
            entity: song('s$i'),
            source: 'play-$i',
            rank: 5 + i,
            streams: 1,
            at: DateTime.utc(2026, 10, 26, 10, i),
          ),
      ]);
      final first = desk().compose(feed);
      final again = desk().compose(feed);
      expect(
        [for (final s in again) (s.id, s.publisher, s.headline, s.body)],
        [for (final s in first) (s.id, s.publisher, s.headline, s.body)],
      );
    });

    test('a newer story never rewrites the ones before it', () {
      final older = [
        for (var i = 0; i < 4; i++)
          event(
            ChartMomentEventType.newPeak,
            entity: song('s$i'),
            source: 'play-$i',
            rank: 9,
            previousRank: 12,
            previousPeak: 12,
            threshold: 10,
            streams: 9,
            at: DateTime.utc(2026, 10, 26, 10, i),
          ),
      ];
      final before = {
        for (final s in desk().compose(items(older))) s.id: s.headline,
      };
      final after = {
        for (final s in desk().compose(
          items([
            ...older,
            event(
              ChartMomentEventType.newPeak,
              entity: song('s9'),
              source: 'play-9',
              rank: 4,
              previousRank: 8,
              previousPeak: 8,
              threshold: 5,
              streams: 30,
              at: DateTime.utc(2026, 10, 26, 11),
            ),
          ]),
        ))
          s.id: s.headline,
      };
      for (final MapEntry(key: id, value: headline) in before.entries) {
        expect(after[id], headline, reason: id);
      }
    });

    test('adjacent stories never share a headline when another fits', () {
      final feed = items([
        for (var i = 0; i < 24; i++)
          event(
            ChartMomentEventType.newPeak,
            entity: song('s$i'),
            source: 'play-$i',
            rank: 9,
            previousRank: 12,
            previousPeak: 12,
            threshold: 10,
            streams: 9,
            at: DateTime.utc(2026, 10, 26, 8, i),
          ),
      ]);
      final stories = desk().compose(feed);
      for (var i = 1; i < stories.length; i++) {
        expect(
          stories[i].variantId,
          isNot(stories[i - 1].variantId),
          reason: 'stories ${i - 1} and $i',
        );
      }
      expect(
        {for (final s in stories) s.publisher},
        MomentPublisher.chartDesks.toSet(),
        reason: 'both publishers write',
      );
    });

    test('minor stories are capped per day, keeping the first ones', () {
      final feed = items([
        for (var i = 0; i < 6; i++)
          event(
            ChartMomentEventType.debut,
            entity: song('s$i'),
            source: 'play-$i',
            rank: 150 + i,
            streams: 1,
            at: DateTime.utc(2026, 10, 26, 10, i),
          ),
      ]);
      final stories = desk(minor: 3).compose(feed);
      expect(stories, hasLength(3));
      expect(
        {for (final s in stories) s.item.entity.entityId},
        {'s0', 's1', 's2'},
      );
      expect(stories.first.headline, contains('Sonus Bubbling Under'));
    });

    test('one play\'s facts make one story: the career fact leads', () {
      final stories = desk().compose(
        items([
          event(
            ChartMomentEventType.firstNumberOne,
            entity: song('s1', artist: 'artist-b'),
            rank: 1,
            previousRank: 4,
            threshold: 1,
            streams: 20,
            related: song('s0'),
          ),
          event(
            ChartMomentEventType.artistFirstNumberOneSong,
            entity: song('s1', artist: 'artist-b'),
            rank: 1,
            threshold: 1,
            milestone: 1,
          ),
          event(
            ChartMomentEventType.artistBecomesTopArtist,
            entity: artistEntity('artist-b'),
            threshold: 1,
            streams: 40,
            related: artistEntity('artist-a'),
          ),
        ]),
      );
      final story = stories.single;
      expect(story.family, MomentFamily.artistFirstNumberOne);
      expect(story.headline, contains('#1'));
      expect(
        story.headline,
        contains('"Song s0"'),
        reason: 'names who it passed',
      );
      expect(
        story.body,
        contains('The same stream makes Name artist-b your #1 artist'),
      );
    });

    test('supporting text never repeats itself or the headline', () {
      final stories = desk().compose(
        items([
          for (var i = 0; i < 12; i++)
            event(
              ChartMomentEventType.newPeak,
              entity: song('s$i'),
              source: 'play-$i',
              rank: 2,
              previousRank: 3,
              previousPeak: 3,
              threshold: 2,
              streams: 6,
              at: DateTime.utc(2026, 10, 26, 9, i),
            ),
        ]),
      );
      for (final story in stories) {
        final body = story.body ?? '';
        expect(
          RegExp('The song').allMatches(body).length,
          lessThanOrEqualTo(1),
          reason: body,
        );
        if (story.headline.contains('#3')) {
          expect(body, isNot(contains('#3')), reason: story.headline);
        }
      }
    });

    test('weekly movement is not news; the week\'s biggest gainer is', () {
      final weekly = [
        event(
          ChartMomentEventType.rankRise,
          entity: song('small'),
          scope: ChartMomentScope.finalized,
          source: 'week',
          rank: 40,
          previousRank: 45,
        ),
        event(
          ChartMomentEventType.rankRise,
          entity: song('big'),
          scope: ChartMomentScope.finalized,
          source: 'week',
          rank: 12,
          previousRank: 60,
        ),
        event(
          ChartMomentEventType.rankFall,
          entity: song('down'),
          scope: ChartMomentScope.finalized,
          source: 'week',
          rank: 50,
          previousRank: 20,
        ),
      ];
      final stories = desk().compose(items(weekly));
      expect(stories.single.item.entity.entityId, 'big');
      expect(stories.single.family, MomentFamily.songBiggestGainer);
      expect(stories.single.headline, contains('#12'));
    });

    test('a release story names its format', () {
      final stories =
          MomentEditorialDesk(
            lookups: FakeLookups(
              artists: {'artist-a': 'Name artist-a'},
              formats: {'r1': ReleaseFormat.ep},
            ),
          ).compose(
            items([
              for (var i = 0; i < 12; i++)
                event(
                  ChartMomentEventType.debut,
                  entity: release('r1'),
                  chartType: ChartType.albums,
                  source: 'p$i',
                  rank: 4,
                  streams: 3,
                ),
            ]),
          );
      expect(stories.first.facts.releaseWord, 'EP');
      expect(stories.first.headline, isNot(contains(' album ')));
    });

    test('a song story names its release correctly: Single, EP, Album, or '
        'Release while unconfirmed', () {
      MomentFacts factsFor(ReleaseFormat? format) => MomentFacts.of(
        items([
          event(
            ChartMomentEventType.debut,
            entity: song('s1'),
            rank: 4,
            streams: 3,
          ),
        ]).single,
        FakeLookups(songFormats: {'s1': format}),
      );

      expect(factsFor(ReleaseFormat.single).releaseLabel, 'Single');
      expect(factsFor(ReleaseFormat.ep).releaseLabel, 'EP');
      expect(factsFor(ReleaseFormat.album).releaseLabel, 'Album');
      expect(factsFor(null).releaseLabel, 'Release');

      // "From <album>" is only said of a song on an EP or album.
      expect(
        factsFor(ReleaseFormat.single).available,
        isNot(contains(MomentFact.album)),
      );
      expect(
        factsFor(ReleaseFormat.album).available,
        contains(MomentFact.album),
      );
    });

    test('a release whose format is unconfirmed is a "release", never an '
        '"album"', () {
      final facts = MomentFacts.of(
        items([
          event(
            ChartMomentEventType.debut,
            entity: release('r1'),
            chartType: ChartType.albums,
            rank: 4,
            streams: 3,
          ),
        ]).single,
        FakeLookups(formats: {'r1': null}),
      );
      expect(facts.releaseWord, 'release');
      expect(facts.releaseLabel, 'Release');
    });
  });

  group('supporting text and grammar', () {
    MomentEditorialDesk desk() => MomentEditorialDesk(
      lookups: FakeLookups(artists: {'artist-a': 'Name artist-a'}),
      minorStoriesPerDay: 1000,
    );

    test('a rank before this stream that was also the best is said once', () {
      final stories = desk().compose(
        items([
          for (var i = 0; i < 12; i++)
            event(
              ChartMomentEventType.newPeak,
              entity: song('s$i'),
              source: 'play-$i',
              rank: 3,
              previousRank: 4,
              previousPeak: 4,
              threshold: 3,
              streams: 2,
              at: DateTime.utc(2026, 10, 26, 9, i),
            ),
        ]),
      );
      for (final story in stories) {
        final body = story.body ?? '';
        expect(
          RegExp('#4').allMatches('${story.headline} $body').length,
          lessThanOrEqualTo(1),
          reason: '${story.headline} | $body',
        );
      }
    });

    test('a first stream is never the whole supporting paragraph', () {
      final stories = desk().compose(
        items([
          for (var i = 0; i < 12; i++)
            event(
              ChartMomentEventType.debut,
              entity: song('s$i'),
              source: 'play-$i',
              rank: 20 + i,
              streams: 1,
              at: DateTime.utc(2026, 10, 26, 9, i),
            ),
        ]),
      );
      for (final story in stories) {
        expect(story.body ?? '', isNot(contains('1 stream')));
      }
    });

    test('SN-49: a small count is never quoted, in any headline or line', () {
      final events = [
        for (var i = 0; i < 24; i++)
          event(
            i.isEven
                ? ChartMomentEventType.firstNumberOne
                : ChartMomentEventType.debut,
            entity: song('s$i'),
            source: 'play-$i',
            rank: i.isEven ? 1 : 4,
            threshold: i.isEven ? 1 : null,
            streams: 1 + i % (MomentFacts.notableStreams - 1),
            at: DateTime.utc(2026, 10, 26, 9, i),
          ),
      ];
      final stories = desk().compose(items(events));
      expect(stories, hasLength(events.length));
      for (final story in stories) {
        final text = '${story.headline} ${story.body ?? ''}';
        expect(text, isNot(matches(RegExp(r'\b\d+ streams?\b'))), reason: text);
      }
    });

    test('SN-49: a notable count can still be quoted', () {
      final quoted = <String>[];
      final stories = desk().compose(
        items([
          for (var i = 0; i < 24; i++)
            event(
              ChartMomentEventType.debut,
              entity: song('s$i'),
              source: 'play-$i',
              rank: 4,
              streams: MomentFacts.notableStreams + i,
              at: DateTime.utc(2026, 10, 26, 9, i),
            ),
        ]),
      );
      for (final story in stories) {
        final text = '${story.headline} ${story.body ?? ''}';
        if (RegExp(r'\b\d+ streams\b').hasMatch(text)) quoted.add(text);
      }
      expect(quoted, isNotEmpty);
    });

    test('ordinals take the right article', () {
      expect(MomentFacts.withArticle('second'), 'a second');
      expect(MomentFacts.withArticle('eighth'), 'an eighth');
      expect(MomentFacts.withArticle('eleventh'), 'an eleventh');
      expect(MomentFacts.withArticle('11th'), 'an 11th');
      expect(MomentFacts.withArticle('18th'), 'an 18th');
      expect(MomentFacts.withArticle('80th'), 'an 80th');
      expect(MomentFacts.withArticle('12th'), 'a 12th');
      expect(MomentFacts.withArticle('100th'), 'a 100th');
      for (final family in MomentFamily.values) {
        for (final variant in MomentHeadlines.of(family)) {
          final text = variant.build(fullFacts(family));
          expect(
            text,
            isNot(matches(RegExp(r'ba (eighth|eleventh|8|11th|18th)'))),
          );
        }
      }
    });
  });

  group('pictures match the headline', () {
    final lookups = FakeLookups(
      artists: {
        'artist-a': 'Name artist-a',
        'artist-b': 'Name artist-b',
        'guest': 'Guest Star',
      },
      featured: {
        'duet': ['Guest Star'],
        'posse': ['Guest Star', 'Someone Else'],
      },
      covers: {
        's1': '/covers/s1.jpg',
        's0': '/covers/s0.jpg',
        'duet': '/covers/duet.jpg',
        'posse': '/covers/posse.jpg',
        'r1': '/covers/r1.jpg',
        'r0': '/covers/r0.jpg',
      },
      portraits: {
        'artist-a': '/portraits/a.jpg',
        'artist-b': '/portraits/b.jpg',
        'guest': '/portraits/guest.jpg',
      },
    );
    MomentStory compose(List<ChartMomentEvent> events) =>
        MomentEditorialDesk(lookups: lookups).compose(items(events)).single;

    void expectImage(
      MomentImage? image,
      MomentImageKind kind,
      String entityId,
      String? path,
    ) {
      expect(image, isNotNull);
      expect(image!.kind, kind);
      expect(image.entityId, entityId);
      expect(image.path, path);
    }

    test('song story: song cover, then its artist', () {
      final story = compose([
        event(ChartMomentEventType.debut, entity: song('s1'), rank: 30),
      ]);
      expect(story.visual.layout, MomentVisualLayout.songAndArtist);
      expectImage(
        story.visual.left,
        MomentImageKind.cover,
        's1',
        '/covers/s1.jpg',
      );
      expectImage(
        story.visual.right,
        MomentImageKind.portrait,
        'artist-a',
        '/portraits/a.jpg',
      );
    });

    test('release story: release cover, then its owner', () {
      final story = compose([
        event(
          ChartMomentEventType.debut,
          entity: release('r1'),
          chartType: ChartType.albums,
          rank: 5,
        ),
      ]);
      expect(story.visual.layout, MomentVisualLayout.releaseAndOwner);
      expectImage(
        story.visual.left,
        MomentImageKind.cover,
        'r1',
        '/covers/r1.jpg',
      );
      expectImage(
        story.visual.right,
        MomentImageKind.portrait,
        'artist-a',
        '/portraits/a.jpg',
      );
    });

    test('artist passes artist: both portraits, in headline order', () {
      final story = compose([
        event(
          ChartMomentEventType.artistBecomesTopArtist,
          entity: artistEntity('artist-b'),
          threshold: 1,
          related: artistEntity('artist-a'),
        ),
      ]);
      expect(story.visual.layout, MomentVisualLayout.artistAndArtist);
      expectImage(
        story.visual.left,
        MomentImageKind.portrait,
        'artist-b',
        '/portraits/b.jpg',
      );
      expectImage(
        story.visual.right,
        MomentImageKind.portrait,
        'artist-a',
        '/portraits/a.jpg',
      );
      expect(
        story.headline.indexOf('Name artist-b'),
        lessThan(story.headline.indexOf('Name artist-a')),
      );
    });

    test('song passes song: both covers', () {
      final story = compose([
        event(
          ChartMomentEventType.firstNumberOne,
          entity: song('s1', artist: 'artist-b'),
          rank: 1,
          previousRank: 2,
          threshold: 1,
          related: song('s0'),
        ),
      ]);
      expect(story.visual.layout, MomentVisualLayout.songAndSong);
      expectImage(
        story.visual.left,
        MomentImageKind.cover,
        's1',
        '/covers/s1.jpg',
      );
      expectImage(
        story.visual.right,
        MomentImageKind.cover,
        's0',
        '/covers/s0.jpg',
      );
    });

    test('release passes release: both covers', () {
      final story = compose([
        event(
          ChartMomentEventType.firstNumberOne,
          entity: release('r1', artist: 'artist-b'),
          chartType: ChartType.albums,
          rank: 1,
          previousRank: 2,
          threshold: 1,
          related: release('r0'),
        ),
      ]);
      expect(story.visual.layout, MomentVisualLayout.releaseAndRelease);
      expectImage(
        story.visual.left,
        MomentImageKind.cover,
        'r1',
        '/covers/r1.jpg',
      );
      expectImage(
        story.visual.right,
        MomentImageKind.cover,
        'r0',
        '/covers/r0.jpg',
      );
    });

    test('a two-artist song: both portraits when the headline names both', () {
      final item = items([
        event(ChartMomentEventType.debut, entity: song('duet'), rank: 8),
      ]).single;
      final facts = MomentFacts.of(item, lookups);
      HeadlineVariant variant(String id) => MomentHeadlines.of(
        MomentFamily.songDebutTop10,
      ).firstWhere((v) => v.id == id);

      // "Song" by artist featuring guest debuts at #8 …
      final both = MomentVisuals.select(
        item: item,
        family: MomentFamily.songDebutTop10,
        facts: facts,
        variant: variant('song-debut-10-d1'),
        lookups: lookups,
      );
      expect(variant('song-debut-10-d1').build(facts), contains('Guest Star'));
      expect(both.layout, MomentVisualLayout.collaboration);
      expectImage(
        both.left,
        MomentImageKind.portrait,
        'artist-a',
        '/portraits/a.jpg',
      );
      expectImage(
        both.right,
        MomentImageKind.portrait,
        'guest',
        '/portraits/guest.jpg',
      );

      // A headline naming only the lead artist shows the song and them.
      final lead = MomentVisuals.select(
        item: item,
        family: MomentFamily.songDebutTop10,
        facts: facts,
        variant: variant('song-debut-10-p2'),
        lookups: lookups,
      );
      expect(
        variant('song-debut-10-p2').build(facts),
        isNot(contains('Guest')),
      );
      expect(lead.layout, MomentVisualLayout.songAndArtist);
    });

    test('three or more artists: the cover alone', () {
      final story = compose([
        event(ChartMomentEventType.debut, entity: song('posse'), rank: 8),
      ]);
      expect(story.visual.layout, MomentVisualLayout.singleCover);
      expectImage(
        story.visual.left,
        MomentImageKind.cover,
        'posse',
        '/covers/posse.jpg',
      );
      expect(story.visual.right, isNull);
    });

    test('artist milestone: one portrait; release milestone: one cover', () {
      final artist = compose([
        event(
          ChartMomentEventType.artistStreamMilestone,
          entity: artistEntity('artist-a'),
          milestone: 100,
          streams: 100,
        ),
      ]);
      expect(artist.visual.layout, MomentVisualLayout.singlePortrait);
      expectImage(
        artist.visual.left,
        MomentImageKind.portrait,
        'artist-a',
        '/portraits/a.jpg',
      );

      final album = compose([
        event(
          ChartMomentEventType.lifetimeStreamMilestone,
          entity: release('r1'),
          chartType: ChartType.albums,
          milestone: 100,
          streams: 100,
        ),
      ]);
      expect(album.visual.layout, MomentVisualLayout.singleCover);
      expectImage(
        album.visual.left,
        MomentImageKind.cover,
        'r1',
        '/covers/r1.jpg',
      );
    });

    test('missing artwork stays missing: never a stand-in picture', () {
      final story = compose([
        event(
          ChartMomentEventType.debut,
          entity: song('unknown', artist: 'nobody'),
          rank: 30,
        ),
      ]);
      expect(story.visual.left.entityId, 'unknown');
      expect(story.visual.left.hasImage, isFalse);
      expect(story.visual.right!.entityId, 'nobody');
      expect(story.visual.right!.hasImage, isFalse);
    });
  });

  group('SN-50 stories', () {
    final activated = ChartMomentRules(
      activatedAtUtc: DateTime.utc(2026, 11, 1),
    );
    final lookups = FakeLookups(
      artists: {'artist-a': 'Name artist-a', 'artist-b': 'Name artist-b'},
    );
    final desk = MomentEditorialDesk(lookups: lookups, rules: activated);
    final before = DateTime.utc(2026, 10, 26, 12);
    final after = DateTime.utc(2026, 11, 3, 12);

    List<MomentStory> debutAndTopArtist(DateTime at) => desk.compose(
      items([
        event(ChartMomentEventType.debut, entity: song('s1'), rank: 30, at: at),
        event(
          ChartMomentEventType.artistBecomesTopArtist,
          entity: artistEntity('artist-a'),
          related: artistEntity('artist-b'),
          rank: 1,
          threshold: 1,
          at: at,
        ),
      ]),
    );

    List<MomentStory> climbWithMilestone(
      int milestone, {
      ChartMomentEventType type = ChartMomentEventType.lifetimeStreamMilestone,
    }) => desk.compose(
      items([
        event(
          ChartMomentEventType.rankRise,
          entity: song('s1'),
          rank: 40,
          previousRank: 80,
          streams: milestone,
          at: after,
        ),
        event(
          type,
          entity: type == ChartMomentEventType.artistStreamMilestone
              ? artistEntity('artist-a')
              : song('s1'),
          milestone: milestone,
          streams: milestone,
          at: after,
        ),
      ]),
    );

    test('F-Q7: a major stream milestone gets its own story beside the '
        "play's other story", () {
      expect(
        climbWithMilestone(1000).map((story) => story.family),
        unorderedEquals([
          MomentFamily.songBigClimb,
          MomentFamily.songStreamMilestone,
        ]),
      );
      expect(
        climbWithMilestone(
          5000,
          type: ChartMomentEventType.artistStreamMilestone,
        ).map((story) => story.family),
        unorderedEquals([
          MomentFamily.songBigClimb,
          MomentFamily.artistStreamMilestone,
        ]),
      );
    });

    test('F-Q7: a smaller stream milestone in the same play is supporting '
        'text, not a story', () {
      final stories = climbWithMilestone(250);

      expect(stories.map((story) => story.family), [MomentFamily.songBigClimb]);
      expect(stories.single.body, contains('250 streams'));
      expect(
        climbWithMilestone(
          500,
          type: ChartMomentEventType.artistStreamMilestone,
        ).map((story) => story.family),
        [MomentFamily.songBigClimb],
      );
    });

    test('F-Q7: 1,000 qualified streams is the first major milestone; '
        'below it is supporting text', () {
      expect(MomentStoryPlanner.majorStreamMilestone, 1000);
      expect(climbWithMilestone(999).map((story) => story.family), [
        MomentFamily.songBigClimb,
      ]);
      expect(
        climbWithMilestone(1000).map((story) => story.family),
        unorderedEquals([
          MomentFamily.songBigClimb,
          MomentFamily.songStreamMilestone,
        ]),
      );
    });

    test('F-Q7: a stream milestone alone is still its own story', () {
      final stories = desk.compose(
        items([
          event(
            ChartMomentEventType.lifetimeStreamMilestone,
            entity: song('s1'),
            milestone: 250,
            streams: 250,
            at: after,
          ),
        ]),
      );

      expect(stories.map((story) => story.family), [
        MomentFamily.songStreamMilestone,
      ]);
    });

    test('one play tells its debut and its new top artist', () {
      expect(
        debutAndTopArtist(after).map((story) => story.family),
        unorderedEquals([MomentFamily.songDebut, MomentFamily.artistTopArtist]),
      );
      // Moments from before the rules keep their single story.
      expect(debutAndTopArtist(before).map((story) => story.family), [
        MomentFamily.artistTopArtist,
      ]);
    });

    test('SN-50 R2: without an activation every story keeps the earlier '
        'rules', () {
      final stories = MomentEditorialDesk(lookups: lookups).compose(
        items([
          event(
            ChartMomentEventType.debut,
            entity: song('s1'),
            rank: 30,
            at: after,
          ),
          event(
            ChartMomentEventType.artistBecomesTopArtist,
            entity: artistEntity('artist-a'),
            related: artistEntity('artist-b'),
            rank: 1,
            threshold: 1,
            at: after,
          ),
        ]),
      );

      expect(stories.map((story) => story.family), [
        MomentFamily.artistTopArtist,
      ]);
      expect(stories.single.facts.refined, isFalse);
    });

    test('a #1 never names the artist passed in the artist ranking as the '
        'displaced song', () {
      final stories = desk.compose(
        items([
          event(
            ChartMomentEventType.firstNumberOne,
            entity: song('s1'),
            rank: 1,
            previousRank: 4,
            previousPeak: 4,
            threshold: 1,
            at: after,
          ),
          event(
            ChartMomentEventType.artistBecomesTopArtist,
            entity: artistEntity('artist-a'),
            related: artistEntity('artist-b'),
            rank: 1,
            threshold: 1,
            at: after,
          ),
        ]),
      );
      final numberOne = stories.singleWhere(
        (story) => story.family == MomentFamily.songFirstNumberOne,
      );
      expect(numberOne.facts.rivalTitle, isNull);
      expect(numberOne.headline, isNot(contains('Name artist-b')));
    });

    test('a displaced #1 with the same artist name but no verified artist '
        'is not named', () {
      final stories = desk.compose(
        items([
          event(
            ChartMomentEventType.firstNumberOne,
            entity: song('s1'),
            rank: 1,
            previousRank: 2,
            previousPeak: 2,
            threshold: 1,
            related: const ChartEntitySnapshot(
              entityId: 's0',
              title: 'Song s0',
              artistName: 'Name artist-a',
            ),
            at: after,
          ),
        ]),
      );
      expect(stories.single.family, MomentFamily.songFirstNumberOne);
      expect(stories.single.facts.rivalTitle, isNull);
    });

    test('F-Q28: an SN-50 story\'s publisher follows its character', () {
      final stories = desk.compose(
        items([
          for (var i = 0; i < 6; i++) ...[
            event(
              ChartMomentEventType.debut,
              entity: song('deep$i'),
              source: 'deep-$i',
              rank: 150,
              at: after.add(Duration(minutes: i)),
            ),
            event(
              ChartMomentEventType.debut,
              entity: song('top$i'),
              source: 'top-$i',
              rank: 4,
              at: after.add(Duration(minutes: 10 + i)),
            ),
          ],
        ]),
      );

      expect(stories, isNotEmpty);
      for (final story in stories) {
        expect(
          story.publisher,
          MomentEditorialDesk.publisherFor(story.family),
          reason: story.family.name,
        );
      }
      expect(
        MomentEditorialDesk.publisherFor(MomentFamily.songBubblingUnderDebut),
        MomentPublisher.sonusDaily,
      );
      expect(
        MomentEditorialDesk.publisherFor(MomentFamily.songDebutTop10),
        MomentPublisher.pulsePop,
      );
    });

    test('F-Q28: earlier stories keep both publishers within one family', () {
      final stories = desk.compose(
        items([
          for (var i = 0; i < 12; i++)
            event(
              ChartMomentEventType.debut,
              entity: song('old$i'),
              source: 'old-$i',
              rank: 4,
              at: before.add(Duration(minutes: i)),
            ),
        ]),
      );

      expect(stories.map((story) => story.publisher).toSet(), {
        MomentPublisher.sonusDaily,
        MomentPublisher.pulsePop,
      });
    });

    test('F-Q23: an artist roundup shows no song rank', () {
      final stories = desk.compose(
        items([
          for (final id in ['r1', 'r2'])
            event(
              ChartMomentEventType.artistSimultaneousThresholdSongs,
              entity: song(id),
              scope: ChartMomentScope.finalized,
              source: 'week',
              rank: id == 'r1' ? 2 : 6,
              threshold: 10,
              milestone: 2,
              at: after,
            ),
        ]),
      );
      final roundup = stories.firstWhere(
        (story) => story.family == MomentFamily.artistSimultaneous,
      );

      expect(roundup.rank, isNull);
    });

    test('F-Q17/C-23: every story uses the current covers, earlier '
        'ones too (approved device QA correction)', () {
      final covered = MomentEditorialDesk(
        lookups: FakeLookups(
          artists: {'artist-a': 'Name artist-a'},
          covers: {'s-new': '/primary.jpg', 's-old': '/primary.jpg'},
          currentCovers: {'s-new': '/deluxe.jpg', 's-old': '/deluxe.jpg'},
        ),
        rules: activated,
      );
      final stories = covered.compose(
        items([
          event(
            ChartMomentEventType.debut,
            entity: song('s-new'),
            source: 'new',
            rank: 30,
            at: after,
          ),
          event(
            ChartMomentEventType.debut,
            entity: song('s-old'),
            source: 'old',
            rank: 30,
            at: before,
          ),
        ]),
      );
      final byEntity = {
        for (final story in stories) story.item.entity.entityId: story,
      };

      expect(byEntity['s-new']!.visual.left.path, '/deluxe.jpg');
      expect(byEntity['s-old']!.visual.left.path, '/deluxe.jpg');
    });
  });
}

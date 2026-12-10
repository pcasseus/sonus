// App Update 1.5 milestone records (owner approval 2026-12-09): every
// approved line word for word, its placeholders ({n}, {ordinal}, {time},
// {edition}, {label}, {release}, {trackCount}, {previousWork}), the
// approved badges, and how the desk tells a record beside the play's
// other stories without hiding or re-wording any of them.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/data/mappers/chart_moment_event_row_mapper.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/moments/milestone_record_fact.dart';
import 'package:sonus_next/features/charts/presentation/editorial/milestone_record_stories.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_category.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_headlines.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_visuals.dart';
import 'package:sonus_next/features/charts/presentation/news/moment_story_format.dart';

import 'moment_editorial_test.dart' as fixtures;

// The same chart week and play time as the shared fixtures' events.
final _week = DateTime.utc(2026, 10, 25);
final _at = DateTime.utc(2026, 10, 26, 12);

ChartEntitySnapshot _song(String id, String title) => ChartEntitySnapshot(
  entityId: id,
  title: title,
  artistId: 'ayo',
  artistName: 'Ayo Nova',
  albumTitle: 'Locket',
);

const _standard = ChartEntitySnapshot(
  entityId: 'locket-standard',
  title: 'Locket (Standard)',
  artistId: 'ayo',
  artistName: 'Ayo Nova',
  albumTitle: 'Locket',
);
const _deluxe = ChartEntitySnapshot(
  entityId: 'locket-deluxe',
  title: 'Locket (Deluxe)',
  artistId: 'ayo',
  artistName: 'Ayo Nova',
  albumTitle: 'Locket',
);
const _deluxeExtras = ChartEntitySnapshot(
  entityId: 'locket-deluxe',
  title: 'Deluxe',
  artistId: 'ayo',
  artistName: 'Ayo Nova',
  albumTitle: 'Locket',
);

/// A stored record, as AllTimeMomentService saves it.
ChartMomentEvent record(
  String key,
  ChartMomentEventType type, {
  required ChartEntitySnapshot song,
  ChartEntitySnapshot? related,
  required int n,
  required int count,
  String source = 'play-1',
  DateTime? at,
}) => ChartMomentEvent(
  id: key,
  deduplicationKey: key,
  sourceId: source,
  chartType: ChartType.songs,
  scope: ChartMomentScope.allTime,
  eventType: type,
  entity: song,
  relatedEntity: related,
  weekStartUtc: _week,
  weekEndUtc: _week.add(const Duration(days: 7)),
  occurredAt: at ?? _at,
  createdAt: _at,
  qualifiedStreamCount: count,
  milestoneValue: n,
);

ChartMomentEvent edition(
  ChartEntitySnapshot set,
  String song,
  int n,
  int ordinal,
  int trackCount, {
  bool exclusive = false,
  String source = 'play-1',
}) => record(
  'alltime|editions|${exclusive ? 'exclusiveTrackMilestone' : 'trackMilestone'}'
  '|${set.entityId}|$n|$ordinal',
  ChartMomentEventType.editionTrackMilestone,
  song: _song('s-$song', song),
  related: set,
  n: n,
  count: trackCount,
  source: source,
);

ChartMomentEvent completion(
  ChartEntitySnapshot set,
  String song,
  int n,
  int trackCount, {
  bool exclusive = false,
  String source = 'play-1',
}) => record(
  'alltime|editions|${exclusive ? 'exclusiveComplete' : 'editionComplete'}'
  '|${set.entityId}|$n',
  ChartMomentEventType.editionComplete,
  song: _song('s-$song', song),
  related: set,
  n: n,
  count: trackCount,
  source: source,
);

ChartMomentEvent speed(
  String song,
  int n,
  Duration elapsed, {
  String? beat,
  String source = 'play-1',
}) => record(
  'alltime|artists|fastestToStreams|ayo|$n|s-$song',
  ChartMomentEventType.artistFastestToStreams,
  song: _song('s-$song', song),
  related: beat == null ? null : _song('s-$beat', beat),
  n: n,
  count: elapsed.inSeconds,
  source: source,
);

final _lookups = fixtures.FakeLookups(artists: {'ayo': 'Ayo Nova'});

List<MomentStory> compose(
  List<ChartMomentEvent> events, {
  ChartMomentRules rules = ChartMomentRules.legacy,
}) => MomentEditorialDesk(
  lookups: _lookups,
  rules: rules,
).compose(fixtures.items(events));

MomentStory tell(ChartMomentEvent event) => compose([event]).single;

void main() {
  group('the approved lines (2026-12-09), word for word', () {
    test('only the nine approved lines, all Sonus Daily', () {
      expect(
        [for (final line in MilestoneRecordHeadlines.lines) line.id],
        [
          'ED-d1',
          'ED-d2',
          'EC-d1',
          'EC-d2',
          'EX-d1',
          'EX-d2',
          'EXC-d1',
          'FR-d1',
          'FR-d2',
        ],
      );
      expect(MilestoneRecordHeadlines.publisher, MomentPublisher.sonusDaily);
    });

    test('ED-d1: the first track on an edition', () {
      final story = tell(edition(_standard, 'Silver Thread', 25, 1, 11));
      expect(story.variantId, 'ED-d1');
      expect(
        story.headline,
        '"Silver Thread" is the first track on Locket (Standard) to reach 25 '
        'streams.',
      );
      expect(story.family, MomentFamily.editionMilestone);
      expect(story.status, 'EDITION MILESTONE');
    });

    test('ED-d2: every later track but the final, ordinals in words to '
        'tenth, then figures', () {
      for (final (ordinal, word) in const [
        (2, 'second'),
        (3, 'third'),
        (10, 'tenth'),
        (11, '11th'),
        (12, '12th'),
        (13, '13th'),
        (21, '21st'),
        (22, '22nd'),
        (23, '23rd'),
      ]) {
        final story = tell(edition(_deluxe, 'Small Hours', 50, ordinal, 40));
        expect(story.variantId, 'ED-d2');
        expect(
          story.headline,
          '"Small Hours" is the $word track on Locket (Deluxe) to reach 50 '
          'streams.',
        );
      }
    });

    test('EC-d1 and EC-d2: the completion, told once, picked by the '
        "story's id, the same every time", () {
      final texts = <String, String>{};
      for (var i = 0; i < 12; i++) {
        final event = completion(
          _standard,
          'The Long Way Home',
          25,
          11,
          source: 'play-$i',
        );
        final story = tell(event);
        expect(story.family, MomentFamily.editionComplete);
        expect(story.status, 'EDITION COMPLETE');
        expect(tell(event).headline, story.headline);
        texts[story.variantId] = story.headline;
      }
      expect(texts, {
        'EC-d1':
            'Every track on Locket (Standard) has now reached 25 streams, '
            'completed by "The Long Way Home".',
        'EC-d2':
            'With "The Long Way Home" at 25 streams, all 11 tracks on Locket '
            '(Standard) have reached the mark.',
      });
      // No other completion wording (the proposed "Clean sweep!" lines
      // were not adopted).
      expect(texts.values.join(), isNot(contains('Clean sweep')));
    });

    test('two completions in a row never read alike', () {
      final stories = compose([
        completion(_standard, 'The Long Way Home', 25, 11, source: 'p-1'),
        completion(
          _deluxe,
          'Silver Thread (Live at the Harbour Hall)',
          25,
          15,
          source: 'p-2',
        ),
      ]);
      expect(stories, hasLength(2));
      expect(stories.first.variantId, isNot(stories.last.variantId));
    });

    test('EX-d1, EX-d2 and EXC-d1: the Deluxe-exclusive tracks', () {
      final first = tell(
        edition(_deluxeExtras, 'Open Locket', 25, 1, 4, exclusive: true),
      );
      expect(first.variantId, 'EX-d1');
      expect(
        first.headline,
        '"Open Locket" is the first of the 4 Deluxe-exclusive tracks from '
        'Locket to reach 25 streams.',
      );
      final second = tell(
        edition(_deluxeExtras, 'Late Bloom', 25, 2, 4, exclusive: true),
      );
      expect(second.variantId, 'EX-d2');
      expect(
        second.headline,
        '"Late Bloom" is the second Deluxe-exclusive track from Locket to '
        'reach 25 streams.',
      );
      final done = tell(
        completion(_deluxeExtras, 'Clasp (Acoustic)', 25, 4, exclusive: true),
      );
      expect(done.variantId, 'EXC-d1');
      expect(
        done.headline,
        'All 4 Deluxe-exclusive tracks from Locket have now reached 25 '
        'streams, completed by "Clasp (Acoustic)".',
      );
      for (final story in [first, second, done]) {
        expect(story.family, MomentFamily.deluxeExtras);
        expect(story.status, 'DELUXE EXTRAS');
      }
    });

    test('FR-d1: the first song sets the benchmark and is told', () {
      final story = tell(speed('Late Bloom', 25, const Duration(days: 3)));
      expect(story.variantId, 'FR-d1');
      expect(
        story.headline,
        '"Late Bloom" is the fastest Ayo Nova song to reach 25 streams, '
        'within 3 days of its first play.',
      );
      expect(story.family, MomentFamily.artistSpeedRecord);
      expect(story.status, 'SPEED RECORD');
    });

    test('FR-d2: a later, faster song, naming the one it beat', () {
      final story = tell(
        speed(
          'Night Swim',
          50,
          const Duration(days: 1, hours: 20),
          beat: 'Open Locket',
        ),
      );
      expect(story.variantId, 'FR-d2');
      expect(
        story.headline,
        '"Night Swim" reaches 50 streams within 44 hours of its first play, '
        'a new record for Ayo Nova, ahead of "Open Locket".',
      );
      // Both songs pictured, as the line names both.
      expect(story.visual.layout, MomentVisualLayout.songAndSong);
      expect(story.visual.right!.entityId, 's-Open Locket');
    });

    test('large milestones keep thousands separators: no maximum', () {
      expect(
        tell(edition(_standard, 'Silver Thread', 650, 1, 11)).headline,
        '"Silver Thread" is the first track on Locket (Standard) to reach 650 '
        'streams.',
      );
      expect(
        tell(speed('Silver Thread', 1050, const Duration(days: 40))).headline,
        '"Silver Thread" is the fastest Ayo Nova song to reach 1,050 '
        'streams, within 40 days of its first play.',
      );
      expect(
        tell(
          completion(_deluxe, 'Late Bloom', 12500, 1200, source: 'p-big'),
        ).headline,
        anyOf(
          'Every track on Locket (Deluxe) has now reached 12,500 streams, '
              'completed by "Late Bloom".',
          'With "Late Bloom" at 12,500 streams, all 1,200 tracks on Locket '
              '(Deluxe) have reached the mark.',
        ),
      );
    });
  });

  group('{time}', () {
    test('whole days from 2 days, otherwise hours from 2 hours, otherwise '
        'minutes; rounded up; never 0', () {
      for (final (elapsed, text) in [
        (Duration.zero, '1 minute'),
        (const Duration(seconds: 59), '1 minute'),
        (const Duration(minutes: 1), '1 minute'),
        (const Duration(minutes: 1, seconds: 1), '2 minutes'),
        (const Duration(minutes: 12), '12 minutes'),
        (const Duration(hours: 1, minutes: 59, seconds: 30), '120 minutes'),
        (const Duration(hours: 2), '2 hours'),
        (const Duration(hours: 2, seconds: 1), '3 hours'),
        (const Duration(hours: 47, minutes: 59), '48 hours'),
        (const Duration(days: 2), '2 days'),
        (const Duration(days: 2, seconds: 1), '3 days'),
        (const Duration(days: 12), '12 days'),
        (const Duration(days: 400), '400 days'),
      ]) {
        expect(
          MilestoneRecordHeadlines.time(elapsed),
          text,
          reason: '$elapsed',
        );
      }
    });
  });

  group('the card', () {
    test('a Milestones spotlight led by the stream milestone, with the '
        'approved badge and the streaming kicker', () {
      for (final (event, category, status) in [
        (
          edition(_standard, 'Silver Thread', 25, 1, 11),
          MomentCategory.milestones,
          'EDITION MILESTONE',
        ),
        (
          completion(_standard, 'The Long Way Home', 25, 11),
          MomentCategory.milestones,
          'EDITION COMPLETE',
        ),
        (
          edition(_deluxeExtras, 'Open Locket', 25, 1, 4, exclusive: true),
          MomentCategory.milestones,
          'DELUXE EXTRAS',
        ),
        (
          speed('Late Bloom', 1050, const Duration(days: 3)),
          MomentCategory.artists,
          'SPEED RECORD',
        ),
      ]) {
        final story = tell(event);
        expect(MomentCategory.of(story.family), category);
        expect(MomentStoryFormat.of(story), MomentStoryFormat.spotlight);
        expect(MomentKind.of(story), MomentKind.milestone);
        expect(story.kicker, 'Streaming milestone');
        expect(story.publisher, MomentPublisher.sonusDaily);
        expect(story.rank, isNull);
        final value = event.milestoneValue!;
        expect(
          [for (final b in MomentBadge.of(story)) b.label],
          [value == 1050 ? '1,050 STREAMS' : '$value STREAMS', status],
        );
        expect(
          MomentSpotlightNumber.of(story)!.value,
          value == 1050 ? '1,050' : '$value',
        );
        // The count stored beside N is never told as streams.
        expect(story.facts.streams, isNull);
        expect(story.body ?? '', isNot(contains('streams on Sonus')));
      }
    });

    test('an edition story pictures the song and its artist, never the '
        'edition as a rival', () {
      final story = tell(edition(_standard, 'Silver Thread', 25, 2, 11));
      expect(story.visual.layout, MomentVisualLayout.songAndArtist);
      expect(story.facts.rivalTitle, isNull);
    });
  });

  group('beside the play\'s other stories', () {
    ChartMomentEvent songMilestone() => fixtures.event(
      ChartMomentEventType.lifetimeStreamMilestone,
      entity: _song('s-Open Locket', 'Open Locket'),
      milestone: 25,
      streams: 25,
      at: _at,
    );

    for (final (name, rules) in [
      ('earlier rules', ChartMomentRules.legacy),
      ('refined rules', ChartMomentRules(activatedAtUtc: DateTime.utc(2026))),
      ('chronicle', ChartMomentRules(chronicleFromUtc: DateTime.utc(2026))),
    ]) {
      test('$name: the song milestone and every record of the same play are '
          'each told; the milestone reads as it does alone', () {
        final alone = compose([songMilestone()], rules: rules);
        expect(alone, hasLength(1));
        final told = compose([
          songMilestone(),
          edition(_deluxe, 'Open Locket', 25, 3, 15),
          edition(_deluxeExtras, 'Open Locket', 25, 1, 4, exclusive: true),
          speed('Open Locket', 25, const Duration(minutes: 12), beat: 'Silver'),
        ], rules: rules);
        expect(
          [for (final s in told) s.family],
          [
            MomentFamily.songStreamMilestone,
            MomentFamily.editionMilestone,
            MomentFamily.deluxeExtras,
            MomentFamily.artistSpeedRecord,
          ],
        );
        expect(
          (told.first.id, told.first.headline, told.first.body),
          (alone.single.id, alone.single.headline, alone.single.body),
        );
        // The record's related entity never becomes the play's rival.
        expect(told.first.facts.rivalTitle, isNull);
      });
    }

    test('ids are stable and one per record', () {
      final events = [
        songMilestone(),
        edition(_standard, 'Open Locket', 25, 3, 11),
        edition(_deluxe, 'Open Locket', 25, 3, 15),
      ];
      final first = [for (final s in compose(events)) s.id];
      expect(first.toSet(), hasLength(3));
      expect([for (final s in compose(events.reversed.toList())) s.id], first);
    });

    test('a family not approved is held: nothing told, nothing else '
        'changes', () {
      final split = MilestoneRecordStories.split(
        fixtures.items([
          songMilestone(),
          speed('Open Locket', 25, const Duration(minutes: 12)),
        ]).single,
      );
      expect(MilestoneRecordStories.plan(split), hasLength(1));
      expect(
        MilestoneRecordStories.plan(
          split,
          approved: MomentHeadlines.approvedFamilies.difference({
            MomentFamily.artistSpeedRecord,
          }),
        ),
        isEmpty,
      );
      expect(
        split.core!.events.single.eventType,
        ChartMomentEventType.lifetimeStreamMilestone,
      );
    });
  });

  group('stored records', () {
    test('read back from their row by any build since App Update 1.1; '
        'unknown to Sonus 1.0, they never leave the device', () {
      for (final event in [
        edition(_standard, 'Silver Thread', 650, 2, 11),
        completion(_deluxeExtras, 'Clasp (Acoustic)', 25, 4, exclusive: true),
        speed('Night Swim', 50, const Duration(days: 2), beat: 'Open Locket'),
      ]) {
        final row = ChartMomentEventRowMapper.toRow(event);
        expect(row['threshold'], isNull);
        final back = ChartMomentEventRowMapper.tryFromRow(row)!;
        expect(
          MilestoneRecordFact.of(back)!.threshold,
          MilestoneRecordFact.of(event)!.threshold,
        );
        expect(back.relatedEntity?.title, event.relatedEntity?.title);
        expect(MilestoneRecordFact.localOnlyTypes, contains(event.eventType));
      }
    });

    test('their facts, from the key and the existing columns', () {
      final ordinal = MilestoneRecordFact.of(
        edition(_deluxe, 'Small Hours', 50, 3, 15),
      )!;
      expect(ordinal.kind, MilestoneRecordKind.editionTrack);
      expect(
        (ordinal.threshold, ordinal.ordinal, ordinal.trackCount),
        (50, 3, 15),
      );
      final extra = MilestoneRecordFact.of(
        edition(_deluxeExtras, 'Late Bloom', 25, 2, 4, exclusive: true),
      )!;
      expect(extra.kind, MilestoneRecordKind.exclusiveTrack);
      expect(extra.isExclusive, isTrue);
      final done = MilestoneRecordFact.of(
        completion(_deluxeExtras, 'Clasp', 25, 4, exclusive: true),
      )!;
      expect(done.kind, MilestoneRecordKind.exclusiveComplete);
      expect((done.ordinal, done.trackCount), (4, 4));
      final fast = MilestoneRecordFact.of(
        speed('Night Swim', 50, const Duration(hours: 5)),
      )!;
      expect(fast.kind, MilestoneRecordKind.fastest);
      expect(fast.elapsed, const Duration(hours: 5));
      expect(
        MilestoneRecordFact.of(
          fixtures.event(
            ChartMomentEventType.lifetimeStreamMilestone,
            entity: _song('x', 'X'),
            milestone: 25,
          ),
        ),
        isNull,
      );
    });
  });
}

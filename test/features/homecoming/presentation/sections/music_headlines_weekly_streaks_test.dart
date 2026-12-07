// App Update 1.4 Music Headlines (device refinement): Home shows one story
// per continuing weekly run (unbroken weeks in a zone, straight Hot 100
// climbs, a sweep's straight weeks), read from stored facts only, and a
// weekly story's dateline names its week compactly ("Week of Nov 22–28")
// while screen readers hear the full period. Presentation only: the shared
// stories are never changed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/services/home_headline_streaks.dart';
import 'package:sonus_next/features/homecoming/application/services/home_headlines_adapter.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/music_headline_qualifier.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/music_headlines_section.dart';

import '../../support/headline_streak_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_test_fonts.dart';
import '../../support/shown_text_finder.dart';

final DateTime _now = DateTime.utc(2026, 12, 5, 11);
DateTime _utc(DateTime instant) => instant;

/// Sundays of 2026: the chart weeks start at local Sunday midnight.
final DateTime _oct25 = DateTime.utc(2026, 10, 25);
final DateTime _nov1 = DateTime.utc(2026, 11, 1);
final DateTime _nov8 = DateTime.utc(2026, 11, 8);
final DateTime _nov15 = DateTime.utc(2026, 11, 15);
final DateTime _nov22 = DateTime.utc(2026, 11, 22);

HomeHeadlineStreak? _of(MomentStory story) =>
    HomeHeadlineStreaks.of(story, toLocal: _utc);

List<MomentStory> _latest(Iterable<MomentStory> stories) =>
    HomeHeadlineStreaks.latestOfEachStreak(stories, toLocal: _utc);

List<String> _ids(Iterable<dynamic> items) => [
  for (final item in items) item.id as String,
];

/// One unbroken run at #1 (from Oct 25) told at week 2 and week 5, one
/// run of straight climbs (from Oct 25) told at weeks 3, 4 and 5, and two
/// stories that are not runs, newest first.
List<MomentStory> _weeklyFeed() => [
  weeksStory('number-one-w5', weekStart: _nov22, weeks: 5),
  climbRunStory('climbs-w5', weekStart: _nov22, weeks: 5),
  plainStory(
    'debut',
    'Ines Vale debuts "Saltwater Static" at #5.',
    at: DateTime.utc(2026, 11, 29, 2),
    entityId: 'song-saltwater-static',
  ),
  climbRunStory('climbs-w4', weekStart: _nov15, weeks: 4),
  climbRunStory('climbs-w3', weekStart: _nov8, weeks: 3),
  weeksStory('number-one-w2', weekStart: _nov1, weeks: 2),
  plainStory(
    'peak',
    '"Overpass" reaches a new peak.',
    at: DateTime.utc(2026, 11, 1, 2),
    entityId: 'song-overpass',
  ),
];

void main() {
  setUpAll(loadHomecomingTestFonts);

  group('the continuing weekly run of a story, from stored facts', () {
    test('weeks in a row at #1: one run from its first week', () {
      final w5 = _of(weeksStory('a', weekStart: _nov22, weeks: 5));
      final w2 = _of(weeksStory('b', weekStart: _nov1, weeks: 2));
      expect(w5, isNotNull);
      expect(w5, w2);
      expect(w5!.runStartDay, _oct25);
      expect(w5.chart, ChartType.songs);
      expect(w5.entityId, 'song-glass-hour');
      expect(w5.family, MomentFamily.songWeeksMilestone);
    });

    test('releases, other zones and the whole chart are runs too', () {
      final album = _of(
        weeksStory(
          'a',
          weekStart: _nov22,
          weeks: 5,
          entityId: 'album-nightglass',
          title: 'Nightglass',
          chartType: ChartType.albums,
        ),
      );
      expect(album!.family, MomentFamily.releaseWeeksMilestone);
      expect(album.runStartDay, _oct25);
      final top10 = _of(
        weeksStory('b', weekStart: _nov22, weeks: 10, threshold: 10),
      );
      expect(top10!.runStartDay, DateTime.utc(2026, 9, 20));
      final chart = _of(
        weeksStory(
          'c',
          weekStart: _nov22,
          weeks: 20,
          threshold: null,
          type: ChartMomentEventType.consecutiveWeeksMilestone,
        ),
      );
      expect(chart!.runStartDay, DateTime.utc(2026, 7, 12));
    });

    test('straight Hot 100 climbs: one run from its first climbing week', () {
      final w5 = _of(climbRunStory('a', weekStart: _nov22, weeks: 5));
      final w3 = _of(climbRunStory('b', weekStart: _nov8, weeks: 3));
      expect(w5, isNotNull);
      expect(w5, w3);
      expect(w5!.runStartDay, _oct25);
      expect(w5.family, MomentFamily.songHot100ClimbRun);
    });

    test('a sweep told as a streak: one run, keyed by the artist', () {
      final w3 = _of(sweepStory('a', weekStart: _nov22, weeks: 3));
      final w2 = _of(
        sweepStory('b', weekStart: _nov15, weeks: 2, leadSongId: 'song-two'),
      );
      expect(w3, isNotNull);
      // The lead song may change; the artist's run does not.
      expect(w3, w2);
      expect(w3!.entityId, 'artist-mira-solenne');
      expect(w3.runStartDay, _nov8);
      expect(w3.family, MomentFamily.artistChartSweep);
    });

    test('total weeks are not a continuing run: never grouped', () {
      for (final type in [
        ChartMomentEventType.totalThresholdWeeksMilestone,
        ChartMomentEventType.totalWeeksMilestone,
      ]) {
        expect(
          _of(weeksStory('t', weekStart: _nov22, weeks: 5, type: type)),
          isNull,
          reason: '$type',
        );
      }
      // A story telling total weeks (its first weeks event, as MomentFacts
      // reads it) is not a run even with a consecutive event after it.
      final total = weeksStory(
        't',
        weekStart: _nov22,
        weeks: 10,
        type: ChartMomentEventType.totalThresholdWeeksMilestone,
        extraEvents: [
          weeksEvent(entityId: 'song-glass-hour', weekStart: _nov22, weeks: 5),
        ],
      );
      expect(_of(total), isNull);
    });

    test('facts that do not match the event: not a run', () {
      final told = weeksStory('a', weekStart: _nov22, weeks: 5);
      MomentStory withFacts({
        bool consecutive = true,
        int? weeks = 5,
        int? threshold = 1,
      }) => streakFixtureStory(
        id: 'x',
        headline: told.headline,
        family: told.family,
        scope: ChartMomentScope.finalized,
        at: told.occurredAt,
        weekStartUtc: _nov22,
        events: told.item.events,
        consecutive: consecutive,
        weeks: weeks,
        threshold: threshold,
      );
      expect(_of(withFacts()), isNotNull);
      expect(_of(withFacts(consecutive: false)), isNull);
      expect(_of(withFacts(weeks: 2)), isNull);
      expect(_of(withFacts(threshold: 10)), isNull);
    });

    test('a new sweep or a climb without its run facts is not a run', () {
      expect(_of(sweepStory('a', weekStart: _nov22, weeks: 1)), isNull);
      final climb = climbRunStory('b', weekStart: _nov22, weeks: 4);
      expect(
        _of(
          streakFixtureStory(
            id: 'b',
            headline: climb.headline,
            family: MomentFamily.songHot100ClimbRun,
            scope: ChartMomentScope.finalized,
            at: climb.occurredAt,
            weekStartUtc: _nov22,
            events: climb.item.events,
          ),
        ),
        isNull,
      );
    });

    test('another chart, subject, achievement or run is another run', () {
      final runs = <HomeHeadlineStreak?>{
        _of(weeksStory('base', weekStart: _nov22, weeks: 5)),
        // Another chart (the release of the same name).
        _of(
          weeksStory(
            'album',
            weekStart: _nov22,
            weeks: 5,
            chartType: ChartType.albums,
          ),
        ),
        // Another song.
        _of(
          weeksStory(
            'song',
            weekStart: _nov22,
            weeks: 5,
            entityId: 'song-overpass',
          ),
        ),
        // Another zone: weeks in the Top 10, not at #1.
        _of(weeksStory('top10', weekStart: _nov22, weeks: 5, threshold: 10)),
        // Another achievement: weeks on the chart.
        _of(
          weeksStory(
            'chart',
            weekStart: _nov22,
            weeks: 5,
            threshold: null,
            type: ChartMomentEventType.consecutiveWeeksMilestone,
          ),
        ),
        // A run that ended and began again: week 2 of a run from Nov 15.
        _of(weeksStory('restart', weekStart: _nov22, weeks: 2)),
        // A climbing run of the same song and weeks.
        _of(
          climbRunStory(
            'climbs',
            weekStart: _nov22,
            weeks: 5,
            entityId: 'song-glass-hour',
          ),
        ),
        // A sweep of another size, from the same week.
        _of(sweepStory('sweep3', weekStart: _nov22, weeks: 3)),
        _of(sweepStory('sweep4', weekStart: _nov22, weeks: 3, tier: 4)),
        // A daily #1 hold of the same song.
        _of(holdStory('daily', day: DateTime.utc(2026, 11, 28), days: 35)),
      };
      expect(runs, hasLength(10));
      expect(runs, isNot(contains(null)));
    });

    test('runs are read in local dates, across a clock change', () {
      // Weeks start at local Sunday midnight: 04:00 UTC in summer time,
      // 05:00 UTC after the clocks go back (Sunday November 1, 2026).
      DateTime eastern(DateTime instant) => instant.subtract(
        instant.isBefore(DateTime.utc(2026, 11, 1, 6))
            ? const Duration(hours: 4)
            : const Duration(hours: 5),
      );
      final summer = weeksStory(
        'w2',
        weekStart: DateTime.utc(2026, 10, 25, 4),
        weeks: 2,
      );
      final winter = weeksStory(
        'w5',
        weekStart: DateTime.utc(2026, 11, 15, 5),
        weeks: 5,
      );
      final a = HomeHeadlineStreaks.of(summer, toLocal: eastern);
      final b = HomeHeadlineStreaks.of(winter, toLocal: eastern);
      expect(a, b);
      expect(a!.runStartDay, DateTime.utc(2026, 10, 18));
      expect(
        _ids(
          HomeHeadlineStreaks.latestOfEachStreak([
            summer,
            winter,
          ], toLocal: eastern),
        ),
        ['w5'],
      );
    });
  });

  group('Home keeps the newest story of each weekly run', () {
    test('older stories of a run are skipped; the rest fill the places', () {
      final feed = _weeklyFeed();
      final headlines = HomeHeadlinesAdapter.headlines(
        feed,
        limit: 4,
        toLocal: _utc,
      );
      expect(_ids(headlines), ['number-one-w5', 'climbs-w5', 'debut', 'peak']);
      // Exactly the stored stories, not copies.
      expect(headlines[0].story, same(feed[0]));
      expect(headlines[1].story, same(feed[1]));
      expect(headlines[2].story, same(feed[2]));
      expect(headlines[3].story, same(feed[6]));
    });

    test('reader order does not change which story of a run is kept', () {
      final feed = _weeklyFeed();
      final orders = <String, List<MomentStory>>{
        'newest first': feed,
        'oldest first': feed.reversed.toList(),
        'interleaved': [
          feed[4],
          feed[5],
          feed[0],
          feed[2],
          feed[3],
          feed[6],
          feed[1],
        ],
      };
      for (final MapEntry(key: name, value: stories) in orders.entries) {
        final kept = _latest(stories);
        expect(_ids(kept).toSet(), {
          'number-one-w5',
          'climbs-w5',
          'debut',
          'peak',
        }, reason: name);
        // Kept stories stay in the order given, and are the same objects.
        expect(
          _ids(kept),
          _ids(stories.where((story) => kept.contains(story))),
          reason: name,
        );
        for (final story in kept) {
          expect(stories.where((s) => identical(s, story)), hasLength(1));
        }
      }
    });

    test('unrelated runs and total-weeks stories are all kept', () {
      final feed = [
        weeksStory('base', weekStart: _nov22, weeks: 5),
        weeksStory(
          'other-chart',
          weekStart: _nov22,
          weeks: 5,
          entityId: 'album-glass-hour',
          chartType: ChartType.albums,
        ),
        weeksStory(
          'other-song',
          weekStart: _nov22,
          weeks: 5,
          entityId: 'song-overpass',
        ),
        weeksStory('other-zone', weekStart: _nov15, weeks: 5, threshold: 10),
        // Week 2 of a run from Nov 1: base's run (from Oct 25) was broken.
        weeksStory('broken', weekStart: _nov8, weeks: 2),
        // Total weeks at #1, which could look like the same run by count.
        weeksStory(
          'total-a',
          weekStart: _nov15,
          weeks: 4,
          type: ChartMomentEventType.totalThresholdWeeksMilestone,
        ),
        weeksStory(
          'total-b',
          weekStart: _nov8,
          weeks: 3,
          type: ChartMomentEventType.totalThresholdWeeksMilestone,
        ),
      ];
      for (final stories in [feed, feed.reversed.toList()]) {
        expect(_ids(_latest(stories)), _ids(stories));
      }
    });

    test('a sweep streak keeps its newest week; a new sweep is kept', () {
      final feed = [
        sweepStory('w3', weekStart: _nov22, weeks: 3),
        sweepStory('w2', weekStart: _nov15, weeks: 2),
        sweepStory('new', weekStart: _nov8, weeks: 1),
      ];
      for (final stories in [feed, feed.reversed.toList()]) {
        expect(_ids(_latest(stories)).toSet(), {'w3', 'new'});
      }
    });

    test('daily and weekly runs together: each keeps its newest', () {
      final feed = [
        holdStory('daily-d4', day: DateTime.utc(2026, 12, 4), days: 4),
        weeksStory('weekly-w5', weekStart: _nov22, weeks: 5),
        holdStory('daily-d3', day: DateTime.utc(2026, 12, 3), days: 3),
        weeksStory('weekly-w2', weekStart: _nov1, weeks: 2),
      ];
      expect(_ids(_latest(feed)), ['daily-d4', 'weekly-w5']);
      expect(_ids(_latest(feed.reversed)), ['weekly-w5', 'daily-d4']);
    });

    test('the shared list and its stories are never written to', () {
      final feed = _weeklyFeed();
      final before = [...feed];
      final headlines = [...feed.map((s) => s.headline)];
      final events = [
        ...feed.map((s) => [...s.item.events]),
      ];
      // An unmodifiable list throws on any write.
      final shared = List<MomentStory>.unmodifiable(feed);
      HomeHeadlinesAdapter.headlines(shared, limit: 4, toLocal: _utc);
      HomeHeadlinesAdapter.headlines(shared, limit: 2, toLocal: _utc);
      _latest(shared);
      expect(shared, hasLength(7));
      for (final (i, story) in shared.indexed) {
        expect(story, same(before[i]));
        expect(story.headline, headlines[i]);
        expect(story.item.events, orderedEquals(events[i]));
      }
    });
  });

  group('the compact chart week', () {
    String compact(DateTime start, {DateTime? now}) =>
        MusicHeadlineQualifier.compactWeek(
          start,
          start.add(const Duration(days: 7)),
          now: now ?? _now,
          toLocal: _utc,
        );

    test('in one month of the current year', () {
      expect(compact(_nov22), 'Nov 22–28');
      expect(compact(DateTime.utc(2026, 3, 1)), 'Mar 1–7');
    });

    test('across two months', () {
      expect(compact(DateTime.utc(2026, 11, 29)), 'Nov 29–Dec 5');
      expect(compact(DateTime.utc(2026, 9, 27)), 'Sep 27–Oct 3');
    });

    test('another year: the year, once', () {
      expect(compact(DateTime.utc(2025, 11, 23)), 'Nov 23–29, 2025');
      expect(compact(DateTime.utc(2025, 8, 31)), 'Aug 31–Sep 6, 2025');
      expect(
        compact(_nov22, now: DateTime.utc(2027, 1, 10)),
        'Nov 22–28, 2026',
      );
    });

    test('across two years: both years', () {
      expect(compact(DateTime.utc(2026, 12, 27)), 'Dec 27, 2026–Jan 2, 2027');
      expect(
        compact(DateTime.utc(2026, 12, 27), now: DateTime.utc(2027, 1, 10)),
        'Dec 27, 2026–Jan 2, 2027',
      );
    });

    test('local dates, as the Bulletin reads its week', () {
      DateTime minus5(DateTime instant) =>
          instant.subtract(const Duration(hours: 5));
      // Local Sunday midnight at UTC-5 is 05:00 UTC.
      expect(
        MusicHeadlineQualifier.compactWeek(
          DateTime.utc(2026, 11, 22, 5),
          DateTime.utc(2026, 11, 29, 5),
          now: _now,
          toLocal: minus5,
        ),
        'Nov 22–28',
      );
      // Still December 31, 2026 locally: the current year is 2026.
      expect(
        MusicHeadlineQualifier.compactWeek(
          DateTime.utc(2026, 11, 22, 5),
          DateTime.utc(2026, 11, 29, 5),
          now: DateTime.utc(2027, 1, 1, 3),
          toLocal: minus5,
        ),
        'Nov 22–28',
      );
    });
  });

  group('the weekly dateline on Home', () {
    MomentStory weekly(String id, DateTime start) => plainStory(
      id,
      'Ines Vale debuts "Saltwater Static" at #5.',
      at: start.add(const Duration(days: 7, hours: 1)),
      weekStartUtc: start,
      weekEndUtc: start.add(const Duration(days: 7)),
      entityId: 'song-saltwater-static',
    );

    // [story] second, after a lead story, so it is a node of its own.
    Future<void> pumpOne(
      WidgetTester tester,
      MomentStory story, {
      required DateTime now,
    }) => pumpSection(
      tester,
      MusicHeadlinesSection(
        number: 4,
        state: HomeSectionState.ready(
          HomeHeadlinesAdapter.headlines([
            plainStory(
              'lead',
              'A lead story.',
              at: now.subtract(const Duration(hours: 1)),
              publisher: MomentPublisher.pulsePop,
              entityId: 'song-lead',
              // A career story, so only [story] names a week.
              scope: ChartMomentScope.allTime,
            ),
            story,
          ], limit: 4),
        ),
        actions: RecordingActions(),
        now: now,
        toLocal: _utc,
      ),
    );

    final cases = <String, (DateTime, DateTime, String, String)>{
      'one month': (
        _nov22,
        _now,
        'WEEK OF NOV 22–28',
        'Week of November 22–28, 2026',
      ),
      'two months': (
        DateTime.utc(2026, 11, 29),
        DateTime.utc(2026, 12, 7, 11),
        'WEEK OF NOV 29–DEC 5',
        'Week of November 29 – December 5, 2026',
      ),
      'another year': (
        _nov22,
        DateTime.utc(2027, 1, 10, 11),
        'WEEK OF NOV 22–28, 2026',
        'Week of November 22–28, 2026',
      ),
      'two years': (
        DateTime.utc(2026, 12, 27),
        DateTime.utc(2027, 1, 10, 11),
        'WEEK OF DEC 27, 2026–JAN 2, 2027',
        'Week of December 27, 2026 – January 2, 2027',
      ),
    };

    for (final MapEntry(key: name, value: (start, now, shown, spoken))
        in cases.entries) {
      testWidgets('$name: compact on screen, the full period when read', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final story = weekly('weekly', start);
        await pumpOne(tester, story, now: now);
        expect(
          findShownText(
            '  ·  WEEKLY SONUS HOT 100  ·  $shown  ·  ',
            contains: true,
          ),
          findsOneWidget,
        );
        // The week never wraps inside itself (device render 2026-12-05):
        // no ordinary space and no break after the dash within it.
        final dateline = tester
            .widgetList<RichText>(
              findShownText(
                '  ·  WEEKLY SONUS HOT 100  ·  $shown  ·  ',
                contains: true,
              ),
            )
            .single
            .text
            .toPlainText();
        final week = RegExp(
          'WEEK.OF.*?(?=[ \u00A0]{2}·)',
        ).allMatches(dateline).last.group(0)!;
        expect(week, isNot(contains(' ')), reason: name);
        expect(week.replaceAll('–⁠', ''), isNot(contains('–')));
        // The full period is not shown.
        expect(
          findShownText(spoken.toUpperCase(), contains: true),
          findsNothing,
        );
        expect(
          find.semantics.byLabel(
            RegExp(
              '^Sonus Daily, .*\\. Weekly Sonus Hot 100\\. '
              '${RegExp.escape(spoken)}\\. '
              '${RegExp.escape(story.headline)}\$',
            ),
          ),
          findsOne,
        );
        semantics.dispose();
      });
    }

    testWidgets('small screens and large text: no overflow', (tester) async {
      final now = DateTime.utc(2027, 1, 10, 11);
      final headlines = HomeHeadlinesAdapter.headlines(
        [
          weekly('two-years', DateTime.utc(2026, 12, 27)),
          weekly('two-months', DateTime.utc(2026, 11, 29)),
          weeksStory('number-one-w5', weekStart: _nov22, weeks: 5),
          climbRunStory('climbs-w5', weekStart: _nov22, weeks: 5),
        ],
        limit: 4,
        toLocal: _utc,
      );
      expect(headlines, hasLength(4));
      for (final size in const [Size(320, 693), Size(393, 852)]) {
        for (final scale in const [1.0, 2.0]) {
          await pumpSection(
            tester,
            MusicHeadlinesSection(
              number: 4,
              state: HomeSectionState.ready(headlines),
              actions: RecordingActions(),
              now: now,
              toLocal: _utc,
            ),
            size: size,
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: '$size $scale');
        }
      }
    });
  });
}

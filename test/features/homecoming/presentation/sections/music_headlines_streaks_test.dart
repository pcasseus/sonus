// App Update 1.4 Music Headlines: one story per continuing #1 streak on
// Home, a deck naming only the publishers shown, and a chart qualifier
// (career standings or the finalized week) beside each story's kicker.
// Presentation only: the shared stories are never changed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/services/home_headline_streaks.dart';
import 'package:sonus_next/features/homecoming/application/services/home_headlines_adapter.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/music_headline_qualifier.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/music_headlines_section.dart';

import '../../support/headline_streak_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_test_fonts.dart';
import '../../support/shown_text_finder.dart';

final DateTime _now = DateTime.utc(2026, 12, 5, 11);
DateTime _utc(DateTime instant) => instant;

/// Two continuing runs, each told on two consecutive days (newest first),
/// then two stories that are not streaks.
List<MomentStory> _phoneLikeFeed() => [
  holdStory(
    'hold-song-d4',
    day: DateTime.utc(2026, 12, 4),
    days: 4,
    entityId: 'song-glass-hour',
  ),
  holdStory(
    'hold-album-d40',
    day: DateTime.utc(2026, 12, 4),
    days: 40,
    entityId: 'album-nightglass',
    title: 'Nightglass',
    chartType: ChartType.albums,
  ),
  holdStory(
    'hold-song-d3',
    day: DateTime.utc(2026, 12, 3),
    days: 3,
    entityId: 'song-glass-hour',
  ),
  holdStory(
    'hold-album-d39',
    day: DateTime.utc(2026, 12, 3),
    days: 39,
    entityId: 'album-nightglass',
    title: 'Nightglass',
    chartType: ChartType.albums,
  ),
  plainStory(
    'climb',
    'Okoye\'s "Paper Satellites" climbs 9 spots to #3.',
    at: DateTime.utc(2026, 12, 3, 18),
    publisher: MomentPublisher.pulsePop,
  ),
  plainStory(
    'debut',
    'Ines Vale debuts "Saltwater Static" at #5.',
    at: DateTime.utc(2026, 12, 2, 11),
    entityId: 'song-saltwater-static',
  ),
];

List<String> _ids(Iterable<dynamic> items) => [
  for (final item in items) item.id as String,
];

void main() {
  setUpAll(loadHomecomingTestFonts);

  group('the continuing streak of a story, from stored facts', () {
    test('consecutive days of one run are one streak', () {
      final d4 = HomeHeadlineStreaks.of(
        holdStory('a', day: DateTime.utc(2026, 12, 4), days: 4),
      );
      final d3 = HomeHeadlineStreaks.of(
        holdStory('b', day: DateTime.utc(2026, 12, 3), days: 3),
      );
      expect(d4, isNotNull);
      expect(d4, d3);
      expect(d4!.runStartDay, DateTime.utc(2026, 12, 1));
      expect(d4.chart, ChartType.songs);
      expect(d4.entityId, 'song-glass-hour');
      expect(d4.family, MomentFamily.songNumberOneHold);
    });

    test('a run across a month end has one start day', () {
      expect(
        HomeHeadlineStreaks.of(
          holdStory('a', day: DateTime.utc(2026, 12, 2), days: 40),
        )!.runStartDay,
        DateTime.utc(2026, 10, 24),
      );
    });

    test('another chart, subject or run is another streak', () {
      final base = HomeHeadlineStreaks.of(
        holdStory('a', day: DateTime.utc(2026, 12, 4), days: 4),
      );
      // The same song, but a run that ended and began again.
      final restarted = HomeHeadlineStreaks.of(
        holdStory('b', day: DateTime.utc(2026, 12, 4), days: 1),
      );
      final otherSong = HomeHeadlineStreaks.of(
        holdStory(
          'c',
          day: DateTime.utc(2026, 12, 4),
          days: 4,
          entityId: 'song-overpass',
        ),
      );
      final otherChart = HomeHeadlineStreaks.of(
        holdStory(
          'd',
          day: DateTime.utc(2026, 12, 4),
          days: 4,
          chartType: ChartType.albums,
        ),
      );
      expect({base, restarted, otherSong, otherChart}, hasLength(4));
    });

    test('a story that is not a daily #1 hold has no streak', () {
      expect(
        HomeHeadlineStreaks.of(
          plainStory('x', 'A debut.', at: DateTime.utc(2026, 12, 4)),
        ),
        isNull,
      );
      // A hold family without its stored hold event: nothing to go on.
      expect(
        HomeHeadlineStreaks.of(
          streakFixtureStory(
            id: 'y',
            headline: 'A hold.',
            family: MomentFamily.songNumberOneHold,
            scope: ChartMomentScope.allTime,
            at: DateTime.utc(2026, 12, 4),
          ),
        ),
        isNull,
      );
      // The hold event on a story told as something else.
      final hold = holdStory('z', day: DateTime.utc(2026, 12, 4), days: 4);
      expect(
        HomeHeadlineStreaks.of(
          streakFixtureStory(
            id: 'z',
            headline: 'Another angle.',
            family: MomentFamily.songChartMove,
            scope: ChartMomentScope.allTime,
            at: hold.occurredAt,
            events: hold.item.events,
          ),
        ),
        isNull,
      );
    });

    test('headline text is never used: same words, different runs', () {
      final a = holdStory('a', day: DateTime.utc(2026, 12, 4), days: 2);
      final b = holdStory('b', day: DateTime.utc(2026, 11, 20), days: 2);
      expect(a.headline, b.headline);
      expect(HomeHeadlineStreaks.of(a), isNot(HomeHeadlineStreaks.of(b)));
    });
  });

  group('Home keeps the newest story of each streak', () {
    test('older stories of a run are skipped; the rest fill the places', () {
      final feed = _phoneLikeFeed();
      final headlines = HomeHeadlinesAdapter.headlines(feed, limit: 4);
      expect(_ids(headlines), [
        'hold-song-d4',
        'hold-album-d40',
        'climb',
        'debut',
      ]);
      // Exactly the stored stories, not copies.
      expect(headlines[0].story, same(feed[0]));
      expect(headlines[1].story, same(feed[1]));
      expect(headlines[2].story, same(feed[4]));
      expect(headlines[3].story, same(feed[5]));
    });

    test('stories that are not streaks are untouched, in order', () {
      final feed = [
        plainStory('a', 'One.', at: DateTime.utc(2026, 12, 4)),
        plainStory('b', 'Two.', at: DateTime.utc(2026, 12, 3)),
        plainStory('c', 'Three.', at: DateTime.utc(2026, 12, 2)),
      ];
      expect(
        HomeHeadlineStreaks.latestOfEachStreak(feed).toList(),
        orderedEquals(feed),
      );
      expect(_ids(HomeHeadlinesAdapter.headlines(feed, limit: 4)), [
        'a',
        'b',
        'c',
      ]);
    });

    test('a run that ended and began again keeps a story for each', () {
      final feed = [
        holdStory('new-run', day: DateTime.utc(2026, 12, 4), days: 2),
        holdStory('old-run', day: DateTime.utc(2026, 12, 1), days: 5),
      ];
      expect(_ids(HomeHeadlinesAdapter.headlines(feed, limit: 4)), [
        'new-run',
        'old-run',
      ]);
    });

    test('the shared list is never written to', () {
      final feed = _phoneLikeFeed();
      final before = [...feed];
      final headlines = [...feed.map((s) => s.headline)];
      // An unmodifiable list throws on any write.
      final shared = List<MomentStory>.unmodifiable(feed);
      HomeHeadlinesAdapter.headlines(shared, limit: 4);
      HomeHeadlinesAdapter.headlines(shared, limit: 2);
      expect(shared, hasLength(6));
      for (final (i, story) in shared.indexed) {
        expect(story, same(before[i]));
        expect(story.headline, headlines[i]);
      }
    });

    // Reader-order independence (regression policy 2026-12-05): the story
    // kept for a run is the one telling its latest day, in whatever order
    // the reader gives the stories. (Replaces the earlier "lazy" test:
    // finding a run's latest day needs every story.)
    test('reader order does not change which story of a run is kept', () {
      final feed = _phoneLikeFeed();
      final orders = <String, List<MomentStory>>{
        'newest first': feed,
        'oldest first': feed.reversed.toList(),
        'interleaved': [feed[2], feed[4], feed[1], feed[3], feed[5], feed[0]],
      };
      for (final MapEntry(key: name, value: stories) in orders.entries) {
        final kept = HomeHeadlineStreaks.latestOfEachStreak(stories);
        expect(_ids(kept).toSet(), {
          'hold-song-d4',
          'hold-album-d40',
          'climb',
          'debut',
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

    test('reader order does not change which runs are told', () {
      final feed = [
        holdStory('old-run', day: DateTime.utc(2026, 12, 1), days: 5),
        holdStory('new-run-d1', day: DateTime.utc(2026, 12, 3), days: 1),
        holdStory('new-run-d2', day: DateTime.utc(2026, 12, 4), days: 2),
      ];
      for (final stories in [feed, feed.reversed.toList()]) {
        expect(_ids(HomeHeadlineStreaks.latestOfEachStreak(stories)).toSet(), {
          'old-run',
          'new-run-d2',
        });
      }
    });

    test('two stories of the same day of a run: the first given is kept', () {
      final a = holdStory('first', day: DateTime.utc(2026, 12, 4), days: 4);
      final b = holdStory('second', day: DateTime.utc(2026, 12, 4), days: 4);
      expect(_ids(HomeHeadlineStreaks.latestOfEachStreak([a, b])), ['first']);
      expect(_ids(HomeHeadlineStreaks.latestOfEachStreak([b, a])), ['second']);
    });
  });

  group('the deck names the publishers of the stories shown', () {
    test('copy', () {
      expect(
        HomecomingSectionCopy.headlinesCaptionFor(
          sonusDaily: true,
          pulsePop: false,
        ),
        'From Sonus Daily',
      );
      expect(
        HomecomingSectionCopy.headlinesCaptionFor(
          sonusDaily: false,
          pulsePop: true,
        ),
        'From PulsePop',
      );
      expect(
        HomecomingSectionCopy.headlinesCaptionFor(
          sonusDaily: true,
          pulsePop: true,
        ),
        'From Sonus Daily and PulsePop',
      );
    });

    Future<void> pumpStories(WidgetTester tester, List<MomentStory> feed) =>
        pumpSection(
          tester,
          MusicHeadlinesSection(
            number: 4,
            state: HomeSectionState.ready(
              HomeHeadlinesAdapter.headlines(feed, limit: 4),
            ),
            actions: RecordingActions(),
            now: _now,
            toLocal: _utc,
          ),
        );

    testWidgets('Sonus Daily only', (tester) async {
      // A PulsePop story beyond the four shown does not count.
      final feed = [
        for (var i = 0; i < 4; i++)
          plainStory(
            'daily-$i',
            'Daily story $i.',
            at: DateTime.utc(2026, 12, 4, 10 - i),
            entityId: 'song-$i',
          ),
        plainStory(
          'pop-late',
          'An older PulsePop story.',
          at: DateTime.utc(2026, 12, 1),
          publisher: MomentPublisher.pulsePop,
        ),
      ];
      await pumpStories(tester, feed);
      expect(find.text('From Sonus Daily'), findsOneWidget);
      expect(find.text('From Sonus Daily and PulsePop'), findsNothing);
    });

    testWidgets('PulsePop only', (tester) async {
      await pumpStories(tester, [
        plainStory(
          'pop',
          'A PulsePop story.',
          at: DateTime.utc(2026, 12, 4),
          publisher: MomentPublisher.pulsePop,
        ),
      ]);
      expect(find.text('From PulsePop'), findsOneWidget);
    });

    testWidgets('both publishers', (tester) async {
      await pumpStories(tester, _phoneLikeFeed());
      expect(find.text('From Sonus Daily and PulsePop'), findsOneWidget);
    });

    testWidgets('the phone case: the four stories become two runs and the '
        'next stories', (tester) async {
      final feed = _phoneLikeFeed().take(4).toList();
      await pumpStories(tester, feed);
      expect(find.text(feed[0].headline), findsOneWidget);
      expect(find.text(feed[1].headline), findsOneWidget);
      expect(find.text(feed[2].headline), findsNothing);
      expect(find.text(feed[3].headline), findsNothing);
      expect(find.text('From Sonus Daily'), findsOneWidget);
    });

    testWidgets('not ready: the approved deck', (tester) async {
      await pumpSection(
        tester,
        MusicHeadlinesSection(
          number: 4,
          state: const HomeSectionState.empty(),
          actions: RecordingActions(),
          now: _now,
        ),
      );
      expect(find.text('From Sonus Daily and PulsePop'), findsOneWidget);
    });
  });

  group('which chart a story is about', () {
    test('career standings for career stories, daily holds included', () {
      expect(
        MusicHeadlineQualifier.of(
          holdStory('a', day: DateTime.utc(2026, 12, 4), days: 4),
          now: _now,
        ),
        'Career standings',
      );
      expect(
        MusicHeadlineQualifier.of(
          plainStory(
            'b',
            'A career debut.',
            at: DateTime.utc(2026, 12, 4),
            scope: ChartMomentScope.allTime,
          ),
          now: _now,
        ),
        'Career standings',
      );
    });

    test('the finalized week for weekly stories', () {
      final story = plainStory(
        'w',
        'A weekly debut.',
        at: DateTime.utc(2026, 11, 29, 6),
        weekStartUtc: DateTime.utc(2026, 11, 22),
        weekEndUtc: DateTime.utc(2026, 11, 29),
      );
      // Shown compact (approved 2026-12-05); read in full.
      expect(
        MusicHeadlineQualifier.of(story, now: _now, toLocal: _utc),
        'Week of Nov 22–28',
      );
      expect(
        MusicHeadlineQualifier.spoken(story, toLocal: _utc),
        'Week of November 22–28, 2026',
      );
    });

    test('none for live stories or stories without a chart claim', () {
      expect(
        MusicHeadlineQualifier.of(
          plainStory(
            'l',
            'Live.',
            at: DateTime.utc(2026, 12, 4),
            scope: ChartMomentScope.live,
          ),
          now: _now,
        ),
        isNull,
      );
      for (final family in [
        MomentFamily.songStreamMilestone,
        MomentFamily.releaseStreamMilestone,
        MomentFamily.artistStreamMilestone,
        MomentFamily.artistTopArtist,
      ]) {
        expect(
          MusicHeadlineQualifier.of(
            plainStory(
              'm',
              'A milestone.',
              at: DateTime.utc(2026, 12, 4),
              family: family,
              scope: ChartMomentScope.allTime,
              kicker: 'Streaming milestone',
            ),
            now: _now,
          ),
          isNull,
          reason: '$family',
        );
      }
    });

    // [story] second, after a lead story, so it is a node of its own.
    Future<void> pumpOne(WidgetTester tester, MomentStory story) => pumpSection(
      tester,
      MusicHeadlinesSection(
        number: 4,
        state: HomeSectionState.ready(
          HomeHeadlinesAdapter.headlines([
            plainStory(
              'lead',
              'A lead story.',
              at: DateTime.utc(2026, 12, 5, 10),
              publisher: MomentPublisher.pulsePop,
              entityId: 'song-lead',
            ),
            story,
          ], limit: 4),
        ),
        actions: RecordingActions(),
        now: _now,
        toLocal: _utc,
      ),
    );

    final weekly = plainStory(
      'weekly',
      'Ines Vale debuts "Saltwater Static" at #5.',
      at: DateTime.utc(2026, 11, 29, 6),
      weekStartUtc: DateTime.utc(2026, 11, 22),
      weekEndUtc: DateTime.utc(2026, 11, 29),
    );
    final career = holdStory('career', day: DateTime.utc(2026, 12, 4), days: 4);

    testWidgets('career: the dateline and the spoken label say so', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpOne(tester, career);
      expect(
        findShownText(
          'SONUS DAILY  ·  SONUS HOT 100  ·  CAREER STANDINGS  ·  6H',
        ),
        findsOneWidget,
      );
      expect(
        find.semantics.byLabel(
          'Sonus Daily, 6 hours ago. Sonus Hot 100. Career standings. '
          '${career.headline}',
        ),
        findsOne,
      );
      // The stored headline is shown word for word.
      expect(find.text(career.headline), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('weekly: the dateline and the spoken label name the week', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpOne(tester, weekly);
      expect(
        findShownText(
          'SONUS DAILY  ·  WEEKLY SONUS HOT 100  ·  WEEK OF NOV 22–28  ·  6D',
        ),
        findsOneWidget,
      );
      expect(
        find.semantics.byLabel(
          'Sonus Daily, 6 days ago. Weekly Sonus Hot 100. '
          'Week of November 22–28, 2026. ${weekly.headline}',
        ),
        findsOne,
      );
      semantics.dispose();
    });

    testWidgets('no claim: no qualifier', (tester) async {
      final semantics = tester.ensureSemantics();
      final milestone = plainStory(
        'milestone',
        '"Glass Hour" reaches 100 streams.',
        at: DateTime.utc(2026, 12, 5, 5),
        family: MomentFamily.songStreamMilestone,
        scope: ChartMomentScope.allTime,
        kicker: 'Streaming milestone',
      );
      await pumpOne(tester, milestone);
      expect(
        findShownText('SONUS DAILY  ·  STREAMING MILESTONE  ·  6H'),
        findsOneWidget,
      );
      expect(
        find.semantics.byLabel(
          'Sonus Daily, 6 hours ago. Streaming milestone. '
          '${milestone.headline}',
        ),
        findsOne,
      );
      semantics.dispose();
    });

    testWidgets('small screens and large text: no overflow', (tester) async {
      final headlines = HomeHeadlinesAdapter.headlines([
        career,
        weekly,
        ..._phoneLikeFeed(),
      ], limit: 4);
      for (final size in const [Size(320, 693), Size(393, 852)]) {
        for (final scale in const [1.0, 2.0]) {
          await pumpSection(
            tester,
            MusicHeadlinesSection(
              number: 4,
              state: HomeSectionState.ready(headlines),
              actions: RecordingActions(),
              now: _now,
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

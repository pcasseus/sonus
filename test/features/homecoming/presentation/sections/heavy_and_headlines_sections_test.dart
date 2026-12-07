// Checkpoint C: Heavy Rotation and Music Headlines, with their states,
// interactions, semantics and layout at small sizes and large text.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/home_headline.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/services/home_headlines_adapter.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/music_headlines_section.dart';

import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';
import '../../support/shown_text_finder.dart';

const _sizes = [Size(320, 693), Size(393, 600), Size(393, 852)];
const _scales = [1.0, 1.3, 2.0];

List<HomeHeadline> _headlines() =>
    HomeHeadlinesAdapter.headlines(headlineStories(), limit: 4);

void main() {
  setUpAll(loadHomecomingTestFonts);

  group('Heavy Rotation', () {
    Future<RecordingActions> pump(
      WidgetTester tester,
      HomeSectionState<HeavyRotationSnapshot> state, {
      Size size = const Size(393, 852),
      double textScale = 1,
    }) async {
      final actions = RecordingActions();
      await pumpSection(
        tester,
        HeavyRotationSection(number: 3, state: state, actions: actions),
        size: size,
        textScale: textScale,
      );
      return actions;
    }

    /// A stream fact on screen whose words match [words] (no-break spaces
    /// read as spaces).
    Finder fact(RegExp words) => find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          words.hasMatch(widget.data?.replaceAll('\u00A0', ' ') ?? ''),
      description: 'fact $words',
    );

    testWidgets('this month so far: the leader featured, then the index', (
      tester,
    ) async {
      await pump(tester, HomeSectionState.ready(rotationSnapshot()));
      expect(find.text('Heavy Rotation'), findsOneWidget);
      expect(
        find.text('Your most-streamed songs, December so far'),
        findsOneWidget,
      );
      for (var rank = 1; rank <= 10; rank++) {
        expect(find.byKey(ValueKey('homecoming-heavy-$rank')), findsOneWidget);
      }
      // App Update 1.4: both figures name their period (the last two
      // words are drawn joined by a no-break space).
      expect(fact(RegExp(r'^31 streams this month$')), findsOneWidget);
      // "streams" when it fits on one line, the short form otherwise.
      expect(
        fact(RegExp(r'^9 (streams )?in the last 7 days$')),
        findsOneWidget,
      );
      expect(find.textContaining('November'), findsNothing);
    });

    testWidgets('last month, labelled; no momentum line', (tester) async {
      await pump(
        tester,
        HomeSectionState.ready(
          rotationSnapshot(basis: HeavyRotationBasis.previousMonthFallback),
        ),
      );
      expect(find.text('Your most-streamed songs of November'), findsOneWidget);
      // The month figure names November, never "this month".
      expect(fact(RegExp(r'^31 streams in November$')), findsOneWidget);
      expect(find.textContaining('this month'), findsNothing);
      expect(fact(RegExp('in the last 7 days')), findsNothing);
      expect(find.textContaining('in the last'), findsNothing);
    });

    testWidgets('the index is one column in rank order, at every width and '
        'text size', (tester) async {
      for (final (size, scale) in const [
        (Size(393, 852), 1.0),
        (Size(320, 693), 1.0),
        (Size(393, 852), 1.5),
      ]) {
        await pump(
          tester,
          HomeSectionState.ready(rotationSnapshot()),
          size: size,
          textScale: scale,
        );
        final two = tester.getTopLeft(
          find.byKey(const ValueKey('homecoming-heavy-2')),
        );
        var previous = two.dy;
        for (var rank = 3; rank <= 10; rank++) {
          final next = tester.getTopLeft(
            find.byKey(ValueKey('homecoming-heavy-$rank')),
          );
          expect(next.dx, two.dx, reason: '$rank at $size ${scale}x');
          expect(next.dy, greaterThan(previous), reason: '$rank below');
          previous = next.dy;
        }
      }
    });

    testWidgets('a tap plays with the list as queue; a long press opens '
        'the song actions', (tester) async {
      final actions = await pump(
        tester,
        HomeSectionState.ready(rotationSnapshot()),
      );
      await tester.tap(find.byKey(const ValueKey('homecoming-heavy-1')));
      await tester.tap(find.byKey(const ValueKey('homecoming-heavy-4')));
      await tester.longPress(find.byKey(const ValueKey('homecoming-heavy-2')));
      expect(actions.log, [
        'play song-rot-0 of 10',
        'play song-rot-3 of 10',
        'actions song-rot-1',
      ]);
    });

    testWidgets('an unavailable song is listed but cannot be played', (
      tester,
    ) async {
      final snapshot = rotationSnapshot(count: 3);
      final entries = [
        for (final e in snapshot.entries)
          HeavyRotationEntry(
            track: e.track,
            rank: e.rank,
            monthStreams: e.monthStreams,
            recentStreams: e.recentStreams,
            lastQualifiedAt: e.lastQualifiedAt,
            isPlayable: e.rank != 2,
          ),
      ];
      final actions = await pump(
        tester,
        HomeSectionState.ready(
          HeavyRotationSnapshot(
            month: snapshot.month,
            status: snapshot.status,
            basis: snapshot.basis,
            entries: entries,
            recentWindowStartUtc: snapshot.recentWindowStartUtc,
            recentWindowEndUtc: snapshot.recentWindowEndUtc,
          ),
        ),
      );
      expect(find.text('Unavailable'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('homecoming-heavy-2')));
      await tester.tap(find.byKey(const ValueKey('homecoming-heavy-3')));
      expect(actions.log, ['play song-rot-2 of 2']);
    });

    testWidgets('semantics: one sentence per song, a More action', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final actions = await pump(
        tester,
        HomeSectionState.ready(rotationSnapshot()),
      );
      final node = find.semantics.byLabel(
        'Number 1, Glass Hour by Mira Solenne, 31 streams this month, 9 '
        'streams in the last 7 days',
      );
      expect(node, findsOne);
      final data = node.evaluate().single.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hint, 'Plays Glass Hour');
      expect(data.customSemanticsActionIds, isNotEmpty);
      final more = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'More options'),
      );
      expect(data.customSemanticsActionIds, contains(more));
      tester.semantics.customAction(
        node,
        const CustomSemanticsAction(label: 'More options'),
      );
      expect(actions.log, ['actions song-rot-0']);
      semantics.dispose();
    });

    testWidgets('loading, empty and failed states', (tester) async {
      await pump(tester, HomeSectionState.empty(rotationSnapshot(count: 0)));
      expect(find.text(HomecomingSectionCopy.heavyEmpty), findsOneWidget);
      await pump(tester, const HomeSectionState.failed());
      expect(find.text(HomecomingSectionCopy.heavyFailed), findsOneWidget);
    });

    testWidgets('small screens and large text: no overflow', (tester) async {
      for (final size in _sizes) {
        for (final scale in _scales) {
          await pump(
            tester,
            HomeSectionState.ready(rotationSnapshot()),
            size: size,
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: '$size $scale');
        }
      }
    });
  });

  group('Music Headlines', () {
    Future<RecordingActions> pump(
      WidgetTester tester,
      HomeSectionState<List<HomeHeadline>> state, {
      Size size = const Size(393, 852),
      double textScale = 1,
    }) async {
      final actions = RecordingActions();
      await pumpSection(
        tester,
        MusicHeadlinesSection(
          number: 4,
          state: state,
          actions: actions,
          now: DateTime.utc(2026, 12, 4, 21),
          toLocal: (instant) => instant,
        ),
        size: size,
        textScale: textScale,
      );
      return actions;
    }

    testWidgets('the shared stories word for word, newest first', (
      tester,
    ) async {
      await pump(tester, HomeSectionState.ready(_headlines()));
      final stories = headlineStories();
      for (final story in stories.take(4)) {
        expect(find.text(story.headline), findsOneWidget);
      }
      expect(find.text(stories[4].headline), findsNothing);
      expect(
        tester.getTopLeft(find.text(stories[0].headline)).dy,
        lessThan(tester.getTopLeft(find.text(stories[1].headline)).dy),
      );
      expect(find.text('From Sonus Daily and PulsePop'), findsOneWidget);
    });

    testWidgets('each story names its publisher, kicker, chart week and age', (
      tester,
    ) async {
      await pump(tester, HomeSectionState.ready(_headlines()));
      // The fixture's stories are weekly (finalized) ones: App Update 1.4
      // names the chart week beside the kicker, compact on screen
      // (approved 2026-12-05: "Week of Dec 4–10", no year in the current
      // year); screen readers hear the full period (semantics test below).
      expect(
        findShownText(
          'SONUS DAILY  ·  SONUS HOT 100  ·  WEEK OF DEC 4–10  ·  12H',
        ),
        findsOneWidget,
      );
      expect(
        findShownText('PULSEPOP  ·  BIGGEST CLIMB  ·  WEEK OF DEC 3–9  ·  1D'),
        findsOneWidget,
      );
    });

    testWidgets('a story opens the story page', (tester) async {
      final actions = await pump(tester, HomeSectionState.ready(_headlines()));
      await tester.tap(find.byKey(const ValueKey('homecoming-headline-m-4')));
      await tester.tap(find.byKey(const ValueKey('homecoming-headline-m-2')));
      expect(actions.log, ['story m-4', 'story m-2']);
    });

    testWidgets('semantics: publisher, age, kicker, chart week and headline, '
        'once', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, HomeSectionState.ready(_headlines()));
      expect(
        find.semantics.byLabel(
          'PulsePop, 1 day ago. BIGGEST CLIMB. Week of December 3–9, 2026. '
          'Okoye\'s "Paper Satellites" climbs 9 spots to #3.',
        ),
        findsOne,
      );
      semantics.dispose();
    });

    testWidgets('empty, failed, unavailable and loading states', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, const HomeSectionState.empty());
      expect(find.text(HomecomingSectionCopy.headlinesEmpty), findsOneWidget);
      await pump(tester, const HomeSectionState.failed());
      expect(find.text(HomecomingSectionCopy.headlinesFailed), findsOneWidget);
      await pump(tester, const HomeSectionState.unavailable());
      expect(
        find.text(HomecomingSectionCopy.headlinesUnavailable),
        findsOneWidget,
      );
      await pump(tester, const HomeSectionState.loading());
      expect(find.semantics.byLabel('Loading Music Headlines'), findsOne);
      semantics.dispose();
    });

    testWidgets('small screens and large text: no overflow', (tester) async {
      for (final size in _sizes) {
        for (final scale in _scales) {
          await pump(
            tester,
            HomeSectionState.ready(_headlines()),
            size: size,
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: '$size $scale');
        }
      }
    });
  });
}

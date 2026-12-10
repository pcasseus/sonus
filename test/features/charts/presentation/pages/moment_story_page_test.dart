import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/application/services/moment_chart_journey_service.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_facts.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_visuals.dart';
import 'package:sonus_next/features/charts/presentation/news/moment_feed_cards.dart';
import 'package:sonus_next/features/charts/presentation/news/moment_story_format.dart';
import 'package:sonus_next/features/charts/presentation/pages/moment_story_page.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

/// App Update 1.1: a story's Chart Journey always belongs to the story's
/// own chart. Weekly and artist stories show an explicit unavailable
/// state; the all-time journey is never borrowed for them.
class _Lookups implements MomentLookups {
  @override
  String? artistName(String artistId) => 'Madison Beer';
  @override
  ReleaseFormat? formatOf(String albumId) => ReleaseFormat.album;
  @override
  ReleaseFormat? songReleaseFormat(String songId) => ReleaseFormat.album;
  @override
  List<String> featuredOf(String songId) => const [];
  @override
  List<String> guestsOf(String songId) => const [];
  @override
  String? artistIdNamed(String name) => null;
  @override
  String? songCover(String songId) => null;
  @override
  String? releaseCover(String albumId) => null;
  @override
  String? currentSongCover(String songId) => null;
  @override
  String? currentReleaseCover(String albumId) => null;
  @override
  String? artistPortrait(String artistId) => null;
}

const _song = ChartEntitySnapshot(
  entityId: 'song-angel',
  title: 'angel wings',
  artistId: 'artist-madison',
  artistName: 'Madison Beer',
);

const _artist = ChartEntitySnapshot(
  entityId: 'artist-madison',
  title: 'Madison Beer',
  artistId: 'artist-madison',
  artistName: 'Madison Beer',
);

const _rival = ChartEntitySnapshot(
  entityId: 'artist-tate',
  title: 'Tate McRae',
  artistId: 'artist-tate',
  artistName: 'Tate McRae',
);

final _at = DateTime.utc(2026, 11, 6, 15);

ChartMomentEvent _event(
  ChartMomentScope scope,
  ChartMomentEventType type, {
  ChartEntitySnapshot entity = _song,
  ChartEntitySnapshot? related,
  int? previousRank,
  int? currentRank,
  int? threshold,
}) {
  final key = '${scope.name}|${type.name}|${entity.entityId}';
  return ChartMomentEvent(
    id: key,
    deduplicationKey: key,
    sourceId: 'play-1',
    chartType: ChartType.songs,
    scope: scope,
    eventType: type,
    entity: entity,
    relatedEntity: related,
    weekStartUtc: DateTime.utc(2026, 10, 25, 4),
    weekEndUtc: DateTime.utc(2026, 11, 1, 4),
    occurredAt: _at,
    createdAt: _at,
    previousRank: previousRank,
    currentRank: currentRank,
    threshold: threshold,
    previousPeakRank: 9,
    currentPeakRank: currentRank,
    qualifiedStreamCount: 30,
  );
}

MomentStory _story(List<ChartMomentEvent> events) => MomentEditorialDesk(
  lookups: _Lookups(),
  rules: ChartMomentRules(devicePolishFromUtc: DateTime.utc(2026, 11, 1)),
).compose(const ChartMomentFeedAggregator().aggregate(events)).first;

void main() {
  final calls = <(ChartType, String)>[];

  Future<MomentChartJourney?> loader(ChartType type, String id) async {
    calls.add((type, id));
    return MomentChartJourney(
      chartType: type,
      entityId: id,
      days: [
        ChartDayStanding(dayStartLocal: DateTime(2026, 11, 4), rank: 4),
        ChartDayStanding(dayStartLocal: DateTime(2026, 11, 5), rank: 3),
      ],
      totals: const ChartDayTotals(chartDays: 2, hot100Days: 2),
      peakRank: 3,
    );
  }

  setUp(calls.clear);

  Future<void> pump(WidgetTester tester, MomentStory story) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        home: MomentStoryPage(story: story, now: _at, journey: loader),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder unavailable(MomentStory story) => find.byKey(
    ValueKey<String>('moment-story-journey-unavailable-${story.id}'),
  );
  Finder chart(MomentStory story) =>
      find.byKey(ValueKey<String>('moment-story-journey-${story.id}'));

  testWidgets('an all-time story shows its own chart\'s journey', (
    tester,
  ) async {
    final story = _story([
      _event(
        ChartMomentScope.allTime,
        ChartMomentEventType.rankRise,
        previousRank: 9,
        currentRank: 3,
      ),
    ]);
    await pump(tester, story);

    expect(calls, [(ChartType.songs, 'song-angel')]);
    expect(chart(story), findsOneWidget);
    expect(unavailable(story), findsNothing);
    // App Update 1.3 (REF-1.3-06): the chart the journey is on.
    expect(find.textContaining('on the Sonus 100'), findsOneWidget);
    // App Update 1.5 (B7): the exact local date and time it happened.
    final at = story.occurredAt.toLocal();
    final dateline = tester.widget<Text>(
      find.byKey(ValueKey<String>('moment-story-dateline-${story.id}')),
    );
    expect(
      dateline.data,
      endsWith(
        ' at ${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}',
      ),
    );
    expect(dateline.data, contains('${at.year}'));
  });

  testWidgets('a weekly story never borrows the all-time journey', (
    tester,
  ) async {
    final story = _story([
      _event(
        ChartMomentScope.finalized,
        ChartMomentEventType.newPeak,
        previousRank: 9,
        currentRank: 3,
      ),
    ]);
    expect(story.item.scope, ChartMomentScope.finalized);
    await pump(tester, story);

    expect(calls, isEmpty, reason: 'nothing from another chart is read');
    expect(chart(story), findsNothing);
    expect(unavailable(story), findsOneWidget);
    expect(
      find.descendant(
        of: unavailable(story),
        matching: find.textContaining(
          'from the Weekly Top 100. Day-by-day ranks are kept only for the '
          'Sonus 100',
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Total Days on Chart'), findsNothing);
  });

  // App Update 1.3 (REF-1.3-06): a weekly #114 is the weekly Bubbling
  // Under, never the Hot 100; the journey's chart is the career Top 200.
  testWidgets('a weekly Bubbling Under story names its own chart', (
    tester,
  ) async {
    final story = _story([
      _event(
        ChartMomentScope.finalized,
        ChartMomentEventType.debut,
        currentRank: 114,
      ),
    ]);
    await pump(tester, story);
    final reason = find.descendant(
      of: unavailable(story),
      matching: find.textContaining('from the Weekly Bubbling Under.'),
    );
    expect(reason, findsOneWidget);
    expect(find.textContaining('Weekly Top 100'), findsNothing);
  });

  testWidgets('the facts name the career Top 200 and LIVE says it is '
      'provisional', (tester) async {
    final story = _story([
      _event(
        ChartMomentScope.allTime,
        ChartMomentEventType.rankRise,
        previousRank: 9,
        currentRank: 3,
      ),
    ]);
    await pump(tester, story);
    expect(find.text('Sonus 100'), findsOneWidget);
    expect(
      find.textContaining(
        "LIVE is today's position so far: provisional, and never added to "
        'the finalized history.',
      ),
      findsOneWidget,
    );
  });

  // App Update 1.3 (REF-1.3-01): the song's version beside the recorded
  // headline, which never changes.
  testWidgets('a version badge sits beside the unchanged headline', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final story = _story([
      _event(
        ChartMomentScope.allTime,
        ChartMomentEventType.rankRise,
        previousRank: 9,
        currentRank: 3,
      ),
    ]);
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        home: MomentStoryPage(
          story: story,
          now: _at,
          journey: loader,
          changes: LibraryChangeSignal(),
          versionBadge: 'Acoustic',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final badge = find.byKey(const ValueKey<String>('moment-story-version'));
    expect(
      find.descendant(of: badge, matching: find.text('ACOUSTIC')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Version: Acoustic'), findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(ValueKey<String>('moment-story-headline-${story.id}')),
          )
          .data,
      story.headline,
    );
    expect(story.headline, isNot(contains('Acoustic')));
    semantics.dispose();
  });

  testWidgets('no version: no badge', (tester) async {
    final story = _story([
      _event(
        ChartMomentScope.allTime,
        ChartMomentEventType.rankRise,
        previousRank: 9,
        currentRank: 3,
      ),
    ]);
    await pump(tester, story);
    expect(
      find.byKey(const ValueKey<String>('moment-story-version')),
      findsNothing,
    );
  });

  testWidgets('an artist story has no chart journey to show', (tester) async {
    final story = _story([
      _event(
        ChartMomentScope.allTime,
        ChartMomentEventType.artistBecomesTopArtist,
        entity: _artist,
        related: _rival,
        currentRank: 1,
        threshold: 1,
      ),
    ]);
    await pump(tester, story);

    expect(calls, isEmpty);
    expect(chart(story), findsNothing);
    expect(unavailable(story), findsOneWidget);
  });

  // App Update 1.3 (REF-1.3-02): the provisional live position after the
  // completed days, never stored.
  group('the live position', () {
    final allTime = _story([
      _event(
        ChartMomentScope.allTime,
        ChartMomentEventType.rankRise,
        previousRank: 9,
        currentRank: 3,
      ),
    ]);
    final days = [
      ChartDayStanding(dayStartLocal: DateTime(2026, 11, 4), rank: 4),
      ChartDayStanding(dayStartLocal: DateTime(2026, 11, 5), rank: 3),
    ];
    MomentChartJourney journeyWith(
      int? live, {
      List<ChartDayStanding>? history,
    }) => MomentChartJourney(
      chartType: ChartType.songs,
      entityId: 'song-angel',
      days: history ?? days,
      totals: const ChartDayTotals(chartDays: 2, hot100Days: 2),
      peakRank: 3,
      currentRank: live,
    );

    Future<void> open(
      WidgetTester tester,
      MomentStory story,
      MomentJourneyLoader load, {
      // The live marker pulses continuously, so a test settles with motion
      // reduced unless it is about the pulse.
      bool reduceMotion = true,
      LibraryChangeSignal? changes,
      bool settle = true,
      double textScale = 1,
      SonusAppearanceSpec spec = const SonusAppearanceSpec(),
      Size size = const Size(400, 2400),
    }) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(spec),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
              textScaler: TextScaler.linear(textScale),
              highContrast: spec.highContrast,
            ),
            child: child!,
          ),
          home: MomentStoryPage(
            story: story,
            now: _at,
            journey: load,
            changes: changes ?? LibraryChangeSignal(),
          ),
        ),
      );
      if (settle) await tester.pumpAndSettle();
    }

    Finder live() => find.byKey(const ValueKey<String>('moment-journey-live'));

    /// Picks [choice] in the climb filter's menu.
    Future<void> chooseClimb(
      WidgetTester tester,
      MomentStory story,
      int choice,
    ) async {
      await tester.tap(
        find.byKey(ValueKey<String>('moment-journey-threshold-${story.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('moment-journey-threshold-$choice')),
      );
      await tester.pumpAndSettle();
    }

    Finder inLive(String text) =>
        find.descendant(of: live(), matching: find.text(text));

    testWidgets('a charting song: LIVE and its rank after the finalized '
        'days, which keep their ranks', (tester) async {
      final semantics = tester.ensureSemantics();
      final journey = journeyWith(2);
      await open(tester, allTime, (_, _) async => journey);

      expect(inLive('LIVE'), findsOneWidget);
      expect(inLive('#2'), findsOneWidget);
      expect(find.text('#4'), findsOneWidget);
      expect(find.text('#3'), findsWidgets);
      expect(
        find.byKey(const ValueKey<String>('moment-journey-live-unranked')),
        findsNothing,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Nov 5: #3, Live now, provisional: #2')),
        findsOneWidget,
      );
      // The provisional position is never added to the history.
      expect([for (final day in journey.days) day.rank], [4, 3]);
      semantics.dispose();
    });

    group('The unified Chart Journey (owner direction 2026-12-10)', () {
      MomentChartJourney withMoves(
        List<ChartRankObservation> moves, {
        int? live = 3,
        List<ChartDayStanding>? days,
      }) => MomentChartJourney(
        chartType: ChartType.songs,
        entityId: 'song-angel',
        days:
            days ??
            [
              ChartDayStanding(dayStartLocal: DateTime(2026, 11, 4), rank: 20),
              ChartDayStanding(dayStartLocal: DateTime(2026, 11, 5), rank: 8),
            ],
        totals: const ChartDayTotals(chartDays: 2, hot100Days: 2),
        peakRank: 3,
        currentRank: live,
        observations: moves,
      );
      final today = DateTime(_at.year, _at.month, _at.day);
      final moves = [
        // Yesterday's climb: history, never today's yellow.
        ChartRankObservation(
          rank: 8,
          at: today.subtract(const Duration(hours: 3)).toUtc(),
          previousRank: 20,
        ),
        ChartRankObservation(
          rank: 16,
          at: today.add(const Duration(minutes: 30)).toUtc(),
          previousRank: 20,
        ),
        ChartRankObservation(
          rank: 3,
          at: today.add(const Duration(hours: 1)).toUtc(),
          previousRank: 16,
        ),
      ];
      Finder jumps() => find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(
              'moment-journey-jump-',
            ),
      );

      testWidgets('one timeline: pink closes, then today\'s yellow climbs at '
          'the threshold, then blue LIVE; no Daily/Intraday switch', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await open(tester, allTime, (_, _) async => withMoves(moves));
        expect(find.text('Daily'), findsNothing);
        expect(find.text('Intraday'), findsNothing);
        // 16 -> 3 (13) is a climb at 10+; 20 -> 16 (4) is not; yesterday's
        // 20 -> 8 is not today's.
        expect(
          find.bySemanticsLabel(
            RegExp(
              r'Nov 4: #20, Nov 5: #8, Today 1:00 AM: #3, climbed 13 '
              r'positions, Live now, provisional: #3',
            ),
          ),
          findsOneWidget,
        );
        expect(jumps(), findsOneWidget);
        expect(
          find.descendant(of: jumps(), matching: find.text('+13')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: jumps(), matching: find.text('1:00 AM')),
          findsOneWidget,
        );
        expect(inLive('LIVE'), findsOneWidget);
        expect(inLive('#3'), findsOneWidget);
        // The legend names each marker.
        final legend = find.byKey(
          ValueKey<String>('moment-journey-legend-${allTime.id}'),
        );
        for (final name in const ['Day close', 'Climb today', 'Live']) {
          expect(
            find.descendant(of: legend, matching: find.text(name)),
            findsOneWidget,
          );
        }

        await chooseClimb(tester, allTime, 15);
        expect(jumps(), findsNothing);
        expect(find.bySemanticsLabel(RegExp('climbed')), findsNothing);
        await chooseClimb(tester, allTime, 5);
        expect(jumps(), findsOneWidget, reason: 'the 4-place move stays out');
        semantics.dispose();
      });

      testWidgets('every one of today\'s climbs is reachable, none capped', (
        tester,
      ) async {
        final many = [
          for (var i = 0; i < 12; i++)
            ChartRankObservation(
              rank: 150 - i * 12,
              at: today.add(Duration(minutes: 10 + i * 20)).toUtc(),
              previousRank: 150 - i * 12 + 12,
            ),
        ];
        await open(
          tester,
          allTime,
          (_, _) async => withMoves(many, live: 18),
          size: const Size(400, 2400),
        );
        expect(jumps(), findsNWidgets(12));
        expect(find.textContaining('moves today'), findsNothing);
      });

      testWidgets('a long history opens at the newest end and scrolls left '
          'to the first day', (tester) async {
        final days = [
          for (var i = 0; i < 40; i++)
            ChartDayStanding(
              dayStartLocal: DateTime(2026, 9, 26 + i),
              rank: 60 - i,
            ),
        ];
        await open(
          tester,
          allTime,
          (_, _) async => withMoves(const [], days: days, live: 12),
          size: const Size(400, 2400),
        );
        final timeline = find.byKey(
          ValueKey<String>('moment-journey-timeline-${allTime.id}'),
        );
        final box = tester.getRect(timeline);
        bool visible(String text) {
          final f = find.descendant(of: timeline, matching: find.text(text));
          if (f.evaluate().isEmpty) return false;
          final r = tester.getRect(f.first);
          return r.right > box.left && r.left < box.right;
        }

        expect(visible('LIVE'), isTrue);
        expect(visible('Nov 4'), isTrue, reason: 'the last completed day');
        expect(visible('Sep 26'), isFalse);
        await tester.drag(timeline, const Offset(5000, 0));
        await tester.pumpAndSettle();
        expect(visible('Sep 26'), isTrue);
        expect(visible('LIVE'), isFalse);
      });

      // EXPR-1.5-ACCEPTANCE-CLOSURE item 10: one compact climb filter.
      testWidgets('the climb filter: one 48 dp button at 10+ by default, '
          'a menu of 5+, 10+ and 15+ as radio items', (tester) async {
        final semantics = tester.ensureSemantics();
        await open(tester, allTime, (_, _) async => withMoves(const []));
        final filter = find.byKey(
          ValueKey<String>('moment-journey-threshold-${allTime.id}'),
        );
        expect(find.text('Climbs 10+'), findsOneWidget);
        expect(find.text('Mark climbs of'), findsNothing);
        final size = tester.getSize(
          find.descendant(of: filter, matching: find.byType(OutlinedButton)),
        );
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        expect(
          tester.getSemantics(
            find.bySemanticsLabel('Mark climbs of 10 or more positions'),
          ),
          matchesSemantics(
            label: 'Mark climbs of 10 or more positions',
            isButton: true,
            hasTapAction: true,
            hasExpandedState: true,
          ),
        );
        // Closed: no choices on screen.
        expect(
          find.byKey(const ValueKey<String>('moment-journey-threshold-5')),
          findsNothing,
        );
        await tester.tap(filter);
        await tester.pumpAndSettle();
        for (final choice in const [5, 10, 15]) {
          final item = find.byKey(
            ValueKey<String>('moment-journey-threshold-$choice'),
          );
          expect(item, findsOneWidget);
          expect(
            find.descendant(
              of: item,
              matching: find.text('$choice+ positions'),
            ),
            findsOneWidget,
          );
          expect(tester.getSize(item).height, greaterThanOrEqualTo(48));
          final radio = tester.widget<RadioMenuButton<int>>(
            find.descendant(
              of: item,
              matching: find.byType(RadioMenuButton<int>),
            ),
          );
          expect(radio.groupValue, 10);
        }
        await tester.tap(
          find.byKey(const ValueKey<String>('moment-journey-threshold-15')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Climbs 15+'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Mark climbs of 15 or more positions'),
          findsOneWidget,
        );
        semantics.dispose();
      });

      testWidgets('the climb filter opens and chooses from the keyboard', (
        tester,
      ) async {
        await open(tester, allTime, (_, _) async => withMoves(const []));
        final button = find.descendant(
          of: find.byKey(
            ValueKey<String>('moment-journey-threshold-${allTime.id}'),
          ),
          matching: find.byType(OutlinedButton),
        );
        final focus = tester.widget<OutlinedButton>(button).focusNode!;
        focus.requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('moment-journey-threshold-5')),
          findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.text('Climbs 5+'), findsOneWidget);
      });

      final seven = withMoves(
        [moves.last],
        days: [
          for (final (i, rank) in const [41, 37, 36, 22, 19, 18, 12].indexed)
            ChartDayStanding(
              dayStartLocal: DateTime(2026, 10, 30 + i),
              rank: rank,
            ),
        ],
      );

      // The test font is much wider than Roboto (a square per letter).
      for (final (scale, width) in const [
        (1.0, 800.0),
        (1.0, 384.0),
        (1.3, 384.0),
        (2.0, 420.0),
      ]) {
        testWidgets('${scale}x text at $width dp: every rank, date, time and '
            'LIVE at the full size and unclipped, reachable by scrolling', (
          tester,
        ) async {
          await open(
            tester,
            allTime,
            (_, _) async => seven,
            textScale: scale,
            size: Size(width, 2400),
          );
          final timeline = find.byKey(
            ValueKey<String>('moment-journey-timeline-${allTime.id}'),
          );
          await tester.scrollUntilVisible(
            timeline,
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final shown = <String>[];
          for (final e
              in find
                  .descendant(
                    of: find.descendant(
                      of: timeline,
                      matching: find.byType(Text),
                    ),
                    matching: find.byType(RichText),
                  )
                  .evaluate()) {
            final p = e.renderObject! as RenderParagraph;
            final text = p.text.toPlainText();
            shown.add(text);
            expect(p.didExceedMaxLines, isFalse, reason: text);
            expect(p.textScaler.scale(10), closeTo(scale * 10, 0.001));
            expect(
              p.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(p.size.width + 0.5),
              reason: text,
            );
          }
          expect(
            find.descendant(of: timeline, matching: find.byType(FittedBox)),
            findsNothing,
          );
          for (final label in const [
            '#41', '#37', '#36', '#22', '#19', '#18', '#12', '#3', //
            'Oct 30', 'Oct 31', 'Nov 1', 'Nov 5', '1:00 AM', '+13', 'LIVE',
          ]) {
            expect(shown, contains(label), reason: label);
          }
        });
      }

      testWidgets('at 2x the filter moves under the legend; at 1x they share '
          'a row', (tester) async {
        // The test font is about twice Roboto's width.
        Future<(Rect, Rect)> rects(double scale, double width) async {
          await open(
            tester,
            allTime,
            (_, _) async => seven,
            textScale: scale,
            size: Size(width, 2400),
          );
          return (
            tester.getRect(
              find.byKey(
                ValueKey<String>('moment-journey-legend-${allTime.id}'),
              ),
            ),
            tester.getRect(
              find.byKey(
                ValueKey<String>('moment-journey-threshold-${allTime.id}'),
              ),
            ),
          );
        }

        final (legend1, filter1) = await rects(1, 900);
        expect(filter1.left, greaterThan(legend1.right));
        final (legend2, filter2) = await rects(2, 600);
        expect(tester.takeException(), isNull);
        expect(filter2.top, greaterThanOrEqualTo(legend2.bottom));
      });

      testWidgets('High Contrast keeps pink history, blue LIVE and yellow '
          'climbs apart, each at least 7:1 on the card', (tester) async {
        late MomentEditorialPalette palette;
        await tester.pumpWidget(
          MaterialApp(
            theme: SonusThemeFactory.build(
              const SonusAppearanceSpec(highContrast: true),
            ),
            home: Builder(
              builder: (context) {
                final theme = SonusTheme.of(context);
                palette = MomentEditorialPalette.of(
                  theme.colors,
                  theme.decoration,
                );
                return const SizedBox();
              },
            ),
          ),
        );
        expect(palette.highContrast, isTrue);
        final series = MomentJourneyColors.of(palette);
        final colors = [series.history, series.live, series.climb];
        for (final c in colors) {
          expect(
            MomentEditorialPalette.contrast(c, palette.surface),
            greaterThanOrEqualTo(MomentJourneyColors.highContrastRatio),
          );
        }
        expect(colors.toSet(), hasLength(3));
        // Distinct hues, not three shades of the text colour.
        final hues = [for (final c in colors) HSVColor.fromColor(c).hue];
        for (var i = 0; i < hues.length; i++) {
          for (var j = i + 1; j < hues.length; j++) {
            final d = (hues[i] - hues[j]).abs();
            expect(math.min(d, 360 - d), greaterThan(40));
          }
        }
        // Other Moments surfaces keep the text colour in High Contrast.
        expect(palette.pink, palette.outline);
      });

      testWidgets('the default colours: a yellow climb and a blue LIVE, '
          'apart from the pink history', (tester) async {
        late MomentEditorialPalette palette;
        await tester.pumpWidget(
          MaterialApp(
            theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
            home: Builder(
              builder: (context) {
                final theme = SonusTheme.of(context);
                palette = MomentEditorialPalette.of(
                  theme.colors,
                  theme.decoration,
                );
                return const SizedBox();
              },
            ),
          ),
        );
        final series = MomentJourneyColors.of(palette);
        final yellow = HSVColor.fromColor(series.climb).hue;
        final blue = HSVColor.fromColor(series.live).hue;
        expect(yellow, inInclusiveRange(40, 60));
        expect(blue, inInclusiveRange(200, 235));
      });

      testWidgets('no climb today: no yellow marker, and nothing invented', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await open(tester, allTime, (_, _) async => withMoves(const []));
        expect(jumps(), findsNothing);
        expect(
          find.bySemanticsLabel(
            RegExp(r'Nov 4: #20, Nov 5: #8, Live now, provisional: #3'),
          ),
          findsOneWidget,
        );
        semantics.dispose();
      });
    });

    testWidgets('not charting now: an explicit unranked live state', (
      tester,
    ) async {
      await open(tester, allTime, (_, _) async => journeyWith(null));

      expect(inLive('LIVE'), findsOneWidget);
      expect(inLive('—'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('moment-journey-live-unranked')),
        findsOneWidget,
      );
      expect(find.text('Not on the all-time chart right now.'), findsOneWidget);
    });

    testWidgets('a weekly story has no live position', (tester) async {
      final weekly = _story([
        _event(
          ChartMomentScope.finalized,
          ChartMomentEventType.newPeak,
          previousRank: 9,
          currentRank: 3,
        ),
      ]);
      await open(tester, weekly, (_, _) async => journeyWith(2));
      expect(live(), findsNothing);
      expect(find.text('LIVE'), findsNothing);
    });

    testWidgets('one completed day and charting now still shows the live '
        'position', (tester) async {
      await open(
        tester,
        allTime,
        (_, _) async => journeyWith(
          7,
          history: [
            ChartDayStanding(dayStartLocal: DateTime(2026, 11, 5), rank: 9),
          ],
        ),
      );
      expect(chart(allTime), findsOneWidget);
      expect(inLive('#7'), findsOneWidget);
    });

    testWidgets('charted before, off the chart now: its whole history with '
        'the gaps, and LIVE unranked', (tester) async {
      final offChart = [
        for (var day = 1; day <= 9; day++)
          ChartDayStanding(
            dayStartLocal: DateTime(2026, 10, 27 + day),
            rank: day <= 2 ? 40 : null,
          ),
      ];
      await open(
        tester,
        allTime,
        (_, _) async => journeyWith(null, history: offChart),
      );
      expect(chart(allTime), findsOneWidget);
      expect(unavailable(allTime), findsNothing);
      expect(inLive('—'), findsOneWidget);
      expect(find.text('#40'), findsNWidgets(2));
    });

    testWidgets('no ranked day and not charting now: the unavailable '
        'message, never an empty chart', (tester) async {
      final offChart = [
        for (var day = 1; day <= 3; day++)
          ChartDayStanding(dayStartLocal: DateTime(2026, 11, day), rank: null),
      ];
      await open(
        tester,
        allTime,
        (_, _) async => journeyWith(null, history: offChart),
      );
      expect(chart(allTime), findsNothing);
      expect(unavailable(allTime), findsOneWidget);
    });

    testWidgets('the live marker pulses continuously while it is shown', (
      tester,
    ) async {
      await open(
        tester,
        allTime,
        (_, _) async => journeyWith(2),
        reduceMotion: false,
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue, reason: 'pulsing');
      await tester.pump(const Duration(seconds: 10));
      expect(tester.hasRunningAnimations, isTrue, reason: 'still pulsing');
    });

    testWidgets('off the chart now: no live marker, so no pulse', (
      tester,
    ) async {
      await open(
        tester,
        allTime,
        (_, _) async => journeyWith(null),
        reduceMotion: false,
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Reduce Motion: no pulse', (tester) async {
      await open(
        tester,
        allTime,
        (_, _) async => journeyWith(2),
        reduceMotion: true,
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
      expect(inLive('#2'), findsOneWidget);
    });

    testWidgets('new listening refreshes the live position in place', (
      tester,
    ) async {
      final changes = LibraryChangeSignal();
      var rank = 5;
      var loads = 0;
      await open(tester, allTime, (_, _) async {
        loads++;
        return journeyWith(rank);
      }, changes: changes);
      expect(inLive('#5'), findsOneWidget);

      rank = 1;
      changes.notify(LibraryChangeKind.listeningRecorded);
      await tester.pump(const Duration(milliseconds: 300));
      // While it reloads, the journey stays on screen.
      expect(chart(allTime), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(inLive('#1'), findsOneWidget);
      expect(find.text('#4'), findsOneWidget, reason: 'history unchanged');
    });
  });

  // Owner direction 2026-12-10: Related is an editorial list that never
  // includes the story's own song.
  group('Related', () {
    final opened = <String>[];
    setUp(opened.clear);

    MomentRelatedLink link(
      String kind,
      String title, {
      String? id,
      String? artist = 'Madison Beer',
      String? context,
    }) => MomentRelatedLink(
      kind: kind,
      id: id,
      title: title,
      subtitle: '$kind • Madison Beer',
      artist: kind == 'Artist' ? null : artist,
      context: context,
      image: MomentImage(
        kind: kind == 'Artist'
            ? MomentImageKind.portrait
            : MomentImageKind.cover,
        entityId: id ?? title,
      ),
      onOpen: () => opened.add('$kind:${id ?? title}'),
    );

    Future<void> pumpRelated(
      WidgetTester tester,
      List<MomentRelatedLink> related, {
      double textScale = 1,
      Size size = const Size(400, 2400),
    }) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final story = _story([
        _event(
          ChartMomentScope.finalized,
          ChartMomentEventType.newPeak,
          currentRank: 3,
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: MomentStoryPage(
            story: story,
            now: _at,
            journey: loader,
            related: related,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<String> rowKeys(WidgetTester tester) {
      final rows = find.descendant(
        of: find.byKey(const ValueKey<String>('moment-story-related-list')),
        matching: find.byType(InkWell),
      );
      return [
        for (final element in rows.evaluate())
          (element.widget.key! as ValueKey<String>).value,
      ];
    }

    test("curate: never the story's own song, by id or under its title "
        '(its own Single); each link once; release, songs, artist', () {
      final curated = MomentRelatedLink.curate(
        [
          link('Song', 'angel wings', id: 'song-angel'),
          link('Song', 'Angel Wings ', id: 'song-angel-duplicate'),
          link('Song', 'Spinnin', id: 'song-spin'),
          link('Song', 'Spinnin', id: 'song-spin'),
          link('Single', 'angel wings - Single'),
          link('Artist', 'Madison Beer'),
          link('Album', 'Locket'),
        ],
        chartType: ChartType.songs,
        entityId: 'song-angel',
        entityTitle: 'angel wings',
      );
      expect(
        [for (final l in curated) '${l.kind}:${l.id ?? l.title}'],
        ['Album:Locket', 'Song:song-spin', 'Artist:Madison Beer'],
      );
    });

    test('curate: an album named like the song stays (it is the album); '
        'an album story keeps its links; at most five', () {
      expect(
        MomentRelatedLink.curate(
          [link('Album', 'angel wings')],
          chartType: ChartType.songs,
          entityId: 'song-angel',
          entityTitle: 'angel wings',
        ),
        hasLength(1),
      );
      final many = MomentRelatedLink.curate(
        [
          for (var i = 0; i < 8; i++) link('Song', 'Song $i', id: 's$i'),
          link('Album', 'Locket'),
          link('Artist', 'Madison Beer'),
        ],
        chartType: ChartType.albums,
        entityId: 'album-locket',
        entityTitle: 'Locket',
      );
      expect(many, hasLength(MomentRelatedLink.maxShown));
      expect(many.first.kind, 'Album');
    });

    test('context lines', () {
      expect(
        MomentRelatedLink.songContext(sameAlbum: true, albumTitle: 'Locket'),
        'Also on Locket',
      );
      expect(
        MomentRelatedLink.songContext(sameAlbum: false, albumTitle: 'Locket'),
        'More by this artist',
      );
      expect(
        MomentRelatedLink.releaseContext('EP', songStory: true),
        "The EP it's on",
      );
      expect(
        MomentRelatedLink.releaseContext('Album', songStory: true),
        "The album it's on",
      );
      expect(
        MomentRelatedLink.releaseContext('Album', songStory: false),
        'Album',
      );
    });

    testWidgets('an editorial list: thumbnail, title, artist, context, '
        'rules between rows, no boxed cards; rows open their links', (
      tester,
    ) async {
      await pumpRelated(tester, [
        link('Song', 'angel wings', id: 'song-angel'),
        link('Song', 'Spinnin', id: 'song-spin', context: 'Also on Locket'),
        link('Album', 'Locket', context: "The album it's on"),
        link('Artist', 'Madison Beer', context: 'Artist'),
      ]);

      expect(find.text('Related'), findsOneWidget);
      expect(rowKeys(tester), [
        'moment-story-related-Album',
        'moment-story-related-Song-song-spin',
        'moment-story-related-Artist',
      ]);
      final list = find.byKey(
        const ValueKey<String>('moment-story-related-list'),
      );
      expect(
        find.descendant(of: list, matching: find.byType(Divider)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: list, matching: find.text('angel wings')),
        findsNothing,
      );
      expect(
        find.descendant(of: list, matching: find.text('Also on Locket')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: list, matching: find.text('Madison Beer')),
        findsNWidgets(3),
        reason: 'the byline of the album and song, and the artist row',
      );
      // No panel behind a row: the rows sit on the page.
      expect(
        find.descendant(
          of: list,
          matching: find.byWidgetPredicate((w) => w is Ink),
        ),
        findsNothing,
      );
      // Small thumbnails.
      final thumb = find.descendant(
        of: find.byKey(const ValueKey<String>('moment-story-related-Album')),
        matching: find.byType(MomentArtwork),
      );
      expect(tester.getSize(thumb), const Size(48, 48));
      // Each row is at least a comfortable touch target.
      for (final key in rowKeys(tester)) {
        expect(
          tester.getSize(find.byKey(ValueKey<String>(key))).height,
          greaterThanOrEqualTo(48),
        );
      }

      await tester.ensureVisible(
        find.byKey(
          const ValueKey<String>('moment-story-related-Song-song-spin'),
        ),
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('moment-story-related-Song-song-spin'),
        ),
      );
      expect(opened, ['Song:song-spin']);
    });

    testWidgets('nothing relevant left: no Related section', (tester) async {
      await pumpRelated(tester, [
        link('Song', 'angel wings', id: 'song-angel'),
        link('Single', 'angel wings'),
      ]);
      expect(find.text('Related'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('moment-story-related-list')),
        findsNothing,
      );
    });

    testWidgets('large text: rows wrap, nothing overflows', (tester) async {
      await pumpRelated(
        tester,
        [
          link(
            'Song',
            'A very long song title that will not fit on one line at all',
            id: 'long',
            context: 'Also on A Rather Long Deluxe Edition Title',
          ),
          link('Artist', 'Madison Beer', context: 'Artist'),
        ],
        textScale: 2,
        size: const Size(360, 4000),
      );
      expect(tester.takeException(), isNull);
      expect(rowKeys(tester), hasLength(2));
    });
  });
}

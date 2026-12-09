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
      bool reduceMotion = false,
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

    group('Daily History and Intraday (EXPR-1.5-ACCEPTANCE items 24-26)', () {
      MomentChartJourney withMoves(List<ChartRankObservation> moves) =>
          MomentChartJourney(
            chartType: ChartType.songs,
            entityId: 'song-angel',
            days: [
              ChartDayStanding(dayStartLocal: DateTime(2026, 11, 4), rank: 20),
              ChartDayStanding(dayStartLocal: DateTime(2026, 11, 5), rank: 8),
            ],
            totals: const ChartDayTotals(chartDays: 2, hot100Days: 2),
            peakRank: 3,
            currentRank: 3,
            observations: moves,
          );
      final today = DateTime(_at.year, _at.month, _at.day);

      testWidgets('the daily view rings a notable climb in gold, at the '
          'chosen threshold', (tester) async {
        final semantics = tester.ensureSemantics();
        await open(tester, allTime, (_, _) async => withMoves(const []));
        expect(find.text('Daily'), findsOneWidget);
        // 20 -> 8 is a climb of 12: marked at 10+, the default.
        expect(
          find.bySemanticsLabel(RegExp(r'#8, climbed 12 positions')),
          findsOneWidget,
        );
        await chooseClimb(tester, allTime, 15);
        expect(find.bySemanticsLabel(RegExp('climbed 12')), findsNothing);
        await chooseClimb(tester, allTime, 5);
        // 8 -> LIVE 3 is a climb of 5.
        expect(
          find.bySemanticsLabel(RegExp(r'provisional: #3, climbed 5')),
          findsOneWidget,
        );
        semantics.dispose();
      });

      testWidgets("intraday: today's observed positions, with times and gold "
          "on a big climb", (tester) async {
        final semantics = tester.ensureSemantics();
        await open(
          tester,
          allTime,
          (_, _) async => withMoves([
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
          ]),
        );
        await tester.tap(find.text('Intraday'));
        await tester.pumpAndSettle();
        final chart = find.byKey(
          ValueKey<String>('moment-journey-intraday-${allTime.id}'),
        );
        expect(chart, findsOneWidget);
        // Yesterday's move is not today's.
        expect(
          find.descendant(of: chart, matching: find.text('#8')),
          findsNothing,
        );
        expect(
          find.descendant(of: chart, matching: find.text('#16')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: chart, matching: find.text('#3')),
          findsOneWidget,
        );
        // 16 -> 3 is gold at 10+; 20 -> 16 is not.
        expect(
          find.bySemanticsLabel(RegExp(r'#3, climbed 13 positions')),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel(RegExp('climbed 4')), findsNothing);
        await chooseClimb(tester, allTime, 15);
        expect(find.bySemanticsLabel(RegExp('climbed')), findsNothing);
        semantics.dispose();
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

      final seven = MomentChartJourney(
        chartType: ChartType.songs,
        entityId: 'song-angel',
        days: [
          for (final (i, rank) in const [41, 37, 36, 22, 19, 18, 12].indexed)
            ChartDayStanding(
              dayStartLocal: DateTime(2026, 10, 30 + i),
              rank: rank,
            ),
        ],
        totals: const ChartDayTotals(chartDays: 7, hot100Days: 7),
        peakRank: 3,
        currentRank: 3,
      );

      // The test font is much wider than Roboto (a square per letter): 800
      // dp fits the labels under their points at 1x; 420-480 dp do not at
      // 2x. (Narrower at 2x, the facts card's "Sonus 100" alone would not
      // fit in this font.)
      for (final (scale, width, layout) in const [
        (1.0, 800.0, 'columns'),
        (1.0, 384.0, null),
        (1.3, 384.0, null),
        (2.0, 420.0, 'table'),
        (2.0, 480.0, 'table'),
      ]) {
        testWidgets('${scale}x text at $width dp: every rank, date and LIVE '
            'at the full size, nothing overflows', (tester) async {
          await open(
            tester,
            allTime,
            (_, _) async => seven,
            textScale: scale,
            size: Size(width, 2400),
          );
          // Large text in the test font pushes the card down the list.
          await tester.scrollUntilVisible(
            find.byKey(ValueKey<String>('moment-story-journey-${allTime.id}')),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (layout != null) {
            expect(
              find.byKey(ValueKey<String>('moment-journey-labels-$layout')),
              findsOneWidget,
            );
          }
          final card = find.byKey(
            ValueKey<String>('moment-story-journey-${allTime.id}'),
          );
          final cardBox = tester.renderObject<RenderBox>(card);
          final cardRect = cardBox.localToGlobal(Offset.zero) & cardBox.size;
          final shown = <String>[];
          for (final e
              in find
                  .descendant(
                    of: find.descendant(of: card, matching: find.byType(Text)),
                    matching: find.byType(RichText),
                  )
                  .evaluate()) {
            final p = e.renderObject! as RenderParagraph;
            final text = p.text.toPlainText();
            shown.add(text.replaceAll('\n', ' '));
            expect(p.didExceedMaxLines, isFalse, reason: text);
            expect(p.textScaler.scale(10), closeTo(scale * 10, 0.001));
            final r = p.localToGlobal(Offset.zero) & p.size;
            expect(r.left, greaterThanOrEqualTo(cardRect.left - 0.01));
            expect(r.right, lessThanOrEqualTo(cardRect.right + 0.01));
            // Each label is wide enough for its longest line, unclipped.
            expect(
              p.getMaxIntrinsicWidth(double.infinity) <= p.size.width + 0.5 ||
                  text.contains(' '),
              isTrue,
              reason: text,
            );
          }
          // Nothing scales a label down.
          expect(
            find.descendant(of: card, matching: find.byType(FittedBox)),
            findsNothing,
          );
          for (final label in const [
            '#41', '#37', '#36', '#22', '#19', '#18', '#12', '#3', //
            'Oct 30', 'Oct 31', 'Nov 1', 'Nov 5', 'LIVE',
          ]) {
            expect(shown, contains(label), reason: label);
          }
        });
      }

      testWidgets('at 2x the filter moves under the view switch; at 1x they '
          'share a row', (tester) async {
        Future<(Rect, Rect)> rects(double scale) async {
          await open(
            tester,
            allTime,
            (_, _) async => seven,
            textScale: scale,
            size: const Size(600, 2400),
          );
          return (
            tester.getRect(
              find.byKey(
                ValueKey<String>('moment-journey-views-${allTime.id}'),
              ),
            ),
            tester.getRect(
              find.byKey(
                ValueKey<String>('moment-journey-threshold-${allTime.id}'),
              ),
            ),
          );
        }

        final (views1, filter1) = await rects(1);
        expect(filter1.left, greaterThan(views1.right));
        final (views2, filter2) = await rects(2);
        expect(tester.takeException(), isNull);
        expect(filter2.top, greaterThanOrEqualTo(views2.bottom));
      });

      testWidgets('High Contrast keeps pink history, cyan LIVE and gold '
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

      testWidgets('intraday with nothing observed today says so', (
        tester,
      ) async {
        await open(tester, allTime, (_, _) async => withMoves(const []));
        await tester.tap(find.text('Intraday'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            ValueKey<String>('moment-journey-intraday-empty-${allTime.id}'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('No position changes observed today'),
          findsOneWidget,
        );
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

    testWidgets('no ranked day shown and not charting now: the unavailable '
        'message, never an empty chart', (tester) async {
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
      expect(chart(allTime), findsNothing);
      expect(unavailable(allTime), findsOneWidget);
    });

    testWidgets('the marker pulses a few times, then rests', (tester) async {
      await open(
        tester,
        allTime,
        (_, _) async => journeyWith(2),
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue, reason: 'pulsing');

      await tester.pump(const Duration(seconds: 5));
      expect(tester.hasRunningAnimations, isFalse, reason: 'at rest');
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
}

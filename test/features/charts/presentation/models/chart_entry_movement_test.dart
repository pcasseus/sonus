import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/models/chart_journey_facts.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_ranking_history.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/presentation/models/chart_entry_movement.dart';
import 'package:sonus_next/features/charts/presentation/widgets/chart_movement_indicator.dart';

final now = DateTime.utc(2026, 10, 30, 12);

ChartEntry entry({
  required int rank,
  required ChartMovement movement,
  int? previousFinalRank,
  int? previousExtendedRank,
  int? priorPeakRank,
  DateTime? firstChartedAt,
  DateTime? firstHot100At,
  int? peakRank,
  DateTime? peakAchievedAt,
  ChartJourneyFacts? journey,
}) => ChartEntry(
  entity: const ChartEntitySnapshot(
    entityId: 'song',
    title: 'Song',
    artistName: 'Artist',
  ),
  rank: rank,
  qualifiedStreamCount: 10,
  lastQualifiedAt: now,
  peakRank: peakRank ?? rank,
  peakAchievedAt: peakAchievedAt ?? now,
  weeksOnChart: 3,
  movement: movement,
  previousFinalRank: previousFinalRank,
  previousExtendedRank: previousExtendedRank,
  priorPeakRank: priorPeakRank,
  firstChartedAt: firstChartedAt,
  firstHot100At: firstHot100At,
  journey: journey,
);

ChartEntryMovement live(ChartEntry e, {DateTime? at}) =>
    ChartEntryMovement.of(e, live: true, now: at ?? now);

ChartEntryMovement finalized(
  ChartEntry e, {
  DateTime? weekStart,
  DateTime? weekEnd,
}) => ChartEntryMovement.of(
  e,
  live: false,
  now: now,
  weekStartUtc: weekStart,
  weekEndUtc: weekEnd,
);

void main() {
  group('movement', () {
    test('a climb: green +N with a bounded position percentage', () {
      final m = live(
        entry(rank: 6, movement: ChartMovement.up, previousFinalRank: 10),
      );
      expect(m.kind, ChartMoveKind.up);
      expect(m.positions, 4);
      expect(m.positionPercent, closeTo(4 / 99 * 100, 1e-9));
      expect(m.shortLabel, '+4');
      expect(m.percentLabel, '+4% position');
      expect(m.spokenLabel(6), 'Up 4 positions');
      expect(m.spokenLabel(6), isNot(contains('percent')));
    });

    test('a fall from #1 to #100 is exactly −100%; = has no percentage', () {
      final m = live(
        entry(rank: 100, movement: ChartMovement.down, previousFinalRank: 1),
      );
      expect(m.positions, -99);
      expect(m.positionPercent, -100);
      expect(m.shortLabel, '−99');
      expect(m.percentLabel, '−100% position');

      final same = live(
        entry(rank: 12, movement: ChartMovement.same, previousFinalRank: 12),
      );
      expect(same.kind, ChartMoveKind.same);
      expect(same.shortLabel, '=');
      expect(same.percentLabel, isNull);
    });

    test('Bubbling Under moves on its own scale', () {
      final m = live(
        entry(
          rank: 150,
          movement: ChartMovement.reentry,
          previousExtendedRank: 160,
        ),
      );
      expect(m.zone, ChartZone.bubblingUnder);
      expect(m.kind, ChartMoveKind.up);
      expect(m.positions, 10);
      expect(m.positionPercent, closeTo(10 / 99 * 100, 1e-9));
    });

    test('across rank 100: real positions, never a percentage', () {
      // All-time view: the stored movement compares with #150.
      final promoted = live(
        entry(rank: 80, movement: ChartMovement.up, previousFinalRank: 150),
      );
      expect(promoted.kind, ChartMoveKind.promoted);
      expect(promoted.positions, 70);
      expect(promoted.positionPercent, isNull);
      expect(promoted.crossChartNote, 'from Bubbling Under');

      final demoted = live(
        entry(rank: 120, movement: ChartMovement.down, previousFinalRank: 90),
      );
      expect(demoted.kind, ChartMoveKind.demoted);
      expect(demoted.positions, -30);
      expect(demoted.positionPercent, isNull);
      expect(demoted.crossChartNote, 'to Bubbling Under');
    });

    test('a recorded Hot 100 debut from Bubbling Under stays NEW', () {
      final m = finalized(
        entry(
          rank: 80,
          movement: ChartMovement.newEntry,
          previousExtendedRank: 150,
        ),
      );
      expect(m.kind, ChartMoveKind.debut);
      expect(m.achievement, ChartAchievement.newEntry);
      expect(m.positionPercent, isNull);
    });

    test('missing history: no movement and no percentage is invented', () {
      final m = live(entry(rank: 40, movement: ChartMovement.same));
      expect(m.kind, ChartMoveKind.unknown);
      expect(m.positions, isNull);
      expect(m.positionPercent, isNull);
      expect(m.shortLabel, '');
      expect(m.achievement, ChartAchievement.none);
    });
  });

  group('achievements', () {
    test('NEW wins over a simultaneous new peak; a #1 debut says so', () {
      final m = live(
        entry(
          rank: 1,
          movement: ChartMovement.newEntry,
          priorPeakRank: 50,
          firstHot100At: now.subtract(const Duration(hours: 2)),
        ),
      );
      expect(m.achievement, ChartAchievement.newEntry);
      // EXPR-1.5-ACCEPTANCE item 23: live status is announced once, at the
      // chart level, not on each row.
      expect(m.spokenLabel(1), 'New entry at number 1');
    });

    test(
      'a new peak beats the best finalized position; live is provisional',
      () {
        final m = live(
          entry(
            rank: 7,
            movement: ChartMovement.up,
            previousFinalRank: 12,
            priorPeakRank: 9,
          ),
        );
        expect(m.achievement, ChartAchievement.newPeak);
        expect(m.highlighted, isTrue);
        expect(m.provisional, isTrue);
        expect(m.spokenLabel(7), endsWith(', new peak'));

        final notBetter = live(
          entry(
            rank: 9,
            movement: ChartMovement.up,
            previousFinalRank: 12,
            priorPeakRank: 9,
          ),
        );
        expect(notBetter.achievement, ChartAchievement.none);
      },
    );

    test('a finalized week shows a peak reached in that week as final', () {
      final start = DateTime.utc(2026, 10, 18);
      final end = DateTime.utc(2026, 10, 25);
      final m = finalized(
        entry(
          rank: 5,
          movement: ChartMovement.up,
          previousFinalRank: 9,
          peakRank: 5,
          peakAchievedAt: DateTime.utc(2026, 10, 20),
        ),
        weekStart: start,
        weekEnd: end,
      );
      expect(m.achievement, ChartAchievement.newPeak);
      expect(m.provisional, isFalse);
      expect(m.spokenLabel(5), endsWith(', new peak'));

      final earlierPeak = finalized(
        entry(
          rank: 5,
          movement: ChartMovement.up,
          previousFinalRank: 9,
          peakRank: 5,
          peakAchievedAt: DateTime.utc(2026, 9, 1),
        ),
        weekStart: start,
        weekEnd: end,
      );
      expect(earlierPeak.achievement, ChartAchievement.none);
    });

    test('NEW and RE-ENTRY stay highlighted for 24 hours on a live chart', () {
      ChartEntryMovement reentryAt(Duration ago, {bool isLive = true}) =>
          ChartEntryMovement.of(
            entry(
              rank: 30,
              movement: ChartMovement.reentry,
              firstHot100At: now.subtract(ago),
            ),
            live: isLive,
            now: now,
          );
      expect(
        reentryAt(const Duration(hours: 23, minutes: 59)).highlighted,
        isTrue,
      );
      expect(reentryAt(const Duration(hours: 24)).highlighted, isFalse);
      expect(
        reentryAt(const Duration(hours: 30)).achievement,
        ChartAchievement.reentry,
        reason: 'the fact stays',
      );
      expect(
        reentryAt(const Duration(hours: 1), isLive: false).highlighted,
        isFalse,
        reason: 'a finalized week shows the fact, not a highlight',
      );
      final unknown = live(entry(rank: 30, movement: ChartMovement.reentry));
      expect(unknown.highlighted, isFalse, reason: 'no first appearance');
    });

    test('Bubbling Under debuts expire from their first Top 200 time', () {
      final m = live(
        entry(
          rank: 140,
          movement: ChartMovement.newEntry,
          firstChartedAt: now.subtract(const Duration(hours: 3)),
          firstHot100At: now.subtract(const Duration(hours: 40)),
        ),
      );
      expect(m.achievement, ChartAchievement.newEntry);
      expect(m.highlighted, isTrue);
    });
  });

  group('engines record display facts without changing ranks', () {
    test('weekly: first Top 200 / Top 100 times, prior peak and last week', () {
      final t0 = DateTime.utc(2026, 10, 26, 10);
      final results = ChartRankingEngine().rank(
        events: [
          for (var i = 0; i < 3; i++)
            ChartRankingEvent(
              entityId: 'a',
              qualifiedAt: t0.add(Duration(minutes: i)),
            ),
          ChartRankingEvent(
            entityId: 'b',
            qualifiedAt: t0.add(const Duration(hours: 2)),
          ),
        ],
        historyByEntityId: {
          'a': ChartRankingHistory(
            entityId: 'a',
            finalizedWeeksOnChart: 4,
            hasEverCharted: true,
            previousFinalRank: 3,
            previousExtendedRank: 3,
            peakRank: 2,
            peakAchievedAt: DateTime.utc(2026, 9, 1),
          ),
        },
      );
      final a = results.firstWhere((r) => r.entityId == 'a');
      final b = results.firstWhere((r) => r.entityId == 'b');
      expect(a.rank, 1);
      expect(a.movement, ChartMovement.up, reason: 'rules unchanged');
      expect(a.priorPeakRank, 2);
      expect(a.previousExtendedRank, 3);
      expect(a.firstChartedAt, t0);
      expect(a.firstHot100At, t0);
      expect(b.firstChartedAt, t0.add(const Duration(hours: 2)));
      expect(b.priorPeakRank, isNull);
    });

    test('all-time: first appearances after the cutoff and the peak then', () {
      final cutoff = DateTime.utc(2026, 10, 25);
      final results = AllTimeChartRankingEngine().rank(
        events: [
          ChartRankingEvent(
            entityId: 'a',
            qualifiedAt: DateTime.utc(2026, 10, 1),
          ),
          ChartRankingEvent(
            entityId: 'b',
            qualifiedAt: DateTime.utc(2026, 10, 26),
          ),
        ],
        comparisonStartUtc: cutoff,
      );
      final a = results.firstWhere((r) => r.entityId == 'a');
      final b = results.firstWhere((r) => r.entityId == 'b');
      expect(a.priorPeakRank, 1);
      expect(a.firstChartedAt, isNull, reason: 'no play since the cutoff');
      expect(b.priorPeakRank, isNull);
      expect(b.firstChartedAt, DateTime.utc(2026, 10, 26));
      expect(b.firstHot100At, DateTime.utc(2026, 10, 26));
    });
  });

  group('indicator', () {
    Future<void> pump(
      WidgetTester tester,
      ChartEntryMovement m,
      ChartEntry e, {
      SonusThemeId theme = SonusThemeId.neonMixtape,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(SonusAppearanceSpec(themeId: theme)),
        home: Scaffold(
          body: Center(
            child: ChartMovementIndicator(entry: e, movement: m),
          ),
        ),
      ),
    );

    testWidgets('climb shows +N and the position percentage', (tester) async {
      final e = entry(
        rank: 6,
        movement: ChartMovement.up,
        previousFinalRank: 10,
      );
      final semantics = tester.ensureSemantics();
      await pump(tester, live(e), e);
      expect(find.text('+4'), findsOneWidget);
      expect(find.text('+4% position'), findsOneWidget);
      // EXPR-1.5-FINAL-POLISH: shown, but spoken as positions only.
      expect(find.bySemanticsLabel('Up 4 positions'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('percent|%')), findsNothing);
      semantics.dispose();
    });

    testWidgets('NEW lit within 24 h, plain afterwards', (tester) async {
      final e = entry(
        rank: 20,
        movement: ChartMovement.newEntry,
        firstHot100At: now.subtract(const Duration(hours: 5)),
      );
      // EXPR-1.5-ACCEPTANCE item 23: a Hot 100 debut is a TOP 100 DEBUT;
      // LIVE is said once by the chart, never on the badge.
      await pump(tester, live(e), e);
      expect(find.text('TOP 100 DEBUT'), findsOneWidget);
      expect(find.textContaining('LIVE'), findsNothing);
      expect(
        find.byKey(const ValueKey('charts-achievement-song-lit')),
        findsOneWidget,
      );

      await pump(tester, live(e, at: now.add(const Duration(days: 1))), e);
      expect(find.text('TOP 100 DEBUT'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('charts-achievement-song-plain')),
        findsOneWidget,
      );
    });

    testWidgets('gold peak reads PEAK, live or finalized', (tester) async {
      final e = entry(
        rank: 7,
        movement: ChartMovement.up,
        previousFinalRank: 12,
        priorPeakRank: 9,
      );
      await pump(tester, live(e), e);
      expect(find.text('PEAK'), findsOneWidget);
      await pump(tester, finalized(e), e);
      expect(find.text('PEAK'), findsOneWidget);
      await pump(tester, finalized(e), e, theme: SonusThemeId.monochrome);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('no badge carries a LIVE label, live or finalized', (
    tester,
  ) async {
    for (final (movement, label) in const [
      (ChartMovement.newEntry, 'TOP 100 DEBUT'),
      (ChartMovement.reentry, 'RE-ENTRY'),
    ]) {
      final e = entry(rank: 20, movement: movement);
      final finalized = ChartEntryMovement.of(e, live: false, now: now);
      final provisional = ChartEntryMovement.of(e, live: true, now: now);
      expect(finalized.spokenLabel(20), isNot(contains('provisional')));
      // Live status is the chart's, said once (EXPR-1.5-ACCEPTANCE).
      expect(provisional.spokenLabel(20), isNot(contains('provisional')));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChartMovementIndicator(entry: e, movement: finalized),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChartMovementIndicator(entry: e, movement: provisional),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
      expect(find.textContaining('LIVE'), findsNothing);
    }
  });

  group('the chart journey (EXPR-1.5-ACCEPTANCE items 20-23)', () {
    final weekStart = now.subtract(const Duration(days: 2));

    Future<void> pump(
      WidgetTester tester,
      ChartEntryMovement m,
      ChartEntry e,
    ) => tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(
          SonusAppearanceSpec(themeId: SonusThemeId.neonMixtape),
        ),
        home: Scaffold(
          body: Center(
            child: ChartMovementIndicator(entry: e, movement: m),
          ),
        ),
      ),
    );

    test('the engine records each journey fact on its own baseline', () {
      final cutoff = DateTime.utc(2026, 11, 1);
      ChartRankingEvent play(String id, DateTime at) =>
          ChartRankingEvent(entityId: id, qualifiedAt: at);
      final before = DateTime.utc(2026, 10, 20);
      final results = AllTimeChartRankingEngine().rank(
        events: [
          for (var i = 0; i < 3; i++)
            play('a', before.add(Duration(minutes: i))),
          for (var i = 0; i < 2; i++)
            play('b', before.add(Duration(hours: 1, minutes: i))),
          play('d', before.add(const Duration(hours: 2))),
          // c enters after the cutoff at #4, then climbs to #2 on its plays.
          for (var i = 0; i < 3; i++)
            play('c', cutoff.add(Duration(hours: 1 + i))),
        ],
        comparisonStartUtc: cutoff,
      );
      final c = results.firstWhere((r) => r.entityId == 'c');
      expect(c.rank, 2);
      expect(c.entryRank, 4);
      expect(c.debutRank, 4);
      expect(c.debutAt, cutoff.add(const Duration(hours: 1)));
      expect(c.observedRank, 2);
      expect(c.observedAt, cutoff.add(const Duration(hours: 3)));
      expect(c.priorObservedRank, 3);
      // d was passed by c, a fall it never observed itself.
      final d = results.firstWhere((r) => r.entityId == 'd');
      expect(d.rank, 4);
      expect(d.debutRank, 3);
      expect(d.entryRank, isNull);
      expect(d.observedRank, 3);
    });

    test('a debut that climbed today shows its move at once', () {
      final m = live(
        entry(
          rank: 122,
          movement: ChartMovement.newEntry,
          firstChartedAt: now.subtract(const Duration(hours: 3)),
          journey: ChartJourneyFacts(
            currentRank: 122,
            entryRank: 190,
            debutRank: 190,
            comparisonStartUtc: weekStart,
          ),
        ),
      );
      expect(m.kind, ChartMoveKind.debut);
      expect(m.sinceEntry, 68);
      expect(m.shortLabel, '+68');
      expect(m.sinceEntryNote, 'since entering at #190');
      expect(m.badgeLabel, 'BUBBLING UNDER DEBUT');
      expect(
        m.spokenLabel(122),
        'New entry, up 68 positions since it entered at number 190',
      );
    });

    test('a debut that has not moved since it entered stays NEW', () {
      final m = live(
        entry(
          rank: 190,
          movement: ChartMovement.newEntry,
          journey: ChartJourneyFacts(
            currentRank: 190,
            entryRank: 190,
            comparisonStartUtc: weekStart,
          ),
        ),
      );
      expect(m.sinceEntry, isNull);
      expect(m.shortLabel, 'NEW');
    });

    test('a first arrival in the Hot 100 is a TOP 100 DEBUT, not a reset', () {
      final m = live(
        entry(
          rank: 88,
          movement: ChartMovement.up,
          previousFinalRank: 140,
          previousExtendedRank: 140,
          journey: ChartJourneyFacts(
            currentRank: 88,
            debutRank: 199,
            firstHot100EverAt: now.subtract(const Duration(hours: 1)),
            comparisonStartUtc: weekStart,
          ),
        ),
      );
      expect(m.kind, ChartMoveKind.promoted);
      expect(m.positions, 52);
      expect(m.achievement, ChartAchievement.top100Debut);
      expect(m.badgeLabel, 'TOP 100 DEBUT');
      expect(m.spokenLabel(88), endsWith('first time in the Hot 100'));
    });

    test('an earlier Hot 100 arrival is not a debut again', () {
      final m = live(
        entry(
          rank: 88,
          movement: ChartMovement.up,
          previousFinalRank: 140,
          previousExtendedRank: 140,
          journey: ChartJourneyFacts(
            currentRank: 88,
            firstHot100EverAt: weekStart.subtract(const Duration(days: 30)),
            comparisonStartUtc: weekStart,
          ),
        ),
      );
      expect(m.achievement, isNot(ChartAchievement.top100Debut));
    });

    testWidgets('the row shows the move and where it entered', (tester) async {
      final e = entry(
        rank: 122,
        movement: ChartMovement.newEntry,
        journey: ChartJourneyFacts(
          currentRank: 122,
          entryRank: 190,
          comparisonStartUtc: weekStart,
        ),
      );
      await pump(tester, live(e), e);
      expect(find.text('+68'), findsOneWidget);
      expect(find.text('since entering at #190'), findsOneWidget);
      expect(find.text('BUBBLING UNDER DEBUT'), findsOneWidget);
    });
  });
}

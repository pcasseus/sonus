// App Update 1.5 Expression (B7): the lifetime Sonus 100 at each week's
// close, and lifetime ranking with chart corrections.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/domain/services/chart_week_resolver.dart';
import 'package:sonus_next/features/charts/domain/services/lifetime_total.dart';
import 'package:sonus_next/features/charts/domain/services/lifetime_week_replay.dart';

// Chart weeks start on Sunday, local time. 2026-11-01 is a Sunday.
DateTime day(int d, [int hour = 12]) => DateTime(2026, 11, d, hour);

ChartRankingEvent play(String id, DateTime at) => ChartRankingEvent(
  entityId: id,
  qualifiedAt: at.toUtc(),
  sourceEventId: '$id@$at',
);

ChartRankingEvent correction(String id, DateTime at, int delta) =>
    ChartRankingEvent.correction(
      entityId: id,
      at: at.toUtc(),
      countDelta: delta,
      correctionId: 'c-$id-$at',
    );

List<ChartRankingEvent> plays(String id, DateTime at, int count) => [
  for (var i = 0; i < count; i++) play(id, at.add(Duration(minutes: i))),
];

void main() {
  const replay = LifetimeWeekReplay();

  Map<String, LifetimeWeekStanding> byId(LifetimeWeekClose close) => {
    for (final standing in close.standings) standing.entityId: standing,
  };

  group('week closes', () {
    test('start with the week of the first play and end with the last '
        'completed week; nothing before the first play exists', () {
      final closes = replay.run(
        events: [play('a', day(3)), play('b', day(12))],
        throughUtc: day(22, 6).toUtc(),
      );
      expect(closes.map((c) => c.week.startUtc), [
        DateTime(2026, 11, 1).toUtc(),
        DateTime(2026, 11, 8).toUtc(),
        DateTime(2026, 11, 15).toUtc(),
      ]);
      expect(closes.first.week.endUtc, DateTime(2026, 11, 8).toUtc());
      expect(replay.run(events: const [], throughUtc: day(22)), isEmpty);
    });

    test('a week with no listening keeps the standings: lifetime totals '
        'never reset', () {
      final closes = replay.run(
        events: [...plays('a', day(3), 3), ...plays('b', day(4), 2)],
        throughUtc: DateTime(2026, 11, 22).toUtc(),
      );
      final last = closes.last;
      expect(last.standings.map((s) => (s.entityId, s.rank, s.total)), [
        ('a', 1, 3),
        ('b', 2, 2),
      ]);
      expect(byId(last)['a']!.movement, ChartMovement.same);
      expect(byId(last)['a']!.weeksOnChart, 3);
    });

    test('a week crossing the end of daylight saving closes at local '
        'midnight', () {
      final closes = replay.run(
        events: [play('a', DateTime(2026, 10, 27))],
        throughUtc: DateTime(2026, 11, 9).toUtc(),
      );
      for (final close in closes) {
        final endLocal = close.week.endUtc.toLocal();
        expect(endLocal.weekday, DateTime.sunday);
        expect((endLocal.hour, endLocal.minute), (0, 0));
      }
    });
  });

  group('movement', () {
    test('climbing, falling, unchanged and new', () {
      final closes = replay.run(
        events: [
          ...plays('a', day(2), 3),
          ...plays('b', day(3), 2),
          ...plays('c', day(4), 1),
          // Week 2: b passes a; d debuts.
          ...plays('b', day(9), 2),
          ...plays('d', day(10), 1),
        ],
        throughUtc: DateTime(2026, 11, 15).toUtc(),
      );
      final week2 = byId(closes[1]);
      expect(week2['b']!.rank, 1);
      expect(week2['b']!.movement, ChartMovement.up);
      expect(week2['b']!.previousRank, 2);
      expect(week2['a']!.movement, ChartMovement.down);
      expect(week2['c']!.movement, ChartMovement.same);
      expect(week2['d']!.movement, ChartMovement.newEntry);
      expect(week2['d']!.previousRank, isNull);
      expect(week2['a']!.peakRank, 1);
    });

    test('equal totals keep the song that reached the total first', () {
      final closes = replay.run(
        events: [play('late', day(5)), play('early', day(3))],
        throughUtc: DateTime(2026, 11, 8).toUtc(),
      );
      expect(closes.single.standings.map((s) => s.entityId), ['early', 'late']);
    });

    test('a song that leaves the Top 100 and returns is a re-entry', () {
      const small = LifetimeWeekReplay(limit: 1);
      final closes = small.run(
        events: [
          ...plays('a', day(2), 2),
          ...plays('b', day(9), 3),
          ...plays('a', day(16), 2),
        ],
        throughUtc: DateTime(2026, 11, 22).toUtc(),
      );
      expect(closes[0].standings.single.entityId, 'a');
      expect(closes[1].standings.single.entityId, 'b');
      final back = closes[2].standings.single;
      expect(back.entityId, 'a');
      expect(back.movement, ChartMovement.reentry);
      expect(back.weeksOnChart, 2);
    });
  });

  group('corrections', () {
    test('change a total from the instant made; earlier closes keep what '
        'they were', () {
      final closes = replay.run(
        events: [
          ...plays('a', day(2), 5),
          ...plays('b', day(3), 3),
          correction('a', day(10), -4),
        ],
        throughUtc: DateTime(2026, 11, 15).toUtc(),
      );
      expect(byId(closes[0])['a']!.total, 5);
      expect(byId(closes[0])['a']!.rank, 1);
      expect(byId(closes[1])['a']!.total, 1);
      expect(byId(closes[1])['a']!.rank, 2);
      expect(closes[1].correctionCount, 1);
      expect(closes[1].playCount, 8);
    });

    test('a reset to zero takes the song off the chart; plays after it '
        'count again', () {
      final closes = replay.run(
        events: [
          ...plays('a', day(2), 4),
          correction('a', day(9), -4),
          ...plays('a', day(16), 2),
        ],
        throughUtc: DateTime(2026, 11, 22).toUtc(),
      );
      expect(closes[1].standings, isEmpty);
      final back = closes[2].standings.single;
      expect(back.total, 2);
      expect(back.movement, ChartMovement.reentry);
    });

    test('never take a total below zero', () {
      final closes = replay.run(
        events: [
          play('a', day(2)),
          correction('a', day(3), -5),
          play('a', day(4)),
        ],
        throughUtc: DateTime(2026, 11, 8).toUtc(),
      );
      expect(closes.single.standings.single.total, 1);
    });
  });

  group('the lifetime ranking engine with corrections', () {
    const engine = AllTimeChartRankingEngine();

    test('a corrected song reaches its new total when corrected: it stands '
        'behind a song already there', () {
      final ranked = engine.rank(
        events: [
          ...plays('a', day(2), 5),
          ...plays('b', day(3), 2),
          correction('a', day(10), -3),
        ],
        comparisonStartUtc: DateTime(2026, 11, 15).toUtc(),
      );
      expect(ranked.map((r) => (r.entityId, r.lifetimeStreamCount)), [
        ('b', 2),
        ('a', 2),
      ]);
    });

    test('an undo adds back exactly what was removed; plays since stay', () {
      final ranked = engine.rank(
        events: [
          ...plays('a', day(2), 10),
          correction('a', day(3), -10),
          ...plays('a', day(4), 2),
          correction('a', day(5), 10),
        ],
        comparisonStartUtc: DateTime(2026, 11, 15).toUtc(),
      );
      expect(ranked.single.lifetimeStreamCount, 12);
    });

    test('a song on zero takes no place, and a correction sets no peak', () {
      final ranked = engine.rank(
        events: [
          ...plays('a', day(2), 3),
          ...plays('b', day(3), 2),
          correction('a', day(4), -3),
        ],
        comparisonStartUtc: DateTime(2026, 11, 15).toUtc(),
      );
      expect(ranked.map((r) => r.entityId), ['b']);
      // b was #2 on its own plays; a's reset does not make that a #1 peak.
      expect(ranked.single.peakRank, 1);
      expect(ranked.single.peakAchievedAt, isNot(day(4).toUtc()));
    });

    test('without corrections the ranking is unchanged', () {
      final events = [
        ...plays('a', day(2), 3),
        ...plays('b', day(3), 3),
        ...plays('c', day(4), 1),
      ];
      final ranked = engine.rank(
        events: events,
        comparisonStartUtc: DateTime(2026, 11, 15).toUtc(),
      );
      expect(ranked.map((r) => r.entityId), ['a', 'b', 'c']);
    });
  });

  group('the all-time replay with corrections', () {
    test('a correction tells no story and keeps the standings ordered', () {
      final events = [
        ...plays('a', day(2), 6),
        ...plays('b', day(3), 3),
        ...plays('c', day(4), 2),
        correction('a', day(5), -5),
      ];
      final result = const AllTimeHistoryReplay().run(
        events: events,
        referenceLocal: DateTime(2026, 11, 22),
      );
      expect(
        result.achievements.where((a) => a.occurredAt == day(5).toUtc()),
        isEmpty,
      );
    });
  });

  group('lifetime totals', () {
    ChartCountCorrection change(DateTime at, int delta) => ChartCountCorrection(
      id: 'c$at',
      songId: 'a',
      atUtc: at.toUtc(),
      countDelta: delta,
    );

    test('plays, then corrections in time order, never below zero', () {
      final plays = [day(2), day(3), day(4)];
      expect(LifetimeTotal.of(plays: plays), 3);
      expect(
        LifetimeTotal.of(plays: plays, corrections: [change(day(5), -2)]),
        1,
      );
      // A reset brought to zero, then two new plays.
      expect(
        LifetimeTotal.of(
          plays: [...plays, day(9), day(10)],
          corrections: [change(day(5), -3)],
        ),
        2,
      );
      // An adjustment larger than the plays before it stops at zero.
      expect(
        LifetimeTotal.of(
          plays: [day(2), day(9)],
          corrections: [change(day(5), -4)],
        ),
        1,
      );
      // At the very same instant the play comes first.
      expect(
        LifetimeTotal.of(plays: [day(5)], corrections: [change(day(5), -1)]),
        0,
      );
    });

    test('agree with the lifetime ranking engine', () {
      final events = [
        ...plays('a', day(2), 4),
        correction('a', day(5), -3),
        ...plays('a', day(9), 2),
      ];
      final ranked = const AllTimeChartRankingEngine().rank(
        events: events,
        comparisonStartUtc: DateTime(2026, 11, 15).toUtc(),
      );
      expect(
        LifetimeTotal.of(
          plays: [
            for (final e in events)
              if (!e.isCorrection) e.qualifiedAt,
          ],
          corrections: [change(day(5), -3)],
        ),
        ranked.single.lifetimeStreamCount,
      );
    });
  });

  test('a stream milestone is told once, even when a correction brings the '
      'total back below it', () {
    final result = const AllTimeHistoryReplay().run(
      events: [
        ...plays('a', day(2), 2),
        correction('a', day(3), -2),
        ...plays('a', day(4), 3),
      ],
      referenceLocal: DateTime(2026, 11, 22),
      streamMilestones: const [2],
    );
    expect(
      result.achievements.where(
        (a) => a.type == AllTimeAchievementType.streamMilestone,
      ),
      hasLength(1),
    );
  });

  test('ChartWeekResolver closes weeks at Sunday 00:00 local', () {
    final week = const ChartWeekResolver().resolve(day(4));
    expect(week.startUtc, DateTime(2026, 11, 1).toUtc());
    expect(week.endUtc, DateTime(2026, 11, 8).toUtc());
  });
}

// UI polish (2026-12-11): which of today's observed positions a Chart
// Journey marks as a climb, and by how much. Root cause of the inconsistent
// marks: each climb was measured from the observation's own previousRank,
// the rank at the entity's own last play. That misses every fall caused by
// others since, so it understated some climbs (no mark), overstated others
// and gave re-entries a climb. A climb is now measured from the previous
// position shown on the journey: the last day's close, then each marked
// climb.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/charts/application/services/moment_chart_journey_service.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';

final _now = DateTime(2026, 11, 6, 15);
final _today = DateTime(2026, 11, 6);

ChartRankObservation _seen(int rank, int minutes, {int? previousRank}) =>
    ChartRankObservation(
      rank: rank,
      at: _today.add(Duration(minutes: minutes)).toUtc(),
      previousRank: previousRank,
    );

MomentChartJourney _journey({
  required List<int?> closes,
  required List<ChartRankObservation> seen,
}) => MomentChartJourney(
  chartType: ChartType.songs,
  entityId: 'song-a',
  days: [
    for (final (i, rank) in closes.indexed)
      ChartDayStanding(dayStartLocal: DateTime(2026, 11, 1 + i), rank: rank),
  ],
  totals: const ChartDayTotals(),
  observations: seen,
);

List<(int, int)> _marks(MomentChartJourney journey) => [
  for (final c in journey.climbsToday(_now)) (c.rank, c.gain),
];

void main() {
  test('the rule is one fixed size for every song: 10 places', () {
    expect(MomentChartJourney.climbMark, 10);
  });

  test('equal movements are marked the same, whatever the stale '
      'previousRank says', () {
    // Both closed yesterday at #30 and climbed to #20 today. A's last own
    // play left it at #30; B's left it at #26 before others pushed it to
    // #30. The old rule marked A (+10) and not B (+6).
    final a = _journey(closes: [30], seen: [_seen(20, 60, previousRank: 30)]);
    final b = _journey(closes: [30], seen: [_seen(20, 60, previousRank: 26)]);
    expect(_marks(a), [(20, 10)]);
    expect(_marks(b), [(20, 10)]);
  });

  test('the "+N" is the difference between neighbouring ranks shown', () {
    // Closed at #30; today #24 (+6, below the mark), #12 (+18 from #30),
    // then #3 (+9 from #12, below the mark). The observations' own
    // previousRank (24, then 12) would have said +12 and +9.
    final journey = _journey(
      closes: [31, 30],
      seen: [
        _seen(24, 60, previousRank: 30),
        _seen(12, 160, previousRank: 24),
        _seen(3, 195, previousRank: 12),
      ],
    );
    expect(_marks(journey), [(12, 18)]);
  });

  test('a run of small moves is marked once it adds up to 10 from the last '
      'position shown', () {
    final journey = _journey(
      closes: [50],
      seen: [
        _seen(46, 10, previousRank: 50),
        _seen(42, 20, previousRank: 46),
        _seen(38, 30, previousRank: 42),
        _seen(34, 40, previousRank: 38),
        _seen(30, 50, previousRank: 34),
      ],
    );
    // 50 -> 38 is the first 10+; then 38 -> 30 is only 8.
    expect(_marks(journey), [(38, 12)]);
  });

  test('a re-entry is not a climb: off the chart at the last close', () {
    // It fell out of the Top 200 (others passed it) and came back at #150.
    // Its stale previousRank (#190, its last in-chart play) made a +40.
    final journey = _journey(
      closes: [190, null],
      seen: [
        _seen(150, 30, previousRank: 190),
        _seen(135, 90, previousRank: 150),
        _seen(120, 120, previousRank: 135),
      ],
    );
    // Entered at #150; later climbs count from there: 150 -> 135 (15).
    // 135 -> 120 is another 15.
    expect(_marks(journey), [(135, 15), (120, 15)]);
  });

  test('a new entry with no completed day yet is never a climb', () {
    final journey = _journey(closes: [], seen: [_seen(40, 30)]);
    expect(_marks(journey), isEmpty);
  });

  test('below the last close is never a climb, and a fall is never one', () {
    // Closed at #10; others pushed it to #25; its own play reached #18.
    final journey = _journey(
      closes: [10],
      seen: [_seen(18, 30, previousRank: 12)],
    );
    expect(_marks(journey), isEmpty);
  });

  test('a 9-place climb is not marked; a 10-place one is', () {
    expect(_marks(_journey(closes: [20], seen: [_seen(11, 5)])), isEmpty);
    expect(_marks(_journey(closes: [20], seen: [_seen(10, 5)])), [(10, 10)]);
  });

  test('only today counts: yesterday\'s observations are history', () {
    final journey = _journey(
      closes: [40, 20],
      seen: [
        ChartRankObservation(
          rank: 20,
          at: _today.subtract(const Duration(hours: 2)).toUtc(),
          previousRank: 40,
        ),
      ],
    );
    expect(_marks(journey), isEmpty);
  });
}

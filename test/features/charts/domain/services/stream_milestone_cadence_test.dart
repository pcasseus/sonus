// App Update 1.5 Expression, acceptance item 29 (and 32): song stream
// milestones 25, 50, then every 50 without end, from a recorded start;
// plays before it keep the earlier milestones; corrections never re-fire
// one.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/domain/services/stream_milestone_cadence.dart';

final _start = DateTime.utc(2026, 11, 1);

ChartRankingEvent _play(String id, DateTime at) => ChartRankingEvent(
  entityId: id,
  qualifiedAt: at,
  sourceEventId: 'play-$id-${at.toIso8601String()}',
);

ChartRankingEvent _correction(String id, DateTime at, int delta) =>
    ChartRankingEvent.correction(
      entityId: id,
      at: at,
      countDelta: delta,
      correctionId: 'c-$id-${at.toIso8601String()}',
    );

/// [count] plays of [id], a minute apart from [from].
List<ChartRankingEvent> _plays(String id, DateTime from, int count) => [
  for (var i = 0; i < count; i++) _play(id, from.add(Duration(minutes: i))),
];

List<AllTimeAchievement> _milestones(
  Iterable<ChartRankingEvent> events, {
  DateTime? cadenceFrom,
}) => const AllTimeHistoryReplay()
    .run(
      events: events,
      referenceLocal: DateTime(2026, 12, 20),
      streamMilestones: AllTimeMomentService.songStreamMilestones,
      streamMilestoneCadence: AllTimeMomentService.songStreamMilestoneCadence(
        cadenceFrom,
      ),
    )
    .achievements
    .where((a) => a.type == AllTimeAchievementType.streamMilestone)
    .toList();

void main() {
  group('StreamMilestoneCadence.songs', () {
    final cadence = AllTimeMomentService.songStreamMilestoneCadence(_start);
    final after = _start.add(const Duration(days: 1));
    final before = _start.subtract(const Duration(seconds: 1));

    test('from the start: 25, 50, then every 50, without end', () {
      expect(
        [
          for (var total = 1; total <= 1050; total++)
            if (cadence.reaches(total, after)) total,
        ],
        [25, for (var m = 50; m <= 1050; m += 50) m],
      );
      expect(cadence.reaches(100000, after), isTrue);
      expect(cadence.reaches(100025, after), isFalse);
    });

    test('before the start, or with no start: the earlier milestones', () {
      final earlier = [
        for (var total = 1; total <= 10000; total++)
          if (cadence.reaches(total, before)) total,
      ];
      expect(earlier, AllTimeMomentService.songStreamMilestones);
      final none = AllTimeMomentService.songStreamMilestoneCadence(null);
      expect(none.reaches(150, after), isFalse);
      expect(none.reaches(250, after), isTrue);
    });

    test('the start instant itself follows the new cadence', () {
      expect(cadence.reaches(150, _start), isTrue);
      expect(cadence.isOpenEnded(_start), isTrue);
    });

    test('release and artist milestones are unchanged', () {
      expect(AllTimeMomentService.releaseStreamMilestones, [
        50,
        100,
        250,
        500,
        1000,
        2500,
        5000,
        10000,
        25000,
      ]);
      expect(AllTimeMomentService.artistStreamMilestones, [
        100,
        250,
        500,
        1000,
        2500,
        5000,
        10000,
        25000,
      ]);
    });

    test('a non-positive total is never a milestone', () {
      expect(cadence.reaches(0, after), isFalse);
      expect(
        const StreamMilestoneCadence(earlier: [0]).reaches(0, after),
        isFalse,
      );
    });
  });

  group('the all-time replay', () {
    test('after the start: 25, 50, 100, 150 … 1050 fire once each, '
        'nothing between, each at the play that reached it', () {
      final events = _plays('a', _start.add(const Duration(hours: 1)), 1050);
      final milestones = _milestones(events, cadenceFrom: _start);

      expect(
        [for (final m in milestones) m.milestone],
        [25, for (var m = 50; m <= 1050; m += 50) m],
      );
      for (final m in milestones) {
        // The real play that brought the total to the milestone.
        final play = events[m.milestone! - 1];
        expect(m.occurredAt, play.qualifiedAt);
        expect(m.playId, play.sourceEventId);
        expect(m.streams, m.milestone);
      }
      // Keys keep the published format.
      expect(
        milestones.map((m) => m.deduplicationKey('songs')).toSet(),
        hasLength(milestones.length),
      );
      expect(
        milestones[3].deduplicationKey('songs'),
        'alltime|songs|streamMilestone|a|150',
      );
    });

    test('before the start the earlier milestones apply: 150 and 200 '
        'reached then are never told, later ones are', () {
      // 210 plays before the start, then 100 after it.
      final events = [
        ..._plays('a', _start.subtract(const Duration(days: 2)), 210),
        ..._plays('a', _start.add(const Duration(hours: 1)), 100),
      ];
      final milestones = _milestones(events, cadenceFrom: _start);

      expect(
        [for (final m in milestones) m.milestone],
        [25, 50, 100, 250, 300],
      );
      expect(
        milestones
            .where((m) => m.milestone! <= 100)
            .every((m) => m.occurredAt.isBefore(_start)),
        isTrue,
      );
      expect(
        milestones
            .where((m) => m.milestone! >= 250)
            .every((m) => !m.occurredAt.isBefore(_start)),
        isTrue,
      );
    });

    test('without a recorded start every play keeps the earlier list', () {
      final events = _plays('a', _start, 520);
      expect(
        [for (final m in _milestones(events)) m.milestone],
        [25, 50, 100, 250, 500],
      );
    });

    test('a correction down and back up never re-fires a milestone', () {
      final t = _start.add(const Duration(hours: 1));
      final events = [
        ..._plays('a', t, 160),
        // Back below 150, below 100, then plays bring it up again.
        _correction('a', t.add(const Duration(days: 1)), -70),
        ..._plays('a', t.add(const Duration(days: 2)), 100),
      ];
      final milestones = _milestones(events, cadenceFrom: _start);

      // 25, 50, 100, 150 once each, at the first pass; 200 only when the
      // total passes its highest yet (160 + 40 plays after the correction
      // brought it back to 160).
      expect([for (final m in milestones) m.milestone], [25, 50, 100, 150]);
      final more = [
        ...events,
        ..._plays('a', t.add(const Duration(days: 3)), 40),
      ];
      final again = _milestones(more, cadenceFrom: _start);
      expect([for (final m in again) m.milestone], [25, 50, 100, 150, 200]);
      // 200 is the 200th total after the correction: the play that made
      // the corrected total 200 (90 + 100 + 10th play of the last batch).
      expect(
        again.last.occurredAt,
        t.add(const Duration(days: 3)).add(const Duration(minutes: 9)),
      );
      expect(again.last.streams, 200);
    });

    test('a correction lowering the total never takes back a milestone '
        'already reached', () {
      final t = _start.add(const Duration(hours: 1));
      final reached = _milestones(_plays('a', t, 150), cadenceFrom: _start);
      final corrected = _milestones([
        ..._plays('a', t, 150),
        _correction('a', t.add(const Duration(days: 1)), -150),
      ], cadenceFrom: _start);
      expect(
        [for (final m in corrected) (m.milestone, m.occurredAt, m.playId)],
        [for (final m in reached) (m.milestone, m.occurredAt, m.playId)],
      );
    });
  });
}

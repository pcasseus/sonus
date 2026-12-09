// App Update 1.5 Expression, acceptance items 30 to 32: album-edition
// track milestones in order and edition completion, artist
// fastest-to-threshold records, and chart count corrections never
// creating, moving, repeating or taking back any of them.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/moments/artist_fastest_record_detector.dart';
import 'package:sonus_next/features/charts/domain/moments/edition_milestone_detector.dart';
import 'package:sonus_next/features/charts/domain/moments/stream_threshold_reaches.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';

final _t0 = DateTime.utc(2026, 11, 1);

DateTime _at(int day, [int minute = 0]) =>
    _t0.add(Duration(days: day, minutes: minute));

ChartRankingEvent _play(String song, DateTime at) => ChartRankingEvent(
  entityId: song,
  qualifiedAt: at,
  sourceEventId: '$song@${at.toIso8601String()}',
);

/// [count] plays of [song], a minute apart from [from].
List<ChartRankingEvent> _plays(String song, DateTime from, int count) => [
  for (var i = 0; i < count; i++) _play(song, from.add(Duration(minutes: i))),
];

ChartRankingEvent _correction(String song, DateTime at, int delta) =>
    ChartRankingEvent.correction(
      entityId: song,
      at: at,
      countDelta: delta,
      correctionId: 'c-$song-${at.toIso8601String()}',
    );

Map<String, Map<int, StreamThresholdReach>> _reaches(
  Iterable<ChartRankingEvent> events, [
  List<int> thresholds = const [25, 50, 100],
]) => StreamThresholdReaches.of(events: events, thresholds: thresholds);

void main() {
  group('StreamThresholdReaches', () {
    test('a threshold is reached at the real play that reached it', () {
      final events = _plays('a', _at(1), 60);
      final reach = _reaches(events)['a']!;
      expect(reach.keys, unorderedEquals([25, 50]));
      expect(reach[25]!.reachedAt, events[24].qualifiedAt);
      expect(reach[25]!.playId, events[24].sourceEventId);
      expect(reach[50]!.reachedAt, events[49].qualifiedAt);
      expect(reach[50]!.firstPlayAt, events.first.qualifiedAt);
      expect(reach[50]!.elapsed, const Duration(minutes: 49));
    });

    test('a correction never reaches a threshold, never takes one back, '
        'and a total brought back up never reaches it again', () {
      final events = [
        ..._plays('a', _at(1), 30),
        _correction('a', _at(2), -20),
        ..._plays('a', _at(3), 30),
      ];
      final reach = _reaches(events)['a']!;
      // 25 at the 25th play, once; the total came back past 25 at day 3
      // without reaching it again. 50 is not reached: the corrected total
      // is 40.
      expect(reach.keys, [25]);
      expect(reach[25]!.reachedAt, _at(1, 24));
    });

    test('after a correction, a threshold is reached by the play that takes '
        'the corrected total past its highest yet', () {
      final events = [
        ..._plays('a', _at(1), 30),
        _correction('a', _at(2), -10),
        ..._plays('a', _at(3), 30),
      ];
      // 20 after the correction; 50 at the 30th play of day 3.
      expect(_reaches(events)['a']![50]!.reachedAt, _at(3, 29));
    });

    test('agrees with the song stream milestones the all-time replay tells, '
        'corrections included', () {
      final events = [
        ..._plays('a', _at(1), 40),
        _correction('a', _at(2), -30),
        ..._plays('a', _at(3), 100),
        ..._plays('b', _at(1, 5), 60),
        _correction('b', _at(2), -60),
        ..._plays('b', _at(4), 120),
      ];
      final told = const AllTimeHistoryReplay()
          .run(
            events: events,
            referenceLocal: DateTime(2026, 12, 20),
            streamMilestones: const [25, 50, 100],
          )
          .achievements
          .where((a) => a.type == AllTimeAchievementType.streamMilestone);
      final reaches = _reaches(events);
      expect(
        {for (final m in told) (m.entityId, m.milestone, m.playId)},
        {
          for (final MapEntry(key: song, value: byThreshold) in reaches.entries)
            for (final reach in byThreshold.values)
              (song, reach.threshold, reach.playId),
        },
      );
    });

    test('a correction made later never moves a threshold already reached', () {
      final plain = _reaches(_plays('a', _at(1), 120));
      final corrected = _reaches([
        ..._plays('a', _at(1), 120),
        _correction('a', _at(5), -120),
      ]);
      for (final threshold in const [25, 50, 100]) {
        expect(
          corrected['a']![threshold]!.playId,
          plain['a']![threshold]!.playId,
        );
      }
    });
  });

  group('EditionMilestoneDetector (item 30)', () {
    // a, b and c on both editions; d and e only on the Deluxe.
    final standard = EditionTrackList(
      editionId: 'std',
      songIds: ['a', 'b', 'c'],
    );
    final deluxe = EditionTrackList(
      editionId: 'dlx',
      songIds: ['a', 'b', 'c', 'd', 'e'],
    );
    // Each song reaches 25 on its own day: c, a, b, e, d.
    final events = [
      ..._plays('c', _at(1), 25),
      ..._plays('a', _at(2), 25),
      ..._plays('b', _at(3), 25),
      ..._plays('e', _at(4), 25),
      ..._plays('d', _at(5), 25),
    ];
    List<EditionMilestone> detect({
      Iterable<ChartRankingEvent>? from,
      DateTime? fromUtc,
      List<EditionTrackList>? editions,
    }) => EditionMilestoneDetector.detect(
      editions: editions ?? [standard, deluxe],
      reaches: _reaches(from ?? events),
      fromUtc: fromUtc,
    );

    test('each edition in order: first, second … final track, the final '
        'one completing it, at the play that did it', () {
      final milestones = detect();
      List<(int, String, bool)> of(String edition) => [
        for (final m in milestones)
          if (m.editionId == edition) (m.ordinal, m.songId, m.completes),
      ];
      expect(of('std'), [(1, 'c', false), (2, 'a', false), (3, 'b', true)]);
      expect(of('dlx'), [
        (1, 'c', false),
        (2, 'a', false),
        (3, 'b', false),
        (4, 'e', false),
        (5, 'd', true),
      ]);
      for (final m in milestones) {
        expect(m.threshold, 25);
        final play = events.firstWhere((e) => e.sourceEventId == m.playId);
        expect(m.occurredAt, play.qualifiedAt);
        expect(play.entityId, m.songId);
      }
      expect(milestones.map((m) => m.trackCount).toSet(), {3, 5});
    });

    test('stable keys, the requested format, one completion per edition', () {
      final milestones = detect();
      expect(
        milestones.firstWhere((m) => m.editionId == 'std').deduplicationKey,
        'alltime|editions|trackMilestone|std|25|1',
      );
      expect(
        [for (final m in milestones) ?m.completionKey],
        unorderedEquals([
          'alltime|editions|editionComplete|std|25',
          'alltime|editions|editionComplete|dlx|25',
        ]),
      );
      expect(
        milestones.map((m) => m.deduplicationKey).toSet(),
        hasLength(milestones.length),
      );
      // Replaying gives the very same facts.
      expect(
        [for (final m in detect()) (m.deduplicationKey, m.playId)],
        [for (final m in milestones) (m.deduplicationKey, m.playId)],
      );
    });

    test('a song listed twice counts once within its edition', () {
      final twice = EditionTrackList(
        editionId: 'std',
        songIds: ['a', 'b', 'a', 'c'],
      );
      final milestones = detect(editions: [twice]);
      expect(milestones.map((m) => m.ordinal), [1, 2, 3]);
      expect(milestones.last.completes, isTrue);
      expect(milestones.last.trackCount, 3);
    });

    test("the Deluxe completing never re-tells the Standard's completion", () {
      final completions = [
        for (final m in detect())
          if (m.completes) (m.editionId, m.songId, m.occurredAt),
      ];
      expect(completions, [('std', 'b', _at(3, 24)), ('dlx', 'd', _at(5, 24))]);
    });

    test('a one-track edition tells nothing', () {
      expect(
        detect(
          editions: [
            EditionTrackList(editionId: 'single', songIds: ['a']),
          ],
        ),
        isEmpty,
      );
    });

    test('an edition not yet complete has no completion', () {
      final milestones = detect(from: events.take(75));
      expect(milestones.where((m) => m.completes), [
        isA<EditionMilestone>().having((m) => m.editionId, 'edition', 'std'),
      ]);
      expect(
        milestones.where((m) => m.editionId == 'dlx').map((m) => m.ordinal),
        [1, 2, 3],
      );
    });

    test('from the recorded start only, with ordinals counted over the '
        'whole history', () {
      final milestones = detect(fromUtc: _at(3));
      expect(
        [for (final m in milestones) (m.editionId, m.ordinal, m.songId)],
        // Oldest first; at the same play, by key.
        [('dlx', 3, 'b'), ('std', 3, 'b'), ('dlx', 4, 'e'), ('dlx', 5, 'd')],
      );
      expect(milestones.every((m) => !m.occurredAt.isBefore(_at(3))), isTrue);
    });

    test('several thresholds are counted separately', () {
      final milestones = EditionMilestoneDetector.detect(
        editions: [standard],
        reaches: _reaches([
          ..._plays('a', _at(1), 50),
          ..._plays('b', _at(2), 50),
          ..._plays('c', _at(3), 25),
        ]),
      );
      expect(
        [for (final m in milestones) (m.threshold, m.ordinal, m.songId)],
        [(25, 1, 'a'), (50, 1, 'a'), (25, 2, 'b'), (50, 2, 'b'), (25, 3, 'c')],
      );
      expect(
        [
          for (var total = 1; total <= 300; total++)
            if (EditionMilestoneDetector.isThreshold(total)) total,
        ],
        [25, 50, 100, 150, 200, 250, 300],
      );
    });

    group('corrections (item 32)', () {
      test('a correction lowering a track after completion takes nothing '
          'back; brought back up, nothing is told again', () {
        final corrected = detect(
          from: [
            ...events,
            _correction('b', _at(6), -25),
            ..._plays('b', _at(7), 30),
          ],
        );
        expect(
          [for (final m in corrected) (m.deduplicationKey, m.playId)],
          [for (final m in detect()) (m.deduplicationKey, m.playId)],
        );
      });

      test('no ordinal or completion ever happens at a correction', () {
        final withCorrections = [
          ..._plays('a', _at(1), 25),
          _correction('b', _at(2), -3),
          ..._plays('b', _at(2, 10), 25),
          _correction('c', _at(3), -1),
          ..._plays('c', _at(3, 10), 25),
        ];
        final playIds = {
          for (final e in withCorrections)
            if (!e.isCorrection) e.sourceEventId,
        };
        final milestones = EditionMilestoneDetector.detect(
          editions: [standard],
          reaches: _reaches(withCorrections),
        );
        expect(milestones, hasLength(3));
        expect(milestones.every((m) => playIds.contains(m.playId)), isTrue);
        expect(milestones.last.completes, isTrue);
      });
    });
  });

  group('ArtistFastestRecordDetector (item 31)', () {
    String? artistOf(String song) => switch (song) {
      'x1' || 'x2' || 'x3' || 'x4' => 'artist-x',
      'y1' || 'y2' => 'artist-y',
      _ => null,
    };

    /// [song] reaching 25 streams [minutes] minutes after its first play
    /// on [day].
    List<ChartRankingEvent> reach25(String song, int day, int minutes) => [
      _play(song, _at(day)),
      for (var i = 1; i < 24; i++) _play(song, _at(day, i)),
      _play(song, _at(day, minutes)),
    ];

    List<ArtistFastestRecord> detect(
      Iterable<ChartRankingEvent> events, {
      DateTime? fromUtc,
    }) => ArtistFastestRecordDetector.detect(
      reaches: _reaches(events),
      artistOf: artistOf,
      fromUtc: fromUtc,
    );

    test('the first song sets the benchmark, a record of its own (owner '
        'decision 2026-12-09); a slower one is not news; a faster one breaks '
        'it, naming the record it beat', () {
      final events = [
        ...reach25('x1', 1, 600),
        ...reach25('x2', 3, 900),
        ...reach25('x3', 5, 300),
      ];
      final records = detect(events);
      expect(records, hasLength(2));
      final benchmark = records.first;
      expect(benchmark.songId, 'x1');
      expect(benchmark.setsBenchmark, isTrue);
      expect(benchmark.previousSongId, isNull);
      expect(benchmark.previousElapsed, isNull);
      expect(benchmark.elapsed, const Duration(minutes: 600));
      expect(benchmark.occurredAt, _at(1, 600));
      expect(
        benchmark.deduplicationKey,
        'alltime|artists|fastestToStreams|artist-x|25|x1',
      );
      final record = records.last;
      expect(record.setsBenchmark, isFalse);
      expect(record.artistId, 'artist-x');
      expect(record.threshold, 25);
      expect(record.songId, 'x3');
      expect(record.elapsed, const Duration(minutes: 300));
      expect(record.previousSongId, 'x1');
      expect(record.previousElapsed, const Duration(minutes: 600));
      expect(record.occurredAt, _at(5, 300));
      expect(record.playId, 'x3@${_at(5, 300).toIso8601String()}');
      expect(
        record.deduplicationKey,
        'alltime|artists|fastestToStreams|artist-x|25|x3',
      );
    });

    test('a tie never beats the record', () {
      expect(
        [
          for (final r in detect([
            ...reach25('x1', 1, 600),
            ...reach25('x2', 3, 600),
          ]))
            r.songId,
        ],
        ['x1'],
      );
    });

    test('each record breaks the newest one', () {
      final records = detect([
        ...reach25('x1', 1, 600),
        ...reach25('x2', 2, 400),
        ...reach25('x3', 3, 500),
        ...reach25('x4', 4, 100),
      ]);
      expect(
        [for (final r in records) (r.songId, r.previousSongId)],
        [('x1', null), ('x2', 'x1'), ('x4', 'x2')],
      );
    });

    test('artists keep their own records; a song without an artist counts '
        'for none', () {
      final records = detect([
        ...reach25('x1', 1, 600),
        ...reach25('y1', 2, 900),
        ...reach25('z1', 3, 30),
        ...reach25('y2', 4, 700),
      ]);
      expect(
        [for (final r in records) (r.artistId, r.songId, r.previousSongId)],
        [
          ('artist-x', 'x1', null),
          ('artist-y', 'y1', null),
          ('artist-y', 'y2', 'y1'),
        ],
      );
    });

    test('from the recorded start only; an earlier record still has to be '
        'beaten', () {
      final events = [
        ...reach25('x1', 1, 600),
        ...reach25('x2', 2, 400),
        ...reach25('x3', 5, 500),
        ...reach25('x4', 6, 300),
      ];
      final records = detect(events, fromUtc: _at(4));
      expect(
        [for (final r in records) (r.songId, r.previousSongId)],
        [('x4', 'x2')],
      );
    });

    test('replaying gives the very same records', () {
      final events = [...reach25('x1', 1, 600), ...reach25('x2', 2, 60)];
      expect(
        [for (final r in detect(events)) (r.deduplicationKey, r.playId)],
        [
          for (final r in detect(events.reversed))
            (r.deduplicationKey, r.playId),
        ],
      );
    });

    group('corrections (item 32)', () {
      test('a correction never makes a song faster or a record of its own; '
          'a lowered total brought back up never breaks a record again', () {
        final events = [
          ...reach25('x1', 1, 600),
          ...reach25('x2', 2, 60),
          // x2 is lowered after its record, then played back past 25.
          _correction('x2', _at(3), -20),
          ..._plays('x2', _at(3, 10), 30),
        ];
        final records = detect(events);
        expect(
          [for (final r in records) (r.songId, r.occurredAt)],
          [('x1', _at(1, 600)), ('x2', _at(2, 60))],
        );
      });

      test('a correction before a song reaches the threshold only delays '
          'it: the record is timed to the real play', () {
        final events = [
          ...reach25('x1', 1, 600),
          ..._plays('x2', _at(2), 20),
          _correction('x2', _at(2, 30), -10),
          ..._plays('x2', _at(2, 40), 15),
        ];
        // 10 after the correction; the corrected total reaches 25 at the
        // 15th play from minute 40.
        final records = detect(events);
        final x2 = records.singleWhere((r) => r.songId == 'x2');
        expect(x2.occurredAt, _at(2, 54));
        expect(x2.elapsed, const Duration(minutes: 54));
      });
    });
  });
}

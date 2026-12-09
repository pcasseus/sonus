// EXPR-1.5-ACCEPTANCE-CLOSURE item 12 (owner item 12, approved): song,
// album-edition and artist fastest-to-threshold milestones at 25, 50, 100,
// 150, 200, 250 and every further 50, without a maximum or a volume cap,
// independent achievements never collapsed. Their stories are told since
// the owner approved the wording on 2026-12-09 (see
// all_time_moment_service_milestone_records_test.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/application/services/edition_milestone_names.dart';
import 'package:sonus_next/features/charts/domain/moments/artist_fastest_record_detector.dart';
import 'package:sonus_next/features/charts/domain/moments/edition_milestone_detector.dart';
import 'package:sonus_next/features/charts/domain/moments/stream_threshold_reaches.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/domain/services/stream_milestone_cadence.dart';
import 'package:sonus_next/features/library/application/models/library_album_edition.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

final _t0 = DateTime.utc(2026, 11, 1);

DateTime _at(int day, [int minute = 0]) =>
    _t0.add(Duration(days: day, minutes: minute));

/// [count] plays of [song], a minute apart from [from].
List<ChartRankingEvent> _plays(String song, DateTime from, int count) => [
  for (var i = 0; i < count; i++)
    ChartRankingEvent(
      entityId: song,
      qualifiedAt: from.add(Duration(minutes: i)),
      sourceEventId:
          '$song#${from.add(Duration(minutes: i)).toIso8601String()}',
    ),
];

ChartRankingEvent _correction(String song, DateTime at, int delta) =>
    ChartRankingEvent.correction(
      entityId: song,
      at: at,
      countDelta: delta,
      correctionId: 'c-$song-${at.toIso8601String()}',
    );

/// The open-ended milestones up to [max]: 25, 50, 100, 150, …
List<int> _milestonesTo(int max) => [
  for (var total = 1; total <= max; total++)
    if (StreamMilestoneCadence.isOpenEndedSongMilestone(total)) total,
];

void main() {
  group('the open-ended cadence', () {
    test('25, 50, 100, 150, 200, 250, then every 50, with no maximum', () {
      expect(_milestonesTo(400), [25, 50, 100, 150, 200, 250, 300, 350, 400]);
      for (final total in [650, 1000, 10050, 1000000]) {
        expect(StreamMilestoneCadence.isOpenEndedSongMilestone(total), isTrue);
      }
      for (final total in [-50, 0, 1, 24, 26, 75, 125, 649, 651]) {
        expect(
          StreamMilestoneCadence.isOpenEndedSongMilestone(total),
          isFalse,
          reason: '$total',
        );
      }
    });

    test('it is the song milestone cadence from its start: the same totals '
        'as StreamMilestoneCadence.songs after the start', () {
      final songs = StreamMilestoneCadence.songs(
        earlier: const [25, 50, 100, 250],
        openEndedFromUtc: _t0,
      );
      for (var total = 1; total <= 2000; total++) {
        expect(
          StreamMilestoneCadence.isOpenEndedSongMilestone(total),
          songs.reaches(total, _at(1)),
          reason: '$total',
        );
      }
    });

    test('reaches every milestone, however large, once, at the real play '
        'that reached it', () {
      final events = _plays('a', _at(1), 700);
      final reach = StreamThresholdReaches.atMilestones(events)['a']!;
      expect(reach.keys.toList()..sort(), _milestonesTo(700));
      expect(reach[650]!.playId, events[649].sourceEventId);
      expect(reach[650]!.reachedAt, events[649].qualifiedAt);
      expect(reach[650]!.elapsed, const Duration(minutes: 649));
    });

    test('agrees with the song stream milestones the all-time replay tells '
        'under the open-ended cadence, corrections included', () {
      final events = [
        ..._plays('a', _at(1), 400),
        _correction('a', _at(2), -300),
        ..._plays('a', _at(3), 600),
        ..._plays('b', _at(1, 5), 260),
        _correction('b', _at(2), -260),
        ..._plays('b', _at(4), 700),
      ];
      final told = const AllTimeHistoryReplay()
          .run(
            events: events,
            referenceLocal: DateTime(2026, 12, 20),
            streamMilestoneCadence: StreamMilestoneCadence.songs(
              earlier: const [],
              openEndedFromUtc: _t0,
            ),
          )
          .achievements
          .where((a) => a.type == AllTimeAchievementType.streamMilestone);
      final reaches = StreamThresholdReaches.atMilestones(events);
      expect(told, isNotEmpty);
      expect(
        {for (final m in told) (m.entityId, m.milestone, m.playId)},
        {
          for (final MapEntry(key: song, value: byThreshold) in reaches.entries)
            for (final reach in byThreshold.values)
              (song, reach.threshold, reach.playId),
        },
      );
    });

    test('with a list instead, only the listed thresholds', () {
      final reach = StreamThresholdReaches.of(
        events: _plays('a', _at(1), 300),
        thresholds: const [25, 75, 300],
      )['a']!;
      expect(reach.keys.toList()..sort(), [25, 75, 300]);
    });
  });

  group('album-edition milestones', () {
    // Ayo Nova's "Midnight Atlas": a, b and c on the Standard; the Deluxe
    // adds d and e. Each song is one song: its streams are counted once,
    // whichever edition it was played from.
    final standard = EditionTrackList(
      editionId: 'atlas-std',
      releaseId: 'atlas',
      type: AlbumEditionType.standard,
      songIds: ['a', 'b', 'c'],
    );
    final deluxe = EditionTrackList(
      editionId: 'atlas-dlx',
      releaseId: 'atlas',
      type: AlbumEditionType.deluxe,
      songIds: ['a', 'b', 'c', 'd', 'e'],
    );

    // Each song reaches 650 on its own day: c, a, b, e, d.
    final events = [
      ..._plays('c', _at(1), 650),
      ..._plays('a', _at(2), 650),
      ..._plays('b', _at(3), 650),
      ..._plays('e', _at(4), 650),
      ..._plays('d', _at(5), 650),
    ];
    final reaches = StreamThresholdReaches.atMilestones(events);

    List<EditionMilestone> detect({
      Map<String, Map<int, StreamThresholdReach>>? from,
      List<EditionTrackList>? editions,
      DateTime? fromUtc,
    }) => EditionMilestoneDetector.detect(
      editions: editions ?? [standard, deluxe],
      reaches: from ?? reaches,
      fromUtc: fromUtc,
    );

    List<(int, String, bool)> order(
      List<EditionMilestone> milestones,
      String editionId,
      int threshold, {
      EditionTrackSet set = EditionTrackSet.edition,
    }) => [
      for (final m in milestones)
        if (m.editionId == editionId &&
            m.threshold == threshold &&
            m.trackSet == set)
          (m.ordinal, m.songId, m.completes),
    ];

    test('every threshold up to 650 is counted for every track set: no '
        'maximum, no cap, nothing collapsed', () {
      final milestones = detect();
      final thresholds = _milestonesTo(650);
      expect(thresholds, hasLength(14));
      for (final threshold in thresholds) {
        expect(order(milestones, 'atlas-std', threshold), [
          (1, 'c', false),
          (2, 'a', false),
          (3, 'b', true),
        ], reason: 'Standard at $threshold');
        expect(order(milestones, 'atlas-dlx', threshold), [
          (1, 'c', false),
          (2, 'a', false),
          (3, 'b', false),
          (4, 'e', false),
          (5, 'd', true),
        ], reason: 'Deluxe at $threshold');
        expect(
          order(
            milestones,
            'atlas-dlx',
            threshold,
            set: EditionTrackSet.exclusive,
          ),
          [(1, 'e', false), (2, 'd', true)],
          reason: 'Deluxe-exclusive at $threshold',
        );
      }
      // 3 + 5 + 2 facts at each of the 14 thresholds.
      expect(milestones, hasLength(14 * 10));
      expect(
        milestones.map((m) => m.deduplicationKey).toSet(),
        hasLength(milestones.length),
      );
    });

    test('each fact at the real play that reached it, with stable keys', () {
      final milestones = detect();
      for (final m in milestones) {
        final play = events.firstWhere((e) => e.sourceEventId == m.playId);
        expect(play.entityId, m.songId);
        expect(m.occurredAt, play.qualifiedAt);
      }
      final at650 = [
        for (final m in milestones)
          if (m.threshold == 650) m,
      ];
      expect(
        [for (final m in at650) m.deduplicationKey],
        containsAll([
          'alltime|editions|trackMilestone|atlas-std|650|1',
          'alltime|editions|trackMilestone|atlas-dlx|650|5',
          'alltime|editions|exclusiveTrackMilestone|atlas-dlx|650|1',
          'alltime|editions|exclusiveTrackMilestone|atlas-dlx|650|2',
        ]),
      );
      expect(
        [for (final m in at650) ?m.completionKey],
        [
          'alltime|editions|editionComplete|atlas-std|650',
          'alltime|editions|exclusiveComplete|atlas-dlx|650',
          'alltime|editions|editionComplete|atlas-dlx|650',
        ],
      );
      expect(
        [for (final m in detect()) (m.deduplicationKey, m.playId)],
        [for (final m in milestones) (m.deduplicationKey, m.playId)],
        reason: 'replaying gives the very same facts',
      );
    });

    test('a shared track is one song with one total: it counts once on each '
        'edition at the same play, never on the Deluxe-exclusive set', () {
      // "a" played from both editions: the events only know the song.
      final milestones = detect();
      final aAt25 = [
        for (final m in milestones)
          if (m.songId == 'a' && m.threshold == 25) m,
      ];
      expect(
        [for (final m in aAt25) (m.editionId, m.trackSet)],
        unorderedEquals([
          ('atlas-std', EditionTrackSet.edition),
          ('atlas-dlx', EditionTrackSet.edition),
        ]),
      );
      expect(aAt25.map((m) => m.playId).toSet(), hasLength(1));
      expect(reaches['a']![25]!.playId, events[650 + 24].sourceEventId);
    });

    test('the final track and the remaining count', () {
      final milestones = detect();
      final std100 = [
        for (final m in milestones)
          if (m.editionId == 'atlas-std' && m.threshold == 100) m,
      ];
      expect([for (final m in std100) m.remaining], [2, 1, 0]);
      expect(std100.last.completes, isTrue);
      expect(std100.last.songId, 'b');
    });

    test('the Deluxe edition order and completion never re-tell the '
        "Standard's", () {
      final completions = [
        for (final m in detect())
          if (m.completes && m.threshold == 25)
            (m.editionId, m.trackSet, m.songId),
      ];
      expect(completions, [
        ('atlas-std', EditionTrackSet.edition, 'b'),
        ('atlas-dlx', EditionTrackSet.exclusive, 'd'),
        ('atlas-dlx', EditionTrackSet.edition, 'd'),
      ]);
    });

    test('no exclusive set without a known Standard of the same release, '
        'type or release, with fewer than two exclusive tracks, or when the '
        'edition shares nothing with the Standard', () {
      bool hasExclusive(List<EditionTrackList> editions) =>
          detect(editions: editions).any((m) => m.isExclusive);

      expect(hasExclusive([deluxe]), isFalse, reason: 'no Standard');
      expect(
        hasExclusive([
          standard,
          EditionTrackList(editionId: 'atlas-dlx', songIds: deluxe.songIds),
        ]),
        isFalse,
        reason: 'type and release unknown',
      );
      expect(
        hasExclusive([
          standard,
          EditionTrackList(
            editionId: 'other-dlx',
            releaseId: 'other',
            type: AlbumEditionType.deluxe,
            songIds: deluxe.songIds,
          ),
        ]),
        isFalse,
        reason: 'another release',
      );
      expect(
        hasExclusive([
          standard,
          EditionTrackList(
            editionId: 'atlas-dlx',
            releaseId: 'atlas',
            type: AlbumEditionType.deluxe,
            songIds: ['a', 'b', 'c', 'd'],
          ),
        ]),
        isFalse,
        reason: 'one exclusive track',
      );
      expect(
        hasExclusive([
          standard,
          EditionTrackList(
            editionId: 'atlas-live',
            releaseId: 'atlas',
            type: AlbumEditionType.deluxe,
            songIds: ['d', 'e'],
          ),
        ]),
        isFalse,
        reason: 'nothing shared: the exclusive set is the edition',
      );
    });

    test('from the recorded start only, ordinals over the whole history', () {
      final milestones = detect(fromUtc: _at(5));
      expect(milestones.every((m) => m.songId == 'd'), isTrue);
      expect(milestones.every((m) => m.editionId == 'atlas-dlx'), isTrue);
      expect(
        {for (final m in milestones) (m.trackSet, m.ordinal, m.completes)},
        {
          (EditionTrackSet.edition, 5, true),
          (EditionTrackSet.exclusive, 2, true),
        },
      );
    });

    group('corrections', () {
      test('lowering a track at 650 after completion takes nothing back; '
          'played back up, nothing fires again', () {
        final corrected = StreamThresholdReaches.atMilestones([
          ...events,
          _correction('b', _at(6), -650),
          ..._plays('b', _at(7), 700),
        ]);
        final again = detect(from: corrected);
        final before = detect();
        // b went back past 650 and on to 700: every fact up to 650 is the
        // one first found, and the only new ones are b's first 700.
        expect(
          [
            for (final m in again)
              if (m.threshold <= 650) (m.deduplicationKey, m.playId),
          ],
          [for (final m in before) (m.deduplicationKey, m.playId)],
        );
        expect(
          [
            for (final m in again)
              if (m.threshold > 650)
                (m.editionId, m.trackSet, m.threshold, m.ordinal, m.songId),
          ],
          unorderedEquals([
            ('atlas-std', EditionTrackSet.edition, 700, 1, 'b'),
            ('atlas-dlx', EditionTrackSet.edition, 700, 1, 'b'),
          ]),
        );
        expect(
          again.where((m) => m.threshold > 650).map((m) => m.occurredAt),
          everyElement(_at(7, 699)),
        );
      });

      test('a correction never reaches a threshold: a reset at 640 means '
          'nothing at 650 until real plays take the total past 650', () {
        final corrected = StreamThresholdReaches.atMilestones([
          ..._plays('x', _at(1), 640),
          _correction('x', _at(2), -640),
          ..._plays('x', _at(3), 650),
        ]);
        // Back at 640 by the 640th play of day 3: nothing new; 650 at the
        // 650th, a real play.
        expect(corrected['x']![650]!.reachedAt, _at(3, 649));
        expect(corrected['x']!.keys.where((t) => t <= 600), hasLength(13));
        expect(corrected['x']![600]!.reachedAt, _at(1, 599));
      });
    });
  });

  group('artist fastest-to-threshold records', () {
    String? artistOf(String song) => song.startsWith('ayo-') ? 'ayo' : null;

    /// [song] playing [count] times, [gap] minutes apart, from [day].
    List<ChartRankingEvent> paced(String song, int day, int count, int gap) => [
      for (var i = 0; i < count; i++)
        ChartRankingEvent(
          entityId: song,
          qualifiedAt: _at(day, i * gap),
          sourceEventId: '$song#$i',
        ),
    ];

    test('every threshold has its own record, up to 650 and beyond', () {
      // ayo-1 at 10 minutes a play sets every record; ayo-2 at 5 minutes a
      // play breaks every one of them.
      final events = [
        ...paced('ayo-1', 1, 700, 10),
        ...paced('ayo-2', 30, 700, 5),
      ];
      final records = ArtistFastestRecordDetector.detect(
        reaches: StreamThresholdReaches.atMilestones(events),
        artistOf: artistOf,
      );
      // ayo-1's benchmarks are records too (owner decision 2026-12-09).
      expect(
        [
          for (final r in records)
            if (r.setsBenchmark) (r.threshold, r.songId),
        ],
        [for (final m in _milestonesTo(700)) (m, 'ayo-1')],
      );
      final broken = [
        for (final r in records)
          if (!r.setsBenchmark) r,
      ];
      expect([for (final r in broken) r.threshold], _milestonesTo(700));
      final at650 = broken.firstWhere((r) => r.threshold == 650);
      expect(at650.songId, 'ayo-2');
      expect(at650.previousSongId, 'ayo-1');
      expect(at650.elapsed, const Duration(minutes: 649 * 5));
      expect(at650.previousElapsed, const Duration(minutes: 649 * 10));
      expect(
        at650.deduplicationKey,
        'alltime|artists|fastestToStreams|ayo|650|ayo-2',
      );
    });

    test('a later, faster song replaces the holder; earlier holders and the '
        'records they broke are kept', () {
      final events = [
        ...paced('ayo-1', 1, 100, 60),
        ...paced('ayo-2', 10, 100, 30),
        ...paced('ayo-3', 20, 100, 45),
        ...paced('ayo-4', 30, 100, 10),
      ];
      final reaches = StreamThresholdReaches.atMilestones(events);
      final holders = [
        for (final h in ArtistFastestRecordDetector.holders(
          reaches: reaches,
          artistOf: artistOf,
        ))
          if (h.threshold == 100) (h.songId, h.broke?.previousSongId),
      ];
      expect(holders, [
        ('ayo-1', null),
        ('ayo-2', 'ayo-1'),
        ('ayo-4', 'ayo-2'),
      ]);

      final records = ArtistFastestRecordDetector.detect(
        reaches: reaches,
        artistOf: artistOf,
        fromUtc: _at(25),
      );
      // Only ayo-4's records are new; ayo-2's stay as they were.
      expect(records.map((r) => r.songId).toSet(), {'ayo-4'});
      expect(records.map((r) => r.previousSongId).toSet(), {'ayo-2'});
    });

    test('25, 50 and 100: the first song sets each benchmark, a record of its '
        'own; only a strictly faster later song breaks one', () {
      final events = [
        ...paced('ayo-1', 1, 100, 60),
        ...paced('ayo-2', 10, 100, 60), // a tie at every threshold
        ...paced('ayo-3', 20, 30, 30), // faster to 25, never reaches 50
      ];
      final records = ArtistFastestRecordDetector.detect(
        reaches: StreamThresholdReaches.atMilestones(events),
        artistOf: artistOf,
      );
      expect(
        [for (final r in records) (r.threshold, r.songId, r.previousSongId)],
        [
          (25, 'ayo-1', null),
          (50, 'ayo-1', null),
          (100, 'ayo-1', null),
          (25, 'ayo-3', 'ayo-1'),
        ],
      );
    });

    test('a song without an eligible artist counts for none', () {
      final records = ArtistFastestRecordDetector.detect(
        reaches: StreamThresholdReaches.atMilestones([
          ...paced('ayo-1', 1, 100, 60),
          ...paced('blocked', 5, 100, 1),
        ]),
        artistOf: artistOf,
      );
      expect({for (final r in records) r.songId}, {'ayo-1'});
    });

    test('a correction never makes a record: lowered and played back up, a '
        'song breaks no record again; replaying gives the same records', () {
      final events = [
        ...paced('ayo-1', 1, 200, 60),
        ...paced('ayo-2', 20, 200, 30),
        _correction('ayo-2', _at(40), -200),
        ...paced('ayo-2', 41, 250, 1),
      ];
      final records = ArtistFastestRecordDetector.detect(
        reaches: StreamThresholdReaches.atMilestones(events),
        artistOf: artistOf,
      );
      final ayo2 = [
        for (final r in records)
          if (r.songId == 'ayo-2') r,
      ];
      expect(
        [for (final r in ayo2) (r.threshold, r.previousSongId)],
        [
          (25, 'ayo-1'),
          (50, 'ayo-1'),
          (100, 'ayo-1'),
          (150, 'ayo-1'),
          (200, 'ayo-1'),
          (250, null),
        ],
        reason:
            'no record at a total it only regained; 250 is its first '
            'reach of 250 (ayo-1 never got there), at the real play that '
            'took it past its highest, so it sets the benchmark there',
      );
      expect(
        ayo2
            .where((r) => r.threshold <= 200)
            .every((r) => r.occurredAt.isBefore(_at(40))),
        isTrue,
      );
      expect(ayo2.last.occurredAt.isAfter(_at(41)), isTrue);
      expect(
        [
          for (final r in ArtistFastestRecordDetector.detect(
            reaches: StreamThresholdReaches.atMilestones(events.reversed),
            artistOf: artistOf,
          ))
            (r.deduplicationKey, r.playId),
        ],
        [for (final r in records) (r.deduplicationKey, r.playId)],
      );
    });
  });

  group('edition names', () {
    LibraryAlbumEdition edition(
      String id,
      String title,
      AlbumEditionType type,
    ) => LibraryAlbumEdition(
      editionId: id,
      albumId: 'atlas',
      title: title,
      type: type,
      isPrimary: type == AlbumEditionType.standard,
      dateAdded: DateTime.utc(2026, 9, 1),
    );

    test('editions reading alike add their label; distinct titles stay as '
        'they are', () {
      expect(
        EditionMilestoneNames.of(
          baseTitle: 'Midnight Atlas',
          editions: [
            edition('std', 'Midnight Atlas', AlbumEditionType.standard),
            edition('dlx', 'Deluxe', AlbumEditionType.deluxe),
          ],
        ),
        {'std': 'Midnight Atlas (Standard)', 'dlx': 'Midnight Atlas (Deluxe)'},
      );
      expect(
        EditionMilestoneNames.of(
          baseTitle: 'Midnight Atlas',
          editions: [
            edition('std', 'Midnight Atlas', AlbumEditionType.standard),
            edition(
              'dlx',
              'Midnight Atlas (Deluxe Edition)',
              AlbumEditionType.deluxe,
            ),
          ],
        ),
        {'std': 'Midnight Atlas', 'dlx': 'Midnight Atlas (Deluxe Edition)'},
      );
      expect(
        EditionMilestoneNames.of(
          baseTitle: 'Midnight Atlas',
          editions: [
            edition('std', 'Midnight Atlas', AlbumEditionType.standard),
          ],
        ),
        {'std': 'Midnight Atlas'},
      );
      expect(
        EditionMilestoneNames.label(
          edition('dlx', 'Deluxe', AlbumEditionType.deluxe),
          baseTitle: 'Midnight Atlas',
        ),
        'Deluxe',
      );
    });
  });
}

// App Update 1.5 milestone records (owner approval 2026-12-09), end to end
// on an in-memory database: album-edition track order (ED-d1, ED-d2),
// edition completion (EC-d1, EC-d2), Deluxe-exclusive tracks (EX-d1, EX-d2,
// EXC-d1) and artist speed records (FR-d1, FR-d2), recorded from their own
// start at the real plays, once each, and told beside the song's own
// milestone story.
//
// Fixture: "Locket" by Ayo Nova, Standard (11 tracks) and Deluxe (15: the
// Standard's 11 plus "Clasp (Acoustic)", "Open Locket", "Late Bloom" and
// "Silver Thread (Live at the Harbour Hall)"), and "Night Swim", a later
// Single.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/milestone_record_fact.dart';
import 'package:sonus_next/features/charts/domain/services/release_chart_eligibility.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_album_edition.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_release_edition.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/models/song_edition_membership.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

import '../../presentation/editorial/moment_editorial_test.dart' as fixtures;

/// Tuesday 2026-10-27, mid-morning in the test's local zone. Stories are
/// recorded from the start of last chart week.
final _today = DateTime(2026, 10, 27, 10);

/// Where the open-ended song cadence and the milestone records started.
final _cadenceStart = DateTime(2026, 10, 20, 6).toUtc();
final _recordsStart = DateTime(2026, 10, 25, 12).toUtc();

const _standard = [
  'Silver Thread',
  'Keep It Close',
  'Small Hours',
  'Photograph in Gold',
  'Paper Boats',
  'Glass House',
  'Low Light',
  'Harbour Lights',
  'Northbound',
  'Quiet Engine',
  'The Long Way Home',
];
const _deluxeOnly = [
  'Clasp (Acoustic)',
  'Open Locket',
  'Late Bloom',
  'Silver Thread (Live at the Harbour Hall)',
];

String _id(String title) =>
    'song-${title.toLowerCase().replaceAll(RegExp('[^a-z]+'), '-')}';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late SqliteChartMomentRepository moments;
  late _Plays plays;
  late _Library library;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.database;
    moments = SqliteChartMomentRepository(database);
    plays = _Plays();
    library = _Library.locket();
  });

  tearDown(() => database.close());

  AllTimeMomentService service({DateTime? now}) => AllTimeMomentService(
    qualifiedPlays: plays,
    library: library,
    moments: moments,
    activationUtc: DateTime.utc(2026, 1, 1),
    now: () => now ?? _today,
    releaseEligibility: _Singles({'album-night-swim'}),
    corrections: _NoCorrections(),
  );

  final rules = ChartMomentRules(
    milestoneCadenceFromUtc: _cadenceStart,
    milestoneRecordsFromUtc: _recordsStart,
  );

  Future<List<ChartMomentEvent>> records() async => [
    for (final event in await moments.getRecent())
      if (MilestoneRecordFact.isRecord(event)) event,
  ]..sort((a, b) => a.deduplicationKey.compareTo(b.deduplicationKey));

  /// [count] plays of [title], [gap] apart from [from] (local).
  DateTime play(String title, DateTime from, int count, Duration gap) {
    for (var i = 0; i < count; i++) {
      plays.add(_id(title), from.add(gap * i));
    }
    return from.add(gap * count);
  }

  /// Locket's history at 25 streams: "Silver Thread" last week, before the
  /// start (1 a minute); after it "Keep It Close" (1 every 2 minutes),
  /// "Open Locket" (every 30 seconds), the rest of the Standard (every 2
  /// minutes), the Deluxe extras, then the Single "Night Swim" (every 15
  /// seconds).
  void playLocket() {
    const minute = Duration(minutes: 1);
    play('Silver Thread', DateTime(2026, 10, 20, 9), 25, minute);
    var at = DateTime(2026, 10, 25, 13);
    at = play('Keep It Close', at, 25, minute * 2);
    at = play('Open Locket', at, 25, const Duration(seconds: 30));
    for (final title in _standard.skip(2)) {
      at = play(title, at, 25, minute * 2);
    }
    for (final title in [
      'Late Bloom',
      'Clasp (Acoustic)',
      'Silver Thread (Live at the Harbour Hall)',
    ]) {
      at = play(title, at, 25, minute * 2);
    }
    play('Night Swim', at, 25, const Duration(seconds: 15));
  }

  test('every record at its real play, once, with its stable key and '
      'fields; Standard, Deluxe and Deluxe-exclusive apart', () async {
    playLocket();
    await service().record(referenceLocal: _today, rules: rules);
    final saved = await records();

    String kind(ChartMomentEvent e) => e.deduplicationKey.split('|')[2];
    final byKind = <String, List<ChartMomentEvent>>{};
    for (final event in saved) {
      byKind.putIfAbsent(kind(event), () => []).add(event);
    }
    // Ordinals after the start only, counted over the whole history:
    // "Silver Thread" (before the start) is the first everywhere.
    List<int> ordinals(String set, String edition) => [
      for (final e in byKind[set]!)
        if (e.relatedEntity!.entityId == edition)
          int.parse(e.deduplicationKey.split('|').last),
    ]..sort();
    expect(ordinals('trackMilestone', 'locket-standard'), [
      for (var i = 2; i <= 10; i++) i,
    ]);
    expect(ordinals('trackMilestone', 'locket-deluxe'), [
      for (var i = 2; i <= 14; i++) i,
    ]);
    expect(ordinals('exclusiveTrackMilestone', 'locket-deluxe'), [1, 2, 3]);
    expect(
      [for (final e in byKind['editionComplete']!) e.deduplicationKey],
      [
        'alltime|editions|editionComplete|locket-deluxe|25',
        'alltime|editions|editionComplete|locket-standard|25',
      ],
    );
    expect(
      [for (final e in byKind['exclusiveComplete']!) e.deduplicationKey],
      ['alltime|editions|exclusiveComplete|locket-deluxe|25'],
    );
    // No ordinal key for a final track: told once, as the completion.
    expect(
      saved.map((e) => e.deduplicationKey),
      isNot(contains('alltime|editions|trackMilestone|locket-standard|25|11')),
    );
    expect(
      saved.map((e) => e.deduplicationKey),
      isNot(contains('alltime|editions|trackMilestone|locket-deluxe|25|15')),
    );
    expect(
      saved.map((e) => e.deduplicationKey),
      isNot(
        contains('alltime|editions|exclusiveTrackMilestone|locket-deluxe|25|4'),
      ),
    );

    for (final event in saved) {
      // Each at the real play that reached 25: the song's 25th play.
      final songPlays = [
        for (final p in plays.all)
          if (p.songId == event.entity.entityId) p,
      ];
      expect(event.occurredAt, songPlays[24].qualifiedAt, reason: event.id);
      expect(event.sourceId, songPlays[24].id);
      expect(event.occurredAt.isBefore(_recordsStart), isFalse);
      expect(event.milestoneValue, 25);
      expect(event.threshold, isNull);
      expect(event.id, event.deduplicationKey);
      expect(event.createdAt, _today.toUtc());
    }

    // The edition names and the set sizes.
    final keepItClose = saved.firstWhere(
      (e) =>
          e.deduplicationKey ==
          'alltime|editions|trackMilestone|locket-standard|25|2',
    );
    expect(keepItClose.eventType, ChartMomentEventType.editionTrackMilestone);
    expect(keepItClose.entity.title, 'Keep It Close');
    expect(keepItClose.relatedEntity!.title, 'Locket (Standard)');
    expect(keepItClose.relatedEntity!.albumTitle, 'Locket');
    expect(keepItClose.qualifiedStreamCount, 11);
    final deluxeSecond = saved.firstWhere(
      (e) =>
          e.deduplicationKey ==
          'alltime|editions|trackMilestone|locket-deluxe|25|2',
    );
    expect(deluxeSecond.entity.title, 'Keep It Close');
    expect(deluxeSecond.relatedEntity!.title, 'Locket (Deluxe)');
    expect(deluxeSecond.qualifiedStreamCount, 15);
    final firstExtra = saved.firstWhere(
      (e) =>
          e.deduplicationKey ==
          'alltime|editions|exclusiveTrackMilestone|locket-deluxe|25|1',
    );
    expect(firstExtra.entity.title, 'Open Locket');
    expect(firstExtra.relatedEntity!.title, 'Deluxe');
    expect(firstExtra.relatedEntity!.albumTitle, 'Locket');
    expect(firstExtra.qualifiedStreamCount, 4);
    final standardDone = byKind['editionComplete']!.last;
    expect(standardDone.eventType, ChartMomentEventType.editionComplete);
    expect(standardDone.entity.title, 'The Long Way Home');
    expect(standardDone.qualifiedStreamCount, 11);
    final extrasDone = byKind['exclusiveComplete']!.single;
    expect(extrasDone.entity.title, 'Silver Thread (Live at the Harbour Hall)');
    expect(extrasDone.qualifiedStreamCount, 4);

    // Speed records: "Silver Thread" set Ayo Nova's benchmark before the
    // start (not told); "Open Locket" and then the Single "Night Swim"
    // broke it. Slower songs and ties are not records.
    final speed = byKind['fastestToStreams']!
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    expect(
      [
        for (final e in speed)
          (
            e.deduplicationKey,
            e.relatedEntity?.title,
            Duration(seconds: e.qualifiedStreamCount!),
          ),
      ],
      [
        (
          'alltime|artists|fastestToStreams|ayo|25|${_id('Open Locket')}',
          'Silver Thread',
          const Duration(minutes: 12),
        ),
        (
          'alltime|artists|fastestToStreams|ayo|25|${_id('Night Swim')}',
          'Open Locket',
          const Duration(minutes: 6),
        ),
      ],
    );
    // A Single has no edition records.
    expect(
      saved.where(
        (e) =>
            e.entity.entityId == _id('Night Swim') &&
            e.eventType != ChartMomentEventType.artistFastestToStreams,
      ),
      isEmpty,
    );
  });

  test('a second run, or a later one, writes nothing', () async {
    playLocket();
    await service().record(referenceLocal: _today, rules: rules);
    final first = await records();
    final rowsBefore = await _rowCount(database);

    await service(
      now: _today.add(const Duration(hours: 2)),
    ).record(referenceLocal: _today, rules: rules);
    await service(now: _today.add(const Duration(hours: 3))).record(
      referenceLocal: _today.add(const Duration(hours: 3)),
      rules: rules,
    );

    expect(await _rowCount(database), rowsBefore);
    final again = await records();
    expect(
      [
        for (final e in again)
          (
            e.id,
            e.occurredAt,
            e.createdAt,
            e.sourceId,
            e.qualifiedStreamCount,
            e.relatedEntity?.title,
          ),
      ],
      [
        for (final e in first)
          (
            e.id,
            e.occurredAt,
            e.createdAt,
            e.sourceId,
            e.qualifiedStreamCount,
            e.relatedEntity?.title,
          ),
      ],
    );
  });

  test('from the start only: nothing before it is told, then or later; '
      'without a start nothing is recorded', () async {
    // Everything last week, before the start.
    const minute = Duration(minutes: 1);
    var at = DateTime(2026, 10, 20, 9);
    for (final title in _standard) {
      at = play(title, at, 25, minute);
    }
    await service().record(referenceLocal: _today, rules: rules);
    expect(await records(), isEmpty);

    // Without a start (lines not approved): none, even after it.
    play('Open Locket', DateTime(2026, 10, 25, 13), 25, minute);
    await service().record(
      referenceLocal: _today,
      rules: ChartMomentRules(milestoneCadenceFromUtc: _cadenceStart),
    );
    expect(await records(), isEmpty);

    // With it: only "Open Locket", the Deluxe's 12th track (the whole
    // history counts) and the first exclusive one; the Standard's
    // completion, before the start, is never told late.
    await service().record(referenceLocal: _today, rules: rules);
    expect(
      [for (final e in await records()) e.deduplicationKey],
      [
        'alltime|editions|exclusiveTrackMilestone|locket-deluxe|25|1',
        'alltime|editions|trackMilestone|locket-deluxe|25|12',
      ],
    );
  });

  test('a blocked song takes no part: not a track of its sets, never a '
      'record', () async {
    library.block(_id('Late Bloom'));
    playLocket();
    await service().record(referenceLocal: _today, rules: rules);
    final saved = await records();
    expect(saved.where((e) => e.entity.entityId == _id('Late Bloom')), isEmpty);
    final extras = saved.singleWhere(
      (e) => e.deduplicationKey.contains('exclusiveComplete'),
    );
    expect(extras.qualifiedStreamCount, 3);
    expect(
      saved
          .singleWhere(
            (e) =>
                e.deduplicationKey ==
                'alltime|editions|editionComplete|locket-deluxe|25',
          )
          .qualifiedStreamCount,
      14,
    );
  });

  test('every milestone, 25 to 700 and on, is its own record: a first song '
      'sets each benchmark, and the database keeps N above 200', () async {
    library = _Library.paperMoon();
    // "Paper Moon" (Mira Vale), two tracks: the first plays 700 times a
    // minute apart, the second 700 times, faster.
    var at = DateTime(2026, 10, 25, 13);
    for (var i = 0; i < 700; i++) {
      plays.add('song-pm-1', at.add(Duration(minutes: i)));
    }
    at = at.add(const Duration(minutes: 700));
    for (var i = 0; i < 700; i++) {
      plays.add('song-pm-2', at.add(Duration(seconds: 30 * i)));
    }
    await service().record(referenceLocal: _today, rules: rules);
    final saved = await records();
    final milestones = [25, 50, for (var m = 100; m <= 700; m += 50) m];

    List<int> of(ChartMomentEventType type, String song) => [
      for (final e in saved)
        if (e.eventType == type && e.entity.entityId == song) e.milestoneValue!,
    ]..sort();
    expect(
      of(ChartMomentEventType.artistFastestToStreams, 'song-pm-1'),
      milestones,
    );
    expect(
      of(ChartMomentEventType.artistFastestToStreams, 'song-pm-2'),
      milestones,
    );
    expect(
      of(ChartMomentEventType.editionTrackMilestone, 'song-pm-1'),
      milestones,
    );
    expect(of(ChartMomentEventType.editionComplete, 'song-pm-2'), milestones);
    final benchmark650 = saved.singleWhere(
      (e) =>
          e.deduplicationKey ==
          'alltime|artists|fastestToStreams|mira|650|song-pm-1',
    );
    expect(benchmark650.relatedEntity, isNull);
    expect(benchmark650.qualifiedStreamCount, 649 * 60);
    expect(benchmark650.occurredAt, plays.all[649].qualifiedAt);
    expect(
      saved
          .singleWhere(
            (e) =>
                e.deduplicationKey ==
                'alltime|artists|fastestToStreams|mira|650|song-pm-2',
          )
          .relatedEntity!
          .title,
      'Comet Tail',
    );
  });

  group('told beside the song milestone', () {
    Future<List<MomentStory>> stories(
      ChartMomentRules rules, {
      bool withRecords = true,
    }) async =>
        MomentEditorialDesk(
          lookups: fixtures.FakeLookups(
            artists: {'ayo': 'Ayo Nova', 'mira': 'Mira Vale'},
          ),
          rules: rules,
        ).compose(
          const ChartMomentFeedAggregator().aggregate([
            for (final event in await moments.getRecent())
              if (withRecords || !MilestoneRecordFact.isRecord(event)) event,
          ]),
        );

    for (final (name, deskRules) in [
      ('earlier rules', rules),
      (
        'refined rules',
        ChartMomentRules(
          activatedAtUtc: DateTime.utc(2026, 1, 1),
          milestoneCadenceFromUtc: _cadenceStart,
          milestoneRecordsFromUtc: _recordsStart,
        ),
      ),
      (
        'the chronicle',
        ChartMomentRules(
          chronicleFromUtc: DateTime.utc(2026, 1, 1),
          devicePolishFromUtc: DateTime.utc(2026, 1, 1),
          milestoneCadenceFromUtc: _cadenceStart,
          milestoneRecordsFromUtc: _recordsStart,
        ),
      ),
    ]) {
      test('$name: every record is its own Sonus Daily story with an '
          'approved line, and no song milestone story is lost', () async {
        playLocket();
        await service().record(referenceLocal: _today, rules: rules);
        final told = await stories(deskRules);

        // The play's other stories (song milestones among them) are told
        // exactly as they are without the records: none is hidden or
        // re-worded.
        final alone = await stories(deskRules, withRecords: false);
        expect(
          [
            for (final s in told)
              if (!s.family.isMilestoneRecord) (s.id, s.headline, s.body),
          ],
          [for (final s in alone) (s.id, s.headline, s.body)],
        );
        expect(
          told.where((s) => s.family == MomentFamily.songStreamMilestone),
          isNotEmpty,
        );

        final recordStories = [
          for (final s in told)
            if (s.family.isMilestoneRecord) s,
        ];
        // 9 + 13 ordinals, 2 completions, 3 + 1 Deluxe extras, 2 records.
        expect(recordStories, hasLength(30));
        expect(recordStories.map((s) => s.publisher).toSet(), {
          MomentPublisher.sonusDaily,
        });
        expect(recordStories.map((s) => s.kicker).toSet(), {
          'Streaming milestone',
        });
        final headlines = {for (final s in recordStories) s.headline};
        expect(
          headlines,
          containsAll([
            '"Keep It Close" is the second track on Locket (Standard) to '
                'reach 25 streams.',
            '"Keep It Close" is the second track on Locket (Deluxe) to reach '
                '25 streams.',
            '"Open Locket" is the third track on Locket (Deluxe) to reach 25 '
                'streams.',
            '"Small Hours" is the third track on Locket (Standard) to reach '
                '25 streams.',
            '"Quiet Engine" is the tenth track on Locket (Standard) to reach '
                '25 streams.',
            '"Clasp (Acoustic)" is the 14th track on Locket (Deluxe) to '
                'reach 25 streams.',
            '"Open Locket" is the first of the 4 Deluxe-exclusive tracks '
                'from Locket to reach 25 streams.',
            '"Late Bloom" is the second Deluxe-exclusive track from Locket '
                'to reach 25 streams.',
            'All 4 Deluxe-exclusive tracks from Locket have now reached 25 '
                'streams, completed by "Silver Thread (Live at the Harbour '
                'Hall)".',
            '"Open Locket" reaches 25 streams within 12 minutes of its first '
                'play, a new record for Ayo Nova, ahead of "Silver Thread".',
            '"Night Swim" reaches 25 streams within 6 minutes of its first '
                'play, a new record for Ayo Nova, ahead of "Open Locket".',
          ]),
        );
        // Each completion once, with EC-d1 or EC-d2.
        final completions = [
          for (final s in recordStories)
            if (s.family == MomentFamily.editionComplete) s,
        ];
        expect(
          completions.map((s) => s.headline),
          unorderedMatches([
            anyOf(
              'Every track on Locket (Standard) has now reached 25 streams, '
                  'completed by "The Long Way Home".',
              'With "The Long Way Home" at 25 streams, all 11 tracks on Locket '
                  '(Standard) have reached the mark.',
            ),
            anyOf(
              'Every track on Locket (Deluxe) has now reached 25 streams, '
                  'completed by "Silver Thread (Live at the Harbour Hall)".',
              'With "Silver Thread (Live at the Harbour Hall)" at 25 streams, '
                  'all 15 tracks on Locket (Deluxe) have reached the mark.',
            ),
          ]),
        );
        // The final tracks are never also told as an ordinal.
        expect(
          headlines.where(
            (h) =>
                (h.startsWith('"The Long Way Home" is the') &&
                    h.contains('(Standard)')) ||
                h.contains('15th track') ||
                h.startsWith('"Silver Thread (Live at the Harbour Hall)" is '),
          ),
          isEmpty,
        );
        expect(
          {for (final s in recordStories) s.status},
          {
            'EDITION MILESTONE',
            'EDITION COMPLETE',
            'DELUXE EXTRAS',
            'SPEED RECORD',
          },
        );
        // A play's record stories follow its other stories in the feed.
        final reached = recordStories
            .firstWhere(
              (s) =>
                  s.family == MomentFamily.artistSpeedRecord &&
                  s.item.entity.entityId == _id('Open Locket'),
            )
            .occurredAt;
        final openLocket = [
          for (final s in told)
            if (s.item.entity.entityId == _id('Open Locket') &&
                s.occurredAt == reached)
              s.family,
        ];
        final firstRecord = openLocket.indexWhere((f) => f.isMilestoneRecord);
        expect(firstRecord, greaterThan(0));
        expect(openLocket.sublist(firstRecord), [
          MomentFamily.editionMilestone,
          MomentFamily.deluxeExtras,
          MomentFamily.artistSpeedRecord,
        ]);
      });
    }

    test('a song milestone story reads the same with its records beside '
        'it', () async {
      playLocket();
      await service().record(referenceLocal: _today, rules: rules);
      final all = await moments.getRecent();
      final desk = MomentEditorialDesk(
        lookups: fixtures.FakeLookups(artists: {'ayo': 'Ayo Nova'}),
        rules: rules,
      );
      List<(String, String, String?)> songStories(
        Iterable<ChartMomentEvent> events,
      ) => [
        for (final s in desk.compose(
          const ChartMomentFeedAggregator().aggregate(events),
        ))
          if (!s.family.isMilestoneRecord) (s.id, s.headline, s.body),
      ];
      expect(
        songStories(all),
        songStories(all.where((e) => !MilestoneRecordFact.isRecord(e))),
      );
    });
  });
}

Future<int> _rowCount(AppDatabase database) async {
  final db = await database.database;
  final rows = await db.rawQuery(
    'SELECT COUNT(*) AS n FROM chart_moment_events',
  );
  return rows.single['n']! as int;
}

class _NoCorrections implements ChartCorrectionReader {
  @override
  Future<List<ChartCountCorrection>> countCorrections() async => const [];
}

class _Singles implements ReleaseChartEligibility {
  _Singles(this.ids);

  final Set<String> ids;

  @override
  Future<Set<String>> excludedAlbumIds() async => ids;
}

class _Plays implements QualifiedPlayRepository {
  final List<QualifiedPlay> all = [];

  void add(String songId, DateTime atLocal) {
    final id = 'play-${all.length + 1}';
    all.add(
      QualifiedPlay(
        id: id,
        playbackSessionId: 'session-$id',
        songId: songId,
        artistId: songId.startsWith('song-pm-') ? 'mira' : 'ayo',
        albumId: songId == 'song-night-swim'
            ? 'album-night-swim'
            : songId.startsWith('song-pm-')
            ? 'album-paper-moon'
            : 'album-locket',
        albumEditionId: 'edition',
        qualifiedAt: atLocal.toUtc(),
        listenedDuration: const Duration(minutes: 2),
        trackDuration: const Duration(minutes: 3),
        createdAt: atLocal.toUtc(),
      ),
    );
  }

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => List.of(all);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Library
    implements
        LibraryQueryRepository,
        ReleaseEditionQueryRepository,
        SongEditionMembershipQueryRepository {
  _Library();

  /// "Locket" by Ayo Nova, Standard and Deluxe, and the Single "Night
  /// Swim".
  factory _Library.locket() {
    final library = _Library();
    library.album('album-locket', 'Locket', 'ayo', 'Ayo Nova');
    library.edition('locket-standard', 'album-locket', 'Standard', [
      for (final title in _standard) _id(title),
    ], AlbumEditionType.standard);
    library.edition('locket-deluxe', 'album-locket', 'Deluxe', [
      for (final title in [..._standard, ..._deluxeOnly]) _id(title),
    ], AlbumEditionType.deluxe);
    for (final title in [..._standard, ..._deluxeOnly]) {
      library.track(_id(title), title, 'album-locket', 'Locket', 'ayo');
    }
    library.album('album-night-swim', 'Night Swim', 'ayo', 'Ayo Nova');
    library.edition('night-swim-single', 'album-night-swim', 'Night Swim', [
      'song-night-swim',
    ], AlbumEditionType.standard);
    library.track(
      'song-night-swim',
      'Night Swim',
      'album-night-swim',
      'Night Swim',
      'ayo',
    );
    library.artists['ayo'] = 'Ayo Nova';
    return library;
  }

  /// "Paper Moon" by Mira Vale: "Comet Tail" and "Low Orbit".
  factory _Library.paperMoon() {
    final library = _Library();
    library.album('album-paper-moon', 'Paper Moon', 'mira', 'Mira Vale');
    library.edition('paper-moon', 'album-paper-moon', 'Paper Moon', [
      'song-pm-1',
      'song-pm-2',
    ], AlbumEditionType.standard);
    library.track(
      'song-pm-1',
      'Comet Tail',
      'album-paper-moon',
      'Paper Moon',
      'mira',
    );
    library.track(
      'song-pm-2',
      'Low Orbit',
      'album-paper-moon',
      'Paper Moon',
      'mira',
    );
    library.artists['mira'] = 'Mira Vale';
    return library;
  }

  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];
  final List<LibraryReleaseEdition> editions = [];
  final List<SongEditionMembership> memberships = [];
  final Map<String, String> artists = {};

  void album(String id, String title, String artistId, String artistName) =>
      albums.add(
        LibraryAlbum(
          albumId: id,
          title: title,
          artistId: artistId,
          artistName: artistName,
          trackCount: 0,
          dateAdded: DateTime.utc(2026, 9, 1),
        ),
      );

  void edition(
    String id,
    String albumId,
    String title,
    List<String> songIds,
    AlbumEditionType type,
  ) {
    editions.add(
      LibraryReleaseEdition(
        edition: LibraryAlbumEdition(
          editionId: id,
          albumId: albumId,
          title: title,
          type: type,
          isPrimary: type == AlbumEditionType.standard,
          dateAdded: DateTime.utc(2026, 9, 1),
        ),
        trackCount: songIds.length,
      ),
    );
    memberships.addAll([
      for (final songId in songIds)
        SongEditionMembership(songId: songId, editionId: id),
    ]);
  }

  void track(
    String songId,
    String title,
    String albumId,
    String albumTitle,
    String artistId, {
    bool blocked = false,
  }) => tracks.add(
    LibraryTrack(
      songId: songId,
      title: title,
      artistId: artistId,
      artistName: artistId == 'ayo' ? 'Ayo Nova' : 'Mira Vale',
      albumId: albumId,
      albumTitle: albumTitle,
      albumEditionId: 'edition-$songId',
      albumEditionTitle: albumTitle,
      albumEditionType: AlbumEditionType.standard,
      trackNumber: 1,
      durationSeconds: 180,
      isSingle: albumId == 'album-night-swim',
      featuredArtists: const [],
      dateAdded: DateTime.utc(2026, 9, 1),
      isAvailable: true,
      isSongBlocked: blocked,
    ),
  );

  void block(String songId) {
    final index = tracks.indexWhere((t) => t.songId == songId);
    final t = tracks[index];
    tracks[index] = LibraryTrack(
      songId: t.songId,
      title: t.title,
      artistId: t.artistId,
      artistName: t.artistName,
      albumId: t.albumId,
      albumTitle: t.albumTitle,
      albumEditionId: t.albumEditionId,
      albumEditionTitle: t.albumEditionTitle,
      albumEditionType: t.albumEditionType,
      trackNumber: t.trackNumber,
      durationSeconds: t.durationSeconds,
      isSingle: t.isSingle,
      featuredArtists: t.featuredArtists,
      dateAdded: t.dateAdded,
      isAvailable: t.isAvailable,
      isSongBlocked: true,
    );
  }

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => tracks;

  @override
  Future<List<LibraryAlbum>> getAlbums() async => albums;

  @override
  Future<List<LibraryArtist>> getArtists() async => [
    for (final MapEntry(key: id, value: name) in artists.entries)
      LibraryArtist(
        artistId: id,
        name: name,
        albumCount: 1,
        songCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
  ];

  @override
  Future<List<LibraryReleaseEdition>> getReleaseEditions() async => editions;

  @override
  Future<List<SongEditionMembership>> getSongEditionMemberships() async =>
      memberships;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

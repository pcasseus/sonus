// EXPR-1.5-ACCEPTANCE-CLOSURE item 11 (owner item 11): Top 20 and Top 15
// chart milestones, end to end. Made-up plays and finalized weeks go
// through the real all-time replay and Moment service, the real weekly
// detector, the real Moment store, the real feed aggregator and the real
// editorial desk: a song or release crossing into the Top 20 and the Top
// 15 is a told story, a later return is told as a return (never a second
// first entry), and recording the same history again never mints a second
// story.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_finalized_detector.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_live_detector.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_facts.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

const _artists = {'ayo': 'Ayo Nova', 'mira': 'Mira Vale'};

class _Lookups implements MomentLookups {
  @override
  String? artistName(String artistId) => _artists[artistId] ?? artistId;

  @override
  ReleaseFormat? formatOf(String albumId) => ReleaseFormat.album;

  @override
  ReleaseFormat? songReleaseFormat(String songId) => ReleaseFormat.album;

  @override
  List<String> guestsOf(String songId) => const [];

  @override
  List<String> featuredOf(String songId) => const [];

  @override
  String? artistIdNamed(String name) => null;

  @override
  String? songCover(String songId) => '/covers/$songId.jpg';

  @override
  String? releaseCover(String albumId) => '/covers/$albumId.jpg';

  @override
  String? currentSongCover(String songId) => songCover(songId);

  @override
  String? currentReleaseCover(String albumId) => releaseCover(albumId);

  @override
  String? artistPortrait(String artistId) => '/portraits/$artistId.jpg';
}

class _Plays implements QualifiedPlayRepository {
  final List<QualifiedPlay> all = [];

  /// [times] plays of [track], a second apart from [at]; returns the
  /// instant after the last one.
  DateTime add(LibraryTrack track, DateTime at, {int times = 1}) {
    var when = at;
    for (var i = 0; i < times; i++) {
      when = when.add(const Duration(seconds: 1));
      final id = 'play-${all.length + 1}';
      all.add(
        QualifiedPlay(
          id: id,
          playbackSessionId: 'session-$id',
          songId: track.songId,
          artistId: track.artistId,
          albumId: track.albumId,
          albumEditionId: track.albumEditionId,
          qualifiedAt: when.toUtc(),
          listenedDuration: const Duration(seconds: 120),
          trackDuration: const Duration(seconds: 200),
          createdAt: when.toUtc(),
        ),
      );
    }
    return when;
  }

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => List.of(all);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Library implements LibraryQueryRepository {
  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];

  LibraryTrack add(String id, String title, String artist) {
    final name = _artists[artist] ?? artist;
    final track = LibraryTrack(
      songId: id,
      title: title,
      artistId: artist,
      artistName: name,
      albumId: 'album-$id',
      albumTitle: '$title (Album)',
      albumEditionId: 'edition-$id',
      albumEditionTitle: '$title (Album)',
      albumEditionType: AlbumEditionType.standard,
      trackNumber: 1,
      durationSeconds: 180,
      isSingle: false,
      featuredArtists: const [],
      dateAdded: DateTime.utc(2026, 9, 1),
      isAvailable: true,
      isSongBlocked: false,
    );
    tracks.add(track);
    albums.add(
      LibraryAlbum(
        albumId: 'album-$id',
        title: '$title (Album)',
        artistId: artist,
        artistName: name,
        trackCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
    );
    return track;
  }

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => tracks;

  @override
  Future<List<LibraryAlbum>> getAlbums() async => albums;

  @override
  Future<List<LibraryArtist>> getArtists() async => [
    for (final artist in {for (final track in tracks) track.artistId})
      LibraryArtist(
        artistId: artist,
        name: _artists[artist] ?? artist,
        albumCount: 1,
        songCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A Tuesday (local) after every start below.
final _playsOn = DateTime(2026, 11, 17, 9);

/// Today's rules on an install that has run every build since SN-50: the
/// refined rules, the device polish and the App Update 1.1 chronicle.
final _current = ChartMomentRules(
  activatedAtUtc: DateTime.utc(2026, 11, 1),
  devicePolishFromUtc: DateTime.utc(2026, 11, 1),
  chronicleFromUtc: DateTime.utc(2026, 11, 6),
);

/// The SN-50 refined rules only (no chronicle yet).
final _sn50 = ChartMomentRules(activatedAtUtc: DateTime.utc(2026, 11, 1));

/// The climber's plays: it enters the Top 20 at its 63rd play (#21 to
/// #20) and the Top 15 at its 73rd (#16 to #15). Six rivals then push it
/// back to #21; its 75th play brings it back into the Top 20 (#17) and its
/// 77th back into the Top 15 (#13).
///
/// Thirty earlier songs set the standings: the one at #r has 102 - 2r
/// plays, all a month earlier, so on a tie they rank first.
({_Plays plays, _Library library}) _climb() {
  final library = _Library();
  final plays = _Plays();
  var early = _playsOn.subtract(const Duration(days: 30));
  for (var r = 1; r <= 30; r++) {
    final track = library.add('floor-$r', 'Floor $r', 'floor-artist-$r');
    early = plays.add(track, early, times: 102 - 2 * r);
  }
  final climber = library.add('north-star', 'North Star', 'ayo');
  var at = plays.add(climber, _playsOn, times: 73);
  for (final (index, total) in [74, 74, 74, 76, 76, 76].indexed) {
    final rival = library.add('rival-$index', 'Rival $index', 'mira');
    at = plays.add(rival, at, times: total);
  }
  plays.add(climber, at.add(const Duration(minutes: 1)), times: 4);
  return (plays: plays, library: library);
}

AllTimeMomentService _service(
  _Plays plays,
  _Library library,
  SqliteChartMomentRepository moments,
) => AllTimeMomentService(
  qualifiedPlays: plays,
  library: library,
  moments: moments,
  activationUtc: DateTime.utc(2026, 10, 25),
);

/// A finalized weekly chart with the detector the finalization service
/// runs.
class _WeeklyChart {
  _WeeklyChart(this.type, this._start);

  final ChartType type;
  DateTime _start;
  final List<ChartSnapshot> history = [];

  List<ChartMomentEvent> week(Map<ChartEntitySnapshot, int> ranks) {
    final start = _start;
    final end = start.add(const Duration(days: 7));
    final previous = history.isNotEmpty && history.last.weekEndUtc == start
        ? history.last
        : null;
    final previousRanks = {
      for (final entry in previous?.entries ?? const <ChartEntry>[])
        entry.entity.entityId: entry.rank,
    };
    final peaks = <String, int>{};
    for (final snapshot in history) {
      for (final entry in snapshot.entries) {
        final id = entry.entity.entityId;
        if (entry.peakRank < (peaks[id] ?? 999)) peaks[id] = entry.peakRank;
      }
    }
    final snapshot = ChartSnapshot(
      id: 'chart_${type.name}_${start.millisecondsSinceEpoch}',
      chartType: type,
      weekStartUtc: start,
      weekEndUtc: end,
      finalizedAt: end,
      entries: [
        for (final MapEntry(key: entity, value: rank) in ranks.entries)
          ChartEntry(
            entity: entity,
            rank: rank,
            qualifiedStreamCount: 300 - rank,
            lastQualifiedAt: end,
            previousFinalRank: previousRanks[entity.entityId],
            peakRank: rank < (peaks[entity.entityId] ?? 999)
                ? rank
                : peaks[entity.entityId]!,
            peakAchievedAt: end,
            weeksOnChart: 1,
            movement: ChartMovement.same,
          ),
      ],
    );
    final events = const ChartMomentFinalizedDetector().detect(
      snapshot: snapshot,
      history: history,
      createdAt: end,
    );
    history.add(snapshot);
    _start = end;
    return events;
  }
}

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late SqliteChartMomentRepository moments;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.database;
    moments = SqliteChartMomentRepository(database);
  });

  tearDown(() => database.close());

  Future<List<ChartMomentEvent>> record(ChartMomentRules rules) async {
    final (:plays, :library) = _climb();
    return _service(plays, library, moments).record(
      referenceLocal: _playsOn.add(const Duration(days: 1)),
      rules: rules,
    );
  }

  Future<List<MomentStory>> stories(ChartMomentRules rules) =>
      moments.getRecent().then(
        (events) => MomentEditorialDesk(
          lookups: _Lookups(),
          rules: rules,
        ).compose(const ChartMomentFeedAggregator().aggregate(events)),
      );

  /// One entity's stored zone facts on the all-time chart, oldest first.
  Future<List<(ChartMomentEventType, int, int?, int?)>> zoneFacts(
    String entityId,
  ) async => [
    for (final event in (await moments.getRecent()).reversed)
      if (event.entity.entityId == entityId &&
          event.scope == ChartMomentScope.allTime &&
          (event.threshold == 20 || event.threshold == 15) &&
          (event.eventType == ChartMomentEventType.firstThresholdEntry ||
              event.eventType == ChartMomentEventType.thresholdReturn))
        (
          event.eventType,
          event.threshold!,
          event.previousRank,
          event.currentRank,
        ),
  ];

  group('the zones exist on every chart pathway', () {
    test('weekly (final and live) and all-time first entries and returns '
        'include the Top 20 and the Top 15', () {
      for (final zones in [
        ChartMomentFinalizedDetector.thresholds,
        ChartMomentLiveDetector.thresholds,
        AllTimeHistoryReplay.thresholdZones,
        AllTimeHistoryReplay.chronicleZones,
      ]) {
        expect(zones, containsAll([20, 15]));
      }
    });

    test('new-peak zones stay as published: adding 20 or 15 would change '
        'the zone (and so the key) of a new peak already told', () {
      expect(AllTimeHistoryReplay.peakZones, [50, 25, 10, 5, 3, 2]);
    });
  });

  group('all time, today\'s rules', () {
    for (final (chartType, entityId) in [
      (ChartType.songs, 'north-star'),
      (ChartType.albums, 'album-north-star'),
    ]) {
      final what = chartType == ChartType.songs ? 'song' : 'release';

      test('a $what entering the Top 20 and then the Top 15 records each '
          'first entry once, and each return as a return', () async {
        await record(_current);

        expect(await zoneFacts(entityId), [
          (ChartMomentEventType.firstThresholdEntry, 20, 21, 20),
          (ChartMomentEventType.firstThresholdEntry, 15, 16, 15),
          (ChartMomentEventType.thresholdReturn, 20, 21, 17),
          (ChartMomentEventType.thresholdReturn, 15, 17, 13),
        ]);
      });

      test('a $what\'s Top 20 and Top 15 entries and returns are told, and '
          'a return never reads as a first', () async {
        await record(_current);
        final told = [
          for (final story in (await stories(_current)).reversed)
            if (story.item.entity.entityId == entityId &&
                story.item.chartType == chartType &&
                story.item.scope == ChartMomentScope.allTime &&
                (story.status.contains('TOP 20') ||
                    story.status.contains('TOP 15')))
              story,
        ];

        expect(
          [for (final story in told) story.status],
          ['TOP 20 ENTRY', 'TOP 15 ENTRY', 'BACK IN TOP 20', 'BACK IN TOP 15'],
        );
        expect([for (final story in told) story.rank], [20, 15, 17, 13]);
        for (final story in told) {
          expect(
            story.family,
            chartType == ChartType.songs
                ? MomentFamily.songChartMove
                : MomentFamily.releaseChartMove,
          );
          final zone = story.status.contains('TOP 20') ? 20 : 15;
          expect(story.headline, contains('Top $zone'), reason: story.id);
          expect(story.headline, contains('#${story.rank}'), reason: story.id);
        }
        for (final story in told.take(2)) {
          expect(
            story.headline,
            anyOf(contains('first'), contains('unlocked')),
            reason: story.headline,
          );
        }
        for (final story in told.skip(2)) {
          expect(story.headline, isNot(contains('first')), reason: story.id);
          expect(story.headline, isNot(contains('unlocked')), reason: story.id);
        }
      });
    }

    test('recording the same plays again (a later run, a sync that brings '
        'nothing new) mints no new event and no new story', () async {
      await record(_current);
      final events = await moments.getRecent();
      final told = await stories(_current);

      await record(_current);
      await record(_current);

      final again = await moments.getRecent();
      expect(again.map((event) => event.id).toSet(), {
        for (final event in events) event.id,
      });
      expect(again, hasLength(events.length));
      final toldAgain = await stories(_current);
      expect(toldAgain.map((story) => story.id), told.map((story) => story.id));
      expect(
        toldAgain.map((story) => story.headline),
        told.map((story) => story.headline),
      );
      expect(await zoneFacts('north-star'), hasLength(4));
    });
  });

  group('all time, SN-50 rules without the chronicle', () {
    test('the first Top 20 and Top 15 entries are told as first zones; '
        'returns are not recorded before the chronicle start', () async {
      await record(_sn50);

      expect(await zoneFacts('north-star'), [
        (ChartMomentEventType.firstThresholdEntry, 20, 21, 20),
        (ChartMomentEventType.firstThresholdEntry, 15, 16, 15),
      ]);
      final told = [
        for (final story in (await stories(_sn50)).reversed)
          if (story.item.entity.entityId == 'north-star' &&
              story.family == MomentFamily.songFirstThreshold)
            story,
      ];
      expect([
        for (final story in told) story.facts.threshold,
      ], containsAllInOrder([20, 15]));
      for (final story in told) {
        expect(story.headline, contains('Top ${story.facts.threshold}'));
      }
    });

    test('without any start no zone entry is recorded (earlier stories '
        'keep what they were)', () async {
      await record(ChartMomentRules.legacy);
      expect(await zoneFacts('north-star'), isEmpty);
    });
  });

  group('weekly Albums & EPs chart', () {
    final release = const ChartEntitySnapshot(
      entityId: 'night-signals',
      title: 'Night Signals',
      artistId: 'ayo',
      artistName: 'Ayo Nova',
    );

    test('a release reaching the Top 20, then the Top 15, is told once for '
        'each; a later return to the Top 20 is never a first entry', () async {
      final chart = _WeeklyChart(ChartType.albums, DateTime.utc(2026, 11, 1));
      for (final rank in [22, 19, 14, 30, 18]) {
        await moments.publishFinalizedForWeek(
          chartType: ChartType.albums,
          weekStartUtc: chart._start,
          events: chart.week({release: rank}),
        );
      }

      final events = (await moments.getRecent()).reversed.toList();
      final zoned = [
        for (final event in events)
          if (event.threshold == 20 || event.threshold == 15)
            if (event.eventType == ChartMomentEventType.firstThresholdEntry ||
                event.eventType == ChartMomentEventType.thresholdReturn)
              (event.eventType, event.threshold, event.currentRank),
      ];
      expect(zoned, [
        (ChartMomentEventType.firstThresholdEntry, 20, 19),
        (ChartMomentEventType.firstThresholdEntry, 15, 14),
        (ChartMomentEventType.thresholdReturn, 20, 18),
      ]);

      final told = await stories(_current);
      final firsts = [
        for (final story in told)
          if (story.family == MomentFamily.releaseFirstThreshold ||
              story.family == MomentFamily.releaseThresholds)
            story,
      ];
      expect({
        for (final story in firsts) ...[
          ?story.facts.threshold,
          ...story.facts.thresholds,
        ],
      }, containsAll([20, 15]));
      final lastWeek = chart.history.last.weekStartUtc;
      for (final story in told) {
        if (story.item.weekStartUtc != lastWeek) continue;
        expect(story.family, isNot(MomentFamily.releaseFirstThreshold));
        expect(story.family, isNot(MomentFamily.releaseThresholds));
        expect(story.headline, isNot(contains('first time')));
      }
    });
  });
}

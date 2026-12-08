// The shared read contract (Phase 3, D8): Home reads the one story list the
// app composes for the Hot 100 Moments feed. Run against the real
// ChartsController and the real SQLite publication store:
//  T1 identical stories and publication records whichever screen reads
//     first, and when only Home ever reads;
//  T2 repeated Home reads and reloads never publish twice;
//  T3 a stored publication is shown word for word after library edits;
//  T4 Home has no Moments pipeline or chart writer of its own.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/charts/application/models/new_release_library_facts.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_finalization_service.dart';
import 'package:sonus_next/features/charts/application/services/new_release_publication_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_new_release_publication_repository.dart';
import 'package:sonus_next/features/charts/domain/entities/all_time_chart.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_view_size.dart';
import 'package:sonus_next/features/charts/domain/models/chart_week.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/moments/new_release_eligibility.dart';
import 'package:sonus_next/features/charts/domain/moments/new_release_publication.dart';
import 'package:sonus_next/features/charts/domain/repositories/chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/repositories/chart_repository.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/homecoming/application/sources/published_moments.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_album_edition.dart';
import 'package:sonus_next/features/library/application/models/library_release_edition.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/entities/release_date.dart';
import 'package:sonus_next/features/library/domain/entities/song_single_presentation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../charts/support/all_time_chart_fakes.dart';
import '../../charts/support/moment_page_fakes.dart';

final _start = DateTime.utc(2026, 11, 15);
final _week1 = _start;
final _week2 = _start.add(const Duration(days: 7));
final _now = DateTime.utc(2026, 11, 26, 12);
const _careerDebutId = 'allTime-debut-song-dead';

const _dead = ChartEntitySnapshot(
  entityId: 'song-dead',
  title: 'Dead',
  artistId: 'artist-1',
  artistName: 'Madison Beer',
);

final List<ChartMomentEvent> _events = [
  _event(
    _dead,
    scope: ChartMomentScope.allTime,
    weekStart: _week1,
    at: _week1.add(const Duration(days: 2, hours: 10)),
    rank: 45,
  ),
  _event(
    _dead,
    scope: ChartMomentScope.finalized,
    weekStart: _week1,
    at: _week2.add(const Duration(hours: 9)),
    rank: 12,
  ),
  for (var day = 1; day <= 3; day++)
    _event(
      ChartEntitySnapshot(
        entityId: 'song-other-$day',
        title: 'Other $day',
        artistId: 'artist-2',
        artistName: 'Someone Else',
      ),
      scope: ChartMomentScope.allTime,
      weekStart: _week1,
      at: _week1.add(Duration(days: 2 + day, hours: 12)),
      rank: 60 + day,
    ),
];

void main() {
  sqfliteFfiInit();
  late Directory folder;
  final databases = <AppDatabase>[];

  setUp(() => folder = Directory.systemTemp.createTempSync('homecoming_d8_'));
  tearDown(() async {
    for (final database in databases) {
      await database.close();
    }
    databases.clear();
    folder.deleteSync(recursive: true);
  });

  /// A fresh SQLite database with the real publication store, counted.
  _CountingStore storeIn(String name) {
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${folder.path}/$name.db',
    );
    databases.add(database);
    return _CountingStore(SqliteNewReleasePublicationRepository(database));
  }

  List<(String, String, String, String)> told(List<dynamic> stories) => [
    for (final s in stories) (s.id, s.kicker, s.headline, s.variantId),
  ];

  group('T1 reader order', () {
    test('Home first or the Hot 100 page first: identical stories and '
        'publication records', () async {
      final storeA = storeIn('order_a');
      final storeB = storeIn('order_b');
      final a = await _controller(storeA);
      final b = await _controller(storeB);
      final homeA = ChartsControllerMomentsReader(a);
      final homeB = ChartsControllerMomentsReader(b);
      addTearDown(homeA.dispose);
      addTearDown(homeB.dispose);

      // Order A: Home reads, then the Hot 100 page (its tab badge, its
      // feed).
      final homeFirst = homeA.read().stories;
      a.hasNewMoments;
      final pageAfter = a.momentStories;
      await a.newReleaseWritesSettled;

      // Order B: the Hot 100 page reads, then Home.
      b.hasNewMoments;
      final pageFirst = b.momentStories;
      final homeAfter = homeB.read().stories;
      await b.newReleaseWritesSettled;

      expect(identical(homeFirst, pageAfter), isTrue, reason: 'one list');
      expect(identical(pageFirst, homeAfter), isTrue, reason: 'one list');
      expect(told(homeFirst), told(pageFirst));
      expect(
        homeFirst.where((s) => s.newRelease != null),
        isNotEmpty,
        reason: 'the fixture tells a new-release debut',
      );

      final rowsA = await storeA.readAll();
      final rowsB = await storeB.readAll();
      expect(rowsA.keys, [_dead.entityId]);
      expect(rowsA, rowsB, reason: 'every stored column identical');
      expect(storeA.published, storeB.published);
    });

    test('Home the only reader: the same record the Hot 100 page alone '
        'writes', () async {
      final homeOnly = storeIn('home_only');
      final pageOnly = storeIn('page_only');
      final a = await _controller(homeOnly);
      final b = await _controller(pageOnly);
      final home = ChartsControllerMomentsReader(a);
      addTearDown(home.dispose);

      final fromHome = home.read().stories;
      final fromPage = b.momentStories;
      await a.newReleaseWritesSettled;
      await b.newReleaseWritesSettled;

      expect(told(fromHome), told(fromPage));
      expect(await homeOnly.readAll(), await pageOnly.readAll());
    });
  });

  test('T2 repeated Home reads and reloads publish each song once', () async {
    final store = storeIn('repeat');
    final controller = await _controller(store);
    final home = ChartsControllerMomentsReader(controller);
    addTearDown(home.dispose);

    for (var i = 0; i < 5; i++) {
      home.read();
    }
    await controller.newReleaseWritesSettled;
    for (var reload = 0; reload < 2; reload++) {
      await controller.load();
      await pumpEventQueue();
      home.read();
      home.read();
      await controller.newReleaseWritesSettled;
    }

    final rows = await store.readAll();
    expect(rows, hasLength(1), reason: 'one row per new-release song');
    // Attempted at most once per load; after the first, the stored record
    // is told and nothing new is sent.
    expect(store.published.where((id) => id == _dead.entityId), hasLength(1));

    // A restart (a new controller over the same rows) reads, never writes.
    final restarted = await _controller(store);
    final again = ChartsControllerMomentsReader(restarted);
    addTearDown(again.dispose);
    again.read();
    await restarted.newReleaseWritesSettled;
    expect(await store.readAll(), rows);
    expect(store.published, hasLength(1));
  });

  test(
    'T3 after library edits Home shows the stored headline verbatim',
    () async {
      final store = storeIn('edits');
      final first = await _controller(store, library: const _Library());
      final home = ChartsControllerMomentsReader(first);
      addTearDown(home.dispose);
      final original = home
          .read()
          .stories
          .firstWhere((s) => s.item.events.any((e) => e.id == _careerDebutId))
          .headline;
      expect(original, contains('debuts new single'));
      await first.newReleaseWritesSettled;
      final stored = await store.readAll();

      for (final edit in const [
        _Library(isSingle: false),
        _Library(albumTitle: 'Locket (Renamed)'),
        _Library(songTitle: 'Dead (Renamed)'),
        _Library(singleDate: '2026-12-01'),
      ]) {
        final later = await _controller(store, library: edit);
        final reader = ChartsControllerMomentsReader(later);
        final story = reader.read().stories.firstWhere(
          (s) => s.item.events.any((e) => e.id == _careerDebutId),
        );
        expect(story.headline, original, reason: '$edit');
        await later.newReleaseWritesSettled;
        reader.dispose();
      }
      expect(await store.readAll(), stored);
    },
  );

  test('the reader never drives the controller: no load, no paging', () async {
    final store = storeIn('passive');
    final controller = await _controller(store, pageSize: 1);
    final loadsBefore = controller.history.length;
    final hasMore = controller.hasMoreMoments;
    final home = ChartsControllerMomentsReader(controller);
    addTearDown(home.dispose);
    for (var i = 0; i < 3; i++) {
      home.read();
    }
    expect(controller.hasMoreMoments, hasMore, reason: 'no page was read');
    expect(controller.isLoading, isFalse, reason: 'no load was started');
    expect(controller.history.length, loadsBefore);
  });

  test('T4 Home has no Moments pipeline and no chart writer', () {
    const forbiddenImports = [
      'new_release_debut_desk.dart',
      'moment_story_planner.dart',
      'new_release_publication_store.dart',
      'sqlite_new_release_publication_repository.dart',
      'sqlite_chart_moment_repository.dart',
      'chart_finalization_service.dart',
      'chart_snapshot_builder_service.dart',
      'all_time_moment_service.dart',
      'live_chart_moment_service.dart',
      'chart_moment_feed_pager.dart',
    ];
    final forbiddenCode = [
      RegExp(r'MomentEditorialDesk\s*\('),
      RegExp(r'NewReleaseDebutDesk\s*\('),
      RegExp(r'ChartsController\s*\('),
      RegExp(
        r'\.(loadMoreMoments|loadAllMoments|replaceSnapshot|'
        r'publishFinalizedForWeek|finalizeCompletedWeeks|saveAll)\s*\(',
      ),
      RegExp(r'_charts\??\.(load|refresh|dispose)\s*\('),
    ];
    final files = Directory('lib/features/homecoming')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final name in forbiddenImports) {
        expect(source.contains(name), isFalse, reason: '${file.path}: $name');
      }
      for (final pattern in forbiddenCode) {
        expect(
          pattern.hasMatch(source),
          isFalse,
          reason: '${file.path}: ${pattern.pattern}',
        );
      }
    }
  });
}

/// Counts every song the controller asks the real store to publish.
class _CountingStore implements NewReleasePublicationStore {
  _CountingStore(this._inner);

  final SqliteNewReleasePublicationRepository _inner;
  final List<String> published = [];

  @override
  int get restoreGeneration => _inner.restoreGeneration;

  @override
  Future<Map<String, NewReleasePublication>> readAll() => _inner.readAll();

  @override
  Future<Map<String, NewReleasePublication>> publish(
    Iterable<NewReleasePublication> publications, {
    required int restoreGeneration,
  }) {
    published.addAll([for (final p in publications) p.songId]);
    return _inner.publish(publications, restoreGeneration: restoreGeneration);
  }
}

ChartMomentEvent _event(
  ChartEntitySnapshot song, {
  required ChartMomentScope scope,
  required DateTime weekStart,
  required DateTime at,
  required int rank,
}) {
  final key = '${scope.name}-debut-${song.entityId}';
  return ChartMomentEvent(
    id: key,
    deduplicationKey: key,
    sourceId: 'play-$key',
    chartType: ChartType.songs,
    scope: scope,
    eventType: ChartMomentEventType.debut,
    entity: song,
    weekStartUtc: weekStart,
    weekEndUtc: weekStart.add(const Duration(days: 7)),
    occurredAt: at,
    createdAt: at,
    currentRank: rank,
    currentPeakRank: rank,
    qualifiedStreamCount: 1,
  );
}

class _Library {
  const _Library({
    this.isSingle = true,
    this.songTitle = 'Dead',
    this.albumTitle = 'Locket',
    this.singleDate = '2026-11-07',
  });

  final bool isSingle;
  final String songTitle;
  final String albumTitle;
  final String? singleDate;

  @override
  String toString() =>
      '_Library(single: $isSingle, $songTitle, $albumTitle, $singleDate)';
}

/// The real ChartsController over [store], loaded, with the same feed,
/// rules, clock and proof as the Hot 100 new-release tests.
Future<ChartsController> _controller(
  NewReleasePublicationStore store, {
  _Library library = const _Library(),
  int pageSize = 200,
}) async {
  final track = LibraryTrack(
    songId: _dead.entityId,
    title: library.songTitle,
    artistId: 'artist-1',
    artistName: 'Madison Beer',
    albumId: 'album-1',
    albumTitle: library.albumTitle,
    albumEditionId: 'edition-1',
    albumEditionTitle: library.albumTitle,
    albumEditionType: AlbumEditionType.standard,
    trackNumber: 1,
    durationSeconds: 180,
    isSingle: library.isSingle,
    featuredArtists: const [],
    dateAdded: DateTime.utc(2026, 11, 8),
    isAvailable: true,
    filePath: 'C:/Music/dead.mp3',
  );
  final controller = ChartsController(
    allTimeCharts: _EmptyAllTimeCharts(),
    finalization: _NoFinalization(),
    charts: _NoHistory(),
    library: FakeChartLibrary(
      tracks: [track],
      albums: [
        LibraryAlbum(
          albumId: 'album-1',
          title: library.albumTitle,
          artistId: 'artist-1',
          artistName: 'Madison Beer',
          trackCount: 1,
          dateAdded: DateTime.utc(2026, 11, 8),
        ),
      ],
    ),
    moments: _Moments(_events),
    now: () => _now,
    momentPageSize: pageSize,
    momentRules: () async => ChartMomentRules(
      devicePolishFromUtc: DateTime.utc(2026, 10, 1),
      newReleaseDebutsFromUtc: _start,
    ),
    releaseEditions: () async => [
      LibraryReleaseEdition(
        edition: LibraryAlbumEdition(
          editionId: 'edition-1',
          albumId: 'album-1',
          title: library.albumTitle,
          type: AlbumEditionType.standard,
          isPrimary: true,
          dateAdded: DateTime.utc(2026, 11, 8),
          releaseDate: DateTime.utc(2026, 11, 7),
          releaseDatePrecision: ReleaseDatePrecision.day,
          updatedAt: DateTime.utc(2026, 11, 8),
        ),
        trackCount: 1,
      ),
    ],
    singlePresentations: () async => {
      _dead.entityId: SongSinglePresentation(
        songId: _dead.entityId,
        releaseDate: ReleaseDate.tryParse(library.singleDate),
        createdAt: DateTime.utc(2026, 11, 8),
        updatedAt: DateTime.utc(2026, 11, 8),
      ),
    },
    newReleaseClassifications: () async => const NewReleaseClassifications(),
    newReleaseDebutHistory: (fromUtc) async => [
      for (final event in _events)
        if (!event.occurredAt.isBefore(fromUtc) &&
            event.eventType == ChartMomentEventType.debut)
          event,
    ],
    newReleasePublications: store,
    newReleaseEvidence: (songIds) async => NewReleaseEvidence(
      historyOriginUtc: DateTime.utc(2026, 11, 1),
      firstPlayAt: {_dead.entityId: _start},
    ),
    newReleaseDebutsApproved: true,
  );
  addTearDown(controller.dispose);
  await controller.load();
  await pumpEventQueue();
  return controller;
}

class _Moments implements ChartMomentRepository {
  _Moments(this.events);

  final List<ChartMomentEvent> events;

  @override
  Future<List<ChartMomentEvent>> getPage({
    ChartMomentPageCursor? before,
    required int limit,
  }) async => momentPageOf(events, before: before, limit: limit);

  @override
  Future<List<ChartMomentEvent>> getRecent({int? limit}) async =>
      momentPageOf(events, limit: limit ?? events.length);

  @override
  Future<ChartMomentEvent?> getById(String id) async => null;

  @override
  Future<void> saveAll(Iterable<ChartMomentEvent> events) async =>
      throw StateError('no Moments are written here');

  @override
  Future<bool> publishFinalizedForWeek({
    required ChartType chartType,
    required DateTime weekStartUtc,
    required Iterable<ChartMomentEvent> events,
  }) async => throw StateError('no Moments are written here');
}

class _EmptyAllTimeCharts implements AllTimeChartService {
  // B7: the lifetime history's inputs; unused by these fakes.
  @override
  Future<LifetimeChartInputs> inputs(ChartType chartType) =>
      throw UnimplementedError();

  @override
  Future<AllTimeChart> load({
    required ChartType chartType,
    required DateTime referenceLocal,
    ChartViewSize viewSize = ChartViewSize.top100,
    bool includeStats = true,
  }) async => AllTimeChart(
    chartType: chartType,
    comparisonStartUtc: DateTime.utc(2026, 11, 22),
    entries: const [],
  );
}

class _NoFinalization implements ChartFinalizationService {
  @override
  Future<List<ChartSnapshot>> finalizeCompletedWeeks({
    required DateTime referenceLocal,
  }) async => const [];

  @override
  Future<List<ChartSnapshot>> finalizePreviousCompletedWeek({
    required DateTime referenceLocal,
  }) => throw UnimplementedError();

  @override
  Future<List<ChartSnapshot>> reconcileCompletedWeek(ChartWeek week) =>
      throw UnimplementedError();
}

class _NoHistory implements ChartRepository {
  @override
  Future<List<ChartSnapshot>> getHistory(
    ChartType chartType, {
    int? limit,
  }) async => const [];

  @override
  Future<ChartSnapshot?> getById(String id) async => null;

  @override
  Future<ChartSnapshot?> getForWeek({
    required ChartType chartType,
    required DateTime weekStartUtc,
  }) async => null;

  @override
  Future<void> replaceSnapshot(ChartSnapshot snapshot) async =>
      throw StateError('no charts are written here');
}

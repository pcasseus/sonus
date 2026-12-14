// Integrated render evidence for the merged Sonus 1.5 visual refinements
// (EXPR-1.5-REFINEMENT, 2026-12-09): the combined app, not isolated
// widgets. The real AppShellPage, PlaybackHost, dock and mini-player around
// the REAL root destinations (as refine_shell_render_test.dart), each at
// rest and scrolled, and the pushed pages inside that shell: the Artist
// Profile (Madison Beer), the Album Profile (locket Standard and deluxe,
// Housewife), Song Stats, Import Review ("Review metadata") and, where the
// build has it, the Title style editor opened from Artist Studio with a
// bundled face applied, then the resulting profile.
//
// The owner's appearance: Y2K Replay, Editorial typography, Bold text, in
// real faces (deviceFaithfulTheme). Real covers from
// --dart-define=SONUS_EVIDENCE_ART=<folder> (local only, never committed);
// generated artwork otherwise.
//
// Uses only APIs that exist at 53492e2 apart from
// refine_integrated_title_styles.dart, so the same file renders the
// "before" there with a stub of that file. Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden. It asserts
// only that nothing throws or overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/features/analytics/presentation/controllers/pulse_insights_controller.dart';
import 'package:sonus_next/features/analytics/presentation/pages/pulse_insights_page.dart';
import 'package:sonus_next/features/charts/application/services/sonus100_history_service.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/sonus100_week.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/charts/presentation/pages/charts_page.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/import/presentation/pages/import_review_page.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/models/artist_library_statistics.dart';
import 'package:sonus_next/features/library/presentation/pages/album_profile_page.dart';
import 'package:sonus_next/features/library/presentation/pages/artist_profile_page.dart';
import 'package:sonus_next/features/library/presentation/pages/library_page.dart';
import 'package:sonus_next/features/library/presentation/pages/tracks_page.dart';
import 'package:sonus_next/features/library/presentation/services/artist_library_statistics_service.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/playlists/application/models/playlist_summary.dart';
import 'package:sonus_next/features/playlists/application/services/playlist_service.dart';
import 'package:sonus_next/features/playlists/domain/entities/playlist.dart';
import 'package:sonus_next/features/playlists/presentation/pages/playlists_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/settings_page.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_models.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_service.dart';
import 'package:sonus_next/features/song_stats/presentation/song_stats_page.dart';

import '../features/analytics/presentation/support/pulse_rails_fixtures.dart';
import '../features/charts/presentation/pages/charts_page_test.dart' as charts;
import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/import/support/import_review_navigation_fixture.dart'
    show manySongsReviewService;
import '../features/library/presentation/pages/album_profile_page_test.dart'
    as album_base;
import '../features/library/presentation/pages/artist_profile_page_test.dart'
    as artist_base;
import '../features/library/presentation/pages/library_page_test.dart'
    as library_fixtures;
import '../support/device_faithful_theme.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';
import 'refine_integrated_title_styles.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _artDir = String.fromEnvironment('SONUS_EVIDENCE_ART');

// ---------------------------------------------------------------------------
// Artwork: the real covers when given, generated ones otherwise.

String? _real(String name) {
  if (_artDir.isEmpty) return null;
  final file = File('$_artDir/$name.png');
  return file.existsSync() ? file.path : null;
}

String _artOr(String name, BaselineArtwork fallback) =>
    _real(name) ?? BaselineArtworkFiles.ensure().path(fallback);

const List<String> _albumNames = [
  'album_locket',
  'album_so_close_to_what',
  'album_housewife',
  'album_u_me_my_ego',
  'album_cowboy_carter',
  'album_locket_deluxe',
  'album_life_support',
  'album_so_close_to_what_deluxe',
];

String? _albumCover(BaselineArtworkFiles art, int i) =>
    _real(_albumNames[i % _albumNames.length]) ?? art.coverFor(i);

// ---------------------------------------------------------------------------
// Root destination fixtures (as refine_shell_render_test.dart).

class _Statistics implements ArtistLibraryStatisticsService {
  _Statistics(this.snapshot);

  final ArtistLibraryStatisticsSnapshot snapshot;

  @override
  Future<ArtistLibraryStatisticsSnapshot> load() async => snapshot;
}

const List<String> _titles = [
  'Glass Horizon',
  'Afterglow',
  'Slow Motion',
  'City Rain',
  'Gold Line',
  'Outrun',
  'Satellite',
  'Midnight Drive',
  'Paper Suns',
  'Low Tide',
  'Static Bloom',
  'Velvet Hours',
  'Ember Season',
  'Quiet Machines',
  'Northern Lights',
  'Harbour Lights',
  'Copper Moon',
  'Signal Fire',
  'Small Hours',
  'Overpass',
  'Night Bus',
  'Silver Lining',
  'Long Way Home',
  'Neon Garden',
  'Polaroid',
  'Undertow',
  'Daybreak',
  'Wildfire',
  'Blue Hour',
  'Echo Chamber',
];

final DateTime _chartNow = DateTime(2026, 11, 16, 12);
final DateTime _chartWeek = DateTime.utc(2026, 11, 15);

String _songId(int i) => 'songs_${i + 1}';

ChartEntitySnapshot _entity(BaselineLibrary library, int i) =>
    ChartEntitySnapshot(
      entityId: _songId(i),
      title: _titles[i],
      artistId: library.artists[i % 12].artistId,
      artistName: library.artists[i % 12].name,
      albumTitle: library.albums[i % 8].title,
    );

int? _lastWeek(int i) => switch (i % 7) {
  0 => i + 2,
  1 => i,
  2 => null,
  3 => i + 1,
  4 => i + 5,
  5 => i - 1 < 1 ? 1 : i - 1,
  _ => i + 1,
};

ChartMovement _movement(int rank, int? last) => last == null
    ? ChartMovement.newEntry
    : last > rank
    ? ChartMovement.up
    : last < rank
    ? ChartMovement.down
    : ChartMovement.same;

ChartSnapshot _chartSnapshot(BaselineLibrary library) => ChartSnapshot(
  id: 'integrated_live',
  chartType: ChartType.songs,
  weekStartUtc: _chartWeek,
  weekEndUtc: _chartWeek.add(const Duration(days: 7)),
  finalizedAt: null,
  entries: [
    for (var i = 0; i < _titles.length; i++)
      ChartEntry(
        entity: _entity(library, i),
        rank: i + 1,
        qualifiedStreamCount: 412 - i * 11,
        lastQualifiedAt: _chartWeek.add(const Duration(hours: 20)),
        previousFinalRank: _lastWeek(i),
        peakRank: (_lastWeek(i) ?? i + 1) < i + 1 ? _lastWeek(i)! : i + 1,
        peakAchievedAt: DateTime.utc(2026, 10, 25),
        weeksOnChart: 6,
        movement: _movement(i + 1, _lastWeek(i)),
      ),
  ],
);

LibraryTrack _track(BaselineLibrary library, BaselineArtworkFiles art, int i) =>
    LibraryTrack(
      songId: _songId(i),
      title: _titles[i],
      artistId: library.artists[i % 12].artistId,
      artistName: library.artists[i % 12].name,
      albumId: library.albums[i % 8].albumId,
      albumTitle: library.albums[i % 8].title,
      albumEditionId: 'edition-${i % 8}',
      albumEditionTitle: 'Standard',
      albumEditionType: AlbumEditionType.standard,
      trackNumber: i + 1,
      durationSeconds: 180 + i,
      isSingle: i % 5 == 0,
      featuredArtists: const [],
      dateAdded: DateTime.utc(2026, 9, 1),
      isAvailable: true,
      filePath: 'C:/Music/${_songId(i)}.mp3',
      artworkPath: _albumCover(art, i),
    );

class _History implements Sonus100HistoryService {
  @override
  Future<List<Sonus100Week>> weeks(ChartType chartType) async => const [];

  _History(this.library);

  final BaselineLibrary library;

  DateTime _start(int w) => _chartWeek.subtract(Duration(days: 7 * (2 - w)));

  @override
  int get maxWeeksPerRun => 26;

  @override
  Future<int> recordDueWeeks() async => 0;

  @override
  Future<Sonus100Calendar> calendar(ChartType chartType) async =>
      Sonus100Calendar(
        weeks: [
          for (var w = 1; w >= 0; w--)
            Sonus100CalendarWeek(
              weekStartUtc: _start(w),
              weekEndUtc: _start(w + 1),
              source: Sonus100WeekSource.recorded,
            ),
        ],
        historyStartUtc: _start(0),
        firstListeningWeekStartUtc: _start(0),
      );

  @override
  Future<Sonus100Week?> latestWeek(ChartType chartType) =>
      week(chartType, _start(1));

  @override
  Future<Sonus100Week?> week(
    ChartType chartType,
    DateTime weekStartUtc, {
    bool corrected = false,
  }) async {
    if (chartType != ChartType.songs) return null;
    final start = weekStartUtc.toUtc();
    if (start != _start(0) && start != _start(1)) return null;
    return Sonus100Week(
      chartType: chartType,
      weekStartUtc: start,
      weekEndUtc: start.add(const Duration(days: 7)),
      source: Sonus100WeekSource.recorded,
      recordedAtUtc: start.add(const Duration(days: 7, hours: 6)),
      entries: [
        for (var i = 0; i < _titles.length; i++)
          Sonus100WeekEntry(
            rank: i + 1,
            entity: _entity(library, i),
            lifetimeStreams: 380 - i * 10,
            previousRank: _lastWeek(i),
            movement: _movement(i + 1, _lastWeek(i)),
            peakRank: i + 1,
            weeksOnChart: 5,
          ),
      ],
    );
  }
}

Future<ChartsController> _charts(
  BaselineLibrary library,
  List<LibraryTrack> tracks,
) async {
  final controller = ChartsController(
    allTimeCharts: charts.ChartsTestAllTime(
      songs: _chartSnapshot(library),
      albums: ChartSnapshot(
        id: 'integrated_albums',
        chartType: ChartType.albums,
        weekStartUtc: _chartWeek,
        weekEndUtc: _chartWeek.add(const Duration(days: 7)),
        finalizedAt: null,
        entries: const [],
      ),
    ),
    finalization: charts.ChartsTestFinalization(),
    charts: charts.ChartsTestChartRepository(),
    library: charts.ChartsTestLibrary(
      tracks: tracks,
      albums: library.albums,
      artists: library.artists,
    ),
    moments: charts.ChartsTestMoments(),
    lifetimeHistory: _History(library),
    now: () => _chartNow,
    momentRules: () async =>
        ChartMomentRules(activatedAtUtc: DateTime.utc(2026, 11, 1)),
  );
  await controller.load();
  return controller;
}

/// Twelve playlists, so the page scrolls.
class _Playlists implements PlaylistService {
  static const List<String> names = [
    'Car',
    'Chart Filler',
    'Late Night',
    'Gym',
    'Sunday Reset',
    'Pregame',
    'Rainy Days',
    'Throwbacks',
    'Focus',
    'Summer 26',
    'Slow Burn',
    'Road Trip',
  ];

  @override
  Future<List<PlaylistSummary>> getPlaylists() async => [
    for (final (i, name) in names.indexed)
      PlaylistSummary(
        playlist: Playlist(
          id: 'playlist-$i',
          name: name,
          createdAt: DateTime.utc(2026, 10, 1 + i),
          updatedAt: DateTime.utc(2026, 11, 1 + i),
        ),
        trackCount: 298 - i * 17,
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ---------------------------------------------------------------------------
// Pushed page fixtures (the scenes of refine_typography_scenes.dart).

/// Madison Beer with locket and Life Support.
LibraryQueryRepository _artistRepository() {
  const name = 'Madison Beer';
  final header = _artOr('artist_madison_header', BaselineArtwork.warmPortrait);
  final portrait = _artOr(
    'artist_madison_portrait',
    BaselineArtwork.coolPortrait,
  );
  final covers = [
    ('locket', _artOr('album_locket', BaselineArtwork.warmCover)),
    ('Life Support', _artOr('album_life_support', BaselineArtwork.coolCover)),
  ];
  const titles = ['Opening', 'Yes Tonight', 'Glass Hours', 'Healthy Habit'];
  final tracks = [
    for (var i = 0; i < 6; i++)
      LibraryTrack(
        songId: 's$i',
        title: titles[i % titles.length],
        artistId: 'artist-1',
        artistName: name,
        albumId: 'album-${i % 2 + 1}',
        albumTitle: covers[i % 2].$1,
        albumEditionId: 'edition-${i % 2 + 1}',
        albumEditionTitle: 'Standard',
        albumEditionType: AlbumEditionType.standard,
        trackNumber: i + 1,
        durationSeconds: 180 + i * 7,
        isSingle: false,
        featuredArtists: const [],
        dateAdded: DateTime(2026, 1, 1),
        filePath: '/music/s$i.mp3',
        isAvailable: true,
        artworkPath: covers[i % 2].$2,
      ),
  ];
  return artist_base.FakeLibraryQueryRepository(
    artist: artist_base.createArtist(
      name: name,
      headerArtworkPath: header,
      topArtistsArtworkPath: portrait,
      albumCount: 2,
      songCount: tracks.length,
    ),
    albums: [
      for (var i = 0; i < 2; i++)
        artist_base.createAlbum(
          albumId: 'album-${i + 1}',
          title: covers[i].$1,
          artistName: name,
          artworkPath: covers[i].$2,
        ),
    ],
    tracks: tracks,
  );
}

/// A release with its Standard edition and, when given, a deluxe one.
LibraryQueryRepository _releaseRepository({
  required String title,
  required String artist,
  required String standardArt,
  String? deluxeArt,
}) {
  final standard = _artOr(standardArt, BaselineArtwork.warmCover);
  final deluxe = deluxeArt == null
      ? null
      : _artOr(deluxeArt, BaselineArtwork.coolCover);
  const titles = [
    'Opening',
    'Yes Tonight',
    'Glass Hours',
    'For the Night Bus',
    'Bad Enough Weather',
    'Healthy Habit',
  ];
  return album_base.FakeEditionAwareLibraryQueryRepository(
    album: album_base.createAlbum(
      title: title,
      artistName: artist,
      primaryEditionId: 'edition-standard',
      primaryEditionTitle: 'Standard',
      releaseDate: DateTime(2026, 1, 16),
      genre: 'Pop',
      trackCount: titles.length,
    ),
    editions: [
      album_base.createLibraryEdition(
        editionId: 'edition-standard',
        title: 'Standard',
        type: AlbumEditionType.standard,
        isPrimary: true,
        releaseDate: DateTime(2026, 1, 16),
        genre: 'Pop',
        artworkPath: standard,
      ),
      if (deluxe != null)
        album_base.createLibraryEdition(
          editionId: 'edition-deluxe',
          title: '$title (deluxe)',
          type: AlbumEditionType.deluxe,
          releaseDate: DateTime(2026, 5, 8),
          genre: 'Pop',
          artworkPath: deluxe,
        ),
    ],
    editionTracks: {
      for (final edition in [
        'edition-standard',
        if (deluxe != null) 'edition-deluxe',
      ])
        edition: [
          for (var i = 0; i < titles.length; i++)
            album_base.createTrack(
              songId: '$edition-$i',
              title: titles[i],
              artistName: artist,
              albumEditionId: edition,
              trackNumber: i + 1,
              durationSeconds: 150 + i * 23,
            ),
        ],
    },
  );
}

LibraryTrack _songTrack() => LibraryTrack(
  songId: 'song-sports-car',
  title: 'Sports car',
  artistId: 'artist-1',
  artistName: 'Tate McRae',
  albumId: 'album-1',
  albumTitle: 'So Close To What',
  albumEditionId: 'edition-1',
  albumEditionTitle: 'Standard',
  albumEditionType: AlbumEditionType.standard,
  trackNumber: 3,
  durationSeconds: 166,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime(2026, 2, 1),
  filePath: '/music/sports_car.mp3',
  isAvailable: true,
  artworkPath: _artOr('album_so_close_to_what', BaselineArtwork.warmPortrait),
);

class _SongLoader implements SongStatsLoader {
  _SongLoader(this.stats);
  final SongStats stats;

  @override
  Future<SongStats> load(String songId) async => stats;
}

SongStatsPage _songStatsPage() {
  final track = _songTrack();
  return SongStatsPage(
    songId: track.songId,
    loader: _SongLoader(
      SongStats(
        identity: SongStatsIdentity(
          songId: track.songId,
          title: track.displayTitle,
          artistLine: track.creditLine,
          albumTitle: track.albumDisplayTitle,
          artworkPath: track.artworkPath,
          status: SongStatsStatus.of(track),
          track: track,
        ),
        chart: SongChartHistory.none,
        listening: SongListeningStats(
          streams: 214,
          listened: const Duration(hours: 9, minutes: 51),
          allPlays: 260,
          firstPlayedAt: DateTime.utc(2026, 2, 3, 14),
          lastPlayedAt: DateTime.utc(2026, 12, 8, 9),
          historyStartedAt: DateTime.utc(2026, 1, 26, 13),
          weeks: const [],
        ),
      ),
    ),
    now: () => DateTime.utc(2026, 12, 9, 12),
  );
}

// ---------------------------------------------------------------------------
// The app.

/// (name, size, ratio, text scale, High contrast).
const List<(String, Size, double, double, bool)> _conditions = [
  ('s26_t10', s26UltraSize, s26UltraRatio, 1.0, false),
  ('s26_t13', s26UltraSize, s26UltraRatio, 1.3, false),
  ('s26_t20', s26UltraSize, s26UltraRatio, 2.0, false),
  ('s26_hc', s26UltraSize, s26UltraRatio, 1.0, true),
  ('w360_t10', Size(360, 780), 3.0, 1.0, false),
  ('w360_t20', Size(360, 780), 3.0, 2.0, false),
  ('w320_t10', Size(320, 700), 3.0, 1.0, false),
];

/// The whole app as the device runs it, with [repository] as the library
/// (the roster fixture by default). Returns the root navigator.
Future<NavigatorState> _pump(
  WidgetTester tester, {
  required Size size,
  required double ratio,
  required double textScale,
  required bool highContrast,
  LibraryQueryRepository? repository,
  List<String?> warm = const [],
}) async {
  final art = BaselineArtworkFiles.ensure();
  final library = BaselineLibrary(art);
  final tracks = [
    for (var i = 0; i < _titles.length; i++) _track(library, art, i),
  ];
  setDevice(tester, size: size, ratio: ratio);

  final homeArtist =
      _real('artist_madison_portrait') ??
      art.path(BaselineArtwork.warmPortrait);
  final homeSong = _real('album_locket') ?? art.path(BaselineArtwork.coolCover);
  final homeAlbum =
      _real('album_so_close_to_what') ?? art.path(BaselineArtwork.neutralCover);
  final nowPlayingArt =
      _real('album_locket') ?? art.path(BaselineArtwork.warmCover);

  await tester.runAsync(() async {
    for (final path in {
      ...art.allPaths,
      homeArtist,
      homeSong,
      homeAlbum,
      for (final t in tracks) ?t.artworkPath,
      ...warm.whereType<String>(),
    }) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });

  final playing = PlaybackTrack(
    songId: 'song-0',
    title: 'angel wings',
    artistId: library.artists[0].artistId,
    artistName: library.artists[0].name,
    albumId: library.albums[0].albumId,
    albumTitle: library.albums[0].title,
    filePath: 'C:/Music/song-0.mp3',
    duration: const Duration(minutes: 3, seconds: 30),
    artworkPath: nowPlayingArt,
  );
  final engine = FixtureEngine(playing);
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  addTearDown(engine.dispose);

  final sources = HomePageSources()
    ..issue = issueOf([
      artistCover(artworkPath: homeArtist),
      songCover(artworkPath: homeSong),
      albumCover(artworkPath: homeAlbum),
    ]);
  final home = sources.controller();
  addTearDown(home.dispose);
  await tester.runAsync(home.load);

  final chartsController = (await tester.runAsync(
    () => _charts(library, tracks),
  ))!;
  addTearDown(chartsController.dispose);

  final insights = PulseInsightsController(
    loader: RailsPulseLoader(),
    directory: RailsDirectory(cover: art.coverFor, portrait: art.portraitFor),
    nowLocal: () => railsNow,
  );
  addTearDown(insights.dispose);
  await tester.runAsync(insights.initialize);

  final spec = SonusAppearanceSpec(
    themeId: SonusThemeId.y2kReplay,
    typography: SonusTypographyPreset.editorial,
    boldText: true,
    highContrast: highContrast,
  );

  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    withTitleStyles(
      MultiProvider(
        providers: [
          Provider<PlaybackCoordinator>.value(value: coordinator),
          Provider<PlaybackCoordinator?>.value(value: coordinator),
          ChangeNotifierProvider<PlaybackStateController>.value(
            value: playback,
          ),
          ChangeNotifierProvider<LyricsController?>.value(value: null),
          Provider<SongStatsLoader?>.value(value: null),
          Provider<LibraryQueryRepository?>.value(
            value:
                repository ??
                library_fixtures.FakeLibraryQueryRepository(
                  artists: library.artists,
                  albums: library.albums,
                  tracks: tracks,
                ),
          ),
          Provider<ArtistLibraryStatisticsService?>.value(
            value: _Statistics(library.statistics),
          ),
          Provider<PlaylistService?>.value(value: _Playlists()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: deviceFaithfulTheme(spec),
          themeAnimationDuration: Duration.zero,
          navigatorKey: navigatorKey,
          navigatorObservers: [routes],
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              boldText: true,
            ),
            child: PlaybackHost(
              navigatorKey: navigatorKey,
              routes: routes,
              child: navigator!,
            ),
          ),
          home: AppShellPage(
            homeFullBleed: true,
            pageBuilder: (destination) => switch (destination) {
              AppDestination.home =>
                ChangeNotifierProvider<HomecomingController?>.value(
                  value: home,
                  child: HomecomingPage(
                    now: () => DateTime.utc(2026, 12, 4, 21),
                    toLocal: (instant) => instant.toUtc(),
                  ),
                ),
              AppDestination.hot100 =>
                ChangeNotifierProvider<ChartsController?>.value(
                  value: chartsController,
                  child: const ChartsPage(),
                ),
              AppDestination.library => const LibraryPage(),
              AppDestination.insights =>
                ChangeNotifierProvider<PulseInsightsController?>.value(
                  value: insights,
                  child: PulseInsightsPage(nowLocal: () => railsNow),
                ),
              AppDestination.tracks => const TracksPage(),
              AppDestination.playlists => const PlaylistsPage(),
              AppDestination.settings => const SettingsPage(),
            },
          ),
        ),
      ),
    ),
  );
  await settleArtwork(tester);
  return navigatorKey.currentState!;
}

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await settleArtwork(tester);
}

Future<void> _go(WidgetTester tester, AppDestination destination) async {
  final entry = byKey('dock-destination-${destination.name}');
  if (byKey('dock-seven-scroll').evaluate().isNotEmpty) {
    await Scrollable.ensureVisible(tester.element(entry), alignment: 0.5);
    await _settle(tester);
  }
  await tester.tap(entry);
  await _settle(tester);
}

Type _pageType(AppDestination destination) => switch (destination) {
  AppDestination.home => HomecomingPage,
  AppDestination.hot100 => ChartsPage,
  AppDestination.library => LibraryPage,
  AppDestination.insights => PulseInsightsPage,
  AppDestination.tracks => TracksPage,
  AppDestination.playlists => PlaylistsPage,
  AppDestination.settings => SettingsPage,
};

/// A slow drag of [distance] up the first vertical scroll view under
/// [within], from its centre.
Future<bool> _drag(WidgetTester tester, Finder within, double distance) async {
  final vertical = find.descendant(
    of: within,
    matching: find.byWidgetPredicate(
      (w) =>
          w is Scrollable &&
          axisDirectionToAxis(w.axisDirection) == Axis.vertical,
    ),
  );
  if (vertical.evaluate().isEmpty) return false;
  await tester.timedDrag(
    vertical.first,
    Offset(0, -distance),
    const Duration(milliseconds: 1400),
  );
  await _settle(tester);
  return true;
}

/// How far each destination is scrolled for its "scrolled" shot.
const Map<AppDestination, double> _scrolls = {
  AppDestination.home: 520,
  AppDestination.hot100: 330,
  AppDestination.insights: 300,
  AppDestination.tracks: 330,
  AppDestination.playlists: 150,
};

const List<AppDestination> _order = [
  AppDestination.home,
  AppDestination.hot100,
  AppDestination.library,
  AppDestination.insights,
  AppDestination.tracks,
  AppDestination.playlists,
  // App Update 1.7 (N1, D1): Settings left the dock for the header.
];

/// Pushes [page] as the app does (a MaterialPageRoute on the root
/// navigator) and lets it load.
Future<void> _push(
  WidgetTester tester,
  NavigatorState navigator,
  Widget page,
) async {
  // Not awaited: the route completes only when popped.
  navigator.push<void>(MaterialPageRoute<void>(builder: (_) => page));
  await _settle(tester);
  await _settle(tester);
}

void main() {
  setUpAll(loadRealRoboto);

  for (final (scene, size, ratio, scale, highContrast) in _conditions) {
    Future<NavigatorState> pump(
      WidgetTester tester, {
      LibraryQueryRepository? repository,
      List<String?> warm = const [],
    }) => _pump(
      tester,
      size: size,
      ratio: ratio,
      textScale: scale,
      highContrast: highContrast,
      repository: repository,
      warm: warm,
    );

    testWidgets('integrated $scene destinations', (tester) async {
      await pump(tester);
      for (final (i, destination) in _order.indexed) {
        if (destination != AppDestination.home) {
          await _go(tester, destination);
        }
        final base = '${scene}__dest_${i + 1}_${destination.name}';
        await _shot(tester, '${base}_rest');
        final distance = _scrolls[destination];
        final page = find.byType(_pageType(destination));
        if (distance != null && await _drag(tester, page, distance)) {
          await _shot(tester, '${base}_scrolled');
          await _drag(tester, page, -distance - 400);
        }
      }
    });

    testWidgets('integrated $scene artist Madison Beer', (tester) async {
      final navigator = await pump(
        tester,
        repository: _artistRepository(),
        warm: [
          _artOr('artist_madison_header', BaselineArtwork.warmPortrait),
          _artOr('artist_madison_portrait', BaselineArtwork.coolPortrait),
          _artOr('album_locket', BaselineArtwork.warmCover),
          _artOr('album_life_support', BaselineArtwork.coolCover),
        ],
      );
      await _push(
        tester,
        navigator,
        const ArtistProfilePage(
          artistId: 'artist-1',
          initialArtistName: 'Madison Beer',
        ),
      );
      await _shot(tester, '${scene}__page_artist_madison_beer_top');
      if (await _drag(tester, find.byType(ArtistProfilePage), 420)) {
        await _shot(tester, '${scene}__page_artist_madison_beer_scrolled');
      }
    });

    for (final (name, title, artist, standard, deluxe, openDeluxe) in const [
      (
        'album_locket_standard',
        'locket',
        'Madison Beer',
        'album_locket',
        'album_locket_deluxe',
        false,
      ),
      (
        'album_locket_deluxe',
        'locket',
        'Madison Beer',
        'album_locket',
        'album_locket_deluxe',
        true,
      ),
      (
        'album_housewife',
        'Housewife',
        'Tate McRae',
        'album_housewife',
        null,
        false,
      ),
    ]) {
      testWidgets('integrated $scene $name', (tester) async {
        final navigator = await pump(
          tester,
          repository: _releaseRepository(
            title: title,
            artist: artist,
            standardArt: standard,
            deluxeArt: deluxe,
          ),
          warm: [
            _artOr(standard, BaselineArtwork.warmCover),
            if (deluxe != null) _artOr(deluxe, BaselineArtwork.coolCover),
          ],
        );
        await _push(
          tester,
          navigator,
          AlbumProfilePage(
            albumId: 'album-1',
            initialAlbumTitle: title,
            initialEditionId: openDeluxe ? 'edition-deluxe' : null,
          ),
        );
        await _shot(tester, '${scene}__page_${name}_top');
        if (await _drag(tester, find.byType(AlbumProfilePage), 420)) {
          await _shot(tester, '${scene}__page_${name}_scrolled');
        }
      });
    }

    testWidgets('integrated $scene song stats', (tester) async {
      final navigator = await pump(tester, warm: [_songTrack().artworkPath]);
      await _push(tester, navigator, _songStatsPage());
      await _shot(tester, '${scene}__page_song_stats_top');
      if (await _drag(tester, find.byType(SongStatsPage), 420)) {
        await _shot(tester, '${scene}__page_song_stats_scrolled');
      }
    });

    testWidgets('integrated $scene import review', (tester) async {
      final navigator = await pump(tester);
      await _push(
        tester,
        navigator,
        ImportReviewPage(service: manySongsReviewService(), userId: null),
      );
      await _shot(tester, '${scene}__page_import_review_top');
      final reasons = find.text('Why this needs review');
      final page = find
          .descendant(
            of: find.byKey(const ValueKey<String>('import-review-page')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(reasons, 120, scrollable: page);
      await _settle(tester);
      await _shot(tester, '${scene}__page_import_review_reasons');
    });

    testWidgets('integrated $scene artist studio title style', (tester) async {
      final navigator = await pump(
        tester,
        repository: _artistRepository(),
        warm: [
          _artOr('artist_madison_header', BaselineArtwork.warmPortrait),
          _artOr('artist_madison_portrait', BaselineArtwork.coolPortrait),
          _artOr('album_locket', BaselineArtwork.warmCover),
          _artOr('album_life_support', BaselineArtwork.coolCover),
        ],
      );
      await _push(
        tester,
        navigator,
        const ArtistProfilePage(
          artistId: 'artist-1',
          initialArtistName: 'Madison Beer',
        ),
      );
      await tester.tap(byKey('artist-profile-open-studio'));
      await _settle(tester);
      await _shot(tester, '${scene}__page_title_style_1_artist_studio');
      if (!titleStylesAvailable) return;

      final action = byKey('artist-studio-title-style');
      await tester.scrollUntilVisible(
        action,
        120,
        scrollable: find
            .descendant(
              of: byKey('artist-studio-page'),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Scrollable &&
                    axisDirectionToAxis(w.axisDirection) == Axis.vertical,
              ),
            )
            .first,
      );
      await _settle(tester);
      await tester.tap(action);
      await _settle(tester);
      await _shot(tester, '${scene}__page_title_style_2_editor_default');

      // A bundled face: Playfair Display, from the gallery.
      final face = byKey('title-style-face-Playfair Display');
      await tester.scrollUntilVisible(
        face,
        150,
        scrollable: find
            .descendant(
              of: byKey('title-style-list'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _settle(tester);
      await tester.tap(face);
      await _settle(tester);
      final list = tester.state<ScrollableState>(
        find
            .descendant(
              of: byKey('title-style-list'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      list.position.jumpTo(0);
      await _settle(tester);
      await _shot(tester, '${scene}__page_title_style_3_editor_playfair');

      await tester.tap(byKey('title-style-save'));
      await _settle(tester);
      // Back from Artist Studio to the profile, now in Playfair Display.
      navigator.pop();
      await _settle(tester);
      await _shot(tester, '${scene}__page_title_style_4_profile_playfair');
    });
  }
}

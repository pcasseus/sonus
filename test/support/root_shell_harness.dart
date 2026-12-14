// The whole app as the device runs it around the seven REAL root
// destinations (EXPR-1.5-REFINEMENT): the real AppShellPage, PlaybackHost,
// dock and mini-player over Homecoming (HomePageSources), Sonus 100
// (ChartsPage over a fixture lifetime chart), the Library roster, Insights
// (PulseInsightsPage over the rails fixture month), Tracks, Playlists and
// Settings. No stand-ins. As refine_integrated_render_test.dart, shared by
// the shell's root-background geometry test and its render evidence.
//
// The roster leads with Madison Beer and then Cardi B (a light portrait),
// in real covers from --dart-define=SONUS_EVIDENCE_ART=<folder> (local
// only, never committed); generated artwork otherwise, so tests without
// the folder are deterministic.
import 'dart:io';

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
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/models/artist_library_statistics.dart';
import 'package:sonus_next/features/library/presentation/models/artist_profile_sections.dart';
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
import 'package:sonus_next/features/song_stats/application/song_stats_service.dart';

import '../features/analytics/presentation/support/pulse_rails_fixtures.dart';
import '../features/charts/presentation/pages/charts_page_test.dart' as charts;
import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/library/presentation/pages/library_page_test.dart'
    as library_fixtures;
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';
import 'device_layout.dart';

const String _artDir = String.fromEnvironment('SONUS_EVIDENCE_ART');

/// The real cover [name] when the art folder is given, else null.
String? rootShellRealArt(String name) {
  if (_artDir.isEmpty) return null;
  final file = File('$_artDir/$name.png');
  return file.existsSync() ? file.path : null;
}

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
    rootShellRealArt(_albumNames[i % _albumNames.length]) ?? art.coverFor(i);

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

/// The roster's artists: the baselines' library with Madison Beer first
/// and Cardi B (a light portrait) second, then Tate McRae and CHXRRY, in
/// their real portraits when the art folder is given.
List<LibraryArtist> rootShellRosterArtists(BaselineLibrary library) {
  const named = [
    ('Madison Beer', 'artist_madison_portrait'),
    ('Cardi B', 'artist_cardib_portrait'),
    ('Tate McRae', 'artist_tate_portrait'),
    ('CHXRRY', 'artist_chxrry_portrait'),
  ];
  return [
    for (final (i, artist) in library.artists.indexed)
      if (i < named.length)
        LibraryArtist(
          artistId: artist.artistId,
          name: named[i].$1,
          albumCount: artist.albumCount,
          songCount: artist.songCount,
          dateAdded: artist.dateAdded,
          topArtistsArtworkPath:
              rootShellRealArt(named[i].$2) ?? artist.topArtistsArtworkPath,
          headerArtworkPath:
              rootShellRealArt(named[i].$2) ?? artist.headerArtworkPath,
        )
      else
        artist,
  ];
}

ArtistLibraryStatisticsSnapshot _rosterStatistics(
  BaselineLibrary library,
  List<LibraryArtist> artists,
) => ArtistLibraryStatisticsSnapshot([
  for (final (i, artist) in artists.indexed)
    ArtistLibraryStatistics(
      artist: artist,
      rank: i < 50 ? i + 1 : null,
      qualifiedStreams: i < 50 ? 900 - i * 17 : 0,
      listened: Duration(minutes: i < 50 ? 1200 - i * 23 : 0),
      topTrack: i < 50
          ? ArtistTopTrack(track: library.track(i % 8), streamCount: 120 - i)
          : null,
    ),
]);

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
  id: 'root_shell_live',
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
        id: 'root_shell_albums',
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

/// The root destinations, in dock order. App Update 1.7 (N1, D1):
/// Settings left the dock; it opens as a pushed page from the header.
const List<AppDestination> rootShellOrder = [
  AppDestination.home,
  AppDestination.hot100,
  AppDestination.library,
  AppDestination.insights,
  AppDestination.tracks,
  AppDestination.playlists,
];

/// How far each destination is scrolled for its "scrolled" state.
const Map<AppDestination, double> rootShellScrolls = {
  AppDestination.home: 520,
  AppDestination.hot100: 330,
  AppDestination.library: 330,
  AppDestination.insights: 300,
  AppDestination.tracks: 330,
  AppDestination.playlists: 150,
};

Type rootShellPageType(AppDestination destination) => switch (destination) {
  AppDestination.home => HomecomingPage,
  AppDestination.hot100 => ChartsPage,
  AppDestination.library => LibraryPage,
  AppDestination.insights => PulseInsightsPage,
  AppDestination.tracks => TracksPage,
  AppDestination.playlists => PlaylistsPage,
  AppDestination.settings => SettingsPage,
};

/// The whole app as the device runs it: Y2K Replay, Editorial, Bold text,
/// a song playing, [theme] built from that appearance (the device-faithful
/// theme for evidence; the plain factory theme for tests).
Future<NavigatorState> pumpRootShell(
  WidgetTester tester, {
  required ThemeData Function(SonusAppearanceSpec spec) theme,
  Size size = s26UltraSize,
  double ratio = s26UltraRatio,
  double textScale = 1,
  bool highContrast = false,
}) async {
  final art = BaselineArtworkFiles.ensure();
  final library = BaselineLibrary(art);
  final artists = rootShellRosterArtists(library);
  final tracks = [
    for (var i = 0; i < _titles.length; i++) _track(library, art, i),
  ];
  setDevice(tester, size: size, ratio: ratio);

  final homeArtist =
      rootShellRealArt('artist_madison_portrait') ??
      art.path(BaselineArtwork.warmPortrait);
  final homeSong =
      rootShellRealArt('album_locket') ?? art.path(BaselineArtwork.coolCover);
  final homeAlbum =
      rootShellRealArt('album_so_close_to_what') ??
      art.path(BaselineArtwork.neutralCover);
  final nowPlayingArt =
      rootShellRealArt('album_locket') ?? art.path(BaselineArtwork.warmCover);

  await tester.runAsync(() async {
    for (final path in {
      ...art.allPaths,
      homeArtist,
      homeSong,
      homeAlbum,
      for (final t in tracks) ?t.artworkPath,
      for (final a in artists) ?a.topArtistsArtworkPath,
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
    artistId: artists[0].artistId,
    artistName: artists[0].name,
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
    MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        Provider<PlaybackCoordinator?>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
        ChangeNotifierProvider<LyricsController?>.value(value: null),
        Provider<SongStatsLoader?>.value(value: null),
        Provider<LibraryQueryRepository?>.value(
          value: library_fixtures.FakeLibraryQueryRepository(
            artists: artists,
            albums: library.albums,
            tracks: tracks,
          ),
        ),
        Provider<ArtistLibraryStatisticsService?>.value(
          value: _Statistics(_rosterStatistics(library, artists)),
        ),
        Provider<PlaylistService?>.value(value: _Playlists()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme(spec),
        themeAnimationDuration: Duration.zero,
        navigatorKey: navigatorKey,
        navigatorObservers: [routes],
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale), boldText: true),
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
  );
  await settleArtwork(tester);
  return navigatorKey.currentState!;
}

/// Lets animations and artwork settle.
Future<void> settleRootShell(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await settleArtwork(tester);
}

/// Taps [destination] in the dock and lets it settle.
Future<void> goToRootDestination(
  WidgetTester tester,
  AppDestination destination,
) async {
  final entry = byKey('dock-destination-${destination.name}');
  if (byKey('dock-seven-scroll').evaluate().isNotEmpty) {
    await Scrollable.ensureVisible(tester.element(entry), alignment: 0.5);
    await settleRootShell(tester);
  }
  await tester.tap(entry);
  await settleRootShell(tester);
}

/// A slow drag of [distance] up the first vertical scroll view under
/// [within]; false when there is none.
Future<bool> dragRootPage(
  WidgetTester tester,
  Finder within,
  double distance,
) async {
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
  await settleRootShell(tester);
  return true;
}

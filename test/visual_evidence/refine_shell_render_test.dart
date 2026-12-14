// Render evidence for the finalised shell refinements (EXPR-1.5-REFINEMENT,
// owner-approved direction, 2026-12-09; area "shell"): the default dock
// (ShellChrome.sevenCompactLabels: seven labelled destinations while they
// fit, otherwise the refined selected-label row) and Home's floating discs
// over every root destination, with scrolled content dissolving beneath
// them, at rest and scrolled.
//
// The real AppShellPage, PlaybackHost, dock and mini-player around the
// REAL destination pages, as in shell_closure_render_test.dart: Homecoming
// (HomePageSources), Sonus 100 (ChartsPage over a fixture lifetime chart),
// the Library roster (the baselines' fixture library), Insights
// (PulseInsightsPage over the rails fixture month), Tracks (TracksPage over
// a fixture track list), Playlists (PlaylistsPage over a fixture playlist
// service) and Settings (SettingsPage, with no account). No stand-ins.
//
// Covers: real images from --dart-define=SONUS_EVIDENCE_ART=<folder> (local
// only, never committed); generated artwork otherwise. The mini-player
// plays a light cover (album_locket) or a near-black one
// (album_life_support). The theme is the device's (Y2K Replay, Editorial),
// in its real faces (deviceFaithfulTheme).
//
// Writes PNGs and refine_shell_dock_metrics.jsonl only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden. It asserts only
// that nothing throws or overflows, that every dock target is at least
// 48 dp and that no dock label runs outside the dock.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/models/artist_library_statistics.dart';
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
import '../support/device_faithful_theme.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _artDir = String.fromEnvironment('SONUS_EVIDENCE_ART');

// ---------------------------------------------------------------------------
// Artwork: the real covers when given, generated ones otherwise.

String? _real(String name) {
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
    _real(_albumNames[i % _albumNames.length]) ?? art.coverFor(i);

// ---------------------------------------------------------------------------
// Fixtures (as in shell_closure_render_test.dart).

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
  id: 'header_live',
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
        id: 'header_albums',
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
// The app.

Future<void> _pump(
  WidgetTester tester, {
  required String cover,
  Size size = s26UltraSize,
  double ratio = s26UltraRatio,
  double textScale = 1,
  bool highContrast = false,
  bool lowEffects = false,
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
  final nowPlayingArt = cover == 'light'
      ? _real('album_locket') ?? art.path(BaselineArtwork.warmCover)
      : _real('album_life_support') ?? art.path(BaselineArtwork.coolCover);

  await tester.runAsync(() async {
    for (final path in {
      ...art.allPaths,
      homeArtist,
      homeSong,
      homeAlbum,
      for (final t in tracks) ?t.artworkPath,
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
    highContrast: highContrast,
    lowEffects: lowEffects,
  );

  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();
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
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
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
}

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  _checkDock(tester, name);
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
  _measure(tester, name);
}

/// Every dock target is at least 48 x 48 dp and no label runs outside the
/// dock (while the navigation row is shown).
void _checkDock(WidgetTester tester, String name) {
  if (byKey('shell-dock-navigation').evaluate().isEmpty) return;
  final dock = tester.getRect(byKey('shell-dock-surface'));
  for (final d in AppDestination.values) {
    final entry = byKey('dock-destination-${d.name}');
    if (entry.evaluate().isEmpty) continue;
    final r = tester.getRect(entry);
    expect(r.width, greaterThanOrEqualTo(48 - 0.01), reason: '$name ${d.name}');
    expect(
      r.height,
      greaterThanOrEqualTo(48 - 0.01),
      reason: '$name ${d.name}',
    );
    final label = byKey('dock-destination-${d.name}-label');
    if (label.evaluate().isEmpty) continue;
    final l = tester.getRect(label);
    if (byKey('dock-seven-scroll').evaluate().isEmpty) {
      expect(
        l.left,
        greaterThanOrEqualTo(dock.left),
        reason: '$name ${d.name}',
      );
      expect(l.right, lessThanOrEqualTo(dock.right), reason: '$name ${d.name}');
    }
    expect(l.bottom, lessThanOrEqualTo(dock.bottom), reason: '$name ${d.name}');
  }
}

/// The dock's measurements for one shot, appended to
/// refine_shell_dock_metrics.jsonl: the dock, mini-player and navigation
/// row heights (dp), every entry's target, which labels show, and the top
/// controls' opacity.
void _measure(WidgetTester tester, String name) {
  Map<String, double> rect(Rect r) => {
    'l': r.left,
    't': r.top,
    'w': r.width,
    'h': r.height,
  };
  final view = tester.view;
  final dock = tester.getRect(byKey('shell-dock-surface'));
  final nav = byKey('shell-dock-navigation');
  final bar = byKey('playback-host-bar');
  final entries = <String, Map<String, double>>{};
  final labels = <String, Map<String, double>>{};
  for (final d in AppDestination.values) {
    final f = byKey('dock-destination-${d.name}');
    if (f.evaluate().isNotEmpty) entries[d.name] = rect(tester.getRect(f));
    final l = byKey('dock-destination-${d.name}-label');
    if (l.evaluate().isNotEmpty) labels[d.name] = rect(tester.getRect(l));
  }
  final search = find.ancestor(
    of: byKey('shell-search-button'),
    matching: find.byType(Opacity),
  );
  final record = {
    'name': name,
    'screen': {
      'w': view.physicalSize.width / view.devicePixelRatio,
      'h': view.physicalSize.height / view.devicePixelRatio,
      'ratio': view.devicePixelRatio,
    },
    'dock': rect(dock),
    'mini_h': bar.evaluate().isEmpty ? null : tester.getRect(bar).height,
    'nav_h': nav.evaluate().isEmpty ? null : tester.getRect(nav.first).height,
    'scrolls': byKey('dock-seven-scroll').evaluate().isNotEmpty,
    'labels_shown': labels.keys.toList(),
    'controls_opacity': search.evaluate().isEmpty
        ? 1.0
        : tester.widget<Opacity>(search.first).opacity,
    'entries': entries,
    'labels': labels,
  };
  File('$_out/refine_shell_dock_metrics.jsonl')
    ..createSync(recursive: true)
    ..writeAsStringSync('${jsonEncode(record)}\n', mode: FileMode.append);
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

/// A slow drag of [distance] up the page's main (vertical) scroll view,
/// from its centre (on Home, the cover: at large text sizes the cover's own
/// text scrolls). The Library roster has no vertical scroll (it pages
/// sideways), so it is shown at rest only.
Future<bool> _scroll(
  WidgetTester tester,
  AppDestination destination,
  double distance,
) async {
  final vertical = find.descendant(
    of: find.byType(_pageType(destination)),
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

/// Shift+Tab round the page into the dock until [target]'s tab has focus.
Future<void> _focus(WidgetTester tester, AppDestination target) async {
  final tab = byKey('dock-destination-${target.name}');
  var focused = false;
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
  for (var i = 0; i < 80 && !focused; i++) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final context = FocusManager.instance.primaryFocus?.context;
    final element = tab.evaluate().single;
    context?.visitAncestorElements((e) {
      if (e == element) focused = true;
      return !focused;
    });
  }
  expect(focused, isTrue, reason: 'Shift+Tab reaches the ${target.name} tab');
  await _settle(tester);
}

/// How far each destination is scrolled for its "scrolled" shot: enough
/// that a row is caught part-way under the controls.
const Map<AppDestination, double> _scrolls = {
  AppDestination.home: 520,
  AppDestination.hot100: 330,
  AppDestination.insights: 300,
  AppDestination.tracks: 330,
  AppDestination.playlists: 150,
};

/// Home's partial scroll: the masthead part-way under the controls.
const double _homePartial = 30;

/// The dock's order.
const List<AppDestination> _order = [
  AppDestination.home,
  AppDestination.hot100,
  AppDestination.library,
  AppDestination.insights,
  AppDestination.tracks,
  AppDestination.playlists,
  // App Update 1.7 (N1, D1): Settings left the dock for the header.
];

/// (name, size, ratio, text scale, High contrast, low effects, cover).
const List<(String, Size, double, double, bool, bool, String)> _scenes = [
  ('s26_t10', s26UltraSize, s26UltraRatio, 1.0, false, false, 'light'),
  ('s26_t13', s26UltraSize, s26UltraRatio, 1.3, false, false, 'light'),
  ('s26_t20', s26UltraSize, s26UltraRatio, 2.0, false, false, 'light'),
  ('w360_t10', Size(360, 780), 3.0, 1.0, false, false, 'light'),
  ('w360_t13', Size(360, 780), 3.0, 1.3, false, false, 'light'),
  ('w360_t20', Size(360, 780), 3.0, 2.0, false, false, 'light'),
  ('w320_t10', Size(320, 700), 3.0, 1.0, false, false, 'light'),
  ('w320_t13', Size(320, 700), 3.0, 1.3, false, false, 'light'),
  ('w320_t20', Size(320, 700), 3.0, 2.0, false, false, 'light'),
  ('s26_t10_dark', s26UltraSize, s26UltraRatio, 1.0, false, false, 'dark'),
  ('w360_t10_dark', Size(360, 780), 3.0, 1.0, false, false, 'dark'),
  ('s26_hc', s26UltraSize, s26UltraRatio, 1.0, true, false, 'dark'),
  ('w360_hc_t20', Size(360, 780), 3.0, 2.0, true, false, 'dark'),
  ('s26_le', s26UltraSize, s26UltraRatio, 1.0, false, true, 'light'),
];

void main() {
  for (final (scene, size, ratio, scale, highContrast, lowEffects, cover)
      in _scenes) {
    testWidgets('shell $scene', (tester) async {
      await _pump(
        tester,
        cover: cover,
        size: size,
        ratio: ratio,
        textScale: scale,
        highContrast: highContrast,
        lowEffects: lowEffects,
      );
      for (final (i, destination) in _order.indexed) {
        if (destination != AppDestination.home) {
          await _go(tester, destination);
        }
        final base = '${scene}__${i + 1}_${destination.name}';
        await _shot(tester, '${base}_rest');
        if (destination == AppDestination.home &&
            await _scroll(tester, destination, _homePartial)) {
          await _shot(tester, '${base}_scrolled_partial');
          await _scroll(tester, destination, -_homePartial - 400);
        }
        final distance = _scrolls[destination];
        if (distance != null && await _scroll(tester, destination, distance)) {
          await _shot(tester, '${base}_scrolled');
          await _scroll(tester, destination, -distance - 400);
        }
      }
    });
  }

  // Keyboard focus on a dock tab: Library's tab focused with Sonus 100
  // selected, and the selected tab itself.
  for (final (scene, size, ratio, scale, highContrast, target) in const [
    (
      's26_t10',
      s26UltraSize,
      s26UltraRatio,
      1.0,
      false,
      AppDestination.library,
    ),
    ('s26_t10', s26UltraSize, s26UltraRatio, 1.0, false, AppDestination.hot100),
    ('s26_hc', s26UltraSize, s26UltraRatio, 1.0, true, AppDestination.library),
    (
      's26_t20',
      s26UltraSize,
      s26UltraRatio,
      2.0,
      false,
      AppDestination.library,
    ),
    ('w360_t10', Size(360, 780), 3.0, 1.0, false, AppDestination.library),
    ('w360_t13', Size(360, 780), 3.0, 1.3, false, AppDestination.library),
    ('w320_t10', Size(320, 700), 3.0, 1.0, false, AppDestination.library),
  ]) {
    testWidgets('shell focus $scene ${target.name}', (tester) async {
      await _pump(
        tester,
        cover: 'light',
        size: size,
        ratio: ratio,
        textScale: scale,
        highContrast: highContrast,
      );
      await _go(tester, AppDestination.hot100);
      await _focus(tester, target);
      await _shot(tester, 'focus_${scene}__2_hot100__focus_${target.name}');
    });
  }
}

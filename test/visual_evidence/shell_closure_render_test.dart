// Render evidence for the shell change (navigation option "C+B",
// EXPR-1.5-ACCEPTANCE-CLOSURE): the real AppShellPage, PlaybackHost, dock
// and mini-player around the REAL destination pages, each fed by existing
// test fixtures: Homecoming (HomePageSources with the generated baseline
// covers), Sonus 100 (ChartsPage over a fixture lifetime chart), the Library
// roster (the protected baselines' fixture library) and Insights
// (PulseInsightsPage over the Insights rails fixture month).
//
// The same file renders the code before the change (a63a37d) and after it,
// so it uses only API both have: where the after-only Home full-bleed flag
// or the expanded dock's `dock-tray-<name>` keys are missing it falls back
// to what the earlier shell offers.
//
// Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden, and it asserts only that nothing throws or overflows.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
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
import 'package:sonus_next/features/library/presentation/services/artist_library_statistics_service.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/library/presentation/pages/tracks_page.dart';
import 'package:sonus_next/features/playlists/presentation/pages/playlists_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/settings_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_service.dart';

import '../features/analytics/presentation/support/pulse_rails_fixtures.dart';
import '../features/charts/presentation/pages/charts_page_test.dart' as charts;
import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/library/presentation/pages/library_page_test.dart'
    as library_fixtures;
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

class _Statistics implements ArtistLibraryStatisticsService {
  _Statistics(this.snapshot);

  final ArtistLibraryStatisticsSnapshot snapshot;

  @override
  Future<ArtistLibraryStatisticsSnapshot> load() async => snapshot;
}

// ---------------------------------------------------------------------------
// Sonus 100: a fixture lifetime chart of 30 songs (fictional titles, the
// baseline library's artists and generated covers).

const List<String> _chartTitles = [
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

ChartEntitySnapshot _chartEntity(BaselineLibrary library, int i) =>
    ChartEntitySnapshot(
      entityId: _songId(i),
      title: _chartTitles[i],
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
  id: 'shell_live',
  chartType: ChartType.songs,
  weekStartUtc: _chartWeek,
  weekEndUtc: _chartWeek.add(const Duration(days: 7)),
  finalizedAt: null,
  entries: [
    for (var i = 0; i < _chartTitles.length; i++)
      ChartEntry(
        entity: _chartEntity(library, i),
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

LibraryTrack _chartTrack(BaselineLibrary library, int i) => LibraryTrack(
  songId: _songId(i),
  title: _chartTitles[i],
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
  artworkPath: library.albums[i % 8].artworkPath,
);

/// Two closed weeks, both recorded at their close.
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
        for (var i = 0; i < _chartTitles.length; i++)
          Sonus100WeekEntry(
            rank: i + 1,
            entity: _chartEntity(library, i),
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

Future<ChartsController> _charts(BaselineLibrary library) async {
  final controller = ChartsController(
    allTimeCharts: charts.ChartsTestAllTime(
      songs: _chartSnapshot(library),
      albums: ChartSnapshot(
        id: 'shell_albums',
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
      tracks: [
        for (var i = 0; i < _chartTitles.length; i++) _chartTrack(library, i),
      ],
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

// ---------------------------------------------------------------------------
// The app.

/// Home draws to the top edge in the app (the Living Magazine is Sonus's
/// Home). After the change a custom page builder has to say so through
/// `homeFullBleed`; before it, that parameter does not exist and the header
/// sits above every page. Resolved at run time so one file renders both.
Widget _shell(
  Widget Function(AppDestination destination) pageBuilder, {
  ShellChrome? chrome,
}) {
  try {
    return Function.apply(AppShellPage.new, const [], {
          #pageBuilder: pageBuilder,
          #homeFullBleed: true,
          #chrome: ?chrome,
        })
        as Widget;
  } on NoSuchMethodError {
    return AppShellPage(pageBuilder: pageBuilder);
  }
}

/// The track queued, so the mini-player shows: [art] as its cover.
PlaybackTrack _queued(BaselineLibrary library, String title, String art) =>
    PlaybackTrack(
      songId: 'song-0',
      title: title,
      artistId: library.artists[0].artistId,
      artistName: library.artists[0].name,
      albumId: library.albums[0].albumId,
      albumTitle: library.albums[0].title,
      filePath: 'C:/Music/song-0.mp3',
      duration: const Duration(minutes: 3, seconds: 30),
      artworkPath: art,
    );

Future<void> _pump(
  WidgetTester tester, {
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
  (String, String)? nowPlaying,
  Size size = s26UltraSize,
  String? leadCover,
  ShellChrome? chrome,
}) async {
  final art = BaselineArtworkFiles.ensure();
  final library = BaselineLibrary(art);
  setDevice(tester, size: size);
  await tester.runAsync(() async {
    for (final path in {...art.allPaths, ..._drawn.values, ?nowPlaying?.$2}) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });
  final track = nowPlaying == null
      ? library.playingTrack
      : _queued(library, nowPlaying.$1, nowPlaying.$2);
  final engine = FixtureEngine(track);
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  addTearDown(engine.dispose);

  final sources = HomePageSources()
    ..issue = issueOf([
      artistCover(
        artworkPath: leadCover ?? art.path(BaselineArtwork.warmPortrait),
      ),
      songCover(artworkPath: art.path(BaselineArtwork.coolCover)),
      albumCover(artworkPath: art.path(BaselineArtwork.neutralCover)),
    ]);
  final home = sources.controller();
  addTearDown(home.dispose);
  await tester.runAsync(home.load);

  final chartsController = (await tester.runAsync(() => _charts(library)))!;
  addTearDown(chartsController.dispose);

  final insights = PulseInsightsController(
    loader: RailsPulseLoader(),
    directory: RailsDirectory(cover: art.coverFor, portrait: art.portraitFor),
    nowLocal: () => railsNow,
  );
  addTearDown(insights.dispose);
  await tester.runAsync(insights.initialize);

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
          ),
        ),
        Provider<ArtistLibraryStatisticsService?>.value(
          value: _Statistics(library.statistics),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: baselineTheme(spec),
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
        home: _shell(
          (destination) => switch (destination) {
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
          chrome: chrome,
        ),
      ),
    ),
  );
  await settleArtwork(tester);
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
  await tester.tap(byKey('dock-destination-${destination.name}'));
  await _settle(tester);
}

Type _pageType(AppDestination destination) => switch (destination) {
  AppDestination.home => HomecomingPage,
  AppDestination.hot100 => ChartsPage,
  AppDestination.library => LibraryPage,
  _ => PulseInsightsPage,
};

/// A finger drag of [distance] up the page's main (vertical) scroll view,
/// slow enough that it barely flings: header over content.
Future<void> _scroll(
  WidgetTester tester,
  AppDestination destination,
  double distance,
) async {
  final page = find.byType(_pageType(destination));
  Finder along(Axis axis) => find.descendant(
    of: page,
    matching: find.byWidgetPredicate(
      (w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == axis,
    ),
  );
  // The Library roster has no vertical scroll: it pages sideways, so its
  // "scrolled" state is the next roster page.
  final vertical = along(Axis.vertical);
  final sideways = vertical.evaluate().isEmpty;
  await tester.timedDrag(
    sideways ? along(Axis.horizontal).first : vertical.first,
    sideways ? Offset(-distance, 0) : Offset(0, -distance),
    const Duration(milliseconds: 1200),
  );
  await _settle(tester);
}

Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(byKey('dock-more'));
  await _settle(tester);
}

/// Drawn covers for the mini-player's colours (as in
/// mini_player_palette_render_test.dart): name -> file.
final Map<String, String> _drawn = {};

const Map<String, List<(Color, double)>> _drawnCovers = {
  // Cream wall, tan furniture, a red dress and green foliage.
  'housewife_like': [
    (Color(0xFFE8DCC4), 0.46),
    (Color(0xFF8B6B4A), 0.28),
    (Color(0xFFC62828), 0.14),
    (Color(0xFF2E7D32), 0.12),
  ],
  // A dark photo with a vivid pink title.
  'black_pink_title': [(Color(0xFF0A0A0A), 0.84), (Color(0xFFE91E63), 0.16)],
  // Near-white paper with a thin warm-grey title band.
  'near_white': [(Color(0xFFF6F3EC), 0.86), (Color(0xFFB9B2A6), 0.14)],
  // Pure greyscale: no colour to take.
  'greyscale': [
    (Color(0xFF2B2B2B), 0.4),
    (Color(0xFF8A8A8A), 0.35),
    (Color(0xFFDADADA), 0.25),
  ],
};

/// Optional folders of real cover images on this machine, comma
/// separated (never committed). Each PNG/JPG is rendered as a now-playing
/// cover in the mini-player scenes.
const String _localCovers = String.fromEnvironment('SONUS_EVIDENCE_COVERS');

Map<String, String> _localCoverFiles() => {
  if (_localCovers.isNotEmpty)
    for (final folder in _localCovers.split(','))
      for (final file in Directory(folder).listSync().whereType<File>())
        if (RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(file.path))
          'local_${file.uri.pathSegments.last.split('.').first}': file.path,
};

Future<void> _drawCovers(Directory dir) async {
  for (final MapEntry(key: name, value: bands) in _drawnCovers.entries) {
    const size = 400.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    var top = 0.0;
    for (final (colour, share) in bands) {
      canvas.drawRect(
        Rect.fromLTWH(0, top, size, size * share),
        Paint()..color = colour,
      );
      top += size * share;
    }
    final image = await recorder.endRecording().toImage(400, 400);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('${dir.path}/$name.png')
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    _drawn[name] = file.path;
  }
}

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('sonus_shell_evidence');
    await _drawCovers(dir);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  const scrolls = <AppDestination, double>{
    AppDestination.home: 560,
    AppDestination.hot100: 360,
    AppDestination.library: 320,
    AppDestination.insights: 420,
  };

  testWidgets('the four destinations at rest and scrolled', (tester) async {
    await _pump(tester);
    for (final (i, destination) in scrolls.keys.indexed) {
      if (destination != AppDestination.home) await _go(tester, destination);
      await _shot(tester, '1_${i + 1}_${destination.name}_rest');
      await _scroll(tester, destination, scrolls[destination]!);
      await _shot(tester, '2_${i + 1}_${destination.name}_scrolled');
      // Back to the top, which also brings a hidden dock back.
      await _scroll(tester, destination, -scrolls[destination]! - 200);
    }
  });

  // The More scenes record the earlier 4 + More dock (ShellChrome.overlayTray)
  // for comparison; Option A, the default since the navigation amendment,
  // has no More.
  testWidgets('More opened on Home', (tester) async {
    await _pump(tester, chrome: ShellChrome.overlayTray);
    await _openMore(tester);
    await _shot(tester, '3_1_home_more');
  });

  testWidgets('More opened on Sonus 100', (tester) async {
    await _pump(tester, chrome: ShellChrome.overlayTray);
    await _go(tester, AppDestination.hot100);
    await _openMore(tester);
    await _shot(tester, '3_2_hot100_more');
  });

  testWidgets('High contrast: Home and Sonus 100', (tester) async {
    await _pump(tester, spec: const SonusAppearanceSpec(highContrast: true));
    await _shot(tester, '4_1_home_high_contrast');
    await _scroll(tester, AppDestination.home, scrolls[AppDestination.home]!);
    await _shot(tester, '4_2_home_high_contrast_scrolled');
    await _scroll(tester, AppDestination.home, -760);
    await _go(tester, AppDestination.hot100);
    await _shot(tester, '4_3_hot100_high_contrast');
    await _scroll(
      tester,
      AppDestination.hot100,
      scrolls[AppDestination.hot100]!,
    );
    await _shot(tester, '4_4_hot100_high_contrast_scrolled');
  });

  testWidgets('2x text: Home and Sonus 100 (4 + More dock)', (tester) async {
    await _pump(tester, textScale: 2, chrome: ShellChrome.overlayTray);
    await _shot(tester, '5_1_home_text2');
    await _go(tester, AppDestination.hot100);
    await _shot(tester, '5_2_hot100_text2');
    await _openMore(tester);
    await _shot(tester, '5_3_hot100_text2_more');
  });

  // The overlay's discs over other Home covers: the blue cover, and a
  // cream cover whose top is near white (the hardest case for the S).
  for (final (name, cover) in const [
    ('blue', 'cool'),
    ('cream', 'housewife_like'),
  ]) {
    testWidgets('Home overlay over the $name cover', (tester) async {
      final art = BaselineArtworkFiles.ensure();
      await _pump(
        tester,
        leadCover: cover == 'cool'
            ? art.path(BaselineArtwork.coolCover)
            : _drawn[cover]!,
      );
      await _shot(tester, '7_${name}_home_cover');
    });
  }

  testWidgets('2x text at 360x780: Sonus 100 with More', (tester) async {
    await _pump(
      tester,
      textScale: 2,
      size: const Size(360, 780),
      chrome: ShellChrome.overlayTray,
    );
    await _go(tester, AppDestination.hot100);
    await _openMore(tester);
    await _shot(tester, '5_4_hot100_text2_more_360');
  });

  testWidgets('Insights scrolled further (the Pulse ring under the top)', (
    tester,
  ) async {
    await _pump(tester);
    await _go(tester, AppDestination.insights);
    await _scroll(tester, AppDestination.insights, 200);
    await _shot(tester, '2_5_insights_scrolled_ring');
  });

  for (final (name, title) in const [
    ('cool', 'Glass Horizon'),
    ('warm', 'Ember Season'),
    ('housewife_like', 'Cream and Red'),
    ('black_pink_title', 'Pink on Black'),
  ]) {
    testWidgets('mini-player colours: $name', (tester) async {
      final art = BaselineArtworkFiles.ensure();
      final path = switch (name) {
        'cool' => art.path(BaselineArtwork.coolCover),
        'warm' => art.path(BaselineArtwork.warmCover),
        _ => _drawn[name]!,
      };
      await _pump(tester, nowPlaying: (title, path));
      await _go(tester, AppDestination.hot100);
      await _shot(tester, '6_${name}_hot100');
      await _go(tester, AppDestination.library);
      await _shot(tester, '6_${name}_library');
    });
  }

  // The mini-player's per-song colour (EXPR-1.5-ACCEPTANCE-CLOSURE, owner
  // decision): every cover over Home, Sonus 100 and the Library, then in
  // High contrast and Low effects over Sonus 100.
  final covers = <String>[
    'cool',
    'warm',
    'housewife_like',
    'black_pink_title',
    'near_white',
    'greyscale',
    ..._localCoverFiles().keys,
  ];
  String coverPath(String name) {
    final art = BaselineArtworkFiles.ensure();
    return switch (name) {
      'cool' => art.path(BaselineArtwork.coolCover),
      'warm' => art.path(BaselineArtwork.warmCover),
      _ when name.startsWith('local_') => _localCoverFiles()[name]!,
      _ => _drawn[name]!,
    };
  }

  for (final name in covers) {
    testWidgets('mini-player per-song colour: $name', (tester) async {
      await _pump(tester, nowPlaying: ('Now Playing Song', coverPath(name)));
      await _shot(tester, '8_${name}__home');
      await _go(tester, AppDestination.hot100);
      await _shot(tester, '8_${name}__hot100');
      await _go(tester, AppDestination.library);
      await _shot(tester, '8_${name}__library');
    });

    for (final (label, spec) in const [
      ('high_contrast', SonusAppearanceSpec(highContrast: true)),
      ('low_effects', SonusAppearanceSpec(lowEffects: true)),
    ]) {
      testWidgets('mini-player per-song colour: $name, $label', (tester) async {
        await _pump(
          tester,
          spec: spec,
          nowPlaying: ('Now Playing Song', coverPath(name)),
        );
        await _go(tester, AppDestination.hot100);
        await _shot(tester, '8_${name}__hot100_$label');
      });
    }
  }

  // -------------------------------------------------------------------------
  // The seven-destination dock (EXPR-1.5-ACCEPTANCE-CLOSURE navigation
  // amendment, no More): today's dock (C+B, More) beside candidates A, B and
  // C, over the real pages, with the mini-player tinted by a warm cover.
  // Each scene also records the dock's and the page's measurements in
  // dock7_metrics.jsonl.
  _dockSeven();

  // Option A as the default (owner decision): the final comparison with
  // today's dock, and the keyboard focus ring.
  _dockAFinal();
}

const List<(String, Size, double, bool, List<AppDestination>)> _dockAScenes = [
  ('s26', Size(384, 832), 1, false, SonusDockSeven.destinations),
  ('s26_text20', Size(384, 832), 2, false, SonusDockSeven.destinations),
  ('s26_text13', Size(384, 832), 1.3, false, _dockSevenFew),
  ('w360', Size(360, 780), 1, false, _dockSevenFew),
  ('w360_text13', Size(360, 780), 1.3, false, _dockSevenFew),
  ('s26_hc', Size(384, 832), 1, true, _dockSevenFew),
  ('s26_hc_text20', Size(384, 832), 2, true, _dockSevenFew),
];

void _dockAFinal() {
  for (final MapEntry(key: candidate, value: chrome) in const {
    'current': ShellChrome.overlayTray,
    'A': ShellChrome.sevenSelectedLabel,
  }.entries) {
    for (final (scene, size, scale, highContrast, destinations)
        in _dockAScenes) {
      testWidgets('dockA $candidate $scene', (tester) async {
        final art = BaselineArtworkFiles.ensure();
        await _pump(
          tester,
          chrome: chrome,
          size: size,
          textScale: scale,
          spec: SonusAppearanceSpec(highContrast: highContrast),
          nowPlaying: ('Ember Season', art.path(BaselineArtwork.warmCover)),
        );
        for (final destination in destinations) {
          await _dockSevenGo(tester, chrome, destination);
          final name = 'dockA_${candidate}__${scene}__${destination.name}';
          await _shot(tester, name);
          _dockSevenMeasure(tester, name, destination);
        }
      });
    }
  }

  // Keyboard focus: Library's dock tab focused (Sonus 100 selected), in
  // normal and High contrast, at 1x and 2x text. The first Tab focuses the
  // top (Search); Shift+Tab from there goes round into the dock's last tab
  // and back along it (Sonus 100's list is long, so forward Tab would walk
  // the whole chart first).
  // Every width from 320 to 412 dp at 1.0x, 1.3x and 2.0x text; High
  // contrast; and the selected tab itself focused.
  const widths = {
    320: Size(320, 640),
    360: Size(360, 780),
    384: Size(384, 832),
    412: Size(412, 915),
  };
  final focusScenes = <(String, Size, double, bool, AppDestination)>[
    ('s26', widths[384]!, 1.0, false, AppDestination.library),
    ('s26_hc', widths[384]!, 1.0, true, AppDestination.library),
    ('s26_text20', widths[384]!, 2.0, false, AppDestination.library),
    ('s26_hc_text20', widths[384]!, 2.0, true, AppDestination.library),
    for (final MapEntry(key: w, value: size) in widths.entries)
      for (final scale in const [1.0, 1.3, 2.0])
        (
          'w${w}_text${(scale * 10).round()}',
          size,
          scale,
          false,
          AppDestination.library,
        ),
    for (final scale in const [1.3, 2.0])
      (
        'w320_hc_text${(scale * 10).round()}',
        widths[320]!,
        scale,
        true,
        AppDestination.library,
      ),
    ('s26_selfocus', widths[384]!, 1.0, false, AppDestination.hot100),
    ('s26_selfocus_text20', widths[384]!, 2.0, false, AppDestination.hot100),
    ('s26_hc_selfocus_text20', widths[384]!, 2.0, true, AppDestination.hot100),
  ];
  for (final (scene, size, scale, highContrast, target) in focusScenes) {
    testWidgets('dockA focus $scene', (tester) async {
      final art = BaselineArtworkFiles.ensure();
      await _pump(
        tester,
        chrome: ShellChrome.sevenSelectedLabel,
        size: size,
        textScale: scale,
        spec: SonusAppearanceSpec(highContrast: highContrast),
        nowPlaying: ('Ember Season', art.path(BaselineArtwork.warmCover)),
      );
      await _dockSevenGo(
        tester,
        ShellChrome.sevenSelectedLabel,
        AppDestination.hot100,
      );
      final targetTab = byKey('dock-destination-${target.name}');
      var focused = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      for (var i = 0; i < 20 && !focused; i++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        final context = FocusManager.instance.primaryFocus?.context;
        final target = targetTab.evaluate().single;
        context?.visitAncestorElements((e) {
          if (e == target) focused = true;
          return !focused;
        });
      }
      expect(
        focused,
        isTrue,
        reason: 'Shift+Tab reaches the ${target.name} tab',
      );
      await _settle(tester);
      await _shot(tester, 'dockA_focus__${scene}__${target.name}');
    });
  }
}

const Map<String, ShellChrome> _dockSevenChromes = {
  'current': ShellChrome.overlayTray,
  'A_selected_label': ShellChrome.sevenSelectedLabel,
  'B_scroll': ShellChrome.sevenScroll,
  'C_two_tier': ShellChrome.sevenTwoTier,
};

/// (name, width, height, text scale, High contrast, destinations shown).
const List<(String, Size, double, bool, List<AppDestination>)>
_dockSevenScenes = [
  ('s26', Size(384, 832), 1, false, SonusDockSeven.destinations),
  ('w320', Size(320, 640), 1, false, _dockSevenFew),
  ('w360', Size(360, 780), 1, false, _dockSevenFew),
  ('w412', Size(412, 915), 1, false, _dockSevenFew),
  ('s26_text13', Size(384, 832), 1.3, false, _dockSevenFew),
  ('s26_text20', Size(384, 832), 2, false, _dockSevenFew),
  ('w360_text13', Size(360, 780), 1.3, false, _dockSevenFew),
  ('w360_text20', Size(360, 780), 2, false, _dockSevenFew),
  ('w320_text20', Size(320, 640), 2, false, _dockSevenFew),
  ('w412_text20', Size(412, 915), 2, false, _dockSevenFew),
  ('s26_hc', Size(384, 832), 1, true, _dockSevenFew),
  ('s26_hc_text20', Size(384, 832), 2, true, _dockSevenFew),
];

const List<AppDestination> _dockSevenFew = [
  AppDestination.hot100,
  AppDestination.library,
  // App Update 1.7 (N1, D1): Settings left the dock; Playlists is last.
  AppDestination.playlists,
];

void _dockSeven() {
  for (final MapEntry(key: candidate, value: chrome)
      in _dockSevenChromes.entries) {
    for (final (scene, size, scale, highContrast, destinations)
        in _dockSevenScenes) {
      testWidgets('dock7 $candidate $scene', (tester) async {
        final art = BaselineArtworkFiles.ensure();
        await _pump(
          tester,
          chrome: chrome,
          size: size,
          textScale: scale,
          spec: SonusAppearanceSpec(highContrast: highContrast),
          nowPlaying: ('Ember Season', art.path(BaselineArtwork.warmCover)),
        );
        for (final destination in destinations) {
          await _dockSevenGo(tester, chrome, destination);
          final name = 'dock7_${candidate}__${scene}__${destination.name}';
          await _shot(tester, name);
          _dockSevenMeasure(tester, name, destination);
        }
      });
    }
  }
}

/// Today's dock reaches Tracks, Playlists and Settings through More's row
/// (pushed pages); the candidates reach every destination directly.
Future<void> _dockSevenGo(
  WidgetTester tester,
  ShellChrome chrome,
  AppDestination destination,
) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  if (navigator.canPop()) {
    navigator.popUntil((route) => route.isFirst);
    await _settle(tester);
  }
  if (!chrome.hasSevenDestinations && !destination.isPrimary) {
    await _openMore(tester);
    await tester.tap(byKey('dock-tray-${destination.name}'));
    await _settle(tester);
    return;
  }
  final entry = byKey('dock-destination-${destination.name}');
  if (byKey('dock-seven-scroll').evaluate().isNotEmpty) {
    await Scrollable.ensureVisible(tester.element(entry), alignment: 0.5);
    await _settle(tester);
  }
  await tester.tap(entry);
  await _settle(tester);
}

/// The dock's and the page's measurements for one scene, appended to
/// dock7_metrics.jsonl: the dock's height, the height left for the page
/// between the top overlay and the dock, every entry's width, and the
/// selected pill's rectangle (for the styling comparison).
void _dockSevenMeasure(
  WidgetTester tester,
  String name,
  AppDestination selected,
) {
  if (_out.isEmpty) return;
  Map<String, double> rect(Rect r) => {
    'l': r.left,
    't': r.top,
    'w': r.width,
    'h': r.height,
  };
  final dock = byKey('shell-dock-surface');
  final view = tester.view;
  final screen = view.physicalSize / view.devicePixelRatio;
  final statusBar = view.padding.top / view.devicePixelRatio;
  final dockRect = dock.evaluate().isEmpty ? null : tester.getRect(dock.first);
  // The page area: below the status bar and the 52 dp overlay, above the
  // dock (or the screen's bottom when it is folded away).
  final top = statusBar + 52;
  final bottom = dockRect == null
      ? screen.height
      : dockRect.top - 6; // SonusDockMetrics.topMargin
  final entries = <String, Map<String, double>>{};
  for (final d in AppDestination.values) {
    final f = byKey('dock-destination-${d.name}');
    if (f.evaluate().isNotEmpty) entries[d.name] = rect(tester.getRect(f));
  }
  for (final extra in ['dock-more']) {
    final f = byKey(extra);
    if (f.evaluate().isNotEmpty) entries[extra] = rect(tester.getRect(f));
  }
  Map<String, double>? pill;
  final selectedEntry = byKey('dock-destination-${selected.name}');
  if (selectedEntry.evaluate().isNotEmpty) {
    final icon = find.descendant(
      of: selectedEntry,
      matching: find.byType(Icon),
    );
    if (icon.evaluate().isNotEmpty) {
      final r = tester.getRect(icon.first);
      pill = rect(Rect.fromCenter(center: r.center, width: 52, height: 28));
    }
  }
  final label = byKey('dock-destination-${selected.name}-label');
  final record = {
    'name': name,
    'screen': {'w': screen.width, 'h': screen.height},
    'dock': dockRect == null ? null : rect(dockRect),
    'page_height': bottom - top,
    'entries': entries,
    'pill': pill,
    'label': label.evaluate().isEmpty ? null : rect(tester.getRect(label)),
  };
  File('$_out/dock7_metrics.jsonl')
    ..createSync(recursive: true)
    ..writeAsStringSync('${jsonEncode(record)}\n', mode: FileMode.append);
}

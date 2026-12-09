// Render evidence for the EXPR-1.5-FINAL-POLISH header and navigation
// options. Real shell, playback host, dock, mini-player, Homecoming (with
// generated cover art) and Library roster; Sonus 100 and Insights are the
// same plain stand-ins the protected navigation baselines use (their pages
// paint the theme background, the same colour as the header).
//
// Writes PNGs only when --dart-define=SONUS_EVIDENCE_OUT=<folder> is given;
// it is never a golden and asserts only that nothing overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/presentation/models/artist_library_statistics.dart';
import 'package:sonus_next/features/library/presentation/pages/library_page.dart';
import 'package:sonus_next/features/library/presentation/services/artist_library_statistics_service.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';

import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/homecoming/support/homecoming_playback_fakes.dart';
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

/// A stand-in page: the theme background and a heading where the real page
/// has one (the protected navigation baselines use the same idea).
class _StandIn extends StatelessWidget {
  const _StandIn(this.kicker, this.title);

  final String kicker;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        children: [
          Text(kicker, style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(title, style: theme.textTheme.headlineMedium),
          const SizedBox(height: 16),
          for (var i = 1; i <= 12; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text('$i')),
              title: Text('Stand-in row $i'),
              subtitle: const Text('(placeholder page)'),
            ),
        ],
      ),
    );
  }
}

class _Device {
  const _Device(this.name, this.size, this.ratio);

  final String name;
  final Size size;
  final double ratio;
}

const _s26 = _Device('s26', s26UltraSize, 1.5);
const _small = _Device('360x780', Size(360, 780), 1.5);

Future<void> _pump(
  WidgetTester tester, {
  required ShellChrome chrome,
  required _Device device,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
  bool withTrack = true,
}) async {
  final art = BaselineArtworkFiles.ensure();
  final library = BaselineLibrary(art);
  setDevice(tester, size: device.size, ratio: device.ratio);
  await tester.runAsync(() async {
    for (final path in art.allPaths) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });
  final engine = FixtureEngine(withTrack ? library.playingTrack : null);
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  addTearDown(engine.dispose);

  final sources = HomePageSources()
    ..issue = issueOf([
      artistCover(artworkPath: art.path(BaselineArtwork.warmPortrait)),
      songCover(artworkPath: art.path(BaselineArtwork.coolCover)),
      albumCover(artworkPath: art.path(BaselineArtwork.neutralCover)),
    ]);
  final home = sources.controller();
  addTearDown(home.dispose);
  await tester.runAsync(home.load);

  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
        ChangeNotifierProvider<LyricsController?>.value(value: null),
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
        home: AppShellPage(
          chrome: chrome,
          homeFullBleed: true,
          pageBuilder: (destination) => switch (destination) {
            AppDestination.home =>
              ChangeNotifierProvider<HomecomingController?>.value(
                value: home,
                child: HomecomingPage(
                  actions: RecordingActions(),
                  now: () => DateTime.utc(2026, 12, 4, 21),
                  toLocal: (instant) => instant.toUtc(),
                ),
              ),
            AppDestination.library => const LibraryPage(),
            AppDestination.hot100 => const _StandIn(
              'THE LIFETIME CHART',
              'Sonus 100',
            ),
            AppDestination.insights => const _StandIn(
              'YOUR LISTENING',
              'Sonus Pulse',
            ),
            _ => Center(child: Text('${destination.label} page')),
          },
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
    final file = File('$_out/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await settleArtwork(tester);
}

void main() {
  const chromes = {
    ShellChrome.header: '0_current',
    ShellChrome.dockSearch: 'A_dock_search',
    ShellChrome.moreLayer: 'B0_more_layer',
    ShellChrome.expandedDock: 'B_expanded_dock',
    ShellChrome.overlay: 'C_overlay',
    ShellChrome.overlayTray: 'CB_overlay_tray',
  };

  for (final MapEntry(key: chrome, value: label) in chromes.entries) {
    for (final device in const [_s26, _small]) {
      testWidgets('$label ${device.name}: the four main destinations', (
        tester,
      ) async {
        await _pump(tester, chrome: chrome, device: device);
        await _shot(tester, '${label}__${device.name}__1_home');
        for (final (destination, name) in const [
          (AppDestination.hot100, '2_sonus100'),
          (AppDestination.library, '3_library'),
          (AppDestination.insights, '4_insights'),
        ]) {
          await tester.tap(byKey('dock-destination-${destination.name}'));
          await _settle(tester);
          await _shot(tester, '${label}__${device.name}__$name');
        }
      });
    }

    testWidgets('$label s26: Home scrolled, then More', (tester) async {
      await _pump(tester, chrome: chrome, device: _s26);
      await tester.drag(
        find.byType(HomecomingPage),
        const Offset(0, -260),
        warnIfMissed: false,
      );
      await _settle(tester);
      await _shot(tester, '${label}__s26__5_home_scrolled');
      await tester.drag(
        find.byType(HomecomingPage),
        const Offset(0, 400),
        warnIfMissed: false,
      );
      await _settle(tester);
      await tester.tap(byKey('dock-more'));
      await _settle(tester);
      await _shot(tester, '${label}__s26__6_more');
    });

    testWidgets('$label s26: 2x text and High contrast', (tester) async {
      await _pump(tester, chrome: chrome, device: _s26, textScale: 2);
      await _shot(tester, '${label}__s26__7_home_text2');
      await tester.tap(byKey('dock-destination-library'));
      await _settle(tester);
      await _shot(tester, '${label}__s26__8_library_text2');
    });

    testWidgets('$label s26: High contrast and Monochrome', (tester) async {
      await _pump(
        tester,
        chrome: chrome,
        device: _s26,
        spec: const SonusAppearanceSpec(highContrast: true),
      );
      await _shot(tester, '${label}__s26__9_home_high_contrast');
    });

    testWidgets('$label s26: Monochrome', (tester) async {
      await _pump(
        tester,
        chrome: chrome,
        device: _s26,
        spec: const SonusAppearanceSpec(themeId: SonusThemeId.monochrome),
      );
      await _shot(tester, '${label}__s26__10_home_monochrome');
    });

    testWidgets('$label s26: Low effects, Home and Library', (tester) async {
      await _pump(
        tester,
        chrome: chrome,
        device: _s26,
        spec: const SonusAppearanceSpec(lowEffects: true),
      );
      await _shot(tester, '${label}__s26__11_home_low_effects');
      await tester.tap(byKey('dock-destination-library'));
      await _settle(tester);
      await _shot(tester, '${label}__s26__12_library_low_effects');
    });

    testWidgets('$label 360x780: More at 2x text', (tester) async {
      await _pump(tester, chrome: chrome, device: _small, textScale: 2);
      await tester.tap(byKey('dock-more'));
      await _settle(tester);
      await _shot(tester, '${label}__360x780__13_more_text2');
    });
  }
}

// App Update 1.5 Expression, Checkpoint B6: before/after evidence for the
// immersive Now Playing and the Studios (Artist, Release, Track).
//
// Renders the real screens (generated artwork only: the repository is
// public) across artwork shapes and kinds, fallbacks, screen sizes, text
// sizes and themes, with the bundled Expression fonts. Now Playing is
// opened from the mini-player in the real shell and playback host.
//
//   --dart-define=SONUS_LAB_OUT=<new folder>     writes one PNG per case
//   --dart-define=SONUS_LAB_BEFORE=<folder>      also writes side-by-side
//                                                 before/after boards
//
// Nothing is written without SONUS_LAB_OUT; the cases then still pump
// every screen once, as a smoke check.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/controllers/album_profile_controller.dart';
import 'package:sonus_next/features/library/presentation/controllers/artist_profile_controller.dart';
import 'package:sonus_next/features/library/presentation/pages/artist_studio_page.dart';
import 'package:sonus_next/features/library/presentation/pages/release_studio_page.dart';
import 'package:sonus_next/features/library/presentation/pages/track_studio_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';

import '../../features/library/presentation/pages/album_profile_page_test.dart'
    as album_base;
import '../../features/library/presentation/pages/artist_profile_page_test.dart'
    as artist_base;
import '../../support/bundled_fonts.dart';
import '../../support/device_layout.dart';
import '../../visual_baselines/support/baseline_app.dart'
    show FixtureEngine, settleArtwork;
import '../support/lab_board.dart';
import '../support/lab_harness.dart';
import '../support/lab_shaped_artwork.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const String _before = String.fromEnvironment('SONUS_LAB_BEFORE');

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Widget _frame(BuildContext context, Widget? child, double textScale) =>
    RepaintBoundary(
      key: labCaptureKey,
      child: MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    );

PlaybackTrack _track({
  String? artworkPath,
  String title = 'Harbour Theme',
  String artist = 'Ayo Nova',
  String album = 'Harbour Lights',
}) => PlaybackTrack(
  songId: 'song-1',
  title: title,
  artistId: 'artist-1',
  artistName: artist,
  albumId: 'album-1',
  albumTitle: album,
  filePath: 'C:/Music/song-1.mp3',
  duration: const Duration(minutes: 3, seconds: 30),
  artworkPath: artworkPath,
);

/// The real shell with the mini-player for [track]; [open] then opens Now
/// Playing from the mini-player, as on the phone.
Future<void> _pumpPlayer(
  WidgetTester tester, {
  required PlaybackTrack track,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
  bool open = true,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  final path = track.artworkPath;
  if (path != null) {
    await tester.runAsync(
      () => SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      ),
    );
  }
  final engine = FixtureEngine(track);
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  addTearDown(engine.dispose);
  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();

  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
        ChangeNotifierProvider<LyricsController?>.value(value: null),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: labExpressionTheme(spec),
        themeAnimationDuration: Duration.zero,
        navigatorKey: navigatorKey,
        navigatorObservers: [routes],
        builder: (context, navigator) => _frame(
          context,
          PlaybackHost(
            navigatorKey: navigatorKey,
            routes: routes,
            child: navigator!,
          ),
          device.textScale,
        ),
        home: AppShellPage(
          pageBuilder: (destination) =>
              Center(child: Text('${destination.label} page')),
        ),
      ),
    ),
  );
  await settleArtwork(tester);
  if (!open) return;
  await tester.tap(_key('mini-player-open'));
  await settleArtwork(tester);
}

Future<void> _pushOnTop(WidgetTester tester, Widget page) async {
  await settleLab(tester);
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => page)));
  await settleLab(tester);
}

Widget _app(Widget home, SonusAppearanceSpec spec, LabDevice device) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: labExpressionTheme(spec),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => _frame(context, child, device.textScale),
      home: home,
    );

Future<void> _pumpArtistStudio(
  WidgetTester tester, {
  String? banner,
  String? portrait,
  String name = 'Ayo Nova',
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  final repository = artist_base.FakeLibraryQueryRepository(
    artist: artist_base.createArtist(
      name: name,
      headerArtworkPath: banner,
      topArtistsArtworkPath: portrait,
    ),
  );
  final controller = ArtistProfileController(
    repository: repository,
    artistId: 'artist-1',
    // Editing available, as in the app (renaming and removal enabled).
    artistProfileEditingService: artist_base.FakeArtistProfileEditingService(),
  );
  addTearDown(controller.dispose);
  await tester.runAsync(controller.load);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(_app(const Scaffold(), spec, device));
  await _pushOnTop(
    tester,
    ArtistStudioPage(
      controller: controller,
      repository: repository,
      userId: 'user-1',
    ),
  );
}

LibraryTrack _releaseTrack(
  String id,
  String title,
  int number, {
  int disc = 1,
  String edition = 'edition-standard',
  List<String> featured = const [],
}) => album_base.createTrack(
  songId: id,
  title: title,
  albumEditionId: edition,
  albumEditionTitle: edition == 'edition-deluxe' ? 'Deluxe' : 'Standard',
  albumEditionType: edition == 'edition-deluxe'
      ? AlbumEditionType.deluxe
      : AlbumEditionType.standard,
  trackNumber: number,
  discNumber: disc,
  featuredArtists: featured,
);

Future<void> _pumpReleaseStudio(
  WidgetTester tester, {
  required String? standard,
  String? deluxe,
  ReleaseStudioSection section = ReleaseStudioSection.details,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  const titles = [
    'Harbour Theme',
    'Yes Tonight',
    'Glass Hours',
    'For the Night Bus',
    'Bad Enough Weather',
    'An Unusually Long Song Title That Has To Wrap Somewhere',
  ];
  final library = album_base.FakeEditionAwareLibraryQueryRepository(
    album: album_base.createAlbum(
      title: 'Harbour Lights',
      artistName: 'Ayo Nova',
      primaryEditionId: 'edition-standard',
      primaryEditionTitle: 'Standard',
    ),
    editions: [
      album_base.createLibraryEdition(
        editionId: 'edition-standard',
        title: 'Standard',
        type: AlbumEditionType.standard,
        isPrimary: true,
        artworkPath: standard,
      ),
      if (deluxe != null)
        album_base.createLibraryEdition(
          editionId: 'edition-deluxe',
          title: 'Deluxe',
          type: AlbumEditionType.deluxe,
          artworkPath: deluxe,
        ),
    ],
    editionTracks: {
      'edition-standard': [
        for (var i = 0; i < titles.length; i++)
          _releaseTrack(
            's$i',
            titles[i],
            i < 3 ? i + 1 : i - 2,
            disc: i < 3 ? 1 : 2,
            featured: i == 1 ? const ['Kemi Ade'] : const [],
          ),
      ],
      if (deluxe != null)
        'edition-deluxe': [
          for (var i = 0; i < titles.length; i++)
            _releaseTrack('s$i', titles[i], i + 1, edition: 'edition-deluxe'),
          _releaseTrack('d1', 'Bonus Light', 7, edition: 'edition-deluxe'),
        ],
    },
  );
  final controller = AlbumProfileController(
    repository: library,
    albumId: 'album-1',
    albumEditionTrackOrderingService:
        album_base.FakeAlbumEditionTrackOrderingService(),
  );
  addTearDown(controller.dispose);
  await tester.runAsync(controller.load);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(_app(const Scaffold(), spec, device));
  await _pushOnTop(
    tester,
    ReleaseStudioPage(
      controller: controller,
      userId: null,
      initialSection: section,
      library: library,
      onChangeArtwork: () async {},
      onClearArtwork: () async {},
    ),
  );
}

Future<void> _pumpTrackStudio(
  WidgetTester tester, {
  String title = 'Harbour Theme',
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(_app(const Scaffold(), spec, device));
  await _pushOnTop(
    tester,
    TrackStudioPage(
      track: LibraryTrack(
        songId: 'song-1',
        title: title,
        artistId: 'artist-1',
        artistName: 'Ayo Nova',
        albumId: 'album-1',
        albumTitle: 'Harbour Lights',
        albumEditionId: 'edition-1',
        albumEditionTitle: 'Standard',
        albumEditionType: AlbumEditionType.standard,
        trackNumber: 3,
        durationSeconds: 200,
        isSingle: false,
        featuredArtists: const ['Kemi Ade'],
        dateAdded: DateTime(2026),
        isAvailable: true,
      ),
      albums: [
        LibraryAlbum(
          albumId: 'album-1',
          title: 'Harbour Lights',
          artistId: 'artist-1',
          artistName: 'Ayo Nova',
          trackCount: 6,
          dateAdded: DateTime(2026),
          primaryEditionId: 'edition-1',
        ),
      ],
    ),
  );
}

/// Scrolls the first scrollable under the top route by [to].
Future<void> _scrollBy(WidgetTester tester, double to) async {
  if (to == 0) return;
  final state = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .lastWhere((s) => s.position.axis == Axis.vertical);
  state.position.jumpTo(to.clamp(0.0, state.position.maxScrollExtent));
  await tester.pump();
  await settleLab(tester);
}

Future<void> _record(WidgetTester tester, String name, String caption) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final (_, image) = await captureLab(tester, pixelRatio: 1.5);
  await tester.runAsync(() async {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_out/$name.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(png!.buffer.asUint8List());
  });
  if (_before.isEmpty) return;
  final before = await loadImageFile(tester, '$_before/$name.png');
  await writeBoard(tester, '$_out/compare/$name.png', 'B6 · $caption', [
    [
      if (before != null) BoardCell('Before (80ff53e)', before),
      BoardCell('After (B6)', image),
    ],
  ], cellHeight: 1248);
}

/// A case: pumps the screen, and may return a step that ends a gesture it
/// left in progress for the capture.
typedef _Case = (
  String,
  String,
  Future<Future<void> Function()?> Function(WidgetTester),
);

void main() {
  setUpAll(() async {
    await loadBaselineFonts();
    await loadBundledSonusFonts();
  });

  final art = LabArtworkFiles.ensure();
  final shaped = LabShapedArtwork.ensure();
  final cool = art.cover('cool');
  const small = LabDevice.small;
  const daylight = SonusAppearanceSpec(themeId: SonusThemeId.daylight);
  const voltage = SonusAppearanceSpec(themeId: SonusThemeId.voltage);
  const signal = SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal);
  const highContrast = SonusAppearanceSpec(highContrast: true);
  const lowEffects = SonusAppearanceSpec(lowEffects: true);

  Future<Future<void> Function()?> Function(WidgetTester) player({
    String? artwork,
    String title = 'Harbour Theme',
    String artist = 'Ayo Nova',
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    LabDevice device = LabDevice.s26,
    bool open = true,
  }) => (tester) async {
    await _pumpPlayer(
      tester,
      track: _track(artworkPath: artwork, title: title, artist: artist),
      spec: spec,
      device: device,
      open: open,
    );
    return null;
  };

  Future<Future<void> Function()?> Function(WidgetTester) studio(
    Future<void> Function(WidgetTester) pump, {
    double scroll = 0,
  }) => (tester) async {
    await pump(tester);
    await _scrollBy(tester, scroll);
    return null;
  };

  final cases = <_Case>[
    ('n01_square', 'Now Playing · square cover', player(artwork: cool)),
    (
      'n02_tall',
      'Now Playing · portrait artwork',
      player(artwork: shaped.tall),
    ),
    ('n03_wide', 'Now Playing · wide artwork', player(artwork: shaped.wide)),
    (
      'n04_white',
      'Now Playing · very bright cover',
      player(artwork: shaped.white),
    ),
    (
      'n05_typographic',
      'Now Playing · cover with lettering',
      player(artwork: shaped.typographic),
    ),
    ('n06_no_artwork', 'Now Playing · no artwork', player()),
    (
      'n07_long_credits',
      'Now Playing · long title and credits',
      player(
        artwork: art.cover('hue_0'),
        title: 'An Unusually Long Song Title (Extended Night Version)',
        artist: 'Ayo Nova feat. Kemi Ade, The Long Fixture Ensemble & Sol',
      ),
    ),
    (
      'n08_small',
      'Now Playing · 360x780',
      player(artwork: cool, device: small),
    ),
    (
      'n09_large',
      'Now Playing · 412x915',
      player(artwork: cool, device: LabDevice.large),
    ),
    (
      'n10_small_text13',
      'Now Playing · 360x780 text 1.3',
      player(artwork: cool, device: small.withText(1.3)),
    ),
    (
      'n11_text20',
      'Now Playing · text 2.0',
      player(artwork: cool, device: LabDevice.s26.withText(2.0)),
    ),
    (
      'n12_high_contrast',
      'Now Playing · High contrast',
      player(artwork: cool, spec: highContrast),
    ),
    (
      'n13_low_effects',
      'Now Playing · Low effects',
      player(artwork: cool, spec: lowEffects),
    ),
    (
      'n14_voltage',
      'Now Playing · Voltage',
      player(artwork: cool, spec: voltage),
    ),
    (
      'n15_daylight',
      'Now Playing · Daylight',
      player(artwork: art.cover('warm'), spec: daylight),
    ),
    (
      'n16_mini_player',
      'Mini-player (before opening)',
      player(artwork: cool, open: false),
    ),
    (
      'n17_collapse_drag',
      'Now Playing · dragged down halfway',
      (tester) async {
        await _pumpPlayer(tester, track: _track(artworkPath: cool));
        final start = tester.getCenter(_key('now-playing-artwork'));
        final gesture = await tester.startGesture(start);
        await gesture.moveBy(const Offset(0, 24));
        await tester.pump();
        await gesture.moveBy(const Offset(0, 240));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        return () async {
          await gesture.moveBy(const Offset(0, -264));
          await gesture.up();
          await settleLab(tester);
        };
      },
    ),
    (
      's01_artist_studio',
      'Artist Studio',
      studio(
        (t) => _pumpArtistStudio(
          t,
          banner: art.banner(LabVariant.cool),
          portrait: art.portrait(LabVariant.cool),
        ),
      ),
    ),
    (
      's02_artist_studio_scrolled',
      'Artist Studio · scrolled',
      studio(
        (t) => _pumpArtistStudio(
          t,
          banner: art.banner(LabVariant.cool),
          portrait: art.portrait(LabVariant.cool),
        ),
        scroll: 900,
      ),
    ),
    (
      's03_artist_studio_no_art',
      'Artist Studio · no artwork',
      studio((t) => _pumpArtistStudio(t)),
    ),
    (
      's04_artist_studio_text20',
      'Artist Studio · 360x780 text 2.0',
      studio(
        (t) => _pumpArtistStudio(
          t,
          banner: art.banner(LabVariant.warm),
          portrait: art.portrait(LabVariant.warm),
          device: small.withText(2.0),
        ),
      ),
    ),
    (
      's05_artist_studio_high_contrast',
      'Artist Studio · High contrast',
      studio(
        (t) => _pumpArtistStudio(
          t,
          banner: art.banner(LabVariant.cool),
          portrait: art.portrait(LabVariant.cool),
          spec: highContrast,
        ),
      ),
    ),
    (
      's06_release_details',
      'Release Studio · shared details',
      studio(
        (t) =>
            _pumpReleaseStudio(t, standard: cool, deluxe: art.cover('hue_0')),
      ),
    ),
    (
      's07_release_tracklist',
      'Release Studio · tracklist',
      studio(
        (t) => _pumpReleaseStudio(
          t,
          standard: cool,
          deluxe: art.cover('hue_0'),
          section: ReleaseStudioSection.tracklist,
        ),
        scroll: 300,
      ),
    ),
    (
      's08_release_editions',
      'Release Studio · editions',
      studio(
        (t) => _pumpReleaseStudio(
          t,
          standard: cool,
          deluxe: art.cover('hue_0'),
          section: ReleaseStudioSection.editions,
        ),
      ),
    ),
    (
      's09_release_artwork',
      'Release Studio · artwork',
      studio(
        (t) => _pumpReleaseStudio(
          t,
          standard: shaped.tall,
          section: ReleaseStudioSection.artwork,
        ),
      ),
    ),
    (
      's10_release_text20',
      'Release Studio · 360x780 text 2.0',
      studio(
        (t) => _pumpReleaseStudio(
          t,
          standard: cool,
          deluxe: art.cover('hue_0'),
          section: ReleaseStudioSection.tracklist,
          device: small.withText(2.0),
        ),
      ),
    ),
    (
      's11_release_voltage',
      'Release Studio · Voltage, bright cover',
      studio(
        (t) => _pumpReleaseStudio(t, standard: shaped.white, spec: voltage),
      ),
    ),
    ('s12_track_studio', 'Track Studio', studio((t) => _pumpTrackStudio(t))),
    (
      's13_track_studio_scrolled',
      'Track Studio · scrolled',
      studio((t) => _pumpTrackStudio(t), scroll: 900),
    ),
    (
      's14_track_studio_signal',
      'Track Studio · Sonus Signal, text 1.3',
      studio(
        (t) => _pumpTrackStudio(
          t,
          spec: signal,
          device: LabDevice.s26.withText(1.3),
        ),
      ),
    ),
  ];

  group('B6 player and Studios lab', () {
    for (final (name, caption, run) in cases) {
      testWidgets(name, (tester) async {
        // Real soft shadows, as on a device: flutter_test draws them
        // unblurred by default.
        debugDisableShadows = false;
        try {
          final finish = await run(tester);
          await _record(tester, name, caption);
          await finish?.call();
        } finally {
          debugDisableShadows = true;
        }
      });
    }
  });
}

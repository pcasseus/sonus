// Render evidence for the 2026-12-09 Tracks refinement (area "tracks"):
// today's Tracks page (each song in its own rounded tile, "before") beside
// the opt-in proposals: flat rows with hairlines as Sonus 100, the line
// across the row ("lined") or starting under the text ("inset"), both with
// the sort field's label inside the field.
//
// The real AppShellPage, PlaybackHost, header, mini-player and dock around
// the real TracksPage over a fixture library; one song is current (paused,
// so its bars are still) and the selection scenes select two songs. Other
// destinations are plain stand-ins.
//
// Covers: real images from --dart-define=SONUS_EVIDENCE_ART=<folder> (local
// only, never committed); generated artwork otherwise. The theme is the
// owner's phone: Y2K Replay with Editorial typography.
//
// Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden, and it asserts only that nothing throws or overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/core/design/widgets/sonus_track_tile.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/pages/tracks_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_service.dart';

import '../features/library/presentation/pages/library_page_test.dart'
    as library_fixtures;
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _artDir = String.fromEnvironment('SONUS_EVIDENCE_ART');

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
  'album_life_support',
  'album_locket_deluxe',
  'album_so_close_to_what_deluxe',
];

String? _cover(BaselineArtworkFiles art, int i) =>
    _real(_albumNames[i % _albumNames.length]) ?? art.coverFor(i);

// Fictional songs, in title order, starting under "#".
const List<String> _titles = [
  '17 Summers',
  'Afterglow',
  'Angel Glass',
  'Bittersweet Static',
  'City Rain',
  'Copper Moon',
  'Daylight Saving',
  'Echo Park',
  'Gold Line',
  'Harbour Lights',
  'Low Tide',
  'Midnight Drive',
  'Neon Garden',
  'Northern Lights',
  'Paper Suns',
  'Quiet Machines',
  'Satellite',
  'Silver Lining',
  'Velvet Hours',
  'Wildflower',
  'Zero Gravity',
];

/// The current song (paused) and the songs selected in selection scenes.
const int _playing = 2;
const List<int> _selected = [3, 5];

/// A blacklisted song (its "Blacklisted" status line shows).
const int _blocked = 7;

/// A song with long featured credits (the supporting line truncates).
const int _featured = 4;

String _songId(int i) => 'song-$i';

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
      durationSeconds: 151 + i * 7,
      isSingle: false,
      featuredArtists: i == _featured
          ? const ['Fixture Guest Ensemble', 'Another Guest']
          : const [],
      dateAdded: DateTime.utc(2026, 9, 1),
      isAvailable: true,
      isSongBlocked: i == _blocked,
      filePath: 'C:/Music/${_songId(i)}.mp3',
      artworkPath: _cover(art, i),
    );

class _Variant {
  const _Variant(this.name, this.rowStyle, this.sortLabelInside);

  final String name;
  final SonusTrackTileStyle rowStyle;
  final bool sortLabelInside;
}

const List<_Variant> _variants = [
  _Variant('before', SonusTrackTileStyle.card, false),
  _Variant('lined', SonusTrackTileStyle.lined, true),
  _Variant('inset', SonusTrackTileStyle.linedInset, true),
];

Future<void> _pump(
  WidgetTester tester, {
  required _Variant variant,
  required Size size,
  required double ratio,
  double textScale = 1,
  bool highContrast = false,
}) async {
  final art = BaselineArtworkFiles.ensure();
  final library = BaselineLibrary(art);
  final tracks = [
    for (var i = 0; i < _titles.length; i++) _track(library, art, i),
  ];
  setDevice(tester, size: size, ratio: ratio);

  await tester.runAsync(() async {
    for (final path in {for (final t in tracks) ?t.artworkPath}) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });

  final current = tracks[_playing];
  final engine = FixtureEngine(
    PlaybackTrack(
      songId: current.songId,
      title: current.title,
      artistId: current.artistId,
      artistName: current.artistName,
      albumId: current.albumId,
      albumTitle: current.albumTitle,
      filePath: current.filePath!,
      duration: Duration(seconds: current.durationSeconds),
      artworkPath: current.artworkPath,
    ),
  );
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  addTearDown(engine.dispose);

  final spec = SonusAppearanceSpec(
    themeId: SonusThemeId.y2kReplay,
    typography: SonusTypographyPreset.editorial,
    highContrast: highContrast,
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
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: withRealRoboto(SonusThemeFactory.build(spec)),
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
          homeFullBleed: false,
          pageBuilder: (destination) => switch (destination) {
            AppDestination.tracks => TracksPage(
              rowStyle: variant.rowStyle,
              sortLabelInside: variant.sortLabelInside,
            ),
            _ => Center(child: Text('${destination.label} page')),
          },
        ),
      ),
    ),
  );
  await settleArtwork(tester);
  await _go(tester, AppDestination.tracks);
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

Finder get _vertical => find
    .descendant(
      of: find.byType(TracksPage),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            axisDirectionToAxis(w.axisDirection) == Axis.vertical,
      ),
    )
    .first;

Future<void> _scrollTracks(WidgetTester tester, double distance) async {
  await tester.timedDrag(
    _vertical,
    Offset(0, -distance),
    const Duration(milliseconds: 1400),
  );
  await _settle(tester);
}

/// Starts selection with a long press, then adds a second song.
Future<void> _select(WidgetTester tester) async {
  final first = byKey('track-${_songId(_selected[0])}');
  await tester.scrollUntilVisible(first, 80, scrollable: _vertical);
  await tester.longPress(first);
  await _settle(tester);
  final second = byKey('track-${_songId(_selected[1])}');
  await tester.scrollUntilVisible(second, 80, scrollable: _vertical);
  await tester.tap(second);
  await _settle(tester);
}

const Size _w360 = Size(360, 780);
const Size _w320 = Size(320, 700);

/// (name, size, ratio, text scale, High Contrast, then: rest/scroll/select).
const List<(String, Size, double, double, bool, String)> _scenes = [
  ('s26_t10', s26UltraSize, s26UltraRatio, 1.0, false, 'rest'),
  ('s26_t10_scrolled', s26UltraSize, s26UltraRatio, 1.0, false, 'scroll'),
  ('s26_t10_select', s26UltraSize, s26UltraRatio, 1.0, false, 'select'),
  ('s26_t13', s26UltraSize, s26UltraRatio, 1.3, false, 'rest'),
  ('s26_t20', s26UltraSize, s26UltraRatio, 2.0, false, 'rest'),
  ('s26_hc', s26UltraSize, s26UltraRatio, 1.0, true, 'rest'),
  ('s26_hc_select', s26UltraSize, s26UltraRatio, 1.0, true, 'select'),
  ('w360_t10', _w360, 3.0, 1.0, false, 'rest'),
  ('w360_t13', _w360, 3.0, 1.3, false, 'rest'),
  ('w360_t20', _w360, 3.0, 2.0, false, 'rest'),
  ('w320_t10', _w320, 3.0, 1.0, false, 'rest'),
  ('w320_t10_select', _w320, 3.0, 1.0, false, 'select'),
  ('w320_t20', _w320, 3.0, 2.0, false, 'rest'),
];

void main() {
  for (final variant in _variants) {
    for (final (scene, size, ratio, scale, highContrast, then) in _scenes) {
      testWidgets('tracks ${variant.name} $scene', (tester) async {
        await _pump(
          tester,
          variant: variant,
          size: size,
          ratio: ratio,
          textScale: scale,
          highContrast: highContrast,
        );
        switch (then) {
          case 'scroll':
            await _scrollTracks(tester, 420);
          case 'select':
            await _select(tester);
        }
        await _shot(tester, 'y2k__${scene}__${variant.name}');
      });
    }
  }
}

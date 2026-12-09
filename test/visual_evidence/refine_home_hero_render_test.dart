// Render evidence for the device-QA refinement of the Home hero artwork
// (2026-12-09, PROTOTYPE). The owner found the blurred extension above the
// Song's and the Album's square artwork (and the Artist's photo)
// artificial; this draws today's hero beside the opt-in
// [CoverHeroTreatment] options on the real Home (shell, floating controls,
// dock, mini-player and pager) at the S26 Ultra size, in the owner's
// theme (Y2K Replay, Editorial typography), as the device shots; renders go
// under <out>/y2k_replay_editorial/.
//
// Writes PNGs only when --dart-define=SONUS_EVIDENCE_OUT=<folder> is given;
// it is never a golden and asserts only that nothing overflows.
//
// Real covers are read, locally only, from
// --dart-define=SONUS_EVIDENCE_ART=<folder> (album_*.png, artist_*.png);
// without it every case uses the generated baseline artwork. Names and
// figures on the covers are fixture text.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_cover_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';

import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/homecoming/support/homecoming_playback_fakes.dart';
import '../features/library/presentation/pages/library_page_test.dart'
    as library_fixtures;
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _artFolder = String.fromEnvironment('SONUS_EVIDENCE_ART');

/// The art for [name] (a file in SONUS_EVIDENCE_ART), or the generated
/// [fallback].
String _art(String name, BaselineArtwork fallback) {
  if (_artFolder.isNotEmpty) {
    final file = File('$_artFolder/$name.png');
    if (file.existsSync()) return file.path;
  }
  return BaselineArtworkFiles.ensure().path(fallback);
}

class _Device {
  const _Device(this.name, this.size, this.ratio);

  final String name;
  final Size size;
  final double ratio;
}

/// The owner's phone: Y2K Replay with Editorial typography (as the device
/// shots).
const SonusAppearanceSpec _y2k = SonusAppearanceSpec(
  themeId: SonusThemeId.y2kReplay,
  typography: SonusTypographyPreset.editorial,
);
const SonusAppearanceSpec _y2kHighContrast = SonusAppearanceSpec(
  themeId: SonusThemeId.y2kReplay,
  typography: SonusTypographyPreset.editorial,
  highContrast: true,
);

/// The theme folder the renders are written under.
const String _theme = 'y2k_replay_editorial';

const _s26 = _Device('s26', s26UltraSize, s26UltraRatio);
const _narrow = _Device('360x780', Size(360, 780), 3.0);

/// One hero: which cover leads the issue (and is shown) and its art.
class _Case {
  const _Case(this.label, this.kind, this.build);

  final String label;
  final MagazineCoverKind kind;
  final MagazineCover Function() build;
}

final List<_Case> _artists = [
  _Case(
    'artist_chxrry',
    MagazineCoverKind.artist,
    () => artistCover(
      name: 'Chxrry',
      artworkPath: _art('artist_chxrry_header', BaselineArtwork.warmPortrait),
    ),
  ),
  _Case(
    'artist_realdimez',
    MagazineCoverKind.artist,
    () => artistCover(
      name: 'RealDimez',
      artworkPath: _art(
        'artist_realdimez_header',
        BaselineArtwork.coolPortrait,
      ),
    ),
  ),
  _Case(
    'artist_madison',
    MagazineCoverKind.artist,
    () => artistCover(
      name: 'Madison Beer',
      artworkPath: _art(
        'artist_madison_header',
        BaselineArtwork.neutralPortrait,
      ),
    ),
  ),
];

const _releases = [
  ('u_me_my_ego', 'U, Me & My Ego', 'Chxrry', 'R&B/Soul', 10),
  ('housewife', 'Housewife', 'Sonus Fixture', 'Pop', 12),
  ('locket', 'Locket', 'Madison Beer', 'Pop', 13),
  ('so_close_to_what', 'So Close To What', 'Tate McRae', 'Pop', 16),
  ('cowboy_carter', 'Cowboy Carter', 'Beyoncé', 'Country', 27),
  ('life_support', 'Life Support', 'Madison Beer', 'Pop', 14),
];

const _fallbacks = [
  BaselineArtwork.coolCover,
  BaselineArtwork.warmCover,
  BaselineArtwork.neutralCover,
];

final List<_Case> _albums = [
  for (final (i, (file, title, artist, genre, tracks)) in _releases.indexed)
    _Case(
      'album_$file',
      MagazineCoverKind.album,
      () => albumCover(
        id: 'album-$file',
        title: title,
        artistName: artist,
        genre: genre,
        trackCount: tracks,
        artworkPath: _art('album_$file', _fallbacks[i % 3]),
      ),
    ),
];

final List<_Case> _songs = [
  for (final (i, (file, title, artist, _, _)) in _releases.indexed)
    _Case(
      'song_$file',
      MagazineCoverKind.song,
      () => songCover(
        id: 'song-$file',
        // One long two-line title, as the device's song cover.
        title: i == 0 ? 'FTH (Thumb In Thumb Out)' : title,
        artistName: i == 0 ? 'RealDimez' : artist,
        streams: 13,
        peak: 5,
        weeksAtOne: 0,
        length: const Duration(minutes: 2, seconds: 5),
        artworkPath: _art('album_$file', _fallbacks[i % 3]),
      ),
    ),
];

const Map<CoverHeroTreatment, String> _options = {
  CoverHeroTreatment.blurExtension: '0_current',
  CoverHeroTreatment.enlargedFill: 'A_enlarged_fill',
  CoverHeroTreatment.tonalField: 'B_tonal_field',
  CoverHeroTreatment.topAnchored: 'C_top_anchored',
};

final List<String> _report = [];

Future<void> _pump(
  WidgetTester tester, {
  required _Case lead,
  required _Device device,
  SonusAppearanceSpec spec = _y2k,
  double textScale = 1,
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
  final engine = FixtureEngine(library.playingTrack);
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  addTearDown(engine.dispose);

  // The issue's usual order (Artist, Song, Album), the case's cover in its
  // kind's place; the pager is then turned to it.
  final covers = <MagazineCover>[
    lead.kind == MagazineCoverKind.artist ? lead.build() : _artists[0].build(),
    lead.kind == MagazineCoverKind.song ? lead.build() : _songs[3].build(),
    lead.kind == MagazineCoverKind.album ? lead.build() : _albums[0].build(),
  ];
  // Measure every cover's artwork in real time first (the shares of its
  // width the covers show), so no first decode times out in the test's
  // fake time and the renders use the real measurements.
  await tester.runAsync(() async {
    for (final cover in covers) {
      final path = (cover as RankedMagazineCover).subject.artworkPath;
      if (path == null) continue;
      for (final share in const [1.0, 0.6, 0.65, 0.7]) {
        await CoverArtworkInsights.shared.analyse(path, visibleWidth: share);
      }
    }
  });
  final sources = HomePageSources()..issue = issueOf(covers);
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
            _ => Center(child: Text('${destination.label} page')),
          },
        ),
      ),
    ),
  );
  await settleArtwork(tester);
  final index = switch (lead.kind) {
    MagazineCoverKind.song => 1,
    MagazineCoverKind.album => 2,
    _ => 0,
  };
  if (index > 0) {
    tester
        .state<MagazineCoverPagerState>(find.byType(MagazineCoverPager))
        .showCover(index);
    await tester.pump(const Duration(seconds: 2));
  }
  // The artwork's measurements arrive after the first frames.
  await settleArtwork(tester);
}

Future<void> _shot(WidgetTester tester, String folder, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_out/$_theme/$folder/$name.png')
      ..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _render(
  WidgetTester tester,
  CoverHeroTreatment option,
  _Case lead,
  String folder, {
  _Device device = _s26,
  SonusAppearanceSpec spec = _y2k,
  double textScale = 1,
  String suffix = '',
}) async {
  final shipped = MagazineCoverView.debugHeroTreatment;
  MagazineCoverView.debugHeroTreatment = option;
  final lines = <String>{};
  MagazineCoverView.debugHeroReport = lines.add;
  try {
    await _pump(
      tester,
      lead: lead,
      device: device,
      spec: spec,
      textScale: textScale,
    );
    final name = '${lead.label}__${_options[option]}$suffix';
    await _shot(tester, folder, name);
    final mine = lines.where((l) => l.startsWith(lead.kind.name)).toList();
    _report.add(
      '$folder/$name: ${mine.isEmpty ? '(today\'s drawing)' : mine.last}',
    );
  } finally {
    MagazineCoverView.debugHeroTreatment = shipped;
    MagazineCoverView.debugHeroReport = null;
  }
}

void main() {
  tearDownAll(() {
    if (_out.isEmpty) return;
    File('$_out/geometry.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('${_report.join('\n')}\n');
  });

  for (final option in _options.keys) {
    for (final lead in [..._artists, ..._songs, ..._albums]) {
      testWidgets('${_options[option]} ${lead.label}: S26 hero', (
        tester,
      ) async {
        await _render(tester, option, lead, 's26');
      });
    }
  }

  // Accessibility and small screens: every option on one cover of each
  // kind.
  final a11y = [_artists[0], _songs[3], _albums[0]];
  for (final option in _options.keys) {
    for (final lead in a11y) {
      testWidgets('${_options[option]} ${lead.label}: text, contrast, 360', (
        tester,
      ) async {
        await _render(
          tester,
          option,
          lead,
          'a11y',
          textScale: 1.3,
          suffix: '__text1.3',
        );
        await _render(
          tester,
          option,
          lead,
          'a11y',
          textScale: 2,
          suffix: '__text2',
        );
        await _render(
          tester,
          option,
          lead,
          'a11y',
          spec: _y2kHighContrast,
          suffix: '__high_contrast',
        );
        await _render(
          tester,
          option,
          lead,
          'a11y',
          device: _narrow,
          suffix: '__360x780',
        );
      });
    }
  }
}

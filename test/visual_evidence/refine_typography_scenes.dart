// Scenes for the Profile Title Typography evidence: the Artist Profile
// (Madison Beer, Tate McRae), the Album/Release Profile (locket Standard
// and Deluxe, Housewife) and Song Stats, on the owner's appearance (Y2K
// Replay, Editorial typography, Bold text) in real faces, over the real
// covers when SONUS_EVIDENCE_ART names a local folder of them (generated
// artwork otherwise).
//
// Uses only APIs that exist at 53492e2, so the parity render can run the
// same scenes on the baseline: [wrap] adds anything newer around the app.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/features/account/presentation/scopes/account_scope.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/album_edition_track_ordering_service.dart';
import 'package:sonus_next/features/library/application/services/album_profile_editing_service.dart';
import 'package:sonus_next/features/library/application/services/artist_creation_service.dart';
import 'package:sonus_next/features/library/application/services/external_metadata_application_service.dart';
import 'package:sonus_next/features/library/application/services/external_metadata_proposal_service.dart';
import 'package:sonus_next/features/library/application/services/metadata_provider.dart';
import 'package:sonus_next/features/library/application/services/song_block_service.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/pages/album_profile_page.dart';
import 'package:sonus_next/features/library/presentation/pages/artist_profile_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_models.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_service.dart';
import 'package:sonus_next/features/song_stats/presentation/song_stats_page.dart';

import '../features/library/presentation/pages/album_profile_page_test.dart'
    as album_base;
import '../features/library/presentation/pages/artist_profile_page_test.dart'
    as artist_base;
import '../support/device_faithful_theme.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String evidenceOut = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _art = String.fromEnvironment('SONUS_EVIDENCE_ART');

/// Wraps the app with what a scene adds (a title style repository).
typedef SceneWrap = Widget Function(Widget app);

/// The screen, text size and contrast a scene is drawn at.
class SceneCondition {
  const SceneCondition(
    this.name, {
    this.size = s26UltraSize,
    this.ratio = s26UltraRatio,
    this.textScale = 1,
    this.highContrast = false,
  });

  final String name;
  final Size size;
  final double ratio;
  final double textScale;
  final bool highContrast;
}

const List<SceneCondition> sceneConditions = [
  SceneCondition('s26_text1.0'),
  SceneCondition('s26_text1.3', textScale: 1.3),
  SceneCondition('s26_text2.0', textScale: 2),
  SceneCondition('s26_high_contrast', highContrast: true),
  SceneCondition(
    'w320_text1.3',
    size: Size(320, 720),
    ratio: 3,
    textScale: 1.3,
  ),
];

String evidenceArtwork(String name, BaselineArtwork fallback) {
  if (_art.isNotEmpty) {
    final file = File('$_art/$name.png');
    if (file.existsSync()) return file.path;
  }
  return BaselineArtworkFiles.ensure().path(fallback);
}

ThemeData sceneTheme({
  required bool highContrast,
  bool systemFallback = false,
}) {
  final theme = deviceFaithfulTheme(
    SonusAppearanceSpec(
      themeId: SonusThemeId.y2kReplay,
      typography: SonusTypographyPreset.editorial,
      boldText: true,
      highContrast: highContrast,
    ),
  );
  if (!systemFallback) return theme;
  // As Android does: characters a face lacks come from the system font
  // (the real Roboto here), never as empty boxes.
  return theme.copyWith(
    textTheme: theme.textTheme.apply(
      fontFamilyFallback: const [realRobotoFamily],
    ),
  );
}

TransitionBuilder sceneFrame(double textScale) =>
    (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale), boldText: true),
      child: child!,
    );

/// Artwork colours ready before the first frame, as on a warm device.
Future<void> warmPalette(WidgetTester tester, List<String?> paths) async {
  final brightness = sceneTheme(highContrast: false).brightness;
  await tester.runAsync(() async {
    for (final path in paths) {
      await SonusArtworkPalette.shared.colorsFor(path, brightness: brightness);
    }
  });
}

/// Lets real file reads and decoding finish.
Future<void> settleScene(WidgetTester tester) async {
  await tester.pumpAndSettle();
  for (var round = 0; round < 8; round++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Writes the screen to `<out>/<name>.png` (with SONUS_EVIDENCE_OUT) and
/// returns its RGBA pixels.
Future<Uint8List> captureScene(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  final element = tester.element(find.byType(MaterialApp).first);
  late Uint8List rgba;
  await tester.runAsync(() async {
    final image = await captureImage(element);
    rgba = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!.buffer.asUint8List();
    if (evidenceOut.isNotEmpty) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$evidenceOut/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    }
    image.dispose();
  });
  return rgba;
}

// ------------------------------------------------------------------ Artist

class ArtistScene {
  const ArtistScene(
    this.name, {
    required this.artistName,
    required this.header,
    required this.portrait,
    required this.covers,
  });

  final String name;
  final String artistName;
  final String header;
  final String portrait;
  final List<(String, String)> covers;
}

const madisonBeer = ArtistScene(
  'artist_madison_beer',
  artistName: 'Madison Beer',
  header: 'artist_madison_header',
  portrait: 'artist_madison_portrait',
  covers: [('locket', 'album_locket'), ('Life Support', 'album_life_support')],
);

const tateMcRae = ArtistScene(
  'artist_tate_mcrae',
  artistName: 'Tate McRae',
  header: 'artist_tate_header',
  portrait: 'artist_tate_portrait',
  covers: [
    ('So Close To What', 'album_so_close_to_what'),
    ('Housewife', 'album_housewife'),
  ],
);

Future<void> pumpArtistScene(
  WidgetTester tester,
  ArtistScene scene,
  SceneCondition condition, {
  SceneWrap? wrap,
  String? artistName,
  bool systemFallback = false,
}) async {
  setDevice(tester, size: condition.size, ratio: condition.ratio);
  final name = artistName ?? scene.artistName;
  final header = evidenceArtwork(scene.header, BaselineArtwork.warmPortrait);
  final portrait = evidenceArtwork(
    scene.portrait,
    BaselineArtwork.coolPortrait,
  );
  final covers = [
    for (final (_, file) in scene.covers)
      evidenceArtwork(file, BaselineArtwork.warmCover),
  ];
  await warmPalette(tester, [header, portrait, ...covers]);
  const titles = ['Opening', 'Yes Tonight', 'Glass Hours', 'Healthy Habit'];
  final tracks = [
    for (var i = 0; i < 6; i++)
      LibraryTrack(
        songId: 's$i',
        title: titles[i % titles.length],
        artistId: 'artist-1',
        artistName: name,
        albumId: 'album-${i % 2 + 1}',
        albumTitle: scene.covers[i % 2].$1,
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
        artworkPath: covers[i % 2],
      ),
  ];
  final repository = artist_base.FakeLibraryQueryRepository(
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
          title: scene.covers[i].$1,
          artistName: name,
          artworkPath: covers[i],
        ),
    ],
    tracks: tracks,
  );
  final app = artist_base.buildSubject(
    repository: repository,
    theme: sceneTheme(
      highContrast: condition.highContrast,
      systemFallback: systemFallback,
    ),
    appBuilder: sceneFrame(condition.textScale),
    home: ArtistProfilePage(artistId: 'artist-1', initialArtistName: name),
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(wrap == null ? app : wrap(app));
  await settleScene(tester);
}

// ------------------------------------------------------------------- Album

class ReleaseScene {
  const ReleaseScene(
    this.name,
    this.title,
    this.artist, {
    required this.standard,
    this.deluxe,
    this.openDeluxe = false,
  });

  final String name;
  final String title;
  final String artist;
  final String standard;
  final String? deluxe;
  final bool openDeluxe;
}

const locketStandard = ReleaseScene(
  'album_locket_standard',
  'locket',
  'Madison Beer',
  standard: 'album_locket',
  deluxe: 'album_locket_deluxe',
);
const locketDeluxe = ReleaseScene(
  'album_locket_deluxe',
  'locket',
  'Madison Beer',
  standard: 'album_locket',
  deluxe: 'album_locket_deluxe',
  openDeluxe: true,
);
const housewife = ReleaseScene(
  'album_housewife',
  'Housewife',
  'Tate McRae',
  standard: 'album_housewife',
);

Future<void> pumpReleaseScene(
  WidgetTester tester,
  ReleaseScene scene,
  SceneCondition condition, {
  SceneWrap? wrap,
}) async {
  setDevice(tester, size: condition.size, ratio: condition.ratio);
  final standard = evidenceArtwork(scene.standard, BaselineArtwork.warmCover);
  final deluxe = scene.deluxe == null
      ? null
      : evidenceArtwork(scene.deluxe!, BaselineArtwork.coolCover);
  await warmPalette(tester, [standard, deluxe]);
  const titles = [
    'Opening',
    'Yes Tonight',
    'Glass Hours',
    'For the Night Bus',
    'Bad Enough Weather',
    'Healthy Habit',
  ];
  final repository = album_base.FakeEditionAwareLibraryQueryRepository(
    album: album_base.createAlbum(
      title: scene.title,
      artistName: scene.artist,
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
          title: '${scene.title} (deluxe)',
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
              artistName: scene.artist,
              albumEditionId: edition,
              trackNumber: i + 1,
              durationSeconds: 150 + i * 23,
            ),
        ],
    },
  );
  final app = MultiProvider(
    providers: [
      Provider<SongBlockService?>.value(value: null),
      Provider<MetadataProvider?>.value(value: null),
      Provider<ExternalMetadataApplicationService?>.value(value: null),
      Provider<ExternalMetadataProposalService?>.value(value: null),
      Provider<LibraryQueryRepository?>.value(value: repository),
      Provider<PlaybackCoordinator?>.value(value: null),
      Provider<AlbumProfileEditingService?>.value(value: null),
      Provider<AlbumEditionTrackOrderingService?>.value(value: null),
      Provider<TrackProfileEditingService?>.value(value: null),
      Provider<ArtistCreationService?>.value(value: null),
    ],
    child: AccountScope(
      repository: null,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: Duration.zero,
        theme: sceneTheme(highContrast: condition.highContrast),
        builder: sceneFrame(condition.textScale),
        home: AlbumProfilePage(
          albumId: 'album-1',
          initialAlbumTitle: scene.title,
          initialEditionId: scene.openDeluxe ? 'edition-deluxe' : null,
        ),
      ),
    ),
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(wrap == null ? app : wrap(app));
  await settleScene(tester);
}

// -------------------------------------------------------------- Song Stats

const String songSceneName = 'song_stats_sports_car';

LibraryTrack songSceneTrack() => LibraryTrack(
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
  artworkPath: evidenceArtwork(
    'album_so_close_to_what',
    BaselineArtwork.warmPortrait,
  ),
);

class _SongLoader implements SongStatsLoader {
  _SongLoader(this.stats);
  final SongStats stats;

  @override
  Future<SongStats> load(String songId) async => stats;
}

Future<void> pumpSongScene(
  WidgetTester tester,
  SceneCondition condition, {
  SceneWrap? wrap,
}) async {
  setDevice(tester, size: condition.size, ratio: condition.ratio);
  final track = songSceneTrack();
  await warmPalette(tester, [track.artworkPath]);
  final stats = SongStats(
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
  );
  final app = Provider<PlaybackCoordinator?>.value(
    value: null,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: Duration.zero,
      theme: sceneTheme(highContrast: condition.highContrast),
      builder: sceneFrame(condition.textScale),
      home: SongStatsPage(
        songId: track.songId,
        loader: _SongLoader(stats),
        now: () => DateTime.utc(2026, 12, 9, 12),
      ),
    ),
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(wrap == null ? app : wrap(app));
  await settleScene(tester);
}

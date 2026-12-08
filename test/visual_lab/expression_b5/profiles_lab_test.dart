// App Update 1.5 Expression, Checkpoint B5: before/after evidence for the
// immersive Artist and Album Profiles.
//
// Renders the real profiles (generated artwork only: the repository is
// public) across artwork kinds, fallbacks, screen sizes, text sizes and
// themes, with the bundled Expression fonts.
//
//   --dart-define=SONUS_LAB_OUT=<new folder>     writes one PNG per case
//   --dart-define=SONUS_LAB_BEFORE=<folder>      also writes side-by-side
//                                                 before/after boards
//
// Nothing is written without SONUS_LAB_OUT; the cases then still pump
// every profile once, as a smoke check.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/pages/album_profile_page.dart';
import 'package:sonus_next/features/library/presentation/pages/artist_profile_page.dart';

import '../../features/library/presentation/pages/album_profile_page_test.dart'
    as album_base;
import '../../features/library/presentation/pages/artist_profile_page_test.dart'
    as artist_base;
import '../../support/bundled_fonts.dart';
import '../../support/device_layout.dart';
import '../../visual_baselines/support/generated_artwork.dart';
import '../support/lab_board.dart';
import '../support/lab_harness.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const String _before = String.fromEnvironment('SONUS_LAB_BEFORE');

/// The B5 artwork the shared lab set lacks: covers of other shapes and
/// kinds (spec 11.1).
class _B5Art {
  _B5Art._(this.tall, this.white, this.typographic, this.wide);

  static _B5Art? _instance;

  static _B5Art ensure() {
    final existing = _instance;
    if (existing != null) return existing;
    final dir = Directory.systemTemp.createTempSync('sonus_b5_lab_art');
    String write(
      String name,
      int w,
      int h,
      (int, int, int) Function(double, double) at,
    ) {
      final rgb = Uint8List(w * h * 3);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final (r, g, b) = at(x / (w - 1), y / (h - 1));
          final i = (y * w + x) * 3;
          rgb[i] = r;
          rgb[i + 1] = g;
          rgb[i + 2] = b;
        }
      }
      final file = File('${dir.path}${Platform.pathSeparator}$name.png')
        ..writeAsBytesSync(encodePngRgb(w, h, rgb), flush: true);
      return file.path;
    }

    int c(double v) => (v.clamp(0.0, 1.0) * 255).round();
    return _instance = _B5Art._(
      // A portrait-shaped promotional image: a figure on a dusk gradient.
      write('tall', 240, 360, (x, y) {
        final d = math.sqrt(
          math.pow(x - 0.5, 2) + math.pow((y - 0.42) * 0.8, 2),
        );
        final figure = d < 0.2 ? 1.0 : 0.0;
        return (
          c(0.12 + 0.7 * y * (1 - figure) + 0.85 * figure),
          c(0.08 + 0.25 * y * (1 - figure) + 0.62 * figure),
          c(0.30 + 0.2 * (1 - y) * (1 - figure) + 0.5 * figure),
        );
      }),
      // A minimalist, almost white cover with one small mark.
      write('white', 300, 300, (x, y) {
        final mark = (x - 0.5).abs() < 0.06 && (y - 0.62).abs() < 0.06;
        return mark
            ? (24, 24, 28)
            : (c(0.97 - 0.03 * y), c(0.96 - 0.03 * y), c(0.94));
      }),
      // A dark cover with its title set in the artwork.
      write('typographic', 300, 300, (x, y) {
        final band = y > 0.12 && y < 0.3 && x > 0.1 && x < 0.9;
        final letters = band && ((x * 14).floor().isEven || y > 0.24);
        return letters
            ? (238, 214, 120)
            : (c(0.06 + 0.1 * y), c(0.05), c(0.08 + 0.05 * x));
      }),
      // A wide, cinematic banner-shaped image.
      write('wide', 480, 270, (x, y) {
        final sun =
            math.sqrt(math.pow(x - 0.7, 2) + math.pow(y - 0.45, 2)) < 0.14;
        return sun
            ? (250, 220, 160)
            : (c(0.1 + 0.5 * (1 - y)), c(0.25 * (1 - y)), c(0.3 + 0.3 * y));
      }),
    );
  }

  final String tall;
  final String white;
  final String typographic;
  final String wide;
}

/// The theme with the bundled Expression faces; only roles left on the
/// platform face (Roboto, square in the test runner) take real Roboto.
ThemeData _theme(SonusAppearanceSpec spec) {
  final base = SonusThemeFactory.build(spec);
  TextStyle? fix(TextStyle? s) =>
      s == null || (s.fontFamily != null && s.fontFamily != 'Roboto')
      ? s
      : s.copyWith(fontFamily: realRobotoFamily);
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: fix(t.displayLarge),
      displayMedium: fix(t.displayMedium),
      displaySmall: fix(t.displaySmall),
      headlineLarge: fix(t.headlineLarge),
      headlineMedium: fix(t.headlineMedium),
      headlineSmall: fix(t.headlineSmall),
      titleLarge: fix(t.titleLarge),
      titleMedium: fix(t.titleMedium),
      titleSmall: fix(t.titleSmall),
      bodyLarge: fix(t.bodyLarge),
      bodyMedium: fix(t.bodyMedium),
      bodySmall: fix(t.bodySmall),
      labelLarge: fix(t.labelLarge),
      labelMedium: fix(t.labelMedium),
      labelSmall: fix(t.labelSmall),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: fix(base.appBarTheme.titleTextStyle),
    ),
  );
}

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

LibraryTrack _artistTrack(
  String id,
  String title,
  String albumId,
  String? art,
) => LibraryTrack(
  songId: id,
  title: title,
  artistId: 'artist-1',
  artistName: 'Ayo Nova',
  albumId: albumId,
  albumTitle: albumId == 'album-1' ? 'Harbour Lights' : 'Paper Moons',
  albumEditionId: 'edition-$albumId',
  albumEditionTitle: 'Standard',
  albumEditionType: AlbumEditionType.values.first,
  trackNumber: 1,
  durationSeconds: 200,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime(2026, 1, 1),
  filePath: '/music/$id.mp3',
  isAvailable: true,
  artworkPath: art,
);

/// Illustrative artist: a banner, a portrait, two releases, ranked songs.
Future<void> _pumpArtist(
  WidgetTester tester, {
  required String? banner,
  required String? portrait,
  required List<String?> covers,
  required String name,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  await tester.runAsync(() async {
    for (final path in [banner, portrait, ...covers]) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });
  const titles = [
    'Glass Hours',
    'Slow Static',
    'Velvet Signal',
    'Northern Window',
    'Little Earthquake Season',
    'Harbour Song',
    'Paper Moon',
  ];
  final tracks = [
    for (var i = 0; i < titles.length; i++)
      _artistTrack(
        's$i',
        titles[i],
        i < 4 ? 'album-1' : 'album-2',
        covers.isEmpty ? null : covers[(i < 4 ? 0 : 1) % covers.length],
      ),
  ];
  final repository = artist_base.FakeLibraryQueryRepository(
    artist: artist_base.createArtist(
      name: name,
      headerArtworkPath: banner,
      topArtistsArtworkPath: portrait,
      albumCount: 2,
      songCount: tracks.length,
    ),
    albums: [
      artist_base.createAlbum(
        albumId: 'album-1',
        title: 'Harbour Lights',
        artistName: name,
        artworkPath: covers.isEmpty ? null : covers[0],
      ),
      artist_base.createAlbum(
        albumId: 'album-2',
        title: 'Paper Moons',
        artistName: name,
        artworkPath: covers.isEmpty ? null : covers[1 % covers.length],
      ),
    ],
    tracks: tracks,
  );
  final plays = artist_base.FakeQualifiedPlayRepository([
    for (var i = 0; i < tracks.length; i++)
      for (var n = 0; n < 9 - i; n++)
        artist_base.qualifiedPlay(
          tracks[i].songId,
          albumId: tracks[i].albumId,
          at: DateTime.utc(2026, 1, 1 + n),
        ),
  ]);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    artist_base.buildSubject(
      repository: repository,
      qualifiedPlays: plays,
      theme: _theme(spec),
      appBuilder: (context, child) => _frame(context, child, device.textScale),
      home: ArtistProfilePage(artistId: 'artist-1', initialArtistName: name),
    ),
  );
  await _pushOnTop(
    tester,
    ArtistProfilePage(artistId: 'artist-1', initialArtistName: name),
  );
}

/// Illustrative album: Standard (two discs, a featured artist) and
/// Deluxe; or one edition with sparse metadata.
Future<void> _pumpAlbum(
  WidgetTester tester, {
  required String? standard,
  String? deluxe,
  bool single = false,
  bool sparse = false,
  String title = 'Harbour Lights',
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  await tester.runAsync(() async {
    for (final path in [standard, deluxe]) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });
  const titles = [
    'Harbour Theme',
    'Yes Tonight',
    'Glass Hours',
    'For the Night Bus',
    'Bad Enough Weather',
    'Healthy Habit',
  ];
  final date = sparse ? null : DateTime(2026, 1, 16);
  final genre = sparse ? null : 'Pop';
  final repository = album_base.FakeEditionAwareLibraryQueryRepository(
    album: album_base.createAlbum(
      title: title,
      artistName: 'Ayo Nova',
      primaryEditionId: 'edition-standard',
      primaryEditionTitle: 'Standard',
      releaseDate: date,
      genre: genre,
      trackCount: 6,
    ),
    editions: [
      album_base.createLibraryEdition(
        editionId: 'edition-standard',
        title: 'Standard',
        type: AlbumEditionType.standard,
        isPrimary: true,
        releaseDate: date,
        genre: genre,
        artworkPath: standard,
      ),
      if (!single)
        album_base.createLibraryEdition(
          editionId: 'edition-deluxe',
          title: '$title Deluxe',
          type: AlbumEditionType.deluxe,
          releaseDate: DateTime(2026, 6, 20),
          genre: genre,
          artworkPath: deluxe,
        ),
    ],
    editionTracks: {
      'edition-standard': [
        for (var i = 0; i < titles.length; i++)
          album_base.createTrack(
            songId: 's$i',
            title: titles[i],
            artistName: 'Ayo Nova',
            albumEditionId: 'edition-standard',
            trackNumber: sparse ? i + 1 : i % 3 + 1,
            discNumber: sparse ? 1 : (i < 3 ? 1 : 2),
            durationSeconds: 150 + i * 23,
            featuredArtists: i == 1 ? const ['Kemi Ade'] : const [],
          ),
      ],
      if (!single)
        'edition-deluxe': [
          for (var i = 0; i < 8; i++)
            album_base.createTrack(
              songId: 'd$i',
              title: i < titles.length ? titles[i] : 'Bonus Track ${i - 5}',
              artistName: 'Ayo Nova',
              albumEditionId: 'edition-deluxe',
              albumEditionTitle: '$title Deluxe',
              albumEditionType: AlbumEditionType.deluxe,
              trackNumber: i + 1,
              durationSeconds: 160 + i * 19,
            ),
        ],
    },
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    album_base.buildSubject(
      repository: repository,
      theme: _theme(spec),
      appBuilder: (context, child) => _frame(context, child, device.textScale),
    ),
  );
  await _pushOnTop(
    tester,
    const AlbumProfilePage(albumId: 'album-1', initialAlbumTitle: 'Album'),
  );
}

/// Opens [page] as a pushed route over the fixture's home, as the app
/// opens profiles, so the back control shows.
Future<void> _pushOnTop(WidgetTester tester, Widget page) async {
  await settleLab(tester);
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => page)));
  await settleLab(tester);
}

Future<void> _scroll(WidgetTester tester, String scrollKey, double to) async {
  if (to == 0) return;
  final state = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byKey(PageStorageKey<String>(scrollKey)),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  state.position.jumpTo(to.clamp(0.0, state.position.maxScrollExtent));
  await tester.pump();
  await settleLab(tester);
}

Future<void> _selectDeluxe(WidgetTester tester) async {
  final segmented = find.descendant(
    of: find.byKey(
      const ValueKey<String>('album-profile-edition-segmented-button'),
    ),
    matching: find.text('Deluxe'),
  );
  final chip = find.byKey(
    const ValueKey<String>('album-profile-edition-choice-edition-deluxe'),
  );
  final target = segmented.evaluate().isNotEmpty ? segmented : chip;
  await tester.ensureVisible(target.first);
  await tester.pump();
  await tester.tap(target.first);
  await settleLab(tester);
  await _scroll(tester, 'album-profile-scroll', 0.0001);
}

/// Writes the capture as `<out>/<name>.png` and, with a before folder,
/// a before/after board in `<out>/compare/`.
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
  await writeBoard(tester, '$_out/compare/$name.png', 'B5 · $caption', [
    [
      if (before != null) BoardCell('Before (666d7f3)', before),
      BoardCell('After (B5)', image),
    ],
  ], cellHeight: 1248);
}

typedef _Case = (String, String, Future<void> Function(WidgetTester));

void main() {
  setUpAll(() async {
    await loadBaselineFonts();
    await loadBundledSonusFonts();
  });

  final art = LabArtworkFiles.ensure();
  final b5 = _B5Art.ensure();
  final releases = [art.cover('cool'), art.cover('hue_0')];
  const small = LabDevice.small;

  Future<void> Function(WidgetTester) artist({
    String? banner,
    String? portrait,
    List<String?>? covers,
    String name = 'Ayo Nova',
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    LabDevice device = LabDevice.s26,
    double scroll = 0,
  }) => (tester) async {
    await _pumpArtist(
      tester,
      banner: banner,
      portrait: portrait,
      covers: covers ?? releases,
      name: name,
      spec: spec,
      device: device,
    );
    await _scroll(tester, 'artist-profile-scroll', scroll);
  };

  Future<void> Function(WidgetTester) album({
    String? standard,
    String? deluxe,
    bool single = false,
    bool sparse = false,
    bool selectDeluxe = false,
    String title = 'Harbour Lights',
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    LabDevice device = LabDevice.s26,
    double scroll = 0,
  }) => (tester) async {
    await _pumpAlbum(
      tester,
      standard: standard,
      deluxe: deluxe,
      single: single,
      sparse: sparse,
      title: title,
      spec: spec,
      device: device,
    );
    if (selectDeluxe) await _selectDeluxe(tester);
    await _scroll(tester, 'album-profile-scroll', scroll);
  };

  final cool = art.banner(LabVariant.cool);
  final std = art.cover('cool');
  final dlx = art.cover('warm');
  const daylight = SonusAppearanceSpec(themeId: SonusThemeId.daylight);
  const voltage = SonusAppearanceSpec(themeId: SonusThemeId.voltage);
  const signal = SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal);
  const contrast = SonusAppearanceSpec(highContrast: true);
  const lowEffects = SonusAppearanceSpec(lowEffects: true);

  final List<_Case> cases = [
    // Artist Profile.
    (
      'a01_cool_top',
      'Artist · cool banner',
      artist(banner: cool, portrait: art.portrait(LabVariant.cool)),
    ),
    (
      'a02_cool_scrolled',
      'Artist · scrolled 520',
      artist(
        banner: cool,
        portrait: art.portrait(LabVariant.cool),
        scroll: 520,
      ),
    ),
    (
      'a03_cool_deep',
      'Artist · scrolled 1100',
      artist(
        banner: cool,
        portrait: art.portrait(LabVariant.cool),
        scroll: 1100,
      ),
    ),
    (
      'a04_warm_top',
      'Artist · warm banner',
      artist(
        banner: art.banner(LabVariant.warm),
        portrait: art.portrait(LabVariant.warm),
      ),
    ),
    (
      'a05_neutral_top',
      'Artist · neutral banner',
      artist(
        banner: art.banner(LabVariant.neutral),
        portrait: art.portrait(LabVariant.neutral),
      ),
    ),
    (
      'a06_bright_top',
      'Artist · near-white banner',
      artist(
        banner: art.banner(LabVariant.bright),
        portrait: art.portrait(LabVariant.bright),
      ),
    ),
    (
      'a07_portrait_only',
      'Artist · portrait only',
      artist(portrait: art.portrait(LabVariant.warm)),
    ),
    ('a08_release_only', 'Artist · release artwork only', artist()),
    ('a09_no_artwork', 'Artist · no artwork', artist(covers: const [])),
    (
      'a10_long_name',
      'Artist · long name',
      artist(banner: cool, name: 'The Extraordinarily Long-Named Orchestra'),
    ),
    (
      'a11_small_text13',
      'Artist · 360x780 text 1.3',
      artist(banner: cool, device: small.withText(1.3)),
    ),
    (
      'a12_small_text20',
      'Artist · 360x780 text 2.0',
      artist(banner: cool, device: small.withText(2.0)),
    ),
    (
      'a13_small_text20_scrolled',
      'Artist · 360x780 text 2.0 scrolled',
      artist(banner: cool, device: small.withText(2.0), scroll: 700),
    ),
    (
      'a14_daylight',
      'Artist · Daylight theme',
      artist(banner: cool, spec: daylight),
    ),
    (
      'a15_voltage',
      'Artist · Voltage (upper-case display)',
      artist(banner: art.banner(LabVariant.warm), spec: voltage),
    ),
    ('a16_signal', 'Artist · Sonus Signal', artist(banner: cool, spec: signal)),
    (
      'a17_high_contrast',
      'Artist · High contrast',
      artist(banner: cool, spec: contrast),
    ),
    (
      'a18_low_effects',
      'Artist · Low effects',
      artist(banner: cool, spec: lowEffects),
    ),
    (
      'a19_large_phone',
      'Artist · 412x915',
      artist(banner: art.banner(LabVariant.warm), device: LabDevice.large),
    ),
    // Album Profile.
    ('b01_cool_top', 'Album · cool cover', album(standard: std, deluxe: dlx)),
    (
      'b02_cool_scrolled',
      'Album · scrolled 420',
      album(standard: std, deluxe: dlx, scroll: 420),
    ),
    (
      'b03_cool_deep',
      'Album · scrolled 900',
      album(standard: std, deluxe: dlx, scroll: 900),
    ),
    (
      'b04_deluxe',
      'Album · Deluxe selected',
      album(standard: std, deluxe: dlx, selectDeluxe: true),
    ),
    (
      'b05_neutral',
      'Album · neutral cover',
      album(standard: art.cover('neutral'), deluxe: dlx),
    ),
    (
      'b06_white',
      'Album · minimalist near-white cover',
      album(standard: b5.white, single: true),
    ),
    (
      'b07_tall',
      'Album · portrait-shaped artwork',
      album(standard: b5.tall, single: true),
    ),
    (
      'b08_wide',
      'Album · wide artwork',
      album(standard: b5.wide, single: true),
    ),
    (
      'b09_typographic',
      'Album · cover with set title',
      album(standard: b5.typographic, single: true),
    ),
    (
      'b10_no_artwork',
      'Album · no artwork',
      album(standard: null, single: true),
    ),
    (
      'b11_sparse',
      'Album · no date or genre',
      album(standard: art.cover('hue_1'), single: true, sparse: true),
    ),
    (
      'b12_long_title',
      'Album · long title',
      album(
        standard: art.cover('hue_2'),
        deluxe: dlx,
        title: 'Songs for the Longest Night of an Unreasonable Year',
      ),
    ),
    (
      'b13_small_text13',
      'Album · 360x780 text 1.3',
      album(standard: std, deluxe: dlx, device: small.withText(1.3)),
    ),
    (
      'b14_small_text20',
      'Album · 360x780 text 2.0',
      album(standard: std, deluxe: dlx, device: small.withText(2.0)),
    ),
    (
      'b15_small_text20_scrolled',
      'Album · 360x780 text 2.0 scrolled',
      album(
        standard: std,
        deluxe: dlx,
        device: small.withText(2.0),
        scroll: 800,
      ),
    ),
    (
      'b16_daylight',
      'Album · Daylight theme',
      album(standard: std, deluxe: dlx, spec: daylight),
    ),
    (
      'b17_voltage',
      'Album · Voltage (upper-case display)',
      album(standard: dlx, deluxe: std, spec: voltage),
    ),
    (
      'b18_high_contrast',
      'Album · High contrast',
      album(standard: std, deluxe: dlx, spec: contrast),
    ),
    (
      'b19_low_effects',
      'Album · Low effects',
      album(standard: std, deluxe: dlx, spec: lowEffects),
    ),
    (
      'b20_large_phone',
      'Album · 412x915',
      album(standard: art.cover('hue_0'), deluxe: dlx, device: LabDevice.large),
    ),
  ];

  group('B5 profiles lab', () {
    for (final (name, caption, run) in cases) {
      testWidgets(name, (tester) async {
        // Real soft shadows, as on a device: flutter_test draws them
        // unblurred by default, which reads as a hard slab under covers.
        debugDisableShadows = false;
        try {
          await run(tester);
          await _record(tester, name, caption);
        } finally {
          debugDisableShadows = true;
        }
      });
    }
  });
}

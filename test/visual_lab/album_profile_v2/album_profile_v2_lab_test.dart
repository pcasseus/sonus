// App Update 1.5 Expression, acceptance item 11: before/after evidence for
// Album Profile V2 (artwork as the page's environment).
//
// Renders the real Album Profile with generated artwork only (the
// repository is public): a Standard/Deluxe release whose editions have
// different covers and 11 vs 15 tracks, very bright and very dark covers,
// portrait and landscape artwork, a single, a long three-disc release, no
// artwork, 2x text, scrolled states (sticky controls), High contrast and
// Low effects, on the Galaxy S26 Ultra (384x832) and a 360x780 phone.
//
//   --dart-define=SONUS_EVIDENCE_OUT=<new folder>     one PNG per case
//   --dart-define=SONUS_EVIDENCE_BEFORE=<folder>      also before/after
//                                                      boards in compare/
//
// Nothing is written without SONUS_EVIDENCE_OUT; every case still pumps
// the page once, as a smoke check. Never a golden.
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
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';

import '../../features/library/presentation/pages/album_profile_page_test.dart'
    as album_base;
import '../../support/bundled_fonts.dart';
import '../../support/device_layout.dart';
import '../../visual_baselines/support/generated_artwork.dart';
import '../support/lab_board.dart';
import '../support/lab_harness.dart';
import '../support/lab_shaped_artwork.dart';
import 'photo_covers.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _before = String.fromEnvironment('SONUS_EVIDENCE_BEFORE');

/// Generated covers for this evidence set.
class _Art {
  _Art._(this.paths);

  static _Art? _instance;
  final Map<String, String> paths;

  String operator [](String name) => paths[name]!;

  static _Art ensure() {
    final existing = _instance;
    if (existing != null) return existing;
    final dir = Directory.systemTemp.createTempSync('sonus_album_v2_art');
    final paths = <String, String>{};
    void write(
      String name,
      int w,
      int h,
      (double, double, double) Function(double x, double y) at,
    ) {
      final rgb = Uint8List(w * h * 3);
      int c(double v) => (v.clamp(0.0, 1.0) * 255).round();
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final (r, g, b) = at(x / (w - 1), y / (h - 1));
          final i = (y * w + x) * 3;
          rgb[i] = c(r);
          rgb[i + 1] = c(g);
          rgb[i + 2] = c(b);
        }
      }
      final file = File('${dir.path}${Platform.pathSeparator}$name.png')
        ..writeAsBytesSync(encodePngRgb(w, h, rgb), flush: true);
      paths[name] = file.path;
    }

    double heart(double x, double y, double cx, double cy, double s) {
      // Implicit heart curve, < 0 inside.
      final u = (x - cx) / s, v = -(y - cy) / s;
      final a = u * u + v * v - 1;
      return a * a * a - u * u * v * v * v;
    }

    // "Locket" Standard: a gold locket on dusty rose, a soft vignette.
    write('locket_standard', 600, 600, (x, y) {
      final d = math.sqrt(math.pow(x - 0.5, 2) + math.pow(y - 0.5, 2));
      final chain = (x - 0.5).abs() < 0.006 && y < 0.36;
      final inside = heart(x, y, 0.5, 0.52, 0.2) < 0;
      final rim = heart(x, y, 0.5, 0.52, 0.215) < 0 && !inside;
      if (chain || rim) return (0.86, 0.70, 0.36);
      if (inside) {
        final shine = math.max(0.0, 0.35 - (x - 0.42).abs() - (y - 0.44).abs());
        return (0.78 + shine, 0.60 + shine, 0.30 + shine);
      }
      final v = 1 - d * 0.7;
      return (0.80 * v, 0.52 * v, 0.56 * v);
    });
    // "Locket" Deluxe: the same locket, opened, on deep ink blue.
    write('locket_deluxe', 600, 600, (x, y) {
      final d = math.sqrt(math.pow(x - 0.5, 2) + math.pow(y - 0.46, 2));
      final left = heart(x, y, 0.38, 0.55, 0.15) < 0;
      final right = heart(x, y, 0.64, 0.55, 0.15) < 0;
      final stars = ((x * 97).floor() * 31 + (y * 89).floor() * 17) % 211 == 0;
      if (left) return (0.88, 0.72, 0.40);
      if (right) return (0.70, 0.54, 0.26);
      if (stars) return (0.9, 0.9, 1.0);
      final v = 1 - d * 0.8;
      return (0.06 * v, 0.10 * v, 0.26 * v + 0.04);
    });
    // Very bright: an almost white cover with a pale yellow sun.
    write('bright', 600, 600, (x, y) {
      final sun =
          math.sqrt(math.pow(x - 0.62, 2) + math.pow(y - 0.38, 2)) < 0.12;
      if (sun) return (1.0, 0.93, 0.62);
      return (0.98 - 0.02 * y, 0.97 - 0.02 * y, 0.95 - 0.01 * x);
    });
    // Very dark: near-black with a dim red ring.
    write('dark', 600, 600, (x, y) {
      final d = math.sqrt(math.pow(x - 0.5, 2) + math.pow(y - 0.55, 2));
      if ((d - 0.24).abs() < 0.012) return (0.36, 0.05, 0.06);
      return (0.025 + 0.02 * y, 0.022, 0.03);
    });
    // Portrait 2:3: a figure on a teal-to-amber dusk.
    write('portrait', 400, 600, (x, y) {
      final head =
          math.sqrt(math.pow(x - 0.5, 2) + math.pow((y - 0.34) * 0.9, 2)) <
          0.11;
      final body = (x - 0.5).abs() < 0.22 - (0.9 - y) * 0.18 && y > 0.46;
      if (head || body) return (0.10, 0.08, 0.10);
      return (0.10 + 0.8 * y, 0.38 + 0.2 * y, 0.46 - 0.3 * y);
    });
    // Landscape 16:9: a horizon with a low sun.
    write('landscape', 640, 360, (x, y) {
      final sun =
          math.sqrt(math.pow(x - 0.3, 2) + math.pow((y - 0.55) * 1.4, 2)) <
          0.09;
      if (sun) return (1.0, 0.82, 0.50);
      if (y > 0.62) return (0.08, 0.14 + 0.1 * (1 - y), 0.20);
      return (0.36 + 0.5 * y, 0.30 + 0.2 * y, 0.62 - 0.3 * y);
    });
    // A three-disc anthology: green stripes.
    write('anthology', 600, 600, (x, y) {
      final band = ((x + y) * 9).floor() % 3;
      return switch (band) {
        0 => (0.10, 0.36, 0.30),
        1 => (0.16, 0.50, 0.40),
        _ => (0.86, 0.80, 0.56),
      };
    });
    // A single: violet with an orange disc.
    write('single', 600, 600, (x, y) {
      final d = math.sqrt(math.pow(x - 0.5, 2) + math.pow(y - 0.5, 2));
      if (d < 0.22) return (0.96, 0.52, 0.18);
      return (0.30 + 0.1 * x, 0.16, 0.46 + 0.1 * y);
    });
    // Closure (EXPR-1.5-ACCEPTANCE-CLOSURE): photo-like covers.
    write('photo_bright', 600, 600, photoBright);
    write('photo_bright_tall', 400, 600, photoBright);
    write('photo_dark', 600, 600, photoDark);
    // Closure 2: very bright covers of different characters.
    write('photo_sand', 600, 600, photoSand);
    write('photo_sky', 600, 600, photoSky);
    write('photo_yellow', 600, 600, photoYellow);
    return _instance = _Art._(paths);
  }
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

const _locketTitles = [
  'Silver Thread',
  'Keep It Close',
  'Small Hours',
  'Photograph in Gold',
  'Clasp',
  'Hinge',
  'Locket',
  'Under Glass',
  'Second Chance Avenue',
  'Paper Hearts',
  'The Long Way Home',
];

const _deluxeExtras = [
  'Clasp (Acoustic)',
  'Open Locket',
  'Late Bloom',
  'Silver Thread (Live at the Harbour Hall)',
];

/// Which release the case shows.
enum _Release { locket, single, anthology, cover }

/// A playback engine whose current song the evidence sets (paused, so the
/// page settles; the playing row is marked the same way).
class _MarkEngine implements PlaybackEngine {
  final _states = StreamController<PlaybackState>.broadcast();
  PlaybackState _state = const PlaybackState();

  void mark(String songId) {
    _state = PlaybackState(
      status: PlaybackStatus.paused,
      queue: PlaybackQueue(
        tracks: [
          PlaybackTrack(
            songId: songId,
            title: 'x',
            artistId: 'artist-1',
            artistName: 'Ayo Nova',
            albumId: 'album-1',
            albumTitle: 'Album',
            filePath: '/m/$songId.mp3',
            duration: const Duration(minutes: 3),
          ),
        ],
        currentIndex: 0,
      ),
    );
    _states.add(_state);
  }

  @override
  Stream<PlaybackState> get states => _states.stream;
  @override
  PlaybackState get currentState => _state;
  @override
  Future<void> dispose() => _states.close();
  @override
  Future<void> loadQueue(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
    bool autoPlay = false,
  }) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> skipNext() async {}
  @override
  Future<void> skipPrevious() async {}
  @override
  Future<void> skipToIndex(int index) async {}
  @override
  Future<void> insertTrack(PlaybackTrack track, {required int index}) async {}
  @override
  Future<void> appendTrack(PlaybackTrack track) async {}
  @override
  Future<void> removeTrackAt(int index) async {}
  @override
  Future<void> moveTrack({
    required int oldIndex,
    required int newIndex,
  }) async {}
  @override
  Future<void> setShuffleEnabled(bool enabled) async {}
  @override
  Future<void> setRepeatMode(PlaybackRepeatMode mode) async {}
  @override
  Future<void> stop() async {}
}

Future<void> _pumpAlbum(
  WidgetTester tester, {
  required _Release release,
  String? cover,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
  String? playing,
}) async {
  final art = _Art.ensure();
  setDevice(tester, size: device.size, ratio: device.ratio);
  final standardCover = switch (release) {
    _Release.locket => cover ?? art['locket_standard'],
    _Release.single => art['single'],
    _Release.anthology => art['anthology'],
    _Release.cover => cover,
  };
  final deluxeCover = art['locket_deluxe'];
  await tester.runAsync(() async {
    for (final path in [standardCover, deluxeCover]) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });

  final title = switch (release) {
    _Release.locket => 'Locket',
    _Release.single => 'Night Swim',
    _Release.anthology => 'The Complete Harbour Sessions',
    _Release.cover => 'Harbour Lights',
  };
  final editions = release == _Release.locket;
  LibraryTrack track(
    String edition,
    int index,
    String name, {
    int disc = 1,
    int? number,
  }) => album_base.createTrack(
    songId: '$edition-$index',
    title: name,
    artistName: 'Ayo Nova',
    albumTitle: title,
    albumEditionId: 'edition-$edition',
    albumEditionTitle: edition == 'deluxe' ? 'Deluxe' : 'Standard',
    albumEditionType: edition == 'deluxe'
        ? AlbumEditionType.deluxe
        : AlbumEditionType.standard,
    trackNumber: number ?? index + 1,
    discNumber: disc,
    durationSeconds: 151 + (index * 37) % 140,
    featuredArtists: index == 3 ? const ['Kemi Ade'] : const [],
  );

  final standardTracks = switch (release) {
    _Release.locket => [
      for (final (i, name) in _locketTitles.indexed) track('standard', i, name),
    ],
    _Release.single => [track('standard', 0, 'Night Swim')],
    _Release.anthology => [
      for (var i = 0; i < 30; i++)
        track(
          'standard',
          i,
          i % 10 == 0
              ? 'Session ${i ~/ 10 + 1}: Opening'
              : _locketTitles[i % _locketTitles.length],
          disc: i ~/ 10 + 1,
          number: i % 10 + 1,
        ),
    ],
    _Release.cover => [
      for (var i = 0; i < 6; i++) track('standard', i, _locketTitles[i]),
    ],
  };

  final repository = album_base.FakeEditionAwareLibraryQueryRepository(
    album: album_base.createAlbum(
      title: title,
      artistName: 'Ayo Nova',
      primaryEditionId: 'edition-standard',
      primaryEditionTitle: 'Standard',
      releaseDate: DateTime(2026, 3, 13),
      genre: 'Pop',
      trackCount: standardTracks.length,
    ),
    editions: [
      album_base.createLibraryEdition(
        editionId: 'edition-standard',
        title: 'Standard',
        type: AlbumEditionType.standard,
        isPrimary: true,
        releaseDate: DateTime(2026, 3, 13),
        genre: 'Pop',
        artworkPath: standardCover,
      ),
      if (editions)
        album_base.createLibraryEdition(
          editionId: 'edition-deluxe',
          title: 'Deluxe',
          type: AlbumEditionType.deluxe,
          releaseDate: DateTime(2026, 9, 4),
          genre: 'Pop',
          artworkPath: deluxeCover,
        ),
    ],
    editionTracks: {
      'edition-standard': standardTracks,
      if (editions)
        'edition-deluxe': [
          for (final (i, name) in [..._locketTitles, ..._deluxeExtras].indexed)
            track('deluxe', i, name),
        ],
    },
  );
  final engine = playing == null ? null : _MarkEngine();
  if (engine != null) addTearDown(engine.dispose);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    album_base.buildSubject(
      repository: repository,
      playbackCoordinator: engine == null
          ? null
          : PlaybackCoordinator(engine: engine),
      theme: labExpressionTheme(spec),
      appBuilder: (context, child) => _frame(context, child, device.textScale),
    ),
  );
  await settleLab(tester);
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const AlbumProfilePage(
          albumId: 'album-1',
          initialAlbumTitle: 'Album',
        ),
      ),
    ),
  );
  await settleLab(tester);
  if (engine != null) {
    engine.mark(playing!);
    await settleLab(tester);
  }
}

Future<void> _scroll(WidgetTester tester, double to) async {
  if (to == 0) return;
  final state = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byKey(const PageStorageKey<String>('album-profile-scroll')),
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
  // Mid-screen, clear of the toolbar.
  await Scrollable.ensureVisible(tester.element(target.first), alignment: 0.5);
  await tester.pump();
  await tester.tap(target.first);
  await settleLab(tester);
  await _scroll(tester, 0.0001);
  final state = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byKey(const PageStorageKey<String>('album-profile-scroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  state.position.jumpTo(0);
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
  await writeBoard(
    tester,
    '$_out/compare/$name.png',
    'Album Profile V2 · $caption',
    [
      [
        if (before != null) BoardCell('Before (B5)', before),
        BoardCell('After (V2)', image),
      ],
    ],
    cellHeight: 1248,
  );
}

typedef _Case = (String, String, Future<void> Function(WidgetTester));

void main() {
  setUpAll(() async {
    await loadBaselineFonts();
    await loadBundledSonusFonts();
  });

  final art = _Art.ensure();
  final shaped = LabShapedArtwork.ensure();
  const contrast = SonusAppearanceSpec(highContrast: true);
  const lowEffects = SonusAppearanceSpec(lowEffects: true);
  const daylight = SonusAppearanceSpec(themeId: SonusThemeId.daylight);
  const wideDevice = LabDevice('800x400', Size(800, 400), 2.625);

  Future<void> Function(WidgetTester) album(
    _Release release, {
    String? cover,
    bool deluxe = false,
    double scroll = 0,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    LabDevice device = LabDevice.s26,
    String? playing,
  }) => (tester) async {
    await _pumpAlbum(
      tester,
      release: release,
      cover: cover,
      spec: spec,
      device: device,
      playing: playing,
    );
    if (deluxe) await _selectDeluxe(tester);
    await _scroll(tester, scroll);
  };

  final cases = <_Case>[];
  for (final device in const [LabDevice.s26, LabDevice.small]) {
    final tag = device == LabDevice.s26 ? 's26' : '360';
    final name = device == LabDevice.s26 ? 'S26' : '360x780';
    cases.addAll([
      (
        '01_locket_standard_$tag',
        'Locket, Standard (11 tracks) · $name',
        album(_Release.locket, device: device),
      ),
      (
        '02_locket_deluxe_$tag',
        'Locket, Deluxe selected (15 tracks, own cover) · $name',
        album(_Release.locket, deluxe: true, device: device),
      ),
      (
        '03_bright_$tag',
        'Very bright cover · $name',
        album(_Release.cover, cover: art['bright'], device: device),
      ),
      (
        '04_dark_$tag',
        'Very dark cover · $name',
        album(_Release.cover, cover: art['dark'], device: device),
      ),
      (
        '05_portrait_$tag',
        'Portrait artwork (2:3) · $name',
        album(_Release.cover, cover: art['portrait'], device: device),
      ),
      (
        '06_landscape_$tag',
        'Landscape artwork (16:9) · $name',
        album(_Release.cover, cover: art['landscape'], device: device),
      ),
      (
        '07_single_$tag',
        'Single-track release · $name',
        album(_Release.single, device: device),
      ),
      (
        '08_multidisc_$tag',
        'Three-disc release, 30 tracks · $name',
        album(_Release.anthology, device: device),
      ),
      (
        '09_multidisc_scrolled_$tag',
        'Three-disc release, scrolled to disc 2 · $name',
        album(_Release.anthology, device: device, scroll: 1100),
      ),
      (
        '10_text2x_$tag',
        'Locket, 2x text · $name',
        album(_Release.locket, device: device.withText(2.0)),
      ),
      (
        '11_text2x_scrolled_$tag',
        'Locket, 2x text, scrolled · $name',
        album(_Release.locket, device: device.withText(2.0), scroll: 900),
      ),
      (
        '12_scrolled_mid_$tag',
        'Locket, scrolled 320 (hero leaving) · $name',
        album(_Release.locket, device: device, scroll: 320),
      ),
      (
        '13_scrolled_deep_$tag',
        'Locket, scrolled 760 (sticky controls) · $name',
        album(_Release.locket, device: device, scroll: 760),
      ),
      (
        '14_high_contrast_$tag',
        'Locket, High contrast · $name',
        album(_Release.locket, spec: contrast, device: device),
      ),
      (
        '15_high_contrast_scrolled_$tag',
        'Locket, High contrast, scrolled · $name',
        album(_Release.locket, spec: contrast, device: device, scroll: 760),
      ),
      (
        '16_low_effects_$tag',
        'Locket, Low effects · $name',
        album(_Release.locket, spec: lowEffects, device: device),
      ),
      (
        '17_low_effects_scrolled_$tag',
        'Locket, Low effects, scrolled · $name',
        album(_Release.locket, spec: lowEffects, device: device, scroll: 760),
      ),
      (
        '18_no_artwork_$tag',
        'No artwork (fallback) · $name',
        album(_Release.cover, device: device),
      ),
      (
        '19_tall_lab_$tag',
        'Portrait artwork (B5 lab 2:3) · $name',
        album(_Release.cover, cover: shaped.tall, device: device),
      ),
    ]);
  }
  cases.addAll([
    (
      '20_daylight_s26',
      'Locket, Daylight (light theme) · S26',
      album(_Release.locket, spec: daylight),
    ),
    (
      '21_daylight_bright_s26',
      'Very bright cover, Daylight · S26',
      album(_Release.cover, cover: art['bright'], spec: daylight),
    ),
    (
      '22_wide_landscape_phone',
      'Locket, 800x400 (wide layout)',
      album(_Release.locket, device: wideDevice),
    ),
  ]);

  // EXPR-1.5-ACCEPTANCE-CLOSURE: the refinement toward the owner's two
  // references, on a 412x915 phone with a 40 dp status bar. Run with
  // `--name closure_` to render only these.
  const phone = LabDevice.large;
  cases.addAll([
    (
      'closure_01_standard',
      'Locket, Standard',
      album(_Release.locket, device: phone),
    ),
    (
      'closure_02_deluxe',
      'Locket, Deluxe selected',
      album(_Release.locket, deluxe: true, device: phone),
    ),
    (
      'closure_03_bright_photo',
      'Bright photographic cover',
      album(_Release.cover, cover: art['photo_bright'], device: phone),
    ),
    (
      'closure_04_dark_photo',
      'Dark photographic cover',
      album(_Release.cover, cover: art['photo_dark'], device: phone),
    ),
    (
      'closure_05_bright_photo_scrolled',
      'Bright photographic cover, scrolled (toolbar)',
      album(
        _Release.cover,
        cover: art['photo_bright'],
        device: phone,
        scroll: 520,
      ),
    ),
    (
      'closure_06_standard_scrolled',
      'Locket, scrolled (toolbar)',
      album(_Release.locket, device: phone, scroll: 760),
    ),
    (
      'closure_07_scrolled_mid',
      'Dark photographic cover, scrolled 300',
      album(
        _Release.cover,
        cover: art['photo_dark'],
        device: phone,
        scroll: 300,
      ),
    ),
    (
      'closure_08_portrait',
      'Portrait (2:3)',
      album(_Release.cover, cover: art['portrait'], device: phone),
    ),
    (
      'closure_09_bright_portrait',
      'Bright photographic portrait (2:3)',
      album(_Release.cover, cover: art['photo_bright_tall'], device: phone),
    ),
    (
      'closure_10_landscape',
      'Landscape (16:9)',
      album(_Release.cover, cover: art['landscape'], device: phone),
    ),
    (
      'closure_11_multidisc',
      'Three discs, 30 tracks',
      album(_Release.anthology, device: phone),
    ),
    (
      'closure_12_multidisc_scrolled',
      'Three discs, scrolled to disc 2',
      album(_Release.anthology, device: phone, scroll: 1100),
    ),
    (
      'closure_13_single',
      'Single-track release',
      album(_Release.single, device: phone),
    ),
    (
      'closure_14_text2x',
      'Locket, 2x text',
      album(_Release.locket, device: phone.withText(2.0)),
    ),
    (
      'closure_15_text2x_scrolled',
      'Locket, 2x text, scrolled',
      album(_Release.locket, device: phone.withText(2.0), scroll: 900),
    ),
    (
      'closure_16_dark_photo_text2x',
      'Dark photographic cover, 2x text',
      album(
        _Release.cover,
        cover: art['photo_dark'],
        device: phone.withText(2.0),
      ),
    ),
    (
      'closure_17_high_contrast',
      'Locket, High contrast',
      album(_Release.locket, spec: contrast, device: phone),
    ),
    (
      'closure_18_low_effects',
      'Locket, Low effects',
      album(_Release.locket, spec: lowEffects, device: phone),
    ),
    (
      'closure_19_daylight_bright',
      'Bright photographic cover, Daylight',
      album(
        _Release.cover,
        cover: art['photo_bright'],
        spec: daylight,
        device: phone,
      ),
    ),
    (
      'closure_20_near_white',
      'Near-white cover',
      album(_Release.cover, cover: art['bright'], device: phone),
    ),
  ]);

  // EXPR-1.5-ACCEPTANCE-CLOSURE, owner decisions 2 and 3: very bright
  // covers keep a light page of their own hue under dark ink where that
  // reads; track titles are neutral, the accent kept for the playing song.
  // Run with `--name closure2_`.
  cases.addAll([
    for (final (name, key) in const [
      ('bright_photo', 'photo_bright'),
      ('near_white', 'bright'),
      ('pale_sand', 'photo_sand'),
      ('pale_sky', 'photo_sky'),
      ('bright_yellow', 'photo_yellow'),
      ('dark_photo', 'photo_dark'),
    ])
      (
        'closure2_$name',
        name,
        album(_Release.cover, cover: art[key], device: phone),
      ),
    (
      'closure2_playing_dark',
      'Dark photo, second song playing',
      album(
        _Release.cover,
        cover: art['photo_dark'],
        device: phone,
        playing: 'standard-1',
        scroll: 300,
      ),
    ),
    (
      'closure2_playing_light',
      'Pale sand, second song playing',
      album(
        _Release.cover,
        cover: art['photo_sand'],
        device: phone,
        playing: 'standard-1',
        scroll: 300,
      ),
    ),
    (
      'closure2_light_scrolled',
      'Pale sand, Locket-length list scrolled (toolbar)',
      album(
        _Release.locket,
        cover: art['photo_sand'],
        device: phone,
        scroll: 2000,
      ),
    ),
    (
      'closure2_light_text2x',
      'Pale sky, 2x text',
      album(
        _Release.cover,
        cover: art['photo_sky'],
        device: phone.withText(2.0),
      ),
    ),
    (
      'closure2_light_text2x_scrolled',
      'Pale sky, 2x text, scrolled',
      album(
        _Release.locket,
        cover: art['photo_sky'],
        device: phone.withText(2.0),
        scroll: 2000,
      ),
    ),
    (
      'closure2_light_high_contrast',
      'Pale sand, High contrast',
      album(
        _Release.cover,
        cover: art['photo_sand'],
        spec: contrast,
        device: phone,
      ),
    ),
    (
      'closure2_light_release_menu',
      'Pale sand, release actions open',
      (tester) async {
        await album(_Release.cover, cover: art['photo_sand'], device: phone)(
          tester,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('album-profile-artwork-menu')),
        );
        await settleLab(tester);
      },
    ),
    (
      'closure2_light_track_menu',
      'Pale sand, a song menu open',
      (tester) async {
        await album(_Release.cover, cover: art['photo_sand'], device: phone)(
          tester,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('album-track-menu-standard-1')),
        );
        await settleLab(tester);
      },
    ),
    (
      'closure2_light_daylight',
      'Pale sand, Daylight',
      album(
        _Release.cover,
        cover: art['photo_sand'],
        spec: daylight,
        device: phone,
      ),
    ),
  ]);

  group('Album Profile V2 evidence', () {
    for (final (name, caption, run) in cases) {
      testWidgets(name, (tester) async {
        // Real soft shadows, as on a device.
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

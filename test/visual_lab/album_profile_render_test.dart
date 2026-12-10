// The real Album Profile as App Update 1.5 Expression renders it: B5's one
// info area and tracks directly on the page, with Album Profile V2's
// artwork as the environment (acceptance item 11): the cover at its own
// shape, edge to edge, over a layer derived from it that runs under the
// status bar and toolbar and on into the tracklist, and a toolbar that is
// clear over the cover and fills in with a compact title once the hero's
// title has scrolled away. Measured on generated covers, and rendered to
// boards for review.
//
// Boards are written only with --dart-define=SONUS_LAB_OUT=<folder>
// (outside the repository); real covers only with SONUS_LAB_REAL_ART, to
// <out>/real/. The repository is public: no real artwork is committed.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/widgets/album_profile/album_artwork_stage.dart';

import '../features/library/presentation/pages/album_profile_page_test.dart'
    as base;
import '../support/device_layout.dart';
import '../visual_baselines/support/generated_artwork.dart';
import 'album_profile_v2/photo_covers.dart';
import 'support/lab_board.dart';
import 'support/lab_harness.dart';
import 'support/lab_metrics.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const String _realArt = String.fromEnvironment('SONUS_LAB_REAL_ART');

Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// A compact toolbar: the status bar plus one toolbar row.
double _barLimit(WidgetTester tester) =>
    tester.view.padding.top / tester.view.devicePixelRatio + kToolbarHeight + 1;

/// Illustrative fixture: Standard (two discs, an unavailable and a blocked
/// song, a featured artist) and Deluxe (more songs), each with its cover.
base.FakeEditionAwareLibraryQueryRepository _catalogue(
  String? standard,
  String? deluxe,
) {
  const titles = [
    'Harbour Theme',
    'Yes Tonight',
    'Glass Hours',
    'For the Night Bus',
    'Bad Enough Weather',
    'Healthy Habit',
  ];
  return base.FakeEditionAwareLibraryQueryRepository(
    album: base.createAlbum(
      title: 'Harbour Lights',
      artistName: 'Ayo Nova',
      primaryEditionId: 'edition-standard',
      primaryEditionTitle: 'Standard',
      releaseDate: DateTime(2026, 1, 16),
      genre: 'Pop',
      trackCount: 6,
    ),
    editions: [
      base.createLibraryEdition(
        editionId: 'edition-standard',
        title: 'Standard',
        type: AlbumEditionType.standard,
        isPrimary: true,
        releaseDate: DateTime(2026, 1, 16),
        genre: 'Pop',
        artworkPath: standard,
      ),
      base.createLibraryEdition(
        editionId: 'edition-deluxe',
        title: 'Harbour Lights Deluxe',
        type: AlbumEditionType.deluxe,
        releaseDate: DateTime(2026, 6, 20),
        genre: 'Pop',
        artworkPath: deluxe,
      ),
    ],
    editionTracks: {
      'edition-standard': [
        for (var i = 0; i < titles.length; i++)
          base.createTrack(
            songId: 's$i',
            title: titles[i],
            artistName: 'Ayo Nova',
            albumEditionId: 'edition-standard',
            trackNumber: i % 3 + 1,
            discNumber: i < 3 ? 1 : 2,
            durationSeconds: 150 + i * 23,
            featuredArtists: i == 1 ? const ['Kemi Ade'] : const [],
            isAvailable: i != 4,
            isSongBlocked: i == 5,
          ),
      ],
      'edition-deluxe': [
        for (var i = 0; i < 8; i++)
          base.createTrack(
            songId: 'd$i',
            title: i < titles.length ? titles[i] : 'Bonus Track ${i - 5}',
            artistName: 'Ayo Nova',
            albumEditionId: 'edition-deluxe',
            albumEditionTitle: 'Harbour Lights Deluxe',
            albumEditionType: AlbumEditionType.deluxe,
            trackNumber: i + 1,
            durationSeconds: 160 + i * 19,
          ),
      ],
    },
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required String? standard,
  required String? deluxe,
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
  // A fresh page each time, as opening the album gives.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    base.buildSubject(
      repository: _catalogue(standard, deluxe),
      theme: labTheme(spec),
      appBuilder: (context, child) => RepaintBoundary(
        key: labCaptureKey,
        child: MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(device.textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await settleLab(tester);
}

ScrollableState _scrollable(WidgetTester tester) =>
    tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('album-profile-scroll'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );

/// The cover file the hero shows (Album Profile V2: the derived layer and
/// the cover come from the same file).
String? _shownCover(WidgetTester tester) {
  final image = tester.widget<Image>(_key('album-profile-artwork-image'));
  return ((image.image as ResizeImage).imageProvider as FileImage).file.path;
}

/// The toolbar's compact title: 0 at rest, 1 once the hero's has gone.
double _toolbarTitle(WidgetTester tester) =>
    tester.widget<Opacity>(_key('album-profile-toolbar-title')).opacity;

Future<void> _scroll(WidgetTester tester, double to) async {
  final position = _scrollable(tester).position;
  position.jumpTo(to.clamp(0.0, position.maxScrollExtent));
  await tester.pump();
  await settleLab(tester);
}

/// Selects the Deluxe edition in whichever form the selector takes (a
/// segmented control when the labels fit, chips otherwise).
Future<void> _selectDeluxe(WidgetTester tester) async {
  final segmented = find.descendant(
    of: _key('album-profile-edition-segmented-button'),
    matching: find.text('Deluxe'),
  );
  final chip = _key('album-profile-edition-choice-edition-deluxe');
  final target = segmented.evaluate().isNotEmpty ? segmented : chip;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await settleLab(tester);
}

(String?, String?) _covers(LabVariant v) {
  final art = LabArtworkFiles.ensure();
  return switch (v) {
    LabVariant.cool => (art.cover('cool'), art.cover('hue_0')),
    LabVariant.warm => (art.cover('warm'), art.cover('hue_2')),
    LabVariant.neutral => (art.cover('neutral'), art.cover('neutral')),
    LabVariant.bright => (art.banner(v), art.banner(v)),
  };
}

/// Text under the app bar (status bar + toolbar) is covered by it once
/// scrolled; only text below the bar is measured.
List<TextSample> _visibleTexts(WidgetTester tester) {
  final barBottom =
      tester.view.padding.top / tester.view.devicePixelRatio + kToolbarHeight;
  return [
    for (final t in collectTextsIn(tester, 'album-profile-page'))
      if (t.rect.top >= barBottom + 4) t,
  ];
}

/// The closure's photo-like covers, written once (generated, no real
/// artwork).
String _photoCover(String name, Rgb Function(double x, double y) at) {
  final dir = Directory('${Directory.systemTemp.path}/sonus_album_closure')
    ..createSync(recursive: true);
  final file = File('${dir.path}/$name.png');
  if (file.existsSync()) return file.path;
  const size = 300;
  final rgb = Uint8List(size * size * 3);
  int c(double v) => (v.clamp(0.0, 1.0) * 255).round();
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final (r, g, b) = at(x / (size - 1), y / (size - 1));
      final i = (y * size + x) * 3;
      rgb[i] = c(r);
      rgb[i + 1] = c(g);
      rgb[i + 2] = c(b);
    }
  }
  file.writeAsBytesSync(encodePngRgb(size, size, rgb), flush: true);
  return file.path;
}

void main() {
  setUpAll(loadBaselineFonts);

  // EXPR-1.5-ACCEPTANCE-CLOSURE: the page coloured from the cover's lower
  // edge, measured on photo-like covers (bright and dark) on a 412x915
  // phone: every text keeps its contrast on the ground actually under it,
  // in the dissolve, at rest and scrolled.
  group('closure: photo-like covers keep text readable', () {
    for (final (name, at) in [
      ('bright photo', photoBright),
      ('dark photo', photoDark),
    ]) {
      for (final (state, to) in const [('top', 0.0), ('scrolled', 900.0)]) {
        testWidgets('$name, $state', (tester) async {
          final cover = _photoCover(name.replaceAll(' ', '_'), at);
          await _pump(
            tester,
            standard: cover,
            deluxe: cover,
            device: LabDevice.large,
          );
          await _scroll(tester, to);
          expect(_key('album-profile-artwork-extension'), findsOneWidget);
          final measured = measureTextsBeside(
            _visibleTexts(tester),
            (await captureLab(tester)).$1,
          );
          expect(measured.length, greaterThan(5));
          expect([
            for (final t in measured)
              if (!t.passes) '${t.text}: ${t.worst.toStringAsFixed(2)}',
          ], isEmpty);
        });
      }
    }
  });

  group('Album Profile: text readable on its ground', () {
    for (final variant in [
      LabVariant.cool,
      LabVariant.warm,
      LabVariant.neutral,
      LabVariant.bright,
    ]) {
      for (final (state, to) in const [('top', 0.0), ('collapsed', 900.0)]) {
        testWidgets('${variant.label}, $state', (tester) async {
          final (s, d) = _covers(variant);
          await _pump(tester, standard: s, deluxe: d);
          await _scroll(tester, to);
          // Album Profile V2: the derived layer replaces B5's environment.
          expect(_key('album-profile-artwork-extension'), findsOneWidget);
          final measured = measureTextsBeside(
            _visibleTexts(tester),
            (await captureLab(tester)).$1,
          );
          expect(measured.length, greaterThan(5));
          expect([
            for (final t in measured)
              if (!t.passes) '${t.text}: ${t.worst.toStringAsFixed(2)}',
          ], isEmpty);
        });
      }
    }
  });

  testWidgets('Standard and Deluxe: tracks, cover and environment follow', (
    tester,
  ) async {
    final (s, d) = _covers(LabVariant.cool);
    await _pump(tester, standard: s, deluxe: d);
    String? environmentPath() => tester
        .widget<AlbumArtworkExtension>(find.byType(AlbumArtworkExtension))
        .path;
    expect(environmentPath(), s);
    expect(_shownCover(tester), s);
    expect(_key('album-track-s0'), findsOneWidget);

    await _selectDeluxe(tester);
    expect(environmentPath(), d, reason: 'the page follows the new cover');
    expect(_shownCover(tester), d);
    expect(_key('album-track-d0'), findsOneWidget);
    expect(_key('album-track-s0'), findsNothing);
  });

  testWidgets('disc headings, metadata numbers and row states are kept', (
    tester,
  ) async {
    final (s, d) = _covers(LabVariant.cool);
    await _pump(tester, standard: s, deluxe: d, device: LabDevice.large);
    await _scroll(tester, 300);
    expect(find.text('Disc 1'), findsOneWidget);
    await _scroll(tester, 700);
    expect(find.text('Disc 2'), findsOneWidget);
    // The second disc numbers from 1 again, from the files' metadata.
    expect(
      find.descendant(of: _key('album-track-s3'), matching: find.text('1')),
      findsOneWidget,
    );
    // Unavailable songs stay off the album page, as before.
    expect(_key('album-track-s4'), findsNothing);
  });

  // The album hero scrolls away naturally: never a cover cropped behind
  // pinned metadata, never a second title or cover layer. Album Profile
  // V2: once the hero's title has gone, the toolbar fills in and names the
  // release on one compact line.
  group('the hero scrolls away, the toolbar stays compact', () {
    for (final (name, device, spec) in [
      ('S26', LabDevice.s26, const SonusAppearanceSpec()),
      ('360x780', LabDevice.small, const SonusAppearanceSpec()),
      ('1.3x text', LabDevice.s26.withText(1.3), const SonusAppearanceSpec()),
      ('2x text', LabDevice.s26.withText(2.0), const SonusAppearanceSpec()),
      (
        'High contrast',
        LabDevice.s26,
        const SonusAppearanceSpec(highContrast: true),
      ),
      (
        'Low effects',
        LabDevice.s26,
        const SonusAppearanceSpec(lowEffects: true),
      ),
      (
        'Reduce motion',
        LabDevice.s26,
        const SonusAppearanceSpec(reduceMotion: true),
      ),
    ]) {
      testWidgets(name, (tester) async {
        final (s, d) = _covers(LabVariant.cool);
        await _pump(tester, standard: s, deluxe: d, device: device, spec: spec);
        final cover = _key('album-profile-artwork-album-1');
        // Top: the full cover inside the hero. Closure: a square cover
        // runs edge to edge from the top of the screen, under the
        // status bar and the toolbar's controls; framed (High contrast,
        // Low effects) it sits below the toolbar.
        final bar = tester.getRect(_key('album-profile-app-bar'));
        expect(
          find.descendant(of: _key('album-profile-hero'), matching: cover),
          findsOneWidget,
        );
        final framed = spec.highContrast || spec.lowEffects;
        expect(
          tester.getRect(cover).top,
          framed ? greaterThanOrEqualTo(bar.bottom) : 0,
        );
        expect(_toolbarTitle(tester), 0);
        final start = tester.getRect(cover);
        expect(bar.height, lessThanOrEqualTo(_barLimit(tester)));
        expect(tester.takeException(), isNull);
        for (final to in [80.0, 200.0, 360.0, 900.0]) {
          await _scroll(tester, to);
          expect(tester.takeException(), isNull);
          // The bar never grows.
          final now = tester.getRect(_key('album-profile-app-bar'));
          expect(now.height, lessThanOrEqualTo(_barLimit(tester)));
          expect(_key('album-profile-collapsing-hero'), findsNothing);
          // Natural scroll: the cover keeps its full size and moves exactly
          // with the page (never pinned, shrunk or cropped in place).
          if (cover.evaluate().isNotEmpty) {
            final rect = tester.getRect(cover);
            expect(rect.size.width, closeTo(start.width, 0.5), reason: '$to');
            expect(rect.size.height, closeTo(start.height, 0.5));
            final moved = _scrollable(tester).position.pixels;
            expect(rect.top, closeTo(start.top - moved, 0.5), reason: '$to');
          }
        }
        // Album Profile V2: once the hero has gone the toolbar fills in
        // and names the release.
        expect(_key('album-profile-toolbar-fill'), findsOneWidget);
        expect(_toolbarTitle(tester), 1);
      });
    }
  });

  testWidgets('switching to Deluxe while scrolled keeps the page coherent', (
    tester,
  ) async {
    final (s, d) = _covers(LabVariant.cool);
    await _pump(tester, standard: s, deluxe: d);
    await _selectDeluxe(tester);
    await _scroll(tester, 600);
    expect(
      _key('album-track-d0').evaluate().isNotEmpty ||
          _key('album-track-d5').evaluate().isNotEmpty,
      isTrue,
    );
    expect(_key('album-profile-collapsing-hero'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // The hero's title wraps by word within the page; Album Profile V2's
  // toolbar title, once scrolled, keeps to one line.
  testWidgets('a long title wraps in the hero, never in the toolbar', (
    tester,
  ) async {
    final (s, d) = _covers(LabVariant.cool);
    await _pump(tester, standard: s, deluxe: d, device: LabDevice.small);
    await _selectDeluxe(tester);
    final title = tester.getRect(_key('album-profile-title-album-1'));
    expect(title.left, greaterThanOrEqualTo(0));
    expect(title.right, lessThanOrEqualTo(LabDevice.small.size.width));
    await _scroll(tester, 900);
    expect(_toolbarTitle(tester), 1);
    final toolbarTitle = tester.widget<Text>(
      find.descendant(
        of: _key('album-profile-toolbar-title'),
        matching: find.byType(Text),
      ),
    );
    expect(toolbarTitle.maxLines, 1);
    expect(toolbarTitle.overflow, TextOverflow.ellipsis);
    expect(
      tester.getRect(_key('album-profile-app-bar')).height,
      lessThanOrEqualTo(_barLimit(tester)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the end of the list scrolls clear of the mini-player room', (
    tester,
  ) async {
    final (s, d) = _covers(LabVariant.cool);
    await _pump(tester, standard: s, deluxe: d);
    final position = _scrollable(tester).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await settleLab(tester);
    final last = _key('album-track-s5');
    expect(last, findsOneWidget);
    final bottomInset =
        tester.view.padding.bottom / tester.view.devicePixelRatio;
    expect(
      tester.getRect(last).bottom,
      lessThanOrEqualTo(LabDevice.s26.size.height - bottomInset),
    );
  });

  // Album Profile V2: clear over the cover at rest (only a status-bar
  // shade where the cover's top needs it); frosted, with the page colour,
  // once the hero's title has scrolled under it.
  testWidgets('the toolbar is clear at rest and frosts once scrolled', (
    tester,
  ) async {
    final (s, d) = _covers(LabVariant.cool);
    await _pump(tester, standard: s, deluxe: d);
    Finder blur() => find.descendant(
      of: _key('album-profile-app-bar'),
      matching: find.byType(BackdropFilter),
    );
    Finder fillBlur() => find.descendant(
      of: _key('album-profile-toolbar-fill'),
      matching: find.byType(BackdropFilter),
    );
    // Closure: at rest only the controls' glass discs blur (here Release
    // actions; this page is the first route, with no Back); the bar itself
    // is clear.
    expect(_key('album-profile-toolbar-fill'), findsNothing);
    expect(fillBlur(), findsNothing);
    expect(blur(), findsOneWidget);
    expect(
      find.ancestor(
        of: _key('album-profile-artwork-menu'),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
    await _scroll(tester, 900);
    expect(_key('album-profile-toolbar-fill'), findsOneWidget);
    // Once scrolled the bar frosts and the discs give up their glass.
    expect(fillBlur(), findsOneWidget);
    expect(blur(), findsOneWidget);
  });

  testWidgets('track menus still open with their actions', (tester) async {
    final (s, d) = _covers(LabVariant.cool);
    await _pump(tester, standard: s, deluxe: d);
    await _scroll(tester, 300);
    await tester.tap(_key('album-track-menu-s0'));
    await tester.pumpAndSettle();
    expect(find.text('Play next'), findsOneWidget);
    expect(find.text('Add to queue'), findsOneWidget);
  });

  group('High contrast keeps a restrained backdrop', () {
    for (final variant in LabVariant.values) {
      for (final (state, to) in const [('top', 0.0), ('collapsed', 900.0)]) {
        testWidgets('${variant.label}, $state', (tester) async {
          final (s, d) = _covers(variant);
          await _pump(
            tester,
            standard: s,
            deluxe: d,
            spec: const SonusAppearanceSpec(highContrast: true),
          );
          await _scroll(tester, to);
          // Album Profile V2: High contrast is opaque, with a framed,
          // bordered cover on the page colour; no derived layer or blur.
          expect(_key('album-profile-artwork-extension'), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);
          expect(find.byType(BackdropFilter), findsNothing);
          final measured = measureTextsBeside(
            _visibleTexts(tester),
            (await captureLab(tester)).$1,
          );
          expect(measured.length, greaterThan(5));
          expect([
            for (final t in measured)
              if (!t.passes) '${t.text}: ${t.worst.toStringAsFixed(2)}',
          ], isEmpty);
        });
      }
    }
  });

  group('Low effects and Decoration Off keep the solid page', () {
    for (final spec in const [
      SonusAppearanceSpec(lowEffects: true),
      SonusAppearanceSpec(decoration: SonusDecorationIntensity.off),
      SonusAppearanceSpec(highContrast: true, lowEffects: true),
    ]) {
      testWidgets('$spec', (tester) async {
        final (s, d) = _covers(LabVariant.cool);
        await _pump(tester, standard: s, deluxe: d, spec: spec);
        expect(_key('sonus-artwork-environment-image'), findsNothing);
        expect(_key('album-profile-artwork-extension'), findsNothing);
        expect(find.byType(ImageFiltered), findsNothing);
      });
    }
  });

  // Bold text strengthens type without removing the artwork atmosphere.
  group('Bold text keeps the full atmosphere', () {
    for (final device in [LabDevice.s26, LabDevice.small.withText(2.0)]) {
      testWidgets(device.name, (tester) async {
        final (s, d) = _covers(LabVariant.cool);
        await _pump(
          tester,
          standard: s,
          deluxe: d,
          spec: const SonusAppearanceSpec(boldText: true),
          device: device,
        );
        expect(tester.takeException(), isNull);
        expect(_key('album-profile-artwork-extension'), findsOneWidget);
      });
    }
  });

  testWidgets('boards: the real Album Profile', skip: _out.isEmpty, (
    tester,
  ) async {
    Future<ui.Image> shot(
      (String?, String?) covers,
      double to, {
      bool deluxe = false,
      LabDevice device = LabDevice.s26,
      SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    }) async {
      await _pump(
        tester,
        standard: covers.$1,
        deluxe: covers.$2,
        device: device,
        spec: spec,
      );
      if (deluxe) await _selectDeluxe(tester);
      await settleLab(tester);
      await settleLab(tester);
      await _scroll(tester, to);
      return (await captureLab(tester, pixelRatio: 2)).$2;
    }

    final rows = <List<BoardCell>>[
      for (final v in LabVariant.values)
        [
          BoardCell('${v.label} · Standard', await shot(_covers(v), 0)),
          BoardCell(
            '${v.label} · Deluxe',
            await shot(_covers(v), 0, deluxe: true),
          ),
          BoardCell('${v.label} · Collapsed', await shot(_covers(v), 900)),
        ],
    ];
    await writeBoard(
      tester,
      '$_out/board_album_profile.png',
      'Album Profile (production) with the Lab rendering · generated covers',
      rows,
    );

    if (_realArt.isEmpty) return;
    String? f(String name) {
      final file = File('$_realArt/$name');
      return file.existsSync() ? file.path : null;
    }

    final locket = (f('locket_locket.png'), f('locket_locket_deluxe.png'));
    final sun = (
      f('midnight_sun_midnight_sun.png'),
      f('midnight_sun_midnight_sun.png'),
    );
    await writeBoard(
      tester,
      '$_out/real/board_album_profile_real.png',
      'Album Profile (production) · real covers (local only)',
      [
        [
          BoardCell('locket · Standard', await shot(locket, 0)),
          BoardCell('locket · Deluxe', await shot(locket, 0, deluxe: true)),
          BoardCell('locket · Collapsed', await shot(locket, 900)),
        ],
        [
          BoardCell('Midnight Sun · Standard', await shot(sun, 0)),
          BoardCell('Midnight Sun · Collapsed', await shot(sun, 900)),
          BoardCell(
            'locket · 360x780',
            await shot(locket, 0, device: LabDevice.small),
          ),
        ],
        [
          BoardCell(
            'locket · 2x text',
            await shot(locket, 0, device: LabDevice.s26.withText(2.0)),
          ),
          BoardCell(
            'locket · High contrast',
            await shot(
              locket,
              0,
              spec: const SonusAppearanceSpec(highContrast: true),
            ),
          ),
          BoardCell(
            'locket · Low effects',
            await shot(
              locket,
              0,
              spec: const SonusAppearanceSpec(lowEffects: true),
            ),
          ),
        ],
      ],
    );
  });
}

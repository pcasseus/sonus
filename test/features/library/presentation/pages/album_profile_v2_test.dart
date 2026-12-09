// Album Profile V2 (App Update 1.5 Expression, acceptance item 11): the
// cover as the page's environment. Real (generated) cover files, so the
// cover's shape, the derived layer and its measured light are the real
// ones; on the Galaxy S26 Ultra's geometry (a 40 dp status bar).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/library_organization_service.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';
import 'package:sonus_next/features/library/domain/repositories/library_organization_repository.dart';
import 'package:sonus_next/features/library/presentation/pages/album_profile_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';

import '../../../../support/device_layout.dart';
import '../../../../support/profile_meta.dart';
import '../../../../visual_baselines/support/generated_artwork.dart';
import 'album_profile_page_test.dart' as base;

/// A flat-coloured PNG of [width] x [height] with a lighter band, written
/// once per name.
String _cover(String name, int width, int height, (int, int, int) colour) {
  final dir = Directory('${Directory.systemTemp.path}/sonus_album_v2_test')
    ..createSync(recursive: true);
  final file = File('${dir.path}/$name.png');
  if (file.existsSync()) return file.path;
  final rgb = Uint8List(width * height * 3);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final band = y > height * 0.4 && y < height * 0.6 ? 40 : 0;
      final i = (y * width + x) * 3;
      rgb[i] = (colour.$1 + band).clamp(0, 255);
      rgb[i + 1] = (colour.$2 + band).clamp(0, 255);
      rgb[i + 2] = (colour.$3 + band).clamp(0, 255);
    }
  }
  file.writeAsBytesSync(encodePngRgb(width, height, rgb), flush: true);
  return file.path;
}

/// A square bright beach for closure 2: pale sky above, pale sand below
/// with a band of deep blue towels.
String _sandCover() {
  final dir = Directory('${Directory.systemTemp.path}/sonus_album_v2_test')
    ..createSync(recursive: true);
  final file = File('${dir.path}/sand_closure2.png');
  if (file.existsSync()) return file.path;
  const size = 120;
  final rgb = Uint8List(size * size * 3);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final i = (y * size + x) * 3;
      final (r, g, b) = y < 50
          ? (205, 226, 244)
          : y > 70 && y < 78 && x > 20 && x < 100 && x % 6 < 4
          ? (30, 80, 170)
          : (236 - (x % 3), 220, 190);
      rgb[i] = r;
      rgb[i + 1] = g;
      rgb[i + 2] = b;
    }
  }
  file.writeAsBytesSync(encodePngRgb(size, size, rgb), flush: true);
  return file.path;
}

/// A playback engine paused on one song (its row is marked as playing).
class _PausedOn implements PlaybackEngine {
  _PausedOn(String songId)
    : currentState = PlaybackState(
        status: PlaybackStatus.paused,
        queue: PlaybackQueue(
          tracks: [
            PlaybackTrack(
              songId: songId,
              title: 'x',
              artistId: 'artist-1',
              artistName: 'Artist',
              albumId: 'album-1',
              albumTitle: 'Locket',
              filePath: '/m/$songId.mp3',
              duration: const Duration(minutes: 3),
            ),
          ],
          currentIndex: 0,
        ),
      );

  @override
  final PlaybackState currentState;

  @override
  Stream<PlaybackState> get states => const Stream.empty();

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A square photo-like cover for the closure: bright sky above, a warm
/// brown lower edge with a band of gold lettering.
String _stageCover() {
  final dir = Directory('${Directory.systemTemp.path}/sonus_album_v2_test')
    ..createSync(recursive: true);
  final file = File('${dir.path}/stage_closure.png');
  if (file.existsSync()) return file.path;
  const size = 120;
  final rgb = Uint8List(size * size * 3);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final i = (y * size + x) * 3;
      final (r, g, b) = y < 60
          ? (200, 225, 240)
          : y > 70 && y < 78 && x > 20 && x < 100 && x % 6 < 4
          ? (242, 168, 26)
          : (74 + (x % 3), 56, 40);
      rgb[i] = r;
      rgb[i + 1] = g;
      rgb[i + 2] = b;
    }
  }
  file.writeAsBytesSync(encodePngRgb(size, size, rgb), flush: true);
  return file.path;
}

void main() {
  final square = _cover('square', 120, 120, (150, 60, 80));
  final stage = _stageCover();
  final portrait = _cover('portrait', 80, 120, (40, 90, 110));
  final landscape = _cover('landscape', 160, 90, (90, 60, 140));
  final tall = _cover('tall', 40, 120, (120, 100, 40));
  final white = _cover('white', 120, 120, (248, 246, 240));
  final sand = _sandCover();

  Finder byKey(String key) => find.byKey(ValueKey<String>(key));

  /// Lets real file reads, decoding and the light measurement finish.
  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    for (var round = 0; round < 8; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  /// Opens the profile pushed over a home, as the app does, so Back shows.
  Future<void> pump(
    WidgetTester tester, {
    required String? standard,
    String? deluxe,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = s26UltraSize,
    double ratio = s26UltraRatio,
    double textScale = 1,
    ReleaseFormat? format,
    PlaybackCoordinator? playback,
  }) async {
    setDevice(tester, size: size, ratio: ratio);
    final repository = base.FakeEditionAwareLibraryQueryRepository(
      album: base.createAlbum(
        title: 'Locket',
        primaryEditionId: 'edition-standard',
        primaryEditionTitle: 'Standard',
        releaseDate: DateTime(2026, 3, 13),
        genre: 'Pop',
      ),
      editions: [
        base.createLibraryEdition(
          editionId: 'edition-standard',
          title: 'Standard',
          type: AlbumEditionType.standard,
          isPrimary: true,
          artworkPath: standard,
        ),
        if (deluxe != null)
          base.createLibraryEdition(
            editionId: 'edition-deluxe',
            title: 'Deluxe',
            type: AlbumEditionType.deluxe,
            artworkPath: deluxe,
          ),
      ],
      editionTracks: {
        'edition-standard': [
          for (var i = 1; i <= 11; i++)
            base.createTrack(
              songId: 's$i',
              title: 'Song $i',
              albumEditionId: 'edition-standard',
              trackNumber: i,
            ),
        ],
        if (deluxe != null)
          'edition-deluxe': [
            for (var i = 1; i <= 15; i++)
              base.createTrack(
                songId: 'd$i',
                title: 'Deluxe Song $i',
                albumEditionId: 'edition-deluxe',
                albumEditionTitle: 'Deluxe',
                albumEditionType: AlbumEditionType.deluxe,
                trackNumber: i,
              ),
          ],
      },
    );
    await tester.pumpWidget(
      Provider<LibraryOrganizationService?>.value(
        value: format == null
            ? null
            : LibraryOrganizationService(
                library: repository,
                collaborators: _UnusedCollaborators(),
                organization: _Formats({'album-1': format}),
              ),
        child: base.buildSubject(
          repository: repository,
          playbackCoordinator: playback,
          theme: SonusThemeFactory.build(spec),
          appBuilder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await settle(tester);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const AlbumProfilePage(albumId: 'album-1'),
        ),
      ),
    );
    await settle(tester);
  }

  Rect coverRect(WidgetTester tester) =>
      tester.getRect(byKey('album-profile-artwork-album-1'));

  ScrollPosition page(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(
                const PageStorageKey<String>('album-profile-scroll'),
              ),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  String? shownCover(WidgetTester tester) {
    final image = tester.widget<Image>(
      find.descendant(
        of: byKey('album-profile-artwork-album-1'),
        matching: find.byType(Image),
      ),
    );
    expect(image.fit, BoxFit.contain, reason: 'never cropped or stretched');
    final provider = image.image as ResizeImage;
    return (provider.imageProvider as FileImage).file.path;
  }

  group('composition by the cover\'s own shape', () {
    testWidgets('square: edge to edge from the top of the screen, under the '
        'status bar and the toolbar controls', (tester) async {
      await pump(tester, standard: square);

      final cover = coverRect(tester);
      expect(cover.left, 0);
      expect(cover.width, 384);
      expect(cover.height, closeTo(384, 0.5), reason: 'its own aspect');
      // Closure: from the very top, behind the 40 dp status bar and the
      // toolbar's glass controls, as in the owner's references.
      expect(cover.top, 0);
      // The derived layer runs only as far as the dissolve under the
      // cover, where the page colour is solid.
      final layer = tester.getRect(byKey('album-profile-artwork-extension'));
      final dissolve = tester.getRect(byKey('album-profile-dissolve'));
      expect(layer.top, lessThanOrEqualTo(0), reason: 'under the status bar');
      expect(layer.bottom, greaterThan(cover.bottom));
      expect(layer.bottom, lessThanOrEqualTo(dissolve.bottom));
      expect(dissolve.top, lessThan(cover.bottom));
      expect(shownCover(tester), square);
      expect(tester.takeException(), isNull);
    });

    testWidgets('portrait: the full width from the top of the screen, at '
        'its own height', (tester) async {
      await pump(tester, standard: portrait);

      final cover = coverRect(tester);
      expect(cover.top, 0);
      expect(cover.width, 384);
      expect(cover.width / cover.height, closeTo(80 / 120, 0.01));
      expect(cover.height, lessThanOrEqualTo(832 * 0.7));
    });

    testWidgets('landscape keeps its composition, edge to edge', (
      tester,
    ) async {
      await pump(tester, standard: landscape);

      final cover = coverRect(tester);
      expect(cover.top, 92);
      expect(cover.width, 384);
      expect(cover.width / cover.height, closeTo(160 / 90, 0.01));
    });

    testWidgets('a very tall cover is narrowed and centred, never cropped', (
      tester,
    ) async {
      await pump(tester, standard: tall);

      final cover = coverRect(tester);
      expect(cover.width / cover.height, closeTo(40 / 120, 0.01));
      expect(cover.height, closeTo(832 * 0.7, 0.5));
      expect(cover.center.dx, closeTo(192, 0.5));
    });

    testWidgets('no artwork: the established placeholder, framed, and no '
        'derived layer', (tester) async {
      await pump(tester, standard: null);

      expect(byKey('album-profile-artwork-fallback'), findsOneWidget);
      expect(byKey('album-profile-artwork-extension'), findsNothing);
      expect(coverRect(tester).width, 384 - 40);
    });
  });

  group('editions', () {
    testWidgets('Deluxe switches to its own cover and shape and its 15 '
        'tracks; the selector stays obvious', (tester) async {
      await pump(tester, standard: square, deluxe: portrait);

      expect(byKey('album-profile-edition-selector'), findsOneWidget);
      expect(profileMeta(tester, 'album-profile-summary'), startsWith('11'));
      expect(shownCover(tester), square);

      final deluxe = find.descendant(
        of: byKey('album-profile-edition-segmented-button'),
        matching: find.text('Deluxe'),
      );
      expect(deluxe.hitTestable(), findsOneWidget, reason: 'first screen');
      await tester.tap(deluxe);
      await settle(tester);

      expect(shownCover(tester), portrait);
      expect(coverRect(tester).top, 0, reason: 'a poster now');
      expect(profileMeta(tester, 'album-profile-summary'), startsWith('15'));
      expect(byKey('album-profile-edition-selector'), findsOneWidget);
    });
  });

  group('toolbar', () {
    testWidgets('back and release actions are reachable at rest and '
        'scrolled; the title appears once the hero\'s has gone', (
      tester,
    ) async {
      await pump(tester, standard: square);

      void reachable() {
        for (final key in [
          'album-profile-back',
          'album-profile-artwork-menu',
        ]) {
          final control = byKey(key);
          expect(control.hitTestable(), findsOneWidget, reason: key);
          final size = tester.getSize(control);
          expect(size.width, greaterThanOrEqualTo(48), reason: key);
          expect(size.height, greaterThanOrEqualTo(48), reason: key);
        }
      }

      double titleOpacity() =>
          tester.widget<Opacity>(byKey('album-profile-toolbar-title')).opacity;

      reachable();
      expect(titleOpacity(), 0);
      expect(byKey('album-profile-toolbar-fill'), findsNothing);

      // Not yet: most of the title still shows under the toolbar.
      final title = tester.getRect(byKey('album-profile-title-album-1'));
      page(tester).jumpTo(title.center.dy - 96 - 6);
      await tester.pumpAndSettle();
      expect(titleOpacity(), 0);

      // Once its middle has passed under the toolbar.
      page(tester).jumpTo(title.center.dy - 96 + 6);
      await tester.pumpAndSettle();
      expect(titleOpacity(), 1);
      expect(byKey('album-profile-toolbar-fill'), findsOneWidget);
      reachable();

      page(tester).jumpTo(1400);
      await tester.pumpAndSettle();
      reachable();
    });
  });

  group('appearances', () {
    testWidgets('High contrast: an opaque, bordered, framed cover; nothing '
        'blurred', (tester) async {
      await pump(
        tester,
        standard: square,
        spec: const SonusAppearanceSpec(highContrast: true),
      );

      expect(byKey('album-profile-artwork-extension'), findsNothing);
      expect(byKey('album-profile-status-protection'), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);
      final frame =
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: byKey('album-profile-artwork-album-1'),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(frame.border, isNotNull);
      expect(coverRect(tester).width, 384 - 40, reason: 'framed');

      page(tester).jumpTo(1400);
      await tester.pumpAndSettle();
      expect(byKey('album-profile-toolbar-fill'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('Low effects: no derived layer, no blur, a solid toolbar', (
      tester,
    ) async {
      await pump(
        tester,
        standard: square,
        spec: const SonusAppearanceSpec(lowEffects: true),
      );

      expect(byKey('album-profile-artwork-extension'), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(ShaderMask), findsNothing, reason: 'no feathering');

      page(tester).jumpTo(1400);
      await tester.pumpAndSettle();
      expect(byKey('album-profile-toolbar-fill'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('2x text on 360x780: no overflow, every part reachable', (
      tester,
    ) async {
      await pump(
        tester,
        standard: square,
        deluxe: portrait,
        size: const Size(360, 780),
        ratio: 3,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(byKey('album-profile-edition-selector'), findsOneWidget);

      for (final offset in [300.0, 700.0, 1400.0]) {
        page(tester).jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at $offset');
      }
      expect(
        tester.widget<Opacity>(byKey('album-profile-toolbar-title')).opacity,
        1,
      );
    });

    // Closure 2: a near-white cover keeps a light page under dark ink, so
    // the status bar's icons turn dark over it and need no shade.
    testWidgets(
      'a near-white cover keeps a light page with dark status icons',
      (tester) async {
        await pump(tester, standard: white);

        final page = tester
            .widget<Scaffold>(byKey('album-profile-page'))
            .backgroundColor!;
        expect(page.computeLuminance(), greaterThan(0.5));
        final bar = tester.widget<AppBar>(byKey('album-profile-app-bar'));
        expect(
          bar.systemOverlayStyle!.statusBarIconBrightness,
          Brightness.dark,
        );
        expect(bar.foregroundColor!.computeLuminance(), lessThan(0.1));
        expect(byKey('album-profile-artwork-extension'), findsOneWidget);
      },
    );
  });

  // EXPR-1.5-ACCEPTANCE-CLOSURE: the page continues the cover's lower edge
  // and keeps that colour through the tracks and the scrolled toolbar.
  group('the page takes the colour of the lower edge of the cover', () {
    Color pageColour(WidgetTester tester) =>
        tester.widget<Scaffold>(byKey('album-profile-page')).backgroundColor!;

    testWidgets('the cover dissolves into it; text and accent read on it', (
      tester,
    ) async {
      await pump(tester, standard: stage);

      final ground = pageColour(tester);
      // The warm brown of the lower edge (dark enough to keep as it is),
      // not the sky, the gold, or a generic grey.
      expect((ground.r * 255 - 75).abs(), lessThan(4));
      expect((ground.g * 255 - 56).abs(), lessThan(4));
      expect((ground.b * 255 - 40).abs(), lessThan(4));

      // The dissolve starts within the cover and ends below it.
      final cover = coverRect(tester);
      final dissolve = tester.getRect(byKey('album-profile-dissolve'));
      expect(dissolve.top, lessThan(cover.bottom));
      expect(dissolve.bottom, greaterThan(cover.bottom));

      // Play filled with the cover's gold, toned to 4.5:1 on the page; the
      // metadata stays neutral (closure 2: the accent is for Play, the
      // playing song and selected states).
      final summary = tester.widget<Text>(
        find
            .descendant(
              of: byKey('album-profile-summary'),
              matching: find.byType(Text),
            )
            .first,
      );
      final play = tester
          .widget<IconButton>(byKey('album-profile-play-all-button'))
          .style!
          .backgroundColor!
          .resolve(const {})!;
      expect(SonusContrast.ratio(play, ground), greaterThan(4.5));
      expect(HSLColor.fromColor(play).hue, closeTo(39, 12));
      final meta = summary.style!.color!;
      expect(meta, isNot(play));
      final spread =
          [meta.r, meta.g, meta.b].reduce((a, b) => a > b ? a : b) -
          [meta.r, meta.g, meta.b].reduce((a, b) => a < b ? a : b);
      expect(spread, lessThan(0.1));
      expect(SonusContrast.ratio(meta, ground), greaterThan(4.5));
    });

    testWidgets('scrolled, the toolbar is that same colour, with no line', (
      tester,
    ) async {
      await pump(tester, standard: stage);
      final ground = pageColour(tester);
      page(tester).jumpTo(1400);
      await tester.pumpAndSettle();

      final fill = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: byKey('album-profile-toolbar-fill'),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = fill.decoration as BoxDecoration;
      expect(decoration.color!.withValues(alpha: 1), ground);
      expect(decoration.color!.a, greaterThanOrEqualTo(0.9));
      expect(decoration.border, isNull);
    });

    testWidgets('Low effects keeps the flat theme page', (tester) async {
      await pump(
        tester,
        standard: stage,
        spec: const SonusAppearanceSpec(lowEffects: true),
      );
      expect(byKey('album-profile-dissolve'), findsNothing);
      final ground = pageColour(tester);
      expect(
        (ground.r * 255 - 75).abs() < 4 && (ground.g * 255 - 56).abs() < 4,
        isFalse,
      );
    });
  });

  // EXPR-1.5-ACCEPTANCE-CLOSURE, owner decisions 2 and 3: a very bright
  // cover keeps a light page under dark ink where every role reads; track
  // titles are neutral, the accent kept for the playing song and Play.
  group('closure 2: light pages and selective accents', () {
    Color pageColour(WidgetTester tester) =>
        tester.widget<Scaffold>(byKey('album-profile-page')).backgroundColor!;

    Color colourOf(WidgetTester tester, Finder text) => tester
        .renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)).first,
        )
        .text
        .style!
        .color!;

    Color titleColour(WidgetTester tester, String title) =>
        colourOf(tester, find.text(title).first);

    Color playFill(WidgetTester tester) => tester
        .widget<IconButton>(byKey('album-profile-play-all-button'))
        .style!
        .backgroundColor!
        .resolve(const {})!;

    testWidgets('a pale sand cover keeps a light sand page; every text and '
        'icon on it reads at 4.5:1', (tester) async {
      await pump(tester, standard: sand);

      final ground = pageColour(tester);
      expect(ground.computeLuminance(), greaterThan(0.45));
      final hsl = HSLColor.fromColor(ground);
      expect(
        hsl.hue,
        closeTo(HSLColor.fromColor(const Color(0xFFECDCBE)).hue, 8),
      );
      expect(hsl.saturation, greaterThan(0.15));
      final bar = tester.widget<AppBar>(byKey('album-profile-app-bar'));
      expect(bar.systemOverlayStyle!.statusBarIconBrightness, Brightness.dark);

      // Every paragraph (text and icon glyphs) in the hero's text and the
      // tracklist, except those on Play and Shuffle, against the page.
      final controls = [
        byKey('album-profile-play-all-button'),
        byKey('album-profile-shuffle-button'),
      ];
      bool onControl(Element element) {
        for (final control in controls) {
          final found = control.evaluate();
          if (found.isEmpty) continue;
          var inside = false;
          element.visitAncestorElements((ancestor) {
            if (ancestor == found.first) inside = true;
            return !inside;
          });
          if (inside) return true;
        }
        return false;
      }

      final scroll = find.byKey(
        const PageStorageKey<String>('album-profile-scroll'),
      );
      var checked = 0;
      for (final element
          in find
              .descendant(of: scroll, matching: find.byType(RichText))
              .evaluate()) {
        if (onControl(element)) continue;
        final paragraph = element.renderObject! as RenderParagraph;
        if (!paragraph.hasSize || paragraph.size.isEmpty) continue;
        final colour = paragraph.text.style?.color;
        if (colour == null || colour.a == 0) continue;
        final shown = Color.alphaBlend(colour, ground);
        expect(
          SonusContrast.ratio(shown, ground),
          greaterThan(4.5),
          reason: paragraph.text.toPlainText(),
        );
        checked++;
      }
      expect(checked, greaterThan(20));

      // Play's label on its fill; Shuffle's icon on its glass.
      final play = playFill(tester);
      final label = colourOf(tester, byKey('album-profile-play-all-button'));
      expect(SonusContrast.ratio(label, play), greaterThan(4.5));
      final shuffle = tester
          .widget<IconButton>(byKey('album-profile-shuffle-button'))
          .style!
          .backgroundColor!
          .resolve(const {})!;
      final shuffleIcon = colourOf(
        tester,
        byKey('album-profile-shuffle-button'),
      );
      expect(
        SonusContrast.ratio(shuffleIcon, Color.alphaBlend(shuffle, ground)),
        greaterThan(4.5),
      );
    });

    testWidgets('a song menu on the light page reads in its ink', (
      tester,
    ) async {
      await pump(tester, standard: sand);
      await tester.tap(
        find.byKey(const ValueKey<String>('album-track-menu-s1')),
      );
      await tester.pumpAndSettle();

      final label = find.text('Play next');
      final ground = tester
          .widgetList<Material>(
            find.ancestor(of: label, matching: find.byType(Material)),
          )
          .map((material) => material.color)
          .firstWhere((colour) => colour != null && colour.a == 1)!;
      expect(ground.computeLuminance(), greaterThan(0.45));
      final text = colourOf(tester, label);
      final icon = colourOf(tester, find.byIcon(Icons.skip_next_rounded));
      expect(SonusContrast.ratio(text, ground), greaterThan(4.5));
      expect(SonusContrast.ratio(icon, ground), greaterThan(4.5));
    });

    testWidgets('track titles stay neutral when nothing plays', (tester) async {
      for (final cover in [sand, stage]) {
        await pump(tester, standard: cover);
        final play = playFill(tester);
        final neutral = titleColour(tester, 'Locket');
        for (final title in ['Song 1', 'Song 2', 'Song 3']) {
          final colour = titleColour(tester, title);
          expect(colour, isNot(play), reason: '$cover $title');
          expect(
            HSLColor.fromColor(colour).saturation,
            lessThan(0.35),
            reason: '$cover $title',
          );
          expect(colour.withValues(alpha: 1), neutral.withValues(alpha: 1));
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('the playing song takes the accent, readable on its row', (
      tester,
    ) async {
      for (final cover in [sand, stage]) {
        final engine = _PausedOn('s2');
        await pump(
          tester,
          standard: cover,
          playback: PlaybackCoordinator(engine: engine),
        );
        final ground = pageColour(tester);
        final play = playFill(tester);
        final playing = titleColour(tester, 'Song 2');
        final other = titleColour(tester, 'Song 3');
        expect(playing, isNot(other), reason: cover);
        // The accent's own hue, toned to read on its highlighted row.
        expect(
          HSLColor.fromColor(playing).hue,
          closeTo(HSLColor.fromColor(play).hue, 12),
          reason: cover,
        );
        final row = Color.alphaBlend(play.withValues(alpha: 0.22), ground);
        expect(SonusContrast.ratio(playing, row), greaterThan(4.5));
        expect(
          find.byKey(const ValueKey<String>('album-track-playing-s2')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  });

  testWidgets('the stated release format leads the metadata', (tester) async {
    await pump(tester, standard: square, format: ReleaseFormat.ep);

    expect(profileMeta(tester, 'album-profile-summary'), startsWith('EP · 11'));
  });
}

class _Formats extends Fake implements LibraryOrganizationRepository {
  _Formats(this.formats);

  final Map<String, ReleaseFormat> formats;

  @override
  Future<List<AlbumReleaseClassification>> getClassifications() async =>
      const [];

  @override
  Future<List<AlbumReleaseFormat>> getFormats() async => [
    for (final MapEntry(key: id, value: format) in formats.entries)
      AlbumReleaseFormat(
        albumId: id,
        format: format,
        authority: ReleaseClassificationAuthority.manual,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
  ];
}

class _UnusedCollaborators extends Fake
    implements ProjectCollaboratorQueryRepository {}

// Album Profile V2 (App Update 1.5 Expression, acceptance item 11): the
// cover as the page's environment. Real (generated) cover files, so the
// cover's shape, the derived layer and its measured light are the real
// ones; on the Galaxy S26 Ultra's geometry (a 40 dp status bar).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/library_organization_service.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';
import 'package:sonus_next/features/library/domain/repositories/library_organization_repository.dart';
import 'package:sonus_next/features/library/presentation/pages/album_profile_page.dart';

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

void main() {
  final square = _cover('square', 120, 120, (150, 60, 80));
  final portrait = _cover('portrait', 80, 120, (40, 90, 110));
  final landscape = _cover('landscape', 160, 90, (90, 60, 140));
  final tall = _cover('tall', 40, 120, (120, 100, 40));
  final white = _cover('white', 120, 120, (248, 246, 240));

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
    testWidgets('square: edge to edge just under the controls, the derived '
        'layer behind the status bar and toolbar', (tester) async {
      await pump(tester, standard: square);

      final cover = coverRect(tester);
      expect(cover.left, 0);
      expect(cover.width, 384);
      expect(cover.height, closeTo(384, 0.5), reason: 'its own aspect');
      // The toolbar ends 96 dp down (40 dp status bar + 56 dp toolbar).
      expect(cover.top, 92);
      final layer = tester.getRect(byKey('album-profile-artwork-extension'));
      expect(layer.top, lessThanOrEqualTo(0), reason: 'under the status bar');
      expect(layer.bottom, greaterThan(cover.bottom + 300));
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

    testWidgets('a near-white cover gets a shade for the status bar', (
      tester,
    ) async {
      await pump(tester, standard: white);

      expect(byKey('album-profile-status-protection'), findsOneWidget);
      expect(byKey('album-profile-artwork-extension'), findsOneWidget);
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

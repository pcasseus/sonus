import 'package:sonus_next/core/design/context/sonus_context_theme.dart';
import '../../../../support/profile_meta.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_profile_colors.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/library/application/models/library_album_edition.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

import 'album_profile_page_test.dart' as base;

// SN-48J J6: Album Profile atmosphere, edition switching and track list.
void main() {
  const red = SonusArtworkColors(
    accent: Color(0xFFFF8A80),
    container: Color(0xFF8C1D18),
  );
  const blue = SonusArtworkColors(
    accent: Color(0xFF82B1FF),
    container: Color(0xFF0D47A1),
  );

  LibraryTrack track(
    String id, {
    required String edition,
    int number = 1,
    int disc = 1,
    String? title,
  }) => base.createTrack(
    songId: id,
    title: title ?? 'Song $id',
    albumEditionId: edition,
    albumEditionTitle: edition == 'edition-deluxe' ? 'Deluxe' : 'Standard',
    albumEditionType: edition == 'edition-deluxe'
        ? AlbumEditionType.deluxe
        : AlbumEditionType.standard,
    trackNumber: number,
    discNumber: disc,
  );

  LibraryAlbumEdition edition(
    String id,
    String title,
    AlbumEditionType type, {
    bool primary = false,
    String? artworkPath,
  }) => base.createLibraryEdition(
    editionId: id,
    title: title,
    type: type,
    isPrimary: primary,
    artworkPath: artworkPath,
  );

  /// Standard (red artwork) and Deluxe (blue artwork, two bonus tracks).
  base.FakeEditionAwareLibraryQueryRepository standardAndDeluxe() =>
      base.FakeEditionAwareLibraryQueryRepository(
        album: base.createAlbum(
          title: 'Concept Album',
          primaryEditionId: 'edition-standard',
          primaryEditionTitle: 'Standard',
        ),
        editions: [
          edition(
            'edition-standard',
            'Standard',
            AlbumEditionType.standard,
            primary: true,
            artworkPath: '/art/standard.png',
          ),
          edition(
            'edition-deluxe',
            'Deluxe',
            AlbumEditionType.deluxe,
            artworkPath: '/art/deluxe.png',
          ),
        ],
        editionTracks: {
          'edition-standard': [
            track('s1', edition: 'edition-standard', number: 1),
            track('s2', edition: 'edition-standard', number: 2),
          ],
          'edition-deluxe': [
            track('s1', edition: 'edition-deluxe', number: 1),
            track('s2', edition: 'edition-deluxe', number: 2),
            track('d3', edition: 'edition-deluxe', number: 3, title: 'Bonus'),
          ],
        },
      );

  Future<_FakePalette> pump(
    WidgetTester tester, {
    base.FakeEditionAwareLibraryQueryRepository? repository,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = const Size(411, 900),
    double textScale = 1,
    EdgeInsets padding = EdgeInsets.zero,
    Map<String?, SonusArtworkColors?>? colours,
    bool settle = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final palette = _FakePalette(
      colours ??
          {'/art/standard.png': red, '/art/deluxe.png': blue, null: null},
    );

    await tester.pumpWidget(
      base.buildSubject(
        repository: repository ?? standardAndDeluxe(),
        theme: SonusThemeFactory.build(spec),
        artworkPalette: palette,
        appBuilder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            padding: padding,
          ),
          child: child!,
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
    return palette;
  }

  (SonusColors, SonusDecorationTokens) tokensFor(SonusAppearanceSpec spec) {
    final theme = SonusThemeFactory.build(spec);
    return (
      theme.extension<SonusColors>()!,
      theme.extension<SonusDecorationTokens>()!,
    );
  }

  Color pageBackground(WidgetTester tester) => tester
      .widget<Scaffold>(
        find.byKey(const ValueKey<String>('album-profile-page')),
      )
      .backgroundColor!;

  // B5: the track list sits directly on the page, in the profile colours
  // (its rows, menus and sheets take the context's surface).
  Color tracksSurface(WidgetTester tester) => SonusContextTheme.of(
    tester.element(
      find.byKey(const ValueKey<String>('album-profile-tracks-section')),
    ),
  ).surface;

  group('atmosphere', () {
    testWidgets('theme colours show first, then the artwork tints the page '
        'and the track list', (tester) async {
      const spec = SonusAppearanceSpec();
      final (colors, decoration) = tokensFor(spec);
      final tinted = SonusProfileColors.resolve(
        colors: colors,
        decoration: decoration,
        artwork: red,
      );

      await pump(tester, settle: false);
      // Data loads, but artwork colours are not applied yet.
      await tester.pump();
      expect(pageBackground(tester), colors.background);

      await tester.pumpAndSettle();
      expect(pageBackground(tester), tinted.background);
      expect(tracksSurface(tester), tinted.surface);
      expect(tinted.isTinted, isTrue);
    });

    for (final (label, spec) in [
      (
        'Decoration Off',
        const SonusAppearanceSpec(decoration: SonusDecorationIntensity.off),
      ),
      (
        'High contrast',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          highContrast: true,
        ),
      ),
      (
        'Low effects',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          lowEffects: true,
        ),
      ),
    ]) {
      testWidgets('$label keeps the theme colours', (tester) async {
        final (colors, _) = tokensFor(spec);
        await pump(tester, spec: spec);

        expect(pageBackground(tester), colors.background);
        expect(tracksSurface(tester), colors.surface);
      });
    }

    testWidgets('colours ease in, and jump with reduced motion', (
      tester,
    ) async {
      // Standard motion: one frame after the colours arrive, the page is
      // part-way between theme and artwork.
      await pump(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 60));
      final (colors, decoration) = tokensFor(const SonusAppearanceSpec());
      final end = SonusProfileColors.resolve(
        colors: colors,
        decoration: decoration,
        artwork: red,
      ).background;
      final mid = pageBackground(tester);
      expect(mid, isNot(colors.background));
      expect(mid, isNot(end));
      await tester.pumpAndSettle();

      // Reduced motion: straight to the final colour.
      const reduced = SonusAppearanceSpec(reduceMotion: true);
      await pump(tester, spec: reduced, settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final (rc, rd) = tokensFor(reduced);
      expect(
        pageBackground(tester),
        SonusProfileColors.resolve(
          colors: rc,
          decoration: rd,
          artwork: red,
        ).background,
      );
    });

    testWidgets('missing or colourless artwork falls back to the theme', (
      tester,
    ) async {
      final (colors, _) = tokensFor(const SonusAppearanceSpec());
      await pump(
        tester,
        // The palette reports no colour, as for missing, corrupt or
        // greyscale artwork.
        colours: const {},
      );

      expect(pageBackground(tester), colors.background);
      expect(tracksSurface(tester), colors.surface);
    });

    testWidgets('artwork is decoded at display size', (tester) async {
      await pump(tester);

      final image = tester.widget<Image>(find.byType(Image).first);
      expect(image.image, isA<ResizeImage>());
      final width = (image.image as ResizeImage).width!;
      // P2: the cover is larger, and still decoded at its display size.
      final shown = tester.getSize(
        find.byKey(const ValueKey<String>('album-profile-artwork-album-1')),
      );
      final ratio = tester.view.devicePixelRatio;
      expect(width, lessThanOrEqualTo((shown.width * ratio).ceil()));
    });
  });

  group('editions', () {
    testWidgets('switching to Deluxe shows its tracks, count and colours', (
      tester,
    ) async {
      final palette = await pump(tester);
      final (colors, decoration) = tokensFor(const SonusAppearanceSpec());

      expect(find.text('Bonus'), findsNothing);
      expect(profileMeta(tester, 'album-profile-summary'), '2 tracks · 6 min');

      await tester.tap(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('album-profile-edition-segmented-button'),
          ),
          matching: find.text('Deluxe'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bonus'), findsOneWidget);
      expect(profileMeta(tester, 'album-profile-summary'), '3 tracks · 9 min');
      // Rows don't repeat the edition that is already on screen.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('album-track-d3')),
          matching: find.textContaining('Deluxe'),
        ),
        findsNothing,
      );
      // B5 (spec 11.3): the selector names the edition, nothing else does.
      expect(
        find.byKey(
          const ValueKey<String>('album-profile-selected-edition-label'),
        ),
        findsNothing,
      );
      expect(palette.requested, contains('/art/deluxe.png'));
      expect(
        pageBackground(tester),
        SonusProfileColors.resolve(
          colors: colors,
          decoration: decoration,
          artwork: blue,
        ).background,
      );
    });

    testWidgets('one edition shows no selector', (tester) async {
      await pump(
        tester,
        repository: base.FakeEditionAwareLibraryQueryRepository(
          album: base.createAlbum(primaryEditionId: 'edition-standard'),
          editions: [
            edition(
              'edition-standard',
              'Standard',
              AlbumEditionType.standard,
              primary: true,
            ),
          ],
          editionTracks: {
            'edition-standard': [track('s1', edition: 'edition-standard')],
          },
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('album-profile-edition-selector')),
        findsNothing,
      );
      expect(find.text('Deluxe'), findsNothing);
    });

    testWidgets('only the album\'s real editions are offered', (tester) async {
      await pump(
        tester,
        repository: base.FakeEditionAwareLibraryQueryRepository(
          album: base.createAlbum(primaryEditionId: 'edition-standard'),
          editions: [
            edition(
              'edition-standard',
              'Standard',
              AlbumEditionType.standard,
              primary: true,
            ),
            edition(
              'edition-anniversary',
              'Anniversary',
              AlbumEditionType.anniversary,
            ),
          ],
          editionTracks: {
            'edition-standard': [track('s1', edition: 'edition-standard')],
            'edition-anniversary': [
              track('s1', edition: 'edition-anniversary'),
            ],
          },
        ),
      );

      final selector = find.byKey(
        const ValueKey<String>('album-profile-edition-selector'),
      );
      expect(
        find.descendant(of: selector, matching: find.text('Standard')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: selector, matching: find.text('Anniversary')),
        findsOneWidget,
      );
      for (final absent in ['Deluxe', 'Expanded', 'Remaster']) {
        expect(
          find.descendant(of: selector, matching: find.text(absent)),
          findsNothing,
          reason: absent,
        );
      }
    });

    testWidgets('an Other edition is offered by its own name, never "Other" '
        '(SN-50 BUG-03)', (tester) async {
      await pump(
        tester,
        repository: base.FakeEditionAwareLibraryQueryRepository(
          album: base.createAlbum(
            title: 'Skyline',
            primaryEditionId: 'edition-standard',
          ),
          editions: [
            edition(
              'edition-standard',
              'Skyline',
              AlbumEditionType.standard,
              primary: true,
            ),
            edition(
              'edition-other',
              'Skyline (Remixes)',
              AlbumEditionType.other,
            ),
          ],
          editionTracks: {
            'edition-standard': [track('s1', edition: 'edition-standard')],
            'edition-other': [track('s1', edition: 'edition-other')],
          },
        ),
      );

      final selector = find.byKey(
        const ValueKey<String>('album-profile-edition-selector'),
      );
      expect(
        find.descendant(of: selector, matching: find.text('Remixes')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: selector, matching: find.text('Other')),
        findsNothing,
      );
    });

    testWidgets('long edition titles wrap on small screens and still switch', (
      tester,
    ) async {
      const longTitle = 'Unless You Want It To Be (Extended Edition Version)';
      await pump(
        tester,
        size: const Size(320, 900),
        textScale: 2,
        repository: base.FakeEditionAwareLibraryQueryRepository(
          album: base.createAlbum(primaryEditionId: 'edition-standard'),
          editions: [
            edition(
              'edition-standard',
              'Standard',
              AlbumEditionType.standard,
              primary: true,
            ),
            edition('edition-long', longTitle, AlbumEditionType.other),
          ],
          editionTracks: {
            'edition-standard': [track('s1', edition: 'edition-standard')],
            'edition-long': [
              track('s1', edition: 'edition-long'),
              track('x2', edition: 'edition-long', number: 2, title: 'Extra'),
            ],
          },
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('album-profile-edition-choices')),
        findsOneWidget,
      );
      final rect = tester.getRect(find.text(longTitle));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      // Regression (J6 QA): chips force one line, which clipped the title.
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(longTitle))
            .didExceedMaxLines,
        isFalse,
      );
      expect(tester.takeException(), isNull);

      final choice = find.byKey(
        const ValueKey<String>('album-profile-edition-choice-edition-long'),
      );
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Extra'),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(
                const PageStorageKey<String>('album-profile-scroll'),
              ),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Extra'), findsOneWidget);
    });
  });

  group('track list', () {
    testWidgets('multi-disc editions get disc headings in the existing order', (
      tester,
    ) async {
      await pump(
        tester,
        repository: base.FakeEditionAwareLibraryQueryRepository(
          album: base.createAlbum(primaryEditionId: 'edition-standard'),
          editions: [
            edition(
              'edition-standard',
              'Standard',
              AlbumEditionType.standard,
              primary: true,
            ),
          ],
          editionTracks: {
            'edition-standard': [
              track('a', edition: 'edition-standard', number: 1, disc: 1),
              track('b', edition: 'edition-standard', number: 2, disc: 1),
              track('c', edition: 'edition-standard', number: 1, disc: 2),
            ],
          },
        ),
      );

      expect(find.text('Disc 1'), findsOneWidget);
      expect(find.text('Disc 2'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Disc 2')).dy,
        greaterThan(tester.getTopLeft(find.text('Song b')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Disc 2')).dy,
        lessThan(tester.getTopLeft(find.text('Song c')).dy),
      );
    });

    testWidgets('single-disc editions have no disc headings', (tester) async {
      await pump(tester);

      expect(find.textContaining('Disc '), findsNothing);
    });

    testWidgets('double-digit track numbers stay on one line at 2x text', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(320, 8000),
        textScale: 2,
        repository: base.FakeEditionAwareLibraryQueryRepository(
          album: base.createAlbum(primaryEditionId: 'edition-standard'),
          editions: [
            edition(
              'edition-standard',
              'Standard',
              AlbumEditionType.standard,
              primary: true,
            ),
          ],
          editionTracks: {
            'edition-standard': [
              for (var n = 1; n <= 12; n++)
                track('t$n', edition: 'edition-standard', number: n),
            ],
          },
        ),
      );

      final number = find.descendant(
        of: find.byKey(const ValueKey<String>('album-track-t12')),
        matching: find.text('12'),
      );
      expect(number, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(number);
      final oneLine = TextPainter(
        text: paragraph.text,
        textScaler: paragraph.textScaler,
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      expect(paragraph.size.height, lessThanOrEqualTo(oneLine.height + 0.5));
      oneLine.dispose();
    });

    // Regression (J6 QA): at 320dp and 2x text the number, duration and
    // menu left the title so little width that words broke apart.
    testWidgets('large text moves the duration to the credit line', (
      tester,
    ) async {
      await pump(tester, size: const Size(320, 4000), textScale: 2);

      final row = find.byKey(const ValueKey<String>('album-track-s1'));
      final duration = find.descendant(
        of: row,
        matching: find.textContaining('3:00'),
      );
      final title = find.descendant(of: row, matching: find.text('Song s1'));
      expect(duration, findsOneWidget);
      // Beneath the title, on the credit line, not beside it.
      expect(
        tester.getTopLeft(duration).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(title).dy - 1),
      );
      expect(
        tester.getSize(title).width,
        greaterThan(tester.getSize(row).width * 0.5),
      );
    });

    testWidgets('the list leaves room for anything anchored at the bottom', (
      tester,
    ) async {
      await pump(tester, padding: const EdgeInsets.only(bottom: 120));

      // The track list is the last sliver; its padding clears the inset.
      final paddings = tester.widgetList<SliverPadding>(
        find.descendant(
          of: find.byKey(const PageStorageKey<String>('album-profile-scroll')),
          matching: find.byType(SliverPadding),
        ),
      );
      expect(
        (paddings.last.padding as EdgeInsets).bottom,
        greaterThanOrEqualTo(120),
      );
    });
  });

  // UI redesign P2: artwork-adaptive page, a collapsing artwork header and
  // the track list on glass.
  group('P2 album revamp', () {
    Finder byKey(String key) => find.byKey(ValueKey<String>(key));

    BoxDecoration background(WidgetTester tester) =>
        tester
                .widget<DecoratedBox>(byKey('album-profile-background'))
                .decoration
            as BoxDecoration;

    ScrollableState page(WidgetTester tester) => tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('album-profile-scroll'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    testWidgets('the page runs from the artwork\'s colour to the theme', (
      tester,
    ) async {
      final (colors, decoration) = tokensFor(const SonusAppearanceSpec());
      await pump(tester, colours: {'/art/standard.png': blue, null: null});

      final profile = SonusProfileColors.resolve(
        colors: colors,
        decoration: decoration,
        artwork: blue,
      );
      final gradient = background(tester).gradient! as LinearGradient;
      expect(gradient.colors, [profile.background, profile.backgroundDeep]);
      expect(tracksSurface(tester), profile.surface);
    });

    double toolbarTitleOpacity(WidgetTester tester) =>
        tester.widget<Opacity>(byKey('album-profile-toolbar-title')).opacity;

    // Album Profile V2 (acceptance item 11), after B5 spec 11.1 and 11.5:
    // the cover runs edge to edge just under the toolbar's controls and
    // scrolls away with the hero; once the title has gone under the
    // toolbar, the toolbar fills in and names the release, compact.
    testWidgets('phones: an edge-to-edge cover under the controls; once the '
        'title scrolls away the toolbar fills in and names the release', (
      tester,
    ) async {
      // A release long enough to scroll its cover away.
      final long = base.FakeEditionAwareLibraryQueryRepository(
        album: base.createAlbum(
          title: 'Concept Album',
          primaryEditionId: 'edition-standard',
          primaryEditionTitle: 'Standard',
        ),
        editions: [
          edition(
            'edition-standard',
            'Standard',
            AlbumEditionType.standard,
            primary: true,
            artworkPath: '/art/standard.png',
          ),
        ],
        editionTracks: {
          'edition-standard': [
            for (var i = 1; i <= 14; i++)
              track('t$i', edition: 'edition-standard', number: i),
          ],
        },
      );
      await pump(tester, repository: long);

      expect(byKey('album-profile-collapsing-hero'), findsNothing);
      expect(
        find.descendant(
          of: byKey('album-profile-hero'),
          matching: byKey('album-profile-artwork-album-1'),
        ),
        findsOneWidget,
      );
      final art = tester.getRect(byKey('album-profile-artwork-album-1'));
      // The page's full width. Closure: a square cover starts at the very
      // top of the screen, under the toolbar's controls.
      expect(art.width, 411);
      expect(art.left, 0);
      expect(art.top, 0);
      // At rest: no fill, the toolbar's title invisible and not read.
      expect(byKey('album-profile-toolbar-fill'), findsNothing);
      expect(toolbarTitleOpacity(tester), 0);
      expect(find.bySemanticsLabel('Concept Album'), findsOneWidget);

      page(tester).position.jumpTo(art.bottom + 160);
      await tester.pumpAndSettle();

      expect(byKey('album-profile-toolbar-fill'), findsOneWidget);
      expect(toolbarTitleOpacity(tester), 1);
      expect(
        find.descendant(
          of: byKey('album-profile-app-bar'),
          matching: find.text('Concept Album'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getRect(byKey('album-profile-app-bar')).height,
        lessThanOrEqualTo(kToolbarHeight + 1),
        reason: 'a compact toolbar',
      );
      expect(byKey('album-profile-artwork-menu').hitTestable(), findsOneWidget);

      // Back at the top, the toolbar is clear again.
      page(tester).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(byKey('album-profile-toolbar-fill'), findsNothing);
      expect(toolbarTitleOpacity(tester), 0);
    });

    testWidgets('reduced motion: the toolbar fills in and names the '
        'release at once', (tester) async {
      await pump(tester, spec: const SonusAppearanceSpec(reduceMotion: true));
      final art = tester.getRect(byKey('album-profile-artwork-album-1'));

      page(tester).position.jumpTo(art.bottom + 160);
      // One frame, no settling.
      await tester.pump();
      await tester.pump();

      expect(toolbarTitleOpacity(tester), 1);
      expect(byKey('album-profile-toolbar-fill'), findsOneWidget);
    });

    testWidgets('wide screens keep the cover beside the details, no '
        'collapsing header', (tester) async {
      await pump(tester, size: const Size(800, 900));

      expect(byKey('album-profile-collapsing-hero'), findsNothing);
      expect(byKey('album-profile-artwork-album-1'), findsOneWidget);
    });

    // B5 (spec 11.4): no panel around the tracks.
    testWidgets('tracks on the page with hairlines between rows', (
      tester,
    ) async {
      await pump(tester);

      expect(byKey('sonus-frosted-glass-surface'), findsNothing);
      final glass = byKey('album-profile-tracks-section');
      expect(
        find.descendant(of: glass, matching: byKey('album-track-s1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: glass, matching: find.byType(Divider)),
        findsOneWidget,
        reason: 'two tracks, one hairline',
      );
      expect(tester.takeException(), isNull);
    });

    for (final (label, spec) in [
      (
        'Low effects',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          lowEffects: true,
        ),
      ),
      (
        'High contrast',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          highContrast: true,
        ),
      ),
      (
        'Decoration Off',
        const SonusAppearanceSpec(decoration: SonusDecorationIntensity.off),
      ),
    ]) {
      testWidgets('$label: flat page, tracks on the page, no bleed', (
        tester,
      ) async {
        final (colors, _) = tokensFor(spec);
        await pump(tester, spec: spec);

        expect(background(tester).gradient, isNull);
        expect(background(tester).color, colors.background);
        expect(byKey('sonus-frosted-glass-surface'), findsNothing);
        expect(byKey('sonus-artwork-bleed'), findsNothing);
        expect(byKey('album-profile-artwork-extension'), findsNothing);
      });
    }

    testWidgets('editions still switch, the header follows the new cover', (
      tester,
    ) async {
      final palette = await pump(tester);

      await tester.tap(
        find.descendant(
          of: byKey('album-profile-edition-segmented-button'),
          matching: find.text('Deluxe'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bonus'), findsOneWidget);
      expect(palette.requested, contains('/art/deluxe.png'));
      expect(byKey('album-profile-collapsing-hero'), findsNothing);
      expect(
        find.descendant(
          of: byKey('album-profile-hero'),
          matching: byKey('album-profile-artwork-album-1'),
        ),
        findsOneWidget,
      );
    });
  });

  // UI redesign V2: the selected edition's cover is the environment of the
  // whole page; nothing is a fixed palette.
  group('V2 visual fidelity', () {
    Finder byKey(String key) => find.byKey(ValueKey<String>(key));

    // As Sonus's palette extraction gives them for a dark theme.
    const palettes = <String, (SonusArtworkColors, double)>{
      'cool blue': (
        SonusArtworkColors(
          accent: Color(0xFFA8C8FF),
          container: Color(0xFF1B3A63),
        ),
        213,
      ),
      'vivid pink': (
        SonusArtworkColors(
          accent: Color(0xFFFFB0CF),
          container: Color(0xFF8A1F58),
        ),
        327,
      ),
      'warm orange': (
        SonusArtworkColors(
          accent: Color(0xFFFFB77C),
          container: Color(0xFF7A3A00),
        ),
        28,
      ),
      'green': (
        SonusArtworkColors(
          accent: Color(0xFF8FD99A),
          container: Color(0xFF1C5228),
        ),
        135,
      ),
    };

    double hueDistance(double a, double b) {
      final d = (a - b).abs() % 360;
      return d > 180 ? 360 - d : d;
    }

    for (final MapEntry(key: name, value: (artwork, hue)) in palettes.entries) {
      testWidgets('$name cover: a $name page, controls and track list', (
        tester,
      ) async {
        final (colors, decoration) = tokensFor(const SonusAppearanceSpec());
        await pump(tester, colours: {'/art/standard.png': artwork, null: null});

        final profile = SonusProfileColors.resolve(
          colors: colors,
          decoration: decoration,
          artwork: artwork,
        );
        for (final ground in [profile.background, profile.backgroundDeep]) {
          final hsl = HSLColor.fromColor(ground);
          expect(hueDistance(hsl.hue, hue), lessThan(30), reason: name);
          expect(hsl.saturation, greaterThan(0.2), reason: 'not charcoal');
        }
        expect(pageBackground(tester), profile.background);
        expect(tracksSurface(tester), profile.surface);
        // The compact Play takes the cover's colour too.
        final play = tester
            .widget<IconButton>(byKey('album-profile-play-all-button'))
            .style!
            .backgroundColor!
            .resolve(const {})!;
        expect(
          hueDistance(HSLColor.fromColor(play).hue, hue),
          lessThan(30),
          reason: name,
        );
      });
    }

    // Album Profile V2: the artwork itself carries the top of the page
    // (no light pools); the toolbar is clear over it and fills in, frosted,
    // only once the hero's title has scrolled under it.
    testWidgets('the artwork, not light pools, carries the page; the '
        'toolbar fills in, frosted, only once scrolled', (tester) async {
      final long = base.FakeEditionAwareLibraryQueryRepository(
        album: base.createAlbum(
          title: 'Concept Album',
          primaryEditionId: 'edition-standard',
          primaryEditionTitle: 'Standard',
        ),
        editions: [
          edition(
            'edition-standard',
            'Standard',
            AlbumEditionType.standard,
            primary: true,
            artworkPath: '/art/standard.png',
          ),
        ],
        editionTracks: {
          'edition-standard': [
            for (var i = 1; i <= 14; i++)
              track('t$i', edition: 'edition-standard', number: i),
          ],
        },
      );
      await pump(tester, repository: long);

      expect(byKey('sonus-profile-light-high'), findsNothing);
      expect(byKey('album-profile-toolbar-fill'), findsNothing);
      // Closure: at rest, only the controls' glass discs blur what is
      // under them; the bar itself is clear.
      expect(
        find.descendant(
          of: byKey('album-profile-artwork-menu'),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: byKey('album-profile-artwork-menu'),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
        reason: 'a glass control',
      );

      tester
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
          .position
          .jumpTo(900);
      await tester.pumpAndSettle();
      expect(byKey('album-profile-toolbar-fill'), findsOneWidget);
      // The bar frosts; the controls lose their own glass on it.
      expect(
        find.descendant(
          of: byKey('album-profile-toolbar-fill'),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: byKey('album-profile-app-bar'),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );
    });

    BoxDecoration coverFrame(WidgetTester tester) =>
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

    // Album Profile V2: an edge-to-edge cover is part of the page, with
    // no frame, rim or shadow; a framed cover (wide screens) keeps B5's
    // soft depth where glow is allowed.
    testWidgets('an edge-to-edge cover has no frame; a framed cover keeps '
        'its soft depth', (tester) async {
      await pump(tester);

      expect(coverFrame(tester).border, isNull);
      expect(coverFrame(tester).boxShadow, isNull);
      expect(coverFrame(tester).borderRadius, BorderRadius.zero);

      await pump(tester, size: const Size(800, 900));
      expect(coverFrame(tester).border, isNull);
      expect(coverFrame(tester).boxShadow, isNotEmpty);
    });

    // Album Profile V2: the hero sits on the artwork stage, whose derived
    // layer replaces B5's bleed (drawn once the cover is decoded and
    // measured: see album_profile_v2_test.dart, with real files).
    testWidgets('the hero sits on the artwork stage', (tester) async {
      await pump(tester);

      expect(
        find.descendant(
          of: byKey('album-profile-stage'),
          matching: byKey('album-profile-hero'),
        ),
        findsOneWidget,
      );
      expect(byKey('sonus-artwork-bleed'), findsNothing);
    });

    testWidgets('Low effects: no light pools, the plain cover', (tester) async {
      await pump(
        tester,
        spec: const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          lowEffects: true,
        ),
      );

      expect(byKey('sonus-profile-light-high'), findsNothing);
      expect(byKey('sonus-artwork-bleed'), findsNothing);
      expect(coverFrame(tester).border, isNull);
      expect(coverFrame(tester).boxShadow, isNull);
    });
  });

  group('layout', () {
    for (final id in SonusThemeId.values) {
      testWidgets('${id.label} fits 320dp at 2x text', (tester) async {
        await pump(
          tester,
          spec: SonusAppearanceSpec(themeId: id),
          size: const Size(320, 4000),
          textScale: 2,
        );

        expect(tester.takeException(), isNull);
        // Upper-cased where the theme sets display text in capitals.
        expect(
          find.text('Concept Album').evaluate().isNotEmpty ||
              find.text('CONCEPT ALBUM').evaluate().isNotEmpty,
          isTrue,
        );
      });
    }

    for (final level in SonusDecorationIntensity.values) {
      testWidgets('Decoration ${level.label} renders cleanly', (tester) async {
        await pump(tester, spec: SonusAppearanceSpec(decoration: level));

        expect(tester.takeException(), isNull);
      });
    }

    // B5: the immersive hero stays readable aloud. The title is a
    // heading, each metadata line is read as one phrase, and every compact
    // control has a name.
    testWidgets('screen readers: a heading, joined metadata, named controls', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);

      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp(r'^Concept Album$')).first,
        ),
        matchesSemantics(label: 'Concept Album', isHeader: true),
      );
      expect(find.bySemanticsLabel('2 tracks, 6 min'), findsOneWidget);
      // The root route has nowhere to go back to; pushed, Back shows
      // (test/visual_lab/expression_b5).
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.byTooltip('Release actions'), findsOneWidget);
      expect(find.byTooltip('Play'), findsOneWidget);
      expect(find.byTooltip('Shuffle off'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('wide screens put the artwork beside the details', (
      tester,
    ) async {
      await pump(tester, size: const Size(800, 600));

      final artwork = tester.getRect(
        find.byKey(const ValueKey<String>('album-profile-artwork-album-1')),
      );
      final title = tester.getRect(
        find.byKey(const ValueKey<String>('album-profile-title-album-1')),
      );
      expect(title.left, greaterThan(artwork.right));
      // The first tracks are on screen.
      expect(find.text('Song s1').hitTestable(), findsOneWidget);
    });
  });
}

/// Returns fixed colours per artwork path, without reading files.
class _FakePalette extends SonusArtworkPalette {
  _FakePalette(this.colours);

  final Map<String?, SonusArtworkColors?> colours;
  final requested = <String?>[];

  @override
  Future<SonusArtworkColors?> colorsFor(
    String? artworkPath, {
    required Brightness brightness,
  }) async {
    requested.add(artworkPath);
    return colours[artworkPath];
  }
}

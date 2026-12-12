// Layout and accessibility tests for one magazine cover: small screens,
// text scaling, long names, the fallback font, side lines and semantics
// (approved small-screen fixes L1-L6, user decisions 2026-12-04).
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_cover_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_headline_catalog.dart';
import 'package:sonus_next/core/design/sonus_brand.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';

import '../../support/homecoming_cover_fixtures.dart';
import '../../../../support/device_layout.dart' show realRobotoFamily;
import '../../support/homecoming_test_fonts.dart';

final _issue = MagazineIssue(month: MagazineMonth(2026, 12));

MagazineCoverCopy _copy(
  MagazineCover cover, {
  Set<MagazineInsideSection> inside = const {},
}) => MagazineCoverCopyBuilder.build(
  cover,
  issue: _issue,
  inside: inside,
  canImportMusic: true,
  canShuffleLibrary: true,
);

Future<MagazineCoverLayout> _pump(
  WidgetTester tester,
  MagazineCoverCopy copy, {
  Size size = const Size(393, 852),
  double textScale = 1,
  VoidCallback? onAction,
  String? artworkPath,
  double bottomReserve = 56,
  double topReserve = 0,
  CoverArtworkInsights? insights,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  MagazineCoverLayout? layout;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(fontFamily: realRobotoFamily),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Material(
            child: MagazineCoverView(
              copy: copy,
              artworkPath: artworkPath,
              bottomReserve: bottomReserve,
              topReserve: topReserve,
              onAction: onAction,
              insights: insights,
              onLayout: (value) => layout = value,
            ),
          ),
        ),
      ),
    ),
  );
  return layout!;
}

/// Insights that report one fixed, already finished analysis (adaptive
/// framing tests): the cover lays out with it from its first frame.
class _FixedInsights extends CoverArtworkInsights {
  _FixedInsights.of(this.analysis);

  _FixedInsights(ArtworkFraming framing)
    : analysis = CoverArtworkAnalysis(
        mastheadBand: const ArtworkRegion(
          luminance: 0.1,
          spread: 0.05,
          detail: 0.02,
        ),
        leftSide: const ArtworkRegion(
          luminance: 0.1,
          spread: 0.05,
          detail: 0.02,
        ),
        rightSide: const ArtworkRegion(
          luminance: 0.1,
          spread: 0.05,
          detail: 0.02,
        ),
        baseColor: const Color(0xFF101010),
        framing: framing,
      );

  final CoverArtworkAnalysis analysis;

  @override
  CoverArtworkAnalysis? cached(String key) => analysis;

  @override
  Future<CoverArtworkAnalysis?> analyse(
    String path, {
    double visibleWidth = 1,
  }) => Future.value(analysis);
}

/// A generated 48 px artwork's real analysis (the top-anchor rule's
/// measurements included): a plain night sky over the top 60 %, a busy,
/// colourful subject below it.
CoverArtworkAnalysis _quietTopAnalysis() {
  const n = 48;
  final bytes = Uint8List(n * n * 4);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final i = (y * n + x) * 4;
      final v = ((x * 7 + y * 13) * 2654435761) & 0xFF;
      final subject = y >= 29 && y < 40 && x >= 12 && x < 36;
      final c = !subject
          ? const [14, 16, 22]
          : (x + y).isEven
          ? [v ~/ 3, 255 - v, 200]
          : const [20, 30, 60];
      bytes[i] = c[0];
      bytes[i + 1] = c[1];
      bytes[i + 2] = c[2];
      bytes[i + 3] = 255;
    }
  }
  return CoverArtworkAnalysis.fromRgba(bytes, n, n);
}

void main() {
  // The app's real fonts, so wrapping matches a phone.
  setUpAll(loadHomecomingTestFonts);

  final covers = <String, MagazineCover>{
    'artist': artistCover(),
    'song': songCover(),
    'album': albumCover(),
    'library': LibraryMagazineCover(
      songCount: 2418,
      artistCount: 312,
      releaseCount: 268,
      newestRelease: releaseSubject(),
    ),
    'welcome': const WelcomeMagazineCover(),
    'last-month artist': artistCover(month: november),
    'historical artist': artistCover(historical: true),
    'long artist': artistCover(name: 'The Velvet Cartographers & Friends'),
    'long song': songCover(
      title: 'Everything I Never Said Out Loud (Acoustic Version)',
    ),
    'long album': albumCover(title: 'Live at the Örebro Konserthus'),
  };
  const sizes = [
    Size(320, 693),
    Size(360, 780),
    Size(393, 852),
    Size(412, 915),
    Size(393, 600),
  ];
  const scales = [1.0, 1.3, 2.0];

  testWidgets('every cover, size and text scale: complete text, no overflow', (
    tester,
  ) async {
    for (final MapEntry(key: name, value: cover) in covers.entries) {
      final copy = _copy(cover);
      for (final size in sizes) {
        for (final scale in scales) {
          final where = '$name at ${size.width}x${size.height}, text $scale';
          final layout = await _pump(
            tester,
            copy,
            size: size,
            textScale: scale,
            onAction: () {},
          );
          expect(tester.takeException(), isNull, reason: where);
          for (final fact in _shownFacts(copy)) {
            expect(find.text(fact), findsOneWidget, reason: '$where: $fact');
            // On standard phone heights every fact is on screen at rest,
            // above the indicator; shorter screens at 2x text may scroll.
            if (size.height >= 780) {
              expect(
                tester.getRect(find.text(fact)).bottom,
                lessThanOrEqualTo(size.height - 56),
                reason: '$where: $fact is cut off',
              );
            }
          }
          // UI polish 2026-12-11: no boxed "Top artist · December so far"
          // on a ranked cover; its headline says what it is.
          expect(
            find.text(copy.kicker.toUpperCase()),
            copy.showsKicker ? findsOneWidget : findsNothing,
            reason: where,
          );
          if (copy.editorial != null) {
            expect(_headline(copy), findsOneWidget);
          }
          for (final stat in copy.stats) {
            expect(find.text(stat.value), findsOneWidget, reason: where);
          }
          if (scale > MagazineCoverView.largeTextScale) {
            expect(layout.stacked, isTrue, reason: where);
            expect(layout.leftSideLine || layout.rightSideLine, isFalse);
          }
          if (size.width < MagazineCoverView.sideLineMinWidth) {
            expect(layout.leftSideLine || layout.rightSideLine, isFalse);
          }
        }
      }
    }
  });

  group('L1: long names are kept whole', () {
    testWidgets('at 320 dp, in up to three lines', (tester) async {
      for (final name in ['long artist', 'long song', 'long album']) {
        final copy = _copy(covers[name]!);
        final layout = await _pump(tester, copy, size: const Size(320, 693));
        expect(layout.nameEllipsized, isFalse, reason: name);
        expect(layout.nameLines, lessThanOrEqualTo(3), reason: name);
        expect(find.text(copy.name), findsOneWidget);
      }
    });

    testWidgets('a short name stays large', (tester) async {
      final layout = await _pump(tester, _copy(songCover()));
      expect(layout.nameSize, MagazineCoverView.songSteps.first);
      expect(layout.nameLines, 1);
    });

    testWidgets('the name grows with text size only up to 1.3x', (
      tester,
    ) async {
      await _pump(tester, _copy(artistCover()), textScale: 2);
      final name = tester.widget<Text>(find.text('Mira Solenne'));
      expect(name.textScaler, const TextScaler.linear(1.3));
      final fact = tester.widget<Text>(find.text('1,204 streams'));
      expect(fact.textScaler, const TextScaler.linear(2));
    });
  });

  group('names as stored', () {
    testWidgets('capitalisation and accents are never changed', (tester) async {
      final copy = _copy(
        albumCover(title: 'nightglass (Deluxe)', artistName: 'zoë ångström'),
      );
      await _pump(tester, copy);
      expect(find.text('nightglass (Deluxe)'), findsOneWidget);
      expect(find.text('zoë ångström'), findsOneWidget);
      expect(find.text('ZOË ÅNGSTRÖM'), findsNothing);
    });

    testWidgets('a name Fraunces cannot draw is set wholly in the app font', (
      tester,
    ) async {
      final layout = await _pump(
        tester,
        _copy(artistCover(name: 'Алина Морозова')),
      );
      expect(layout.nameInFraunces, isFalse);
      final name = tester.widget<Text>(find.text('Алина Морозова'));
      expect(name.style!.fontFamily, realRobotoFamily, reason: 'the app font');

      final latin = await _pump(
        tester,
        _copy(artistCover(name: 'Zoë Ångström')),
      );
      expect(latin.nameInFraunces, isTrue);
      expect(
        tester.widget<Text>(find.text('Zoë Ångström')).style!.fontFamily,
        'Fraunces',
      );
    });
  });

  group('L3: side lines', () {
    testWidgets('shown on a wide cover with quiet background', (tester) async {
      final layout = await _pump(
        tester,
        _copy(artistCover(), inside: {MagazineInsideSection.heavyRotation}),
      );
      expect(layout.leftSideLine, isTrue);
      expect(layout.rightSideLine, isTrue);
      expect(find.text('INSIDE:'), findsOneWidget);
    });

    testWidgets('hidden on narrow covers and larger text', (tester) async {
      final copy = _copy(
        artistCover(),
        inside: {MagazineInsideSection.heavyRotation},
      );
      for (final (size, scale) in [
        (const Size(330, 852), 1.0),
        (const Size(393, 852), 1.5),
      ]) {
        final layout = await _pump(tester, copy, size: size, textScale: scale);
        expect(layout.leftSideLine, isFalse);
        expect(layout.rightSideLine, isFalse);
      }
    });

    testWidgets('hidden while artwork is unmeasured or unreadable', (
      tester,
    ) async {
      final layout = await _pump(
        tester,
        _copy(artistCover(artworkPath: 'Z:/missing/artwork.jpg')),
        artworkPath: 'Z:/missing/artwork.jpg',
      );
      expect(layout.leftSideLine, isFalse);
      expect(layout.masthead, MastheadTreatment.overlaid);
      expect(tester.takeException(), isNull);
    });

    test('words are packed into short rows', () {
      expect(sideLineRows('The song of the moment'), [
        'THE SONG',
        'OF THE',
        'MOMENT',
      ]);
      expect(sideLineRows('Inside: Hot 100 Bulletin'), [
        'INSIDE:',
        'HOT 100',
        'BULLETIN',
      ]);
      // EXPR-1.5-ACCEPTANCE item 8: the weekly Top 10's teaser, four short
      // rows (within the side line's 110-unit room; narrower than
      // BULLETIN).
      expect(sideLineRows("Inside: This Week's Top 10"), [
        'INSIDE:',
        'THIS',
        "WEEK'S",
        'TOP 10',
      ]);
    });
  });

  group('compositions', () {
    testWidgets('without artwork: the artwork-safe field, overlaid masthead', (
      tester,
    ) async {
      final layout = await _pump(tester, _copy(songCover()));
      expect(layout.masthead, MastheadTreatment.overlaid);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('artwork is shown as it is: whole and untouched for Song '
        'and Album (Song canvas and Album A7, 2026-12-05)', (tester) async {
      Image artwork() =>
          tester.widget<Image>(find.byKey(MagazineCoverView.artworkKey));
      final song = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/a.png')),
        artworkPath: 'Z:/a.png',
      );
      // The Song's hero (EXPR-1.5-REFINEMENT, Option A): unmeasured, the
      // whole square a little enlarged, over the cover's ink, its top edge
      // dissolving through a gradient mask - never blurred, tinted or
      // filtered itself, no copy of it anywhere, and not announced.
      expect(song.stacked, isFalse);
      expect(song.hero, CoverHeroPlacement.enlargedFill);
      expect(artwork().fit, anyOf(BoxFit.contain, BoxFit.cover));
      expect(artwork().color, isNull);
      expect(artwork().colorBlendMode, isNull);
      expect(artwork().opacity, isNull);
      expect(artwork().excludeFromSemantics, isTrue);
      expect(find.byType(Image), findsOneWidget, reason: 'no blurred copy');
      final mask = find.ancestor(
        of: find.byKey(MagazineCoverView.artworkKey),
        matching: find.byType(ShaderMask),
      );
      expect(mask, findsOneWidget);
      expect(tester.widget<ShaderMask>(mask).blendMode, BlendMode.dstIn);
      for (final type in [
        ImageFiltered,
        BackdropFilter,
        Opacity,
        ColorFiltered,
      ]) {
        expect(
          find.ancestor(
            of: find.byKey(MagazineCoverView.artworkKey),
            matching: find.byType(type),
          ),
          findsNothing,
          reason: '$type',
        );
      }
      final album = await _pump(
        tester,
        _copy(albumCover(artworkPath: 'Z:/b.png')),
        artworkPath: 'Z:/b.png',
      );
      // The Album shares the Song's hero: full bleed, the same mask.
      expect(album.stacked, isFalse);
      expect(album.hero, CoverHeroPlacement.enlargedFill);
      expect(artwork().fit, anyOf(BoxFit.contain, BoxFit.cover));
      expect(mask, findsOneWidget);
      expect(find.byType(Image), findsOneWidget, reason: 'no blurred copy');
      for (final type in [ImageFiltered, ColorFiltered, Opacity]) {
        expect(
          find.ancestor(
            of: find.byKey(MagazineCoverView.artworkKey),
            matching: find.byType(type),
          ),
          findsNothing,
          reason: 'Album: $type',
        );
      }
      expect(artwork().color, isNull);
      expect(artwork().colorBlendMode, isNull);
    });

    testWidgets('no blurred or mirrored copy of the artwork on any hero: '
        'the picture alone over the ink (EXPR-1.5-REFINEMENT)', (tester) async {
      for (final copy in [
        _copy(artistCover(artworkPath: 'Z:/p.png')),
        _copy(songCover(artworkPath: 'Z:/s.png')),
        _copy(albumCover(artworkPath: 'Z:/b.png')),
      ]) {
        for (final scale in [1.0, 2.0]) {
          final where = '${copy.kind.name} text $scale';
          final layout = await _pump(
            tester,
            copy,
            artworkPath: 'Z:/${copy.kind.name}.png',
            size: const Size(384, 594),
            textScale: scale,
          );
          expect(layout.hero, CoverHeroPlacement.enlargedFill, reason: where);
          expect(find.byType(Image), findsOneWidget, reason: where);
          expect(find.byType(ImageFiltered), findsNothing, reason: where);
          expect(find.byType(BackdropFilter), findsNothing, reason: where);
          expect(
            tester
                .widget<Image>(find.byKey(MagazineCoverView.artworkKey))
                .excludeFromSemantics,
            isTrue,
          );
        }
      }
    });

    Rect mastheadBox(WidgetTester tester) =>
        tester.getRect(find.byType(FittedBox).first);

    // The S26 Ultra's in-page cover: 502 dp, of which the pager's controls
    // take 56 (2026-12-05 calibration).
    const s26 = Size(384, 502);
    const s26Visible = Size(384, 446);

    Rect artRect(WidgetTester tester) =>
        tester.getRect(find.byKey(MagazineCoverView.artworkKey));

    void expectUntouched(WidgetTester tester) {
      final artwork = find.byKey(MagazineCoverView.artworkKey);
      // Only an edge mask may lie over the picture: never a blur, tint or
      // opacity, and nothing filters what lies beneath it.
      for (final type in [
        ImageFiltered,
        BackdropFilter,
        Opacity,
        ColorFiltered,
      ]) {
        expect(
          find.ancestor(of: artwork, matching: find.byType(type)),
          findsNothing,
          reason: '$type',
        );
      }
      expect(find.byType(BackdropFilter), findsNothing);
      final image = tester.widget<Image>(artwork);
      expect(image.fit, anyOf(BoxFit.contain, BoxFit.cover));
      expect(image.color, isNull);
      expect(image.colorBlendMode, isNull);
      expect(image.opacity, isNull);
      expect(image.excludeFromSemantics, isTrue);
    }

    test('Album A7: the shipped composition is the adaptive one', () {
      expect(
        MagazineCoverView.debugAlbumComposition,
        AlbumComposition.adaptive,
      );
    });

    testWidgets('Album hero A: unmeasured artwork is shown whole, '
        'enlarged 1.1x and centred, raised so the masthead stands on at '
        'most its top fifth, its top dissolving into the ink (no tile, no '
        'panel, no blurred copy)', (tester) async {
      for (final size in [s26, const Size(393, 852), const Size(320, 420)]) {
        final copy = _copy(albumCover(artworkPath: 'Z:/b.png'));
        final layout = await _pump(
          tester,
          copy,
          artworkPath: 'Z:/b.png',
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(layout.nameEllipsized, isFalse, reason: '$size');
        final art = artRect(tester);
        // Square, a little enlarged (at least 90 % of its width shown),
        // centred, never above the cover's top.
        expect(art.width, moreOrLessEquals(art.height, epsilon: 0.01));
        expect(
          art.width,
          moreOrLessEquals(
            size.width * MagazineCoverView.heroFillScale,
            epsilon: 0.01,
          ),
        );
        expect(
          art.left + art.right,
          moreOrLessEquals(size.width, epsilon: 0.01),
        );
        expect(art.top, greaterThanOrEqualTo(-0.01), reason: '$size');
        // The masthead lies on at most the picture's top 27 %, above a
        // face's eyes (the Song's eye-line rule); its letters' ink on at
        // most the unmeasured top fifth.
        final masthead = mastheadBox(tester);
        expect(
          masthead.bottom - art.top,
          lessThanOrEqualTo(0.27 * art.height + 0.5),
          reason: '$size',
        );
        expect(
          masthead.top +
              MagazineCoverView.mastheadInkBottom * masthead.height -
              art.top,
          lessThanOrEqualTo(
            MagazineCoverView.fallbackInkShare * art.height + 4.5,
          ),
          reason: '$size',
        );
        expectUntouched(tester);
        // Its top edge dissolves (one mask) into the ink: no copy of it,
        // no halo, no square boundary.
        final mask = find.ancestor(
          of: find.byKey(MagazineCoverView.artworkKey),
          matching: find.byType(ShaderMask),
        );
        expect(mask, findsOneWidget);
        expect(find.byType(Image), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('magazine-cover-album-halo')),
          findsNothing,
        );
      }
    });

    testWidgets('Album hero: effect layers - no image filter and at most '
        'one mask, fewer than the A6 backdrop and halo', (tester) async {
      for (final insights in [
        null,
        _FixedInsights(
          const ArtworkFraming(
            quietTop: 0.25,
            focusX: 0.5,
            focusY: 0.5,
            confident: true,
          ),
        ),
      ]) {
        await _pump(
          tester,
          _copy(albumCover(artworkPath: 'Z:/b.png')),
          artworkPath: 'Z:/b.png',
          size: s26,
          insights: insights,
        );
        await tester.pump();
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(ShaderMask).evaluate().length, lessThanOrEqualTo(1));
        expect(find.byType(BackdropFilter), findsNothing);
      }
    });

    testWidgets('Album A7: confidently measured artwork with its subject '
        'mid-frame fills the cover, a bounded share off its sides, its '
        'subject in view between the masthead and the text', (tester) async {
      const framing = ArtworkFraming(
        quietTop: 0.32,
        focusX: 0.32,
        focusY: 0.42,
        confident: true,
      );
      final copy = _copy(albumCover(title: 'locket', artworkPath: 'Z:/b.png'));
      await _pump(
        tester,
        copy,
        artworkPath: 'Z:/b.png',
        size: s26,
        insights: _FixedInsights(framing),
      );
      await tester.pump();
      final art = artRect(tester);
      expect(art.width, moreOrLessEquals(art.height, epsilon: 0.01));
      // It covers the whole visible cover.
      expect(art.left, lessThanOrEqualTo(0.01));
      expect(art.top, lessThanOrEqualTo(0.01));
      expect(art.right, greaterThanOrEqualTo(s26.width - 0.01));
      expect(art.bottom, greaterThanOrEqualTo(s26Visible.height - 0.01));
      // At most a tenth of its width off each side.
      expect(art.width, lessThanOrEqualTo(s26.width * 1.25 + 0.01));
      final focus = Offset(
        art.left + framing.focusX * art.width,
        art.top + framing.focusY * art.height,
      );
      expect((Offset.zero & s26Visible).contains(focus), isTrue);
      expect(focus.dy, greaterThan(mastheadBox(tester).bottom));
      expect(focus.dy, lessThan(tester.getRect(_textTop(copy)).top));
      expectUntouched(tester);
    });

    group('balanced titles', () {
      // The test font draws every glyph a square: at 10 px a character is
      // 10 px wide, a space too.
      const style = TextStyle(fontSize: 10, fontFamily: 'FlutterTest');
      double? balanced(String name, double width) =>
          balancedNameWidth(name, style, width, TextScaler.noScaling);

      test('a lone last word wraps balanced: the narrowest two-line width', () {
        // "U, Me & My / Ego" in 115 px -> "U, Me & / My Ego" (70 px).
        expect(balanced('U, Me & My Ego', 115), moreOrLessEquals(71));
        // "THERAPY AT THE / CLUB" -> "THERAPY AT / THE CLUB".
        expect(balanced('THERAPY AT THE CLUB', 150), moreOrLessEquals(101));
      });

      test('no orphan, one line, two words or no narrower break: the '
          "column's own wrapping stands", () {
        expect(balanced('Nobody Wanna Dance Anymore', 140), isNull);
        expect(balanced('U, Me & My Ego', 400), isNull);
        expect(balanced('Glass Hour', 60), isNull);
        expect(balanced('', 60), isNull);
      });

      testWidgets('Album at 516 dp: "U, Me & / My Ego", same size and lines, '
          'nothing else moves', (tester) async {
        // The phone's album (2026-12-05 device capture).
        final copy = _copy(
          albumCover(
            title: 'U, Me & My Ego',
            artistName: 'Chxrry',
            streams: 12,
            peak: null,
            trackCount: 10,
            length: const Duration(seconds: 1717),
            genre: 'R&B/Soul',
            artworkPath: 'Z:/b.png',
          ),
        );
        final layout = await _pump(
          tester,
          copy,
          artworkPath: 'Z:/b.png',
          size: const Size(384, 572),
        );
        expect(layout.nameLines, 2);
        final name = find.text('U, Me & My Ego');
        expect(name, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(name);
        final lineHeight = paragraph.size.height / 2;
        final second = paragraph.getPositionForOffset(
          Offset(1, lineHeight * 1.5),
        );
        expect('U, Me & My Ego'.substring(0, second.offset).trim(), 'U, Me &');
      });
    });

    group('A7: frameCoverArtwork (Song and Album)', () {
      // Visible bands at least as tall as the cover is wide (phones).
      final widths = <(double, double)>[
        (384, 446),
        (393, 796),
        (320, 364),
        (412, 859),
      ];
      final framings = [
        ArtworkFraming.unknown,
        for (final qt in [0.0, 0.1, 0.3])
          for (final fx in [0.05, 0.3, 0.5, 0.8, 0.95])
            for (final fy in [0.1, 0.3, 0.5, 0.7, 0.9])
              for (final confident in [true, false])
                ArtworkFraming(
                  quietTop: qt,
                  focusX: fx,
                  focusY: fy,
                  confident: confident,
                ),
      ];

      test('never distorted, never a tile, crop bounded, the focus never '
          'cut when confident, whole when not; deterministic', () {
        for (final (w, band) in widths) {
          final u = (w / 393).clamp(0.75, 1.2);
          final clearLine = 111.0 * u;
          for (final textTop in [band * 0.45, band * 0.6]) {
            for (final framing in framings) {
              for (final composition in ArtworkComposition.values) {
                ArtworkFrame frame() => frameCoverArtwork(
                  width: w,
                  band: band,
                  clearLine: clearLine,
                  textTop: textTop,
                  framing: framing,
                  composition: composition,
                  stacked: false,
                  unit: u,
                );
                final f = frame();
                final where = '$w×$band $framing $composition text $textTop';
                expect(f.art.width, closeTo(f.art.height, 1e-9), reason: where);
                expect(frame().art, f.art, reason: '$where: deterministic');
                expect(f.composition, isNot(ArtworkComposition.adaptive));
                // The cover's full width, at most 1.2 times it.
                expect(f.art.width, greaterThanOrEqualTo(w - 0.01));
                expect(f.art.width, lessThanOrEqualTo(w * 1.2 + 0.01));
                expect(f.art.left, lessThanOrEqualTo(0.01), reason: where);
                expect(f.art.right, greaterThanOrEqualTo(w - 0.01));
                expect(f.cropShare, lessThanOrEqualTo(0.2), reason: where);
                if (f.composition == ArtworkComposition.extendedCanvas &&
                    !framing.confident) {
                  expect(f.visibleShare, closeTo(1, 1e-9), reason: where);
                }
                if (composition == ArtworkComposition.adaptive &&
                    !framing.confident) {
                  expect(
                    f.composition,
                    ArtworkComposition.extendedCanvas,
                    reason: where,
                  );
                }
                if (!framing.confident) {
                  // The letters stand on at most a fifth of the picture.
                  expect(
                    clearLine - f.art.top,
                    lessThanOrEqualTo(0.2 * f.art.height + 0.01),
                    reason: where,
                  );
                }
                // The shipped (adaptive) cover never cuts a measured focus.
                if (framing.confident &&
                    composition == ArtworkComposition.adaptive) {
                  final focus = Offset(
                    f.art.left + framing.focusX * f.art.width,
                    f.art.top + framing.focusY * f.art.height,
                  );
                  expect(
                    (Offset.zero & Size(w, band)).inflate(0.01).contains(focus),
                    isTrue,
                    reason: '$where: focus cut',
                  );
                }
                expect(f.fadeTop > 0, f.art.top > 0.5, reason: where);
              }
            }
          }
        }
      });

      test('the adaptive cover crops only where the measured subject stays '
          'inside the cover and above the text; an unmeasured low subject '
          'sits as high as the masthead rule allows', () {
        ArtworkFrame frame(ArtworkFraming framing, {double textTop = 240}) =>
            frameCoverArtwork(
              width: 384,
              band: 446,
              clearLine: 111,
              textTop: textTop,
              framing: framing,
              composition: ArtworkComposition.adaptive,
              stacked: false,
              unit: 384 / 393,
            );
        const mid = ArtworkFraming(
          quietTop: 0.3,
          focusX: 0.5,
          focusY: 0.45,
          confident: true,
        );
        expect(frame(mid).composition, ArtworkComposition.fullBleedCrop);
        // A long title raises the text over the subject: shown whole.
        expect(
          frame(mid, textTop: 190).composition,
          ArtworkComposition.extendedCanvas,
        );
        // The same values, not trusted: shown whole, at the cover's foot.
        const doubtful = ArtworkFraming(
          quietTop: 0.3,
          focusX: 0.5,
          focusY: 0.45,
          confident: false,
        );
        final whole = frame(doubtful);
        expect(whole.composition, ArtworkComposition.extendedCanvas);
        expect(whole.art.bottom, moreOrLessEquals(446, epsilon: 0.01));
        // Unmeasured but hinted low (a figure on the floor): as high as a
        // fifth of the picture under the letters allows, still whole.
        const low = ArtworkFraming(
          quietTop: 0,
          focusX: 0.43,
          focusY: 0.79,
          confident: false,
        );
        final raised = frame(low);
        expect(raised.composition, ArtworkComposition.extendedCanvas);
        expect(
          raised.art.top,
          moreOrLessEquals(111 - 0.2 * 384, epsilon: 0.01),
        );
        expect(raised.visibleShare, closeTo(1, 1e-9));
      });

      test("the artwork's foot (a Parental Advisory badge) is left out only "
          'under the text, never above it; the picture is not moved', () {
        ArtworkFrame frame({
          double band = 446,
          double textTop = 249,
          bool stacked = false,
        }) => frameCoverArtwork(
          width: 384,
          band: band,
          clearLine: 111,
          textTop: textTop,
          framing: ArtworkFraming.unknown,
          composition: ArtworkComposition.adaptive,
          stacked: stacked,
          unit: 384 / 393,
        );
        const foot = MagazineCoverView.artworkFootShare;
        const ramp = MagazineCoverView.artworkFootRamp;
        for (final band in [446.0, 516.0]) {
          final f = frame(band: band);
          final where = 'band $band';
          // The phone's covers: the badge's band is left out, the dissolve
          // starting below the text's top.
          expect(f.footClear, moreOrLessEquals(foot * 384), reason: where);
          expect(f.fadeBottom, moreOrLessEquals(ramp * 384), reason: where);
          expect(
            f.art.bottom - f.footClear - f.fadeBottom,
            greaterThanOrEqualTo(249),
            reason: where,
          );
        }
        // The same picture, placed exactly as before.
        expect(frame().art, const Rect.fromLTWH(0, 62, 384, 384));
        // Text that starts low, with the foot in the open picture: drawn.
        final open = frame(textTop: 420);
        expect(open.footClear, 0);
        expect(open.fadeBottom, 0);
        // A stacked cover keeps its own lower edge.
        expect(frame(band: 300, textTop: 300, stacked: true).footClear, 0);
      });

      test("Album: an unmeasured artwork on the cover's foot sits a few dp "
          'lower only where its foot is left out (masthead clearance)', () {
        ArtworkFrame frame({double textTop = 249, double slack = 4}) =>
            frameCoverArtwork(
              width: 384,
              band: 446,
              clearLine: 111,
              textTop: textTop,
              framing: ArtworkFraming.unknown,
              composition: ArtworkComposition.adaptive,
              stacked: false,
              unit: 1,
              footSlack: slack,
            );
        // The Song (no slack) rests on the foot, as before.
        expect(frame(slack: 0).art.top, moreOrLessEquals(62));
        final lowered = frame();
        expect(lowered.art.top, moreOrLessEquals(66));
        expect(lowered.art.width, 384);
        // What passes under the controls lies inside the foot left out.
        expect(lowered.art.bottom - 446, lessThanOrEqualTo(lowered.footClear));
        expect(lowered.footClear, greaterThan(0));
        // The foot in the open picture (text starting low): not lowered.
        expect(frame(textTop: 420).art.top, moreOrLessEquals(62));
        // A low-subject hint already sits as high as the rule allows.
        final low = frameCoverArtwork(
          width: 384,
          band: 446,
          clearLine: 111,
          textTop: 249,
          framing: const ArtworkFraming(
            quietTop: 0,
            focusX: 0.43,
            focusY: 0.79,
            confident: false,
          ),
          composition: ArtworkComposition.adaptive,
          stacked: false,
          unit: 1,
          footSlack: 4,
        );
        expect(low.art.top, moreOrLessEquals(111 - 0.2 * 384));
      });
    });

    testWidgets('Album A7: the figures share one row over the gradient, the '
        'streams among them when all four fit; all on screen at rest', (
      tester,
    ) async {
      final copy = _copy(albumCover(peak: null, artworkPath: 'Z:/b.png'));
      await _pump(tester, copy, artworkPath: 'Z:/b.png', size: s26);
      final labels = [for (final stat in copy.stats) stat.label, 'STREAMS'];
      Rect? last;
      for (final label in labels) {
        final rect = tester.getRect(find.text(label));
        if (last != null) {
          expect(rect.top, moreOrLessEquals(last.top, epsilon: 0.5));
          expect(rect.left, greaterThan(last.right));
        }
        expect(rect.right, lessThanOrEqualTo(s26.width - 19), reason: label);
        expect(
          rect.bottom,
          lessThanOrEqualTo(s26Visible.height + 0.5),
          reason: label,
        );
        last = rect;
      }
      final streams = copy.streamsStat!;
      expect(find.text(streams.value), findsOneWidget);
      // The streams line is not repeated in the lower block.
      expect(find.textContaining(streams.spoken), findsNothing);
    });

    testWidgets('Album A7: a row too wide for four figures (a long genre) '
        'keeps the streams as a line', (tester) async {
      final copy = _copy(
        albumCover(
          genre: 'Progressive Electronic Soundtrack',
          artworkPath: 'Z:/b.png',
        ),
      );
      await _pump(tester, copy, artworkPath: 'Z:/b.png', size: s26);
      expect(tester.takeException(), isNull);
      expect(find.text('STREAMS'), findsNothing);
      expect(find.textContaining(copy.facts.first), findsOneWidget);
    });

    testWidgets('C7: at large text the fold at rest never cuts a line '
        '(Song and Album); the rest is reachable just below it', (
      tester,
    ) async {
      final covers = <(String, MagazineCoverCopy Function(String))>[
        for (final title in [
          'Siren Sounds [Leak This Edition]',
          "I Can't Be High Around You Anymore",
          'Everything I Never Said Out Loud (Acoustic Version)',
        ])
          (title, (art) => _copy(songCover(title: title, artworkPath: art))),
        for (final title in [
          'So Close To What',
          "It's Not That Deep (Unless You Want It To Be)",
          'THERAPY AT THE CLUB',
        ])
          (title, (art) => _copy(albumCover(title: title, artworkPath: art))),
      ];
      for (final (size, reserve) in [
        (const Size(384, 504), 0.0),
        (const Size(384, 572), 56.0),
        (const Size(384, 502), 56.0),
      ]) {
        for (final scale in [1.5, 2.0]) {
          for (final (title, build) in covers) {
            final where = '$title $size text $scale';
            final copy = build('Z:/c.png');
            // A fresh cover, scrolled to the top.
            await tester.pumpWidget(const SizedBox.shrink());
            await _pump(
              tester,
              copy,
              artworkPath: 'Z:/c.png',
              size: size,
              bottomReserve: reserve,
              textScale: scale,
            );
            expect(tester.takeException(), isNull, reason: where);
            final fold = size.height - reserve;
            // Every line of every text: wholly above the fold or wholly
            // below it.
            for (final element in find.byType(RichText).evaluate()) {
              final paragraph = element.renderObject! as RenderParagraph;
              if (!paragraph.attached || !paragraph.hasSize) continue;
              final text = paragraph.text.toPlainText();
              if (text.isEmpty) continue;
              final origin = paragraph.localToGlobal(Offset.zero);
              for (final line in paragraph.getBoxesForSelection(
                TextSelection(baseOffset: 0, extentOffset: text.length),
              )) {
                final top = origin.dy + line.top;
                final bottom = origin.dy + line.bottom;
                expect(
                  top >= fold - 0.5 || bottom <= fold + 0.5,
                  isTrue,
                  reason: '$where: "$text" line $top–$bottom, fold $fold',
                );
              }
            }
            // A framed kicker (fallback covers only) is never cut either.
            if (copy.showsKicker) {
              final kicker = tester.getRect(
                find
                    .ancestor(
                      of: find.text(copy.kicker.toUpperCase()),
                      matching: find.byType(Container),
                    )
                    .first,
              );
              expect(
                kicker.top >= fold - 0.5 || kicker.bottom <= fold + 0.5,
                isTrue,
                reason: '$where: kicker',
              );
            }
            // Scrolled, every figure and fact is reachable above the fold.
            await tester.drag(
              find.byType(SingleChildScrollView),
              const Offset(0, -2000),
            );
            await tester.pump();
            final last = copy.facts.isEmpty
                ? find.text(copy.stats.last.label)
                : find.textContaining(copy.facts.last);
            if (last.evaluate().isNotEmpty) {
              expect(
                tester.getRect(last.last).bottom,
                lessThanOrEqualTo(fold + 0.5),
                reason: '$where: facts after scrolling',
              );
            }
          }
        }
      }
    });

    testWidgets('Song and Album share one faint masthead glow over their '
        'artwork, with no outline (they cannot drift apart)', (tester) async {
      Future<List<Shadow>?> glow(MagazineCoverCopy copy) async {
        await _pump(
          tester,
          copy,
          artworkPath: 'Z:/a.png',
          size: const Size(384, 572),
        );
        // One set of letters: no keyline drawn beneath them.
        final words = tester.widgetList<Text>(find.text('SONUS')).toList();
        expect(words, hasLength(1));
        expect(words.single.style?.foreground, isNull);
        return words.single.style!.shadows;
      }

      final songGlow = await glow(_copy(songCover(artworkPath: 'Z:/a.png')));
      final albumGlow = await glow(_copy(albumCover(artworkPath: 'Z:/a.png')));
      expect(songGlow, MagazineCoverView.mastheadGlow);
      expect(albumGlow, songGlow);
      // Faint: no shadow darker than half opacity, and each wide and soft.
      for (final shadow in MagazineCoverView.mastheadGlow) {
        expect(shadow.color.a, lessThanOrEqualTo(0.5));
        expect(shadow.blurRadius, greaterThanOrEqualTo(24));
        expect(shadow.offset, Offset.zero);
      }
    });

    testWidgets('Album A6: the masthead is solid gold, never blended into '
        'the artwork, with no outline', (tester) async {
      final layout = await _pump(
        tester,
        _copy(albumCover(artworkPath: 'Z:/b.png')),
        artworkPath: 'Z:/b.png',
        size: const Size(384, 572),
      );
      expect(layout.masthead, MastheadTreatment.overlaid);
      final words = tester.widgetList<Text>(find.text('SONUS')).toList();
      expect(words, hasLength(1));
      expect(words.single.style?.foreground, isNull);
      expect(words.single.style?.color, MagazineCoverColors.album);
    });

    testWidgets('Album: real long titles stay whole, with every fact on '
        'screen at rest in page; at text 2.0 the picture stays whole and '
        'the headline readable at rest', (tester) async {
      for (final title in [
        "It's Not That Deep (Unless You Want It To Be)",
        'THERAPY AT THE CLUB',
      ]) {
        for (final size in [
          const Size(384, 504),
          const Size(384, 572),
          const Size(320, 420),
        ]) {
          final copy = _copy(
            albumCover(title: title, peak: 1, artworkPath: 'Z:/b.png'),
          );
          final layout = await _pump(
            tester,
            copy,
            artworkPath: 'Z:/b.png',
            size: size,
          );
          expect(tester.takeException(), isNull);
          expect(layout.nameEllipsized, isFalse, reason: '$title $size');
          // Narrow screens may take a third line (L1), never an ellipsis.
          expect(
            layout.nameLines,
            lessThanOrEqualTo(size.width < 360 ? 3 : 2),
            reason: '$title $size',
          );
          expect(find.text(title), findsOneWidget);
          expect(copy.spokenSummary(), contains(title));
          if (size.height < 504) continue;
          // Every figure and fact on screen at rest, above the controls.
          final bottom = size.height - 56 + 0.5;
          for (final stat in copy.stats) {
            expect(
              tester.getRect(find.text(stat.label)).bottom,
              lessThanOrEqualTo(bottom),
              reason: '$title $size ${stat.label}',
            );
          }
          for (final fact in copy.facts) {
            final line = find.textContaining(fact);
            final shown = line.evaluate().isNotEmpty
                ? line
                : find.text('STREAMS');
            if (line.evaluate().isEmpty) {
              expect(copy.streamsStat?.spoken, fact);
            }
            expect(
              tester.getRect(shown).bottom,
              lessThanOrEqualTo(bottom),
              reason: '$title $size $fact',
            );
          }
          // The picture stays the cover's full width (A7).
          final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
          expect(art.width, greaterThanOrEqualTo(size.width - 0.01));
        }
        final copy = _copy(albumCover(title: title, artworkPath: 'Z:/b.png'));
        final layout = await _pump(
          tester,
          copy,
          artworkPath: 'Z:/b.png',
          size: const Size(384, 572),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
        expect(layout.nameEllipsized, isFalse);
        final square = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        expect(square.height, greaterThanOrEqualTo(120));
      }
      // The stored device title at text 2.0: the headline reads at rest.
      final copy = _copy(
        albumCover(title: 'So Close To What', artworkPath: 'Z:/b.png'),
      );
      await _pump(
        tester,
        copy,
        artworkPath: 'Z:/b.png',
        size: const Size(384, 572),
        textScale: 2,
      );
      expect(
        tester.getRect(_headline(copy)).bottom,
        lessThanOrEqualTo(572 - 56 + 0.5),
      );
    });

    testWidgets('the headline stands on one line, sized to fit; at large '
        'text it keeps its size and wraps whole words', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final cover in [
        albumCover(id: 'album-headline', artworkPath: 'Z:/b.png'),
        songCover(id: 'song-headline'),
        artistCover(id: 'artist-headline'),
      ]) {
        final copy = _copy(cover);
        for (final (size, scale) in [
          (const Size(320, 640), 1.0),
          (const Size(393, 852), 1.0),
          (const Size(393, 852), 1.3),
          (const Size(393, 852), 2.0),
        ]) {
          final where = '${copy.kind.name} ${size.width} @${scale}x';
          await _pump(
            tester,
            copy,
            size: size,
            textScale: scale,
            artworkPath: 'Z:/b.png',
          );
          expect(tester.takeException(), isNull, reason: where);
          final headline = _headline(copy);
          expect(headline, findsOneWidget, reason: where);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: headline, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: where);
          final lines = paragraph
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: 0,
                  extentOffset: copy.editorial!.displayText.length,
                ),
              )
              .map((b) => b.top)
              .toSet();
          final fontSize = tester.widget<Text>(headline).style!.fontSize!;
          final unit = (size.width / 393).clamp(0.75, 1.2);
          if (scale <= MagazineCoverView.largeTextScale) {
            expect(lines, hasLength(1), reason: '$where: one line');
            expect(
              fontSize,
              inInclusiveRange(
                MagazineCoverView.headlineMin * unit - 0.01,
                MagazineCoverView.headlineMax * unit + 0.01,
              ),
              reason: where,
            );
          } else {
            expect(
              fontSize,
              moreOrLessEquals(MagazineCoverView.headlineBase * unit),
              reason: '$where: not shrunk below reading size',
            );
          }
          expect(find.semantics.byLabel(copy.spokenSummary()), findsOne);
        }
      }
      semantics.dispose();
    });

    testWidgets('Artist: streams and listening time share one line, or '
        'take a line each where it does not fit', (tester) async {
      final copy = _copy(
        artistCover(
          id: 'artist-stats',
          streams: 1204,
          listening: const Duration(hours: 8, minutes: 42),
        ),
      );
      final line = copy.statsLine!;
      expect(line.joined, '1,204 streams · 8 hr 42 min listened');

      // The S26 at normal text: one line, one paragraph, so the figures
      // and the dot share a baseline.
      await _pump(tester, copy);
      expect(find.text(line.joined), findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text(line.joined),
          matching: find.byType(RichText),
        ),
      );
      expect(
        paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: line.joined.length),
            )
            .map((b) => b.top)
            .toSet(),
        hasLength(1),
      );

      // A narrow screen at large text: the two parts, a line each, never
      // a break inside a phrase.
      await _pump(tester, copy, size: const Size(320, 640), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text(line.joined), findsNothing);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -2000),
      );
      await tester.pump();
      for (final part in line.parts) {
        expect(find.text(part), findsOneWidget, reason: part);
      }
      expect(
        tester.getRect(find.text(line.parts[1])).top,
        greaterThanOrEqualTo(tester.getRect(find.text(line.parts[0])).bottom),
      );
    });

    testWidgets('Album: one spoken summary, unchanged; the artwork is not '
        'announced', (tester) async {
      final semantics = tester.ensureSemantics();
      final copy = _copy(albumCover(artworkPath: 'Z:/b.png'));
      await _pump(
        tester,
        copy,
        artworkPath: 'Z:/b.png',
        size: const Size(384, 572),
      );
      expect(find.semantics.byLabel(copy.spokenSummary()), findsOne);
      expect(find.semantics.byLabel('SONUS'), findsNothing);
      expect(find.semantics.byLabel(copy.name), findsNothing);
      expect(
        tester
            .widget<Image>(find.byKey(MagazineCoverView.artworkKey))
            .excludeFromSemantics,
        isTrue,
      );
      semantics.dispose();
    });

    testWidgets('Artist: the photo is set down so its eye line clears the '
        'masthead, which still overlaps it', (tester) async {
      for (final size in [const Size(384, 502), const Size(393, 852)]) {
        await _pump(
          tester,
          _copy(artistCover(name: 'Mira Vale', artworkPath: 'Z:/p.png')),
          artworkPath: 'Z:/p.png',
          size: size,
        );
        final photo = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        final masthead = tester.getRect(
          find.ancestor(
            of: find.text('SONUS').first,
            matching: find.byType(FittedBox),
          ),
        );
        // The in-page cover needs the photo set down; a full-screen one
        // already shows the face below the masthead and is not moved.
        final moved = size.height < 600;
        expect(photo.top, moved ? greaterThan(0) : 0, reason: '$size');
        expect(photo.top, lessThan(masthead.bottom), reason: '$size');
        // A square photo is drawn at the larger of the box's sides.
        final shown = photo.height > photo.width ? photo.height : photo.width;
        final eye = photo.top + MagazineCoverView.portraitEyeLine * shown;
        expect(eye, greaterThanOrEqualTo(masthead.bottom), reason: '$size');
        // Above a moved photo only the ink: no blurred copy of it.
        expect(find.byType(Image), findsOneWidget);
        expect(find.byType(ImageFiltered), findsNothing);
      }
    });

    testWidgets('masthead: higher and smaller, on the text edge', (
      tester,
    ) async {
      await _pump(tester, _copy(songCover()), size: const Size(393, 852));
      final masthead = tester.getRect(
        find.ancestor(
          of: find.text('SONUS').first,
          matching: find.byType(FittedBox),
        ),
      );
      expect(masthead.left, closeTo(20, 0.01));
      expect(
        masthead.width,
        closeTo((393 - 40) * MagazineCoverView.mastheadScale, 0.01),
      );
      expect(masthead.top, lessThan(40));
    });
  });

  group('hero (EXPR-1.5-REFINEMENT: adaptive A/C, A the default)', () {
    // The S26 Ultra's Home cover: the status bar and floating controls
    // above (92 dp), the pager's controls below (56 dp).
    const home = Size(384, 594);
    const top = 92.0;

    Rect masthead(WidgetTester tester) => tester.getRect(
      find.ancestor(
        of: find.text('SONUS').first,
        matching: find.byType(FittedBox),
      ),
    );

    testWidgets('Artist: a two-line name gives up size before the cover '
        "stacks, so the photo's eye line clears the masthead at text 1.0", (
      tester,
    ) async {
      for (final name in ['Madison Beer', 'Sabrina Carpenter']) {
        final layout = await _pump(
          tester,
          _copy(artistCover(name: name, artworkPath: 'Z:/p.png')),
          artworkPath: 'Z:/p.png',
          size: home,
          topReserve: top,
        );
        expect(tester.takeException(), isNull, reason: name);
        expect(layout.stacked, isFalse, reason: name);
        expect(layout.nameEllipsized, isFalse, reason: name);
        expect(find.text(name), findsOneWidget, reason: name);
        expect(
          layout.nameSize,
          greaterThanOrEqualTo(MagazineCoverView.artistFullBleedMinStep),
          reason: name,
        );
        final photo = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        final shown = photo.height > photo.width ? photo.height : photo.width;
        final eye = photo.top + MagazineCoverView.portraitEyeLine * shown;
        expect(
          eye,
          greaterThanOrEqualTo(masthead(tester).bottom),
          reason: name,
        );
      }
      // A short name keeps its full size.
      final short = await _pump(
        tester,
        _copy(artistCover(name: 'Chxrry', artworkPath: 'Z:/p.png')),
        artworkPath: 'Z:/p.png',
        size: home,
        topReserve: top,
      );
      expect(short.nameSize, MagazineCoverView.artistSteps.first);
    });

    testWidgets('Artist, stacked (large text, narrow): the artwork block '
        'keeps the face below the masthead; the fold never cuts a line', (
      tester,
    ) async {
      var stackedCases = 0;
      for (final (size, scale) in [
        (home, 1.3),
        (home, 2.0),
        (const Size(360, 556), 2.0),
        (const Size(320, 500), 2.0),
      ]) {
        final where = '$size text $scale';
        final layout = await _pump(
          tester,
          _copy(artistCover(name: 'Madison Beer', artworkPath: 'Z:/p.png')),
          artworkPath: 'Z:/p.png',
          size: size,
          textScale: scale,
          topReserve: top,
        );
        expect(tester.takeException(), isNull, reason: where);
        if (!layout.stacked) continue;
        stackedCases++;
        final photo = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        final eye = photo.top + MagazineCoverView.portraitEyeLine * size.width;
        expect(
          eye,
          greaterThanOrEqualTo(masthead(tester).bottom),
          reason: where,
        );
        // The fold at rest never cuts a line (C7, as the Song and Album).
        final fold = size.height - 56;
        for (final fact in _shownFacts(_copy(artistCover()))) {
          final rect = tester.getRect(find.text(fact));
          expect(
            rect.top >= fold || rect.bottom <= fold,
            isTrue,
            reason: '$where: $fact cut at the fold',
          );
        }
      }
      expect(stackedCases, greaterThanOrEqualTo(3));
    });

    testWidgets('C: artwork measured plain and dark under the masthead, its '
        'subject in the clear zone, starts at the top edge at the cover '
        'width; a solid masthead', (tester) async {
      final insights = _FixedInsights.of(_quietTopAnalysis());
      for (final copy in [
        _copy(songCover(artworkPath: 'Z:/c.png')),
        _copy(albumCover(artworkPath: 'Z:/c.png')),
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        final layout = await _pump(
          tester,
          copy,
          artworkPath: 'Z:/c.png',
          size: home,
          topReserve: top,
          insights: insights,
        );
        final where = copy.kind.name;
        expect(layout.hero, CoverHeroPlacement.topAnchored, reason: where);
        expect(layout.heroCheck!.permitted, isTrue, reason: where);
        expect(layout.masthead, MastheadTreatment.overlaid);
        final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        expect(art.top, moreOrLessEquals(0, epsilon: 0.01), reason: where);
        expect(art.width, moreOrLessEquals(art.height, epsilon: 0.01));
        expect(
          art.width,
          inInclusiveRange(
            home.width - 0.01,
            home.width * MagazineCoverView.heroFillScale + 0.01,
          ),
          reason: where,
        );
        expect(find.byType(Image), findsOneWidget);
      }
    });

    testWidgets('A whenever the rule is unsure: unmeasured, or measured '
        'without the band measurements', (tester) async {
      for (final insights in [
        null,
        _FixedInsights(
          const ArtworkFraming(
            quietTop: 0.45,
            focusX: 0.5,
            focusY: 0.7,
            confident: true,
          ),
        ),
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        final layout = await _pump(
          tester,
          _copy(albumCover(artworkPath: 'Z:/a.png')),
          artworkPath: 'Z:/a.png',
          size: home,
          topReserve: top,
          insights: insights,
        );
        expect(layout.hero, CoverHeroPlacement.enlargedFill);
        expect(layout.heroCheck!.reason, 'unmeasured');
      }
      // No artwork: no hero.
      final field = await _pump(tester, _copy(albumCover()), size: home);
      expect(field.hero, isNull);
    });
  });

  group('Song: artwork-led, title in two lines (device review 2026-12-05)', () {
    testWidgets('long stored titles keep to two lines, whole', (tester) async {
      for (final size in [
        const Size(384, 502),
        const Size(320, 420),
        const Size(393, 852),
        const Size(320, 693),
      ]) {
        for (final title in [
          'Paper Satellites [Leak This Edition]',
          'Everything I Never Said Out Loud (Acoustic Version)',
        ]) {
          final copy = _copy(songCover(title: title));
          final layout = await _pump(tester, copy, size: size);
          expect(
            layout.nameLines,
            lessThanOrEqualTo(2),
            reason: '$size $title',
          );
          expect(layout.nameEllipsized, isFalse);
          expect(find.text(title), findsOneWidget);
          // The full stored title is in the spoken summary.
          expect(copy.spokenSummary(), contains(title));
        }
      }
    });

    testWidgets('the title stands over the lower part of the artwork, '
        'as on the Artist cover (App Update 1.4)', (tester) async {
      final layout = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/s.png')),
        artworkPath: 'Z:/s.png',
      );
      expect(layout.stacked, isFalse);
      final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
      final title = tester.getRect(find.text('Glass Hour'));
      // The hero's square, a little enlarged (Option A).
      expect(
        art.width,
        moreOrLessEquals(393 * MagazineCoverView.heroFillScale, epsilon: 0.5),
      );
      expect(art.top, lessThan(title.top));
      expect(title.bottom, lessThanOrEqualTo(852 - 56));
    });
  });

  group('Song canvas: the artwork over the whole cover, never a tile '
      '(App Update 1.4)', () {
    // The S26 Ultra's cover in the Home page (calibrated 2026-12-05: 502 dp
    // including the 56 dp control strip), the narrow cover, a taller one
    // and a full-screen one.
    const inPage = [
      Size(384, 502),
      Size(320, 420),
      Size(384, 572),
      Size(393, 852),
    ];
    const titles = [
      'Glass Hour',
      'Siren Sounds [Leak This Edition]',
      "I Can't Be High Around You Anymore",
      'Everything I Never Said Out Loud (Acoustic Version)',
    ];

    tearDown(() => MagazineCoverView.debugSongComposition = null);

    Rect masthead(WidgetTester tester) => tester.getRect(
      find.ancestor(
        of: find.text('SONUS').first,
        matching: find.byType(FittedBox),
      ),
    );

    double inkBottom(WidgetTester tester) {
      final m = masthead(tester);
      return m.top + MagazineCoverView.mastheadInkBottom * m.height;
    }

    int effectLayers(WidgetTester tester) =>
        find.byType(ImageFiltered).evaluate().length +
        find.byType(ShaderMask).evaluate().length +
        find.byType(BackdropFilter).evaluate().length;

    testWidgets('unmeasured: the whole artwork enlarged 1.1x and centred, '
        'undistorted, the letters on at most its top fifth, every line of '
        'text on screen at rest, no more effect layers than before', (
      tester,
    ) async {
      for (final composition in [null, SongComposition.extendedCanvas]) {
        MagazineCoverView.debugSongComposition = composition;
        for (final size in inPage) {
          for (final title in titles) {
            final where = '$composition $size $title';
            final copy = _copy(
              songCover(title: title, artworkPath: 'Z:/s.png'),
            );
            final layout = await _pump(
              tester,
              copy,
              size: size,
              artworkPath: 'Z:/s.png',
            );
            expect(tester.takeException(), isNull, reason: where);
            expect(layout.stacked, isFalse, reason: where);
            expect(layout.nameEllipsized, isFalse, reason: where);
            expect(layout.nameLines, lessThanOrEqualTo(2), reason: where);
            expect(find.text(title), findsOneWidget, reason: where);
            final art = tester.getRect(
              find.byKey(MagazineCoverView.artworkKey),
            );
            final image = tester.widget<Image>(
              find.byKey(MagazineCoverView.artworkKey),
            );
            // Undistorted: a square box a little wider than the cover
            // (Option A: at least 90 % of the width shown), centred.
            expect(
              image.fit,
              anyOf(BoxFit.contain, BoxFit.cover),
              reason: where,
            );
            expect(art.width, moreOrLessEquals(art.height, epsilon: 0.5));
            expect(
              art.left + art.right,
              moreOrLessEquals(size.width, epsilon: 0.5),
              reason: where,
            );
            expect(
              art.width,
              moreOrLessEquals(
                size.width * MagazineCoverView.heroFillScale,
                epsilon: 0.5,
              ),
            );
            // The issue line never lies on it; the letters stand on at
            // most the fallback share of its top.
            final issue = tester.getRect(
              find.text(copy.issueLine.toUpperCase()),
            );
            expect(art.top, greaterThanOrEqualTo(issue.bottom - 0.5));
            expect(
              inkBottom(tester) - art.top,
              lessThanOrEqualTo(
                MagazineCoverView.fallbackInkShare * art.height + 4.5,
              ),
              reason: where,
            );
            // Every line of the lower block, figures included, on screen
            // above the controls, in the Artist's order.
            final visible = size.height - 56 + 0.5;
            final name = tester.getRect(find.text(title));
            final byline = tester.getRect(find.text(copy.byline!));
            final headline = tester.getRect(_headline(copy));
            expect(byline.top, greaterThanOrEqualTo(name.bottom));
            expect(headline.top, greaterThan(byline.bottom), reason: where);
            for (final stat in copy.stats) {
              final rect = tester.getRect(find.text(stat.label));
              expect(rect.top, greaterThan(headline.bottom), reason: where);
              expect(rect.bottom, lessThanOrEqualTo(visible), reason: where);
            }
            // The text leaves the artwork's upper part clear.
            expect(name.top, greaterThan(art.top + art.height * 0.3));
            // No floating square: no halo, no blurred copy, at most a mask.
            expect(
              find.byKey(const ValueKey<String>('magazine-cover-album-halo')),
              findsNothing,
            );
            expect(effectLayers(tester), lessThanOrEqualTo(1), reason: where);
          }
        }
      }
    });

    testWidgets('full bleed: the artwork fills the cover, undistorted, '
        'cropped only at its sides and by at most a fifth of its width', (
      tester,
    ) async {
      MagazineCoverView.debugSongComposition = SongComposition.fullBleedCrop;
      for (final size in inPage) {
        final copy = _copy(
          songCover(
            title: 'Siren Sounds [Leak This Edition]',
            artworkPath: 'Z:/s.png',
          ),
        );
        await _pump(tester, copy, size: size, artworkPath: 'Z:/s.png');
        expect(tester.takeException(), isNull);
        final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        expect(art.width, moreOrLessEquals(art.height, epsilon: 0.5));
        expect(art.left, lessThanOrEqualTo(0.5), reason: '$size');
        expect(art.right, greaterThanOrEqualTo(size.width - 0.5));
        expect(
          art.width,
          lessThanOrEqualTo(
            size.width * MagazineCoverView.songMaxCropScale + 0.5,
          ),
        );
        // Unmeasured: centred.
        expect(
          art.left + art.right,
          moreOrLessEquals(size.width, epsilon: 0.5),
          reason: '$size',
        );
        expect(
          inkBottom(tester) - art.top,
          lessThanOrEqualTo(
            MagazineCoverView.fallbackInkShare * art.height + 4.5,
          ),
          reason: '$size',
        );
        expect(effectLayers(tester), lessThanOrEqualTo(1), reason: '$size');
      }
    });

    testWidgets('measured: the letters stand only on the quiet top, the '
        'focus stays in the cover, clear of the letters and above the text; '
        'adaptive crops only then', (tester) async {
      const size = Size(384, 502);
      for (final framing in const [
        ArtworkFraming(
          quietTop: 0.3,
          focusX: 0.5,
          focusY: 0.55,
          confident: true,
        ),
        ArtworkFraming(
          quietTop: 0.25,
          focusX: 0.3,
          focusY: 0.48,
          confident: true,
        ),
        ArtworkFraming(quietTop: 0, focusX: 0.7, focusY: 0.3, confident: true),
      ]) {
        for (final composition in SongComposition.values) {
          MagazineCoverView.debugSongComposition = composition;
          final where = '$composition $framing';
          final copy = _copy(
            songCover(title: 'Like I Do', artworkPath: 'Z:/s.png'),
          );
          // A fresh cover: a measurement is kept per artwork file.
          await tester.pumpWidget(const SizedBox.shrink());
          await _pump(
            tester,
            copy,
            size: size,
            artworkPath: 'Z:/s.png',
            insights: _FixedInsights(framing),
          );
          expect(tester.takeException(), isNull, reason: where);
          final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
          expect(art.width, moreOrLessEquals(art.height, epsilon: 0.5));
          final ink = inkBottom(tester);
          final quiet = framing.quietTop < framing.focusY - 0.12
              ? framing.quietTop
              : framing.focusY - 0.12;
          expect(
            ink - art.top,
            lessThanOrEqualTo(quiet * art.height + 4.5),
            reason: '$where: the letters reach past the quiet top',
          );
          final focusX = art.left + framing.focusX * art.width;
          final focusY = art.top + framing.focusY * art.height;
          expect(focusX, inInclusiveRange(0, size.width), reason: where);
          expect(focusY, greaterThan(ink), reason: where);
          final cropped = art.width > size.width + 0.5;
          // The hero enlarges the uncropped canvas only to the Option A
          // level (at least 90 % of its width shown).
          if (composition == SongComposition.extendedCanvas) {
            expect(
              art.width,
              lessThanOrEqualTo(
                size.width * MagazineCoverView.heroFillScale + 0.5,
              ),
              reason: where,
            );
          }
          if (composition == SongComposition.adaptive && cropped) {
            final top = tester.getRect(_textTop(copy));
            expect(focusY, lessThan(top.top), reason: where);
            expect(
              focusX,
              inInclusiveRange(size.width * 0.15, size.width * 0.85),
              reason: where,
            );
          }
          if (cropped) {
            expect(
              art.width,
              lessThanOrEqualTo(
                size.width * MagazineCoverView.songMaxCropScale + 0.5,
              ),
            );
            expect(art.left, lessThanOrEqualTo(0.5), reason: where);
            expect(art.right, greaterThanOrEqualTo(size.width - 0.5));
          }
        }
      }
      // Unmeasured (or unreadable) artwork is cropped only to the hero's
      // Option A level, centred.
      MagazineCoverView.debugSongComposition = null;
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/s.png')),
        size: size,
        artworkPath: 'Z:/s.png',
        insights: _FixedInsights(ArtworkFraming.unknown),
      );
      final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
      expect(
        art.width,
        moreOrLessEquals(
          size.width * MagazineCoverView.heroFillScale,
          epsilon: 0.5,
        ),
      );
      expect(art.left + art.right, moreOrLessEquals(size.width, epsilon: 0.5));
    });

    testWidgets('large text: the cover stacks and scrolls, the artwork at '
        'the hero width above the text; nothing overflows or is shortened', (
      tester,
    ) async {
      for (final size in [...inPage, const Size(393, 600)]) {
        for (final scale in [1.3, 2.0]) {
          final where = '$size text $scale';
          const title = 'Siren Sounds [Leak This Edition]';
          final copy = _copy(songCover(title: title, artworkPath: 'Z:/s.png'));
          final layout = await _pump(
            tester,
            copy,
            size: size,
            textScale: scale,
            artworkPath: 'Z:/s.png',
          );
          expect(tester.takeException(), isNull, reason: where);
          expect(layout.nameEllipsized, isFalse, reason: where);
          expect(find.text(title), findsOneWidget, reason: where);
          final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
          expect(
            art.width,
            moreOrLessEquals(
              size.width * MagazineCoverView.heroFillScale,
              epsilon: 0.5,
            ),
          );
          for (final stat in copy.stats) {
            expect(find.text(stat.value), findsOneWidget, reason: where);
          }
          if (scale > MagazineCoverView.largeTextScale) {
            expect(layout.stacked, isTrue, reason: where);
            final top = tester.getRect(_textTop(copy));
            // A recognisable part of the artwork shows above the text.
            expect(top.top - art.top, greaterThan(size.height * 0.24));
          }
        }
      }
    });

    testWidgets('one spoken summary, unchanged; the artwork is not '
        'announced', (tester) async {
      final semantics = tester.ensureSemantics();
      final copy = _copy(songCover(artworkPath: 'Z:/s.png'));
      await _pump(
        tester,
        copy,
        artworkPath: 'Z:/s.png',
        size: const Size(384, 502),
      );
      expect(find.semantics.byLabel(copy.spokenSummary()), findsOne);
      expect(find.semantics.byLabel('SONUS'), findsNothing);
      expect(find.semantics.byLabel(copy.name), findsNothing);
      expect(
        tester
            .widget<Image>(find.byKey(MagazineCoverView.artworkKey))
            .excludeFromSemantics,
        isTrue,
      );
      semantics.dispose();
    });

    testWidgets('the masthead stays solid over the artwork, with no '
        'outline around its letters', (tester) async {
      final layout = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/s.png')),
        artworkPath: 'Z:/s.png',
        size: const Size(384, 502),
      );
      expect(layout.masthead, MastheadTreatment.overlaid);
      final outline = find.descendant(
        of: find.ancestor(
          of: find.text('SONUS').first,
          matching: find.byType(FittedBox),
        ),
        matching: find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText() == 'SONUS' &&
              w.text.style?.foreground?.style == PaintingStyle.stroke,
        ),
      );
      expect(outline, findsNothing);
      expect(
        tester.widget<Text>(find.text('SONUS')).style?.shadows,
        MagazineCoverView.mastheadGlow,
      );
    });

    testWidgets('no side line stands on the artwork', (tester) async {
      for (final size in [const Size(384, 502), const Size(393, 852)]) {
        for (final scale in [1.0, 1.3]) {
          final layout = await _pump(
            tester,
            _copy(songCover(artworkPath: 'Z:/s.png')),
            size: size,
            textScale: scale,
            artworkPath: 'Z:/s.png',
          );
          expect(layout.leftSideLine || layout.rightSideLine, isFalse);
        }
      }
    });
  });

  group('semantics', () {
    testWidgets('one summary; the masthead and parts are not read twice', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final copy = _copy(songCover());
      await _pump(tester, copy);
      expect(find.semantics.byLabel(copy.spokenSummary()), findsOne);
      expect(find.semantics.byLabel('SONUS'), findsNothing);
      expect(find.semantics.byLabel('Glass Hour'), findsNothing);
      semantics.dispose();
    });

    testWidgets('the action is a separate button, only when supplied', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final copy = _copy(const WelcomeMagazineCover());
      var taps = 0;
      await _pump(tester, copy, onAction: () => taps++);
      expect(
        tester.getSemantics(find.widgetWithText(FilledButton, 'Import music')),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
          label: 'Import music',
        ),
      );
      await tester.tap(find.text('Import music'));
      expect(taps, 1);
      expect(
        tester.getSize(find.byType(FilledButton)).height,
        greaterThanOrEqualTo(48),
      );

      await _pump(tester, copy);
      expect(find.byType(FilledButton), findsNothing);
      semantics.dispose();
    });

    testWidgets('the action label takes the contrast-safe colour on its '
        'ink (B3 S7)', (tester) async {
      final copy = _copy(const WelcomeMagazineCover());
      await _pump(tester, copy, onAction: () {});
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      final states = <WidgetState>{};
      final ink = MagazineCoverColors.accentFor(copy.kind);
      expect(button.style!.backgroundColor!.resolve(states), ink);
      final label = button.style!.foregroundColor!.resolve(states)!;
      expect(label, MagazineCoverColors.onAccent(ink));
      expect(SonusContrast.ratio(label, ink), greaterThanOrEqualTo(4.5));
    });
  });

  // App Update 1.5 Expression, B3 S7 (B2-D2): the category inks.
  group('editorial inks', () {
    test('each kind takes its brand ink', () {
      expect(
        MagazineCoverColors.accentFor(MagazineCoverKind.artist),
        const Color(0xFFE8333C),
      );
      expect(
        MagazineCoverColors.accentFor(MagazineCoverKind.song),
        const Color(0xFF3D7BFF),
      );
      expect(
        MagazineCoverColors.accentFor(MagazineCoverKind.album),
        const Color(0xFFE9B949),
      );
      expect(
        MagazineCoverColors.accentFor(MagazineCoverKind.library),
        const Color(0xFFE9B949),
      );
      expect(
        MagazineCoverColors.accentFor(MagazineCoverKind.welcome),
        const Color(0xFF3D7BFF),
      );
      expect(MagazineCoverColors.ink, SonusEditorialInks.coverInk);
    });

    test('every kind meets AA as text on the cover and under its labels, at '
        'every text size', () {
      for (final kind in MagazineCoverKind.values) {
        final ink = MagazineCoverColors.accentFor(kind);
        // Kicker, masthead and outlines: the ink drawn on the dark field.
        expect(
          SonusContrast.ratio(ink, MagazineCoverColors.ink),
          greaterThanOrEqualTo(4.5),
          reason: kind.name,
        );
        for (final large in [false, true]) {
          final label = MagazineCoverColors.onAccent(ink, large: large);
          expect(
            SonusContrast.ratio(label, ink),
            greaterThanOrEqualTo(large ? 3 : 4.5),
            reason: '${kind.name} large=$large',
          );
        }
        // The red and the blue take dark labels for normal text.
        if (kind != MagazineCoverKind.album &&
            kind != MagazineCoverKind.library) {
          expect(
            MagazineCoverColors.onAccent(ink),
            SonusEditorialInks.coverInk,
          );
        }
      }
    });
  });
}

/// The cover's headline as drawn.
Finder _headline(MagazineCoverCopy copy) => find.byWidgetPredicate(
  (w) => w is Text && w.data == copy.editorial!.displayText,
);

/// The facts as drawn on the cover in the test: the Artist's streams and
/// listening time on one line, or (when that line is not drawn because it
/// does not fit) its two parts.
Iterable<String> _shownFacts(MagazineCoverCopy copy) sync* {
  for (final fact in copy.facts) {
    final line = copy.statsLine;
    if (line != null &&
        fact == line.joined &&
        find.text(fact).evaluate().isEmpty) {
      yield* line.parts;
    } else {
      yield fact;
    }
  }
}

/// The lower block's first line: the period label, a fallback cover's
/// kicker, or the name.
Finder _textTop(MagazineCoverCopy copy) => find.text(
  copy.periodLabel?.toUpperCase() ??
      (copy.showsKicker ? copy.kicker.toUpperCase() : copy.name),
);

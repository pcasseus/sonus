// Layout and accessibility tests for one magazine cover: small screens,
// text scaling, long names, the fallback font, side lines and semantics
// (approved small-screen fixes L1-L6, user decisions 2026-12-04).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_cover_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_headline_catalog.dart';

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

/// Insights that report one fixed analysis for every artwork (the test
/// artwork paths do not exist).
class _FixedInsights extends CoverArtworkInsights {
  _FixedInsights(ArtworkFraming framing)
    : analysis = CoverArtworkAnalysis(
        mastheadBand: const ArtworkRegion(
          luminance: 0.2,
          spread: 0.1,
          detail: 0.05,
        ),
        leftSide: const ArtworkRegion(luminance: 0.2, spread: 0.1, detail: 0.05),
        rightSide: const ArtworkRegion(
          luminance: 0.2,
          spread: 0.1,
          detail: 0.05,
        ),
        baseColor: const Color(0xFF202020),
        framing: framing,
      );

  final CoverArtworkAnalysis analysis;

  @override
  CoverArtworkAnalysis? cached(String key) => analysis;

  @override
  Future<CoverArtworkAnalysis?> analyse(
    String path, {
    double visibleWidth = 1,
  }) async => analysis;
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
          for (final fact in copy.facts) {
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
          expect(find.text(copy.kicker.toUpperCase()), findsOneWidget);
          if (copy.editorial != null) {
            expect(find.text(copy.editorial!.displayText), findsOneWidget);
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
        'and Album (covers S6 and A6, 2026-12-05)', (tester) async {
      Image artwork() =>
          tester.widget<Image>(find.byKey(MagazineCoverView.artworkKey));
      final song = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/a.png')),
        artworkPath: 'Z:/a.png',
      );
      // S6: the whole artwork, uncropped, over a blur of itself; never
      // blurred, masked, faded or filtered, and not announced.
      expect(song.stacked, isTrue);
      expect(artwork().fit, BoxFit.contain);
      expect(artwork().color, isNull);
      expect(artwork().colorBlendMode, isNull);
      expect(artwork().opacity, isNull);
      expect(artwork().excludeFromSemantics, isTrue);
      expect(find.byKey(MagazineCoverView.backdropKey), findsOneWidget);
      for (final type in [
        ImageFiltered,
        ShaderMask,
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
      expect(album.stacked, isTrue);
      expect(artwork().fit, BoxFit.contain);
      expect(artwork().color, isNull);
      expect(artwork().colorBlendMode, isNull);
    });

    testWidgets('Album: the whole cover over a blur of itself, not plain '
        'panels (device review 2026-12-05)', (tester) async {
      await _pump(
        tester,
        _copy(albumCover(artworkPath: 'Z:/b.png')),
        artworkPath: 'Z:/b.png',
      );
      final backdrop = find.byKey(MagazineCoverView.backdropKey);
      expect(backdrop, findsOneWidget);
      expect(
        find.ancestor(of: backdrop, matching: find.byType(ImageFiltered)),
        findsOneWidget,
      );
      // The backdrop lies beneath the artwork, and neither is announced.
      final artwork = tester.widget<Image>(
        find.byKey(MagazineCoverView.artworkKey),
      );
      expect(artwork.excludeFromSemantics, isTrue);
      expect(tester.widget<Image>(backdrop).excludeFromSemantics, isTrue);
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

    testWidgets('Album A7: unmeasured artwork is shown whole at the full '
        "width, set down to the cover's foot so the masthead clears it, "
        'its top dissolving into a blur of itself (no tile, no panel)', (
      tester,
    ) async {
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
        final visible = size.height - 56;
        // Whole, square, the cover's full width, never cut.
        expect(art.width, moreOrLessEquals(art.height, epsilon: 0.01));
        expect(art.left, moreOrLessEquals(0, epsilon: 0.01));
        expect(art.width, moreOrLessEquals(size.width, epsilon: 0.01));
        expect(art.top, greaterThanOrEqualTo(-0.01), reason: '$size');
        expect(art.bottom, lessThanOrEqualTo(visible + 0.01), reason: '$size');
        if (size.height - 56 > size.width) {
          expect(art.bottom, moreOrLessEquals(visible, epsilon: 0.01));
        }
        // The masthead lies on at most the picture's top 27 %, above a
        // face's eyes (the Song's eye-line rule).
        final masthead = mastheadBox(tester);
        expect(
          masthead.bottom - art.top,
          lessThanOrEqualTo(0.27 * art.height + 0.5),
          reason: '$size',
        );
        expectUntouched(tester);
        // Its top edge dissolves (one mask), over a blur of itself that
        // fills the cover; no halo, no square boundary.
        final mask = find.ancestor(
          of: find.byKey(MagazineCoverView.artworkKey),
          matching: find.byType(ShaderMask),
        );
        expect(mask, findsOneWidget);
        expect(
          tester.getSize(find.byKey(MagazineCoverView.backdropKey)),
          size,
        );
        expect(
          find.byKey(const ValueKey<String>('magazine-cover-album-halo')),
          findsNothing,
        );
      }
    });

    testWidgets('Album A7: effect layers - one image filter (the backdrop) '
        'and at most one mask, fewer than the A6 backdrop and halo', (
      tester,
    ) async {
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
        expect(find.byType(ImageFiltered), findsOneWidget);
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
      expect(
        focus.dy,
        lessThan(tester.getRect(find.text(copy.kicker.toUpperCase())).top),
      );
      expectUntouched(tester);
    });

    group('Album A7: frameAlbumArtwork', () {
      final sizes = [
        s26Visible,
        const Size(393, 796),
        const Size(320, 364),
        const Size(412, 859),
        const Size(700, 420),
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

      test('never distorted, crop bounded, the focus never cut when '
          'confident, whole when not; deterministic', () {
        for (final size in sizes) {
          final u = (size.width / 393).clamp(0.75, 1.2);
          final mastheadBottom = 117 * u;
          for (final textTop in [size.height * 0.45, size.height * 0.6]) {
            for (final framing in framings) {
              for (final composition in AlbumComposition.values) {
                AlbumFrame frame() => frameAlbumArtwork(
                  visible: size,
                  mastheadBottom: mastheadBottom,
                  textTop: textTop,
                  framing: framing,
                  composition: composition,
                  unit: u,
                );
                final f = frame();
                final where = '$size $framing $composition text $textTop';
                expect(f.art.width, closeTo(f.art.height, 1e-9), reason: where);
                expect(frame().art, f.art, reason: '$where: deterministic');
                expect(f.composition, isNot(AlbumComposition.adaptive));
                // Never a tile: the square spans the cover's width or
                // its height.
                expect(
                  f.art.width >= size.width - 0.01 ||
                      f.art.height >= size.height - 0.01,
                  isTrue,
                  reason: where,
                );
                final cropLimit = composition == AlbumComposition.adaptive
                    ? 0.2
                    : 0.21;
                expect(
                  f.cropShare,
                  lessThanOrEqualTo(cropLimit + 1e-9),
                  reason: where,
                );
                if (f.composition == AlbumComposition.extendedCanvas) {
                  expect(f.visibleShare, closeTo(1, 1e-9), reason: where);
                }
                if (composition == AlbumComposition.adaptive &&
                    !framing.confident) {
                  expect(
                    f.composition,
                    AlbumComposition.extendedCanvas,
                    reason: where,
                  );
                  expect(f.visibleShare, closeTo(1, 1e-9), reason: where);
                }
                if (framing.confident) {
                  final focus = Offset(
                    f.art.left + framing.focusX * f.art.width,
                    f.art.top + framing.focusY * f.art.height,
                  );
                  expect(
                    (Offset.zero & size).inflate(0.01).contains(focus),
                    isTrue,
                    reason: '$where: focus cut',
                  );
                }
                // Only edges inside the cover fade; one direction only.
                final vertical = f.fadeTop > 0 || f.fadeBottom > 0;
                final horizontal = f.fadeLeft > 0 || f.fadeRight > 0;
                expect(vertical && horizontal, isFalse, reason: where);
                expect(f.fadeTop > 0, f.art.top > 0.5, reason: where);
                expect(f.fadeLeft > 0, f.art.left > 0.5, reason: where);
              }
            }
          }
        }
      });

      test('the adaptive cover crops only where the measured subject stays '
          'clear of the masthead and the text', () {
        AlbumFrame frame(ArtworkFraming framing, {double textTop = 240}) =>
            frameAlbumArtwork(
              visible: s26Visible,
              mastheadBottom: 117,
              textTop: textTop,
              framing: framing,
              composition: AlbumComposition.adaptive,
              unit: 384 / 393,
            );
        const mid = ArtworkFraming(
          quietTop: 0.2,
          focusX: 0.5,
          focusY: 0.45,
          confident: true,
        );
        expect(frame(mid).composition, AlbumComposition.fullBleedCrop);
        // A long title raises the text over the subject: shown whole.
        expect(
          frame(mid, textTop: 190).composition,
          AlbumComposition.extendedCanvas,
        );
        // The same values, not trusted: shown whole.
        const doubtful = ArtworkFraming(
          quietTop: 0.2,
          focusX: 0.5,
          focusY: 0.45,
          confident: false,
        );
        expect(frame(doubtful).composition, AlbumComposition.extendedCanvas);
        // A subject high in the frame stays below the masthead.
        const high = ArtworkFraming(
          quietTop: 0,
          focusX: 0.5,
          focusY: 0.25,
          confident: true,
        );
        final f = frame(high);
        expect(
          f.art.top + (high.focusY - 0.2) * f.art.height,
          greaterThanOrEqualTo(117 - 0.01),
        );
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
            // The framed kicker is never cut either.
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

    testWidgets('Song and Album share one masthead underlay over their '
        'artwork (they cannot drift apart)', (tester) async {
      Future<(Paint, List<Shadow>?)> underlay(MagazineCoverCopy copy) async {
        await _pump(
          tester,
          copy,
          artworkPath: 'Z:/a.png',
          size: const Size(384, 572),
        );
        final words = tester.widgetList<Text>(find.text('SONUS')).toList();
        expect(words, hasLength(2));
        return (words.first.style!.foreground!, words.last.style!.shadows);
      }

      final (songLine, songShadows) = await underlay(
        _copy(songCover(artworkPath: 'Z:/a.png')),
      );
      final (albumLine, albumShadows) = await underlay(
        _copy(albumCover(artworkPath: 'Z:/a.png')),
      );
      expect(songLine.style, PaintingStyle.stroke);
      expect(albumLine.style, songLine.style);
      expect(albumLine.strokeWidth, songLine.strokeWidth);
      expect(albumLine.color, songLine.color);
      expect(albumLine.maskFilter, songLine.maskFilter);
      expect(albumShadows, isNotNull);
      expect(albumShadows, songShadows);
    });

    testWidgets('Album A6: the masthead is solid gold, never blended into '
        'the artwork, over a soft dark keyline of its own', (tester) async {
      final layout = await _pump(
        tester,
        _copy(albumCover(artworkPath: 'Z:/b.png')),
        artworkPath: 'Z:/b.png',
        size: const Size(384, 572),
      );
      expect(layout.masthead, MastheadTreatment.overlaid);
      final words = tester.widgetList<Text>(find.text('SONUS')).toList();
      expect(words, hasLength(2));
      final keyline = words.first.style!.foreground!;
      expect(keyline.style, PaintingStyle.stroke);
      expect(words.last.style?.foreground, isNull);
      expect(words.last.style?.color, MagazineCoverColors.album);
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
        tester.getRect(find.text(copy.editorial!.displayText)).bottom,
        lessThanOrEqualTo(572 - 56 + 0.5),
      );
    });

    testWidgets('Album: one spoken summary, unchanged; artwork and '
        'backdrop are not announced', (tester) async {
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
      for (final key in [
        MagazineCoverView.artworkKey,
        MagazineCoverView.backdropKey,
      ]) {
        expect(
          tester.widget<Image>(find.byKey(key)).excludeFromSemantics,
          isTrue,
        );
      }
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
        expect(
          find.byKey(MagazineCoverView.backdropKey),
          moved ? findsOneWidget : findsNothing,
        );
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

    testWidgets('the title sits in a lower editorial area under the '
        'artwork', (tester) async {
      final layout = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/s.png')),
        artworkPath: 'Z:/s.png',
      );
      expect(layout.stacked, isTrue);
      final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
      final title = tester.getRect(find.text('Glass Hour'));
      expect(art.bottom, lessThan(title.top));
      expect(art.height, greaterThan(852 * 0.3));
    });
  });

  group('Song S6: the whole artwork set down beside its figures '
      '(2026-12-05)', () {
    // The S26 Ultra's cover in the Home page (measured on the device: 516 dp
    // of cover above the 56 dp control strip), the lab's narrow cover, and a
    // short one.
    const inPage = [Size(384, 572), Size(320, 476), Size(384, 504)];
    const titles = [
      'Glass Hour',
      'Siren Sounds [Leak This Edition]',
      "I Can't Be High Around You Anymore",
      'Everything I Never Said Out Loud (Acoustic Version)',
    ];

    Rect masthead(WidgetTester tester) => tester.getRect(
      find.ancestor(
        of: find.text('SONUS').first,
        matching: find.byType(FittedBox),
      ),
    );

    testWidgets('in page: a whole square against the right edge, its top a '
        'third of the way into the masthead, clear of every line of text', (
      tester,
    ) async {
      for (final size in inPage) {
        for (final title in titles) {
          final where = '$size $title';
          final copy = _copy(songCover(title: title, artworkPath: 'Z:/s.png'));
          final layout = await _pump(
            tester,
            copy,
            size: size,
            artworkPath: 'Z:/s.png',
          );
          expect(tester.takeException(), isNull, reason: where);
          expect(layout.nameEllipsized, isFalse, reason: where);
          expect(find.text(title), findsOneWidget, reason: where);
          final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
          expect(art.width, moreOrLessEquals(art.height, epsilon: 0.5));
          expect(art.right, moreOrLessEquals(size.width, epsilon: 0.5));
          final m = masthead(tester);
          // Set down a third of the way into the masthead (the family rule);
          // only a short cover lifts it (never above the top edge) to keep
          // the picture's share.
          final setDown =
              m.top + MagazineCoverView.familySquareTopShare * m.height;
          if (size.height >= 572) {
            expect(art.top, moreOrLessEquals(setDown, epsilon: 0.5));
          }
          expect(art.top, inInclusiveRange(0, setDown + 0.5), reason: where);
          // Face clearance (the Song's eye line): the masthead's box covers
          // at most about the picture's top quarter (its letters' ink about
          // the top sixth), where a subject's hair or sky sits, not the eyes.
          // Only a crowded short cover lifts its picture under more of it,
          // and a shorter cover's smaller picture allows a little more.
          if (size.height >= 572 || art.top >= setDown - 0.5) {
            expect(
              m.bottom - art.top,
              lessThan(art.height * (size.height >= 572 ? 0.28 : 0.3)),
              reason: where,
            );
          }
          // A real picture, not a thumbnail: on the S26 about two thirds of
          // the cover's width.
          expect(
            art.width,
            greaterThan(size.width * (size.height >= 572 ? 0.6 : 0.45)),
            reason: where,
          );
          // No line of text stands on the artwork (only the masthead
          // overlaps its top edge), and the kicker keeps a clear gap.
          final texts = [
            copy.kicker.toUpperCase(),
            title,
            copy.byline!,
            copy.editorial!.displayText,
            for (final stat in copy.stats) ...[stat.value, stat.label],
          ];
          for (final text in texts) {
            final rect = tester.getRect(find.text(text));
            expect(rect.overlaps(art), isFalse, reason: '$where: $text');
          }
          final kicker = tester.getRect(find.text(copy.kicker.toUpperCase()));
          expect(kicker.top - art.bottom, greaterThanOrEqualTo(16));
          // The figures stand in the column beside the picture, under the
          // masthead, every one on screen at rest. On the short cover they
          // may return to the lower block, under the picture.
          final beside =
              tester.getRect(find.text(copy.stats.first.value)).top <
              art.bottom;
          expect(beside || size.height < 572, isTrue, reason: where);
          // The headline always stands under the byline, in the lower
          // block (as on the Artist and Album); the column holds figures.
          final headline = tester.getRect(
            find.text(copy.editorial!.displayText),
          );
          expect(
            headline.top,
            greaterThan(tester.getRect(find.text(copy.byline!)).bottom),
            reason: where,
          );
          for (final stat in copy.stats.where((_) => beside)) {
            final rect = tester.getRect(find.text(stat.value));
            expect(rect.right, lessThan(art.left), reason: '$where $stat');
            expect(rect.top, greaterThan(m.bottom), reason: '$where $stat');
            expect(rect.bottom, lessThanOrEqualTo(art.bottom + 0.5));
          }
          expect(
            tester.getRect(find.text(copy.editorial!.displayText)).bottom,
            lessThanOrEqualTo(size.height - 56),
            reason: '$where: the lower block is cut off',
          );
          // The blur fills the whole cover behind both.
          final backdrop = tester.getSize(
            find.byKey(MagazineCoverView.backdropKey),
          );
          expect(backdrop, size);
        }
      }
    });

    testWidgets('large text: the figures return to the lower block and the '
        'artwork stays recognisable; nothing overflows or is shortened', (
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
          for (final stat in copy.stats) {
            expect(find.text(stat.value), findsOneWidget, reason: where);
          }
          if (scale > MagazineCoverView.largeTextScale) {
            expect(art.height, greaterThanOrEqualTo(size.height * 0.24 - 0.5));
            for (final stat in copy.stats) {
              expect(
                tester.getRect(find.text(stat.value)).top,
                greaterThan(art.bottom),
                reason: '$where $stat',
              );
            }
          }
        }
      }
    });

    testWidgets('on the S26 the lower block is kicker, title, byline and '
        'headline, under a framed square of about 250 dp', (tester) async {
      const size = Size(384, 572);
      for (final title in titles) {
        final copy = _copy(
          songCover(
            title: title,
            peak: null,
            weeksAtOne: 0,
            artworkPath: 'Z:/s.png',
          ),
        );
        final layout = await _pump(
          tester,
          copy,
          size: size,
          artworkPath: 'Z:/s.png',
        );
        expect(layout.nameEllipsized, isFalse, reason: title);
        final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        expect(art.width, greaterThanOrEqualTo(235), reason: title);
        for (final stat in copy.stats) {
          expect(
            tester.getRect(find.text(stat.value)).right,
            lessThan(art.left),
            reason: '$title $stat',
          );
        }
        final kicker = tester.getRect(find.text(copy.kicker.toUpperCase()));
        final name = tester.getRect(find.text(title));
        final byline = tester.getRect(find.text(copy.byline!));
        final headline = tester.getRect(find.text(copy.editorial!.displayText));
        expect(kicker.top, greaterThan(art.bottom), reason: title);
        expect(name.top, greaterThan(kicker.bottom), reason: title);
        expect(byline.top, greaterThanOrEqualTo(name.bottom), reason: title);
        expect(headline.top, greaterThan(byline.bottom), reason: title);
        expect(headline.bottom, lessThanOrEqualTo(size.height - 56));
        // The picture sits in a halo of itself (the shared framed artwork):
        // a blurred copy at the same place, behind the untouched square, so
        // there is no hard edge and no ledge under it.
        final halo = find.byKey(
          const ValueKey<String>('magazine-cover-album-halo'),
        );
        expect(halo, findsOneWidget, reason: title);
        expect(tester.getRect(halo), art, reason: title);
        expect(tester.widget<Image>(halo).excludeFromSemantics, isTrue);
      }
    });

    testWidgets('the masthead stays solid over the artwork, darkened only '
        'around its letters', (tester) async {
      final layout = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/s.png')),
        artworkPath: 'Z:/s.png',
        size: const Size(384, 572),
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
      expect(outline, findsOneWidget);
    });

    testWidgets('the side line never stands on the artwork', (tester) async {
      for (final size in [const Size(384, 504), const Size(393, 852)]) {
        for (final scale in [1.0, 1.3]) {
          final copy = _copy(songCover(artworkPath: 'Z:/s.png'));
          final layout = await _pump(
            tester,
            copy,
            size: size,
            textScale: scale,
            artworkPath: 'Z:/s.png',
          );
          if (!layout.leftSideLine) continue;
          final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
          for (final row in sideLineRows(copy.leftSideLine!)) {
            expect(
              tester.getRect(find.text(row)).overlaps(art),
              isFalse,
              reason: '$size $scale $row',
            );
          }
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
  });
}

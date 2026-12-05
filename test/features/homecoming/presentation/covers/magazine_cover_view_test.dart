// Layout and accessibility tests for one magazine cover: small screens,
// text scaling, long names, the fallback font, side lines and semantics
// (approved small-screen fixes L1-L6, user decisions 2026-12-04).
import 'package:flutter/material.dart';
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
              onLayout: (value) => layout = value,
            ),
          ),
        ),
      ),
    ),
  );
  return layout!;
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
        'and Album (covers S3 and A5, 2026-12-05)', (tester) async {
      Image artwork() =>
          tester.widget<Image>(find.byKey(MagazineCoverView.artworkKey));
      final song = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/a.png')),
        artworkPath: 'Z:/a.png',
      );
      // S3: the whole artwork, uncropped, over a blur of itself.
      expect(song.stacked, isTrue);
      expect(artwork().fit, BoxFit.contain);
      expect(artwork().color, isNull);
      expect(artwork().colorBlendMode, isNull);
      expect(find.byKey(MagazineCoverView.backdropKey), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(MagazineCoverView.artworkKey),
          matching: find.byType(ImageFiltered),
        ),
        findsNothing,
      );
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

    testWidgets('Album A5: the whole square on the text edge, below the '
        'issue line and clear of the text, untouched, over a blur that '
        'fills the cover (2026-12-05)', (tester) async {
      // The in-page cover as the brief gives it, and as the S26 Ultra draws
      // it (516 dp visible above the pager's 56 dp controls).
      for (final size in [const Size(384, 504), const Size(384, 572)]) {
        final copy = _copy(albumCover(artworkPath: 'Z:/b.png'));
        final layout = await _pump(
          tester,
          copy,
          artworkPath: 'Z:/b.png',
          size: size,
        );
        final square = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        expect(square.width, moreOrLessEquals(square.height, epsilon: 0.5));
        // On the text's left edge, as the masthead and the text are.
        final u = size.width / 393;
        expect(square.left, moreOrLessEquals(20 * u, epsilon: 0.5));
        // Below the issue line, which never lies on the artwork.
        final issue = tester.getRect(find.text(copy.issueLine.toUpperCase()));
        expect(square.top, greaterThanOrEqualTo(issue.bottom), reason: '$size');
        // At least 16 dp of air above the kicker; no text covers it.
        final kicker = tester.getRect(find.text(copy.kicker.toUpperCase()));
        expect(kicker.top - square.bottom, greaterThanOrEqualTo(16));
        // The title gives up size first: the square reaches (nearly) its
        // share of the visible cover, or the title is at its floor.
        final visible = size.height - 56;
        final target = visible * MagazineCoverView.albumArtShare;
        final floorStep = MagazineCoverView.releaseSteps.lastWhere(
          (step) => step >= MagazineCoverView.songArtworkLedMinStep,
        );
        expect(
          square.height >= target * 0.9 - 1 || layout.nameSize <= floorStep,
          isTrue,
          reason: '$size: square ${square.height}, title ${layout.nameSize}',
        );
        expect(square.height, lessThanOrEqualTo(target + 0.5));
        expect(square.height, greaterThan(visible * 0.38), reason: '$size');
        expect(layout.nameEllipsized, isFalse);
        // The square itself is never blurred, feathered, faded or tinted...
        final artwork = find.byKey(MagazineCoverView.artworkKey);
        for (final type in [
          ImageFiltered,
          ShaderMask,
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
        final image = tester.widget<Image>(artwork);
        expect(image.fit, BoxFit.contain);
        expect(image.color, isNull);
        expect(image.colorBlendMode, isNull);
        // ...while its blur fills the whole cover behind it, and a blur of
        // it glows from behind its edges (not around the picture itself).
        final backdrop = tester.getSize(
          find.byKey(MagazineCoverView.backdropKey),
        );
        expect(backdrop.width, moreOrLessEquals(size.width, epsilon: 0.5));
        expect(backdrop.height, moreOrLessEquals(size.height, epsilon: 0.5));
        final halo = find.byKey(
          const ValueKey<String>('magazine-cover-album-halo'),
        );
        expect(halo, findsOneWidget);
        expect(tester.getRect(halo), square);
        expect(tester.widget<Image>(halo).excludeFromSemantics, isTrue);
      }
    });

    testWidgets('Album A5: the masthead is solid gold, never blended into '
        'the artwork', (tester) async {
      final layout = await _pump(
        tester,
        _copy(albumCover(artworkPath: 'Z:/b.png')),
        artworkPath: 'Z:/b.png',
        size: const Size(384, 572),
      );
      expect(layout.masthead, MastheadTreatment.overlaid);
      final masthead = tester.widget<Text>(find.text('SONUS'));
      expect(masthead.style?.foreground, isNull);
      expect(masthead.style?.color, MagazineCoverColors.album);
    });

    testWidgets('Album A5: one size of square from album to album', (
      tester,
    ) async {
      const size = Size(384, 572);
      final sides = <double>[];
      for (final title in ['So Close To What', 'locket deluxe', 'Nightglass']) {
        await _pump(
          tester,
          _copy(albumCover(title: title, peak: null, artworkPath: 'Z:/b.png')),
          artworkPath: 'Z:/b.png',
          size: size,
        );
        sides.add(
          tester.getSize(find.byKey(MagazineCoverView.artworkKey)).height,
        );
      }
      for (final side in sides) {
        expect(
          side,
          moreOrLessEquals(sides.first, epsilon: 1),
          reason: '$sides',
        );
      }
    });

    testWidgets('Album A5: real long titles stay whole, two lines, with every '
        'fact on screen at rest in page; at text 2.0 the square stays '
        'recognisable below the masthead', (tester) async {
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
          if (size.height >= 504) {
            // Every fact on screen at rest, above the pager's controls.
            for (final fact in [...copy.facts]) {
              final line = find.textContaining(fact);
              expect(line, findsOneWidget, reason: fact);
              expect(
                tester.getRect(line).bottom,
                lessThanOrEqualTo(size.height - 56 + 0.5),
                reason: '$title $size $fact',
              );
            }
            final square = tester.getRect(
              find.byKey(MagazineCoverView.artworkKey),
            );
            // Never below the documented floor (a shorter cover scrolls).
            expect(
              square.height,
              greaterThanOrEqualTo(
                MagazineCoverView.albumMinSquare * size.width / 393 - 0.5,
              ),
            );
          }
        }
        final layout = await _pump(
          tester,
          _copy(albumCover(title: title, artworkPath: 'Z:/b.png')),
          artworkPath: 'Z:/b.png',
          size: const Size(384, 572),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
        expect(layout.nameEllipsized, isFalse);
        final square = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
        final masthead = tester.getRect(
          find.ancestor(
            of: find.text('SONUS'),
            matching: find.byType(FittedBox),
          ),
        );
        expect(square.height, greaterThanOrEqualTo(120));
        expect(square.top, greaterThanOrEqualTo(masthead.bottom));
      }
    });

    testWidgets('Album: one spoken summary, unchanged; artwork, halo and '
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
        const ValueKey<String>('magazine-cover-album-halo'),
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
            of: find.text('SONUS'),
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
        find.ancestor(of: find.text('SONUS'), matching: find.byType(FittedBox)),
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
        'artwork, which fills the cover above it', (tester) async {
      final layout = await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/s.png')),
        artworkPath: 'Z:/s.png',
      );
      expect(layout.stacked, isTrue);
      final art = tester.getRect(find.byKey(MagazineCoverView.artworkKey));
      final title = tester.getRect(find.text('Glass Hour'));
      expect(art.top, 0);
      expect(art.bottom, lessThan(title.top));
      expect(art.height, greaterThan(852 * 0.4));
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

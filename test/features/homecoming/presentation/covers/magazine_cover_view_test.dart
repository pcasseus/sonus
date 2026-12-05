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
        'and Album (covers S6 and A4, 2026-12-05)', (tester) async {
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

    testWidgets('Album A4: the whole square at about 54 % of the cover, '
        'untouched, over a blur that fills the cover (2026-12-05)', (
      tester,
    ) async {
      const size = Size(384, 504);
      final layout = await _pump(
        tester,
        _copy(albumCover(artworkPath: 'Z:/b.png')),
        artworkPath: 'Z:/b.png',
        size: size,
      );
      final square = tester.getSize(find.byKey(MagazineCoverView.artworkKey));
      expect(square.width, moreOrLessEquals(square.height, epsilon: 0.5));
      // The title gives up size first: the square reaches the share, or the
      // title is at the smallest step it may take (never shortened). This
      // fixture carries every album fact, so it is the second case: still a
      // far larger square than the approved layout's.
      final floorStep = MagazineCoverView.releaseSteps.lastWhere(
        (step) => step >= MagazineCoverView.songArtworkLedMinStep,
      );
      final share = size.height * MagazineCoverView.albumArtShare;
      expect(
        square.height >= share - 1 || layout.nameSize <= floorStep,
        isTrue,
        reason: 'square ${square.height}, title ${layout.nameSize}',
      );
      expect(layout.nameEllipsized, isFalse);
      expect(square.height, greaterThan(size.height * 0.45));
      // The square itself is never blurred or feathered...
      final artwork = find.byKey(MagazineCoverView.artworkKey);
      for (final type in [ImageFiltered, ShaderMask, BackdropFilter]) {
        expect(
          find.ancestor(of: artwork, matching: find.byType(type)),
          findsNothing,
          reason: '$type',
        );
      }
      // ...while its blur fills the whole cover behind it.
      final backdrop = tester.getSize(
        find.byKey(MagazineCoverView.backdropKey),
      );
      expect(backdrop.width, moreOrLessEquals(size.width, epsilon: 0.5));
      expect(backdrop.height, moreOrLessEquals(size.height, epsilon: 0.5));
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
      find.ancestor(of: find.text('SONUS'), matching: find.byType(FittedBox)),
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
          final setDown = m.top + MagazineCoverView.songArtTop * m.height;
          if (size.height >= 572) {
            expect(art.top, moreOrLessEquals(setDown, epsilon: 0.5));
          }
          expect(art.top, inInclusiveRange(0, setDown + 0.5), reason: where);
          // Face clearance (the Song's eye line): the masthead's box covers
          // at most about the picture's top quarter (its letters' ink about
          // the top sixth), where a subject's hair or sky sits, not the eyes.
          // Only a crowded short cover lifts its picture under more of it.
          if (size.height >= 572 || art.top >= setDown - 0.5) {
            expect(
              m.bottom - art.top,
              lessThan(art.height * 0.28),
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
          // The headline heads the column as its cover line, when it fits.
          final headline = tester.getRect(
            find.text(copy.editorial!.displayText),
          );
          if (headline.right < art.left) {
            expect(headline.top, greaterThan(m.bottom), reason: where);
            expect(
              headline.bottom,
              lessThan(tester.getRect(find.text(copy.stats.first.value)).top),
              reason: where,
            );
          }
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

    testWidgets('on the S26 a song with two figures carries its headline '
        'and figures beside a square of about 270 dp', (tester) async {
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
        expect(art.width, greaterThanOrEqualTo(255), reason: title);
        final headline = tester.getRect(find.text(copy.editorial!.displayText));
        expect(headline.right, lessThan(art.left), reason: title);
        for (final stat in copy.stats) {
          expect(
            tester.getRect(find.text(stat.value)).right,
            lessThan(art.left),
            reason: '$title $stat',
          );
        }
        // The lower block: kicker, title and byline, under the picture.
        expect(
          tester.getRect(find.text(copy.byline!)).bottom,
          lessThanOrEqualTo(size.height - 56),
        );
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
          of: find.text('SONUS'),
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

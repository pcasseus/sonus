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

    testWidgets('artwork is shown as it is: cropped for Artist and Song, '
        'whole for Album', (tester) async {
      await _pump(
        tester,
        _copy(songCover(artworkPath: 'Z:/a.png')),
        artworkPath: 'Z:/a.png',
      );
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.cover);
      final album = await _pump(
        tester,
        _copy(albumCover(artworkPath: 'Z:/b.png')),
        artworkPath: 'Z:/b.png',
      );
      expect(album.stacked, isTrue);
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
      expect(tester.widget<Image>(find.byType(Image)).color, isNull);
      expect(tester.widget<Image>(find.byType(Image)).colorBlendMode, isNull);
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

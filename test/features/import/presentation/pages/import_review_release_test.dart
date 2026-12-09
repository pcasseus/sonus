// EXPR-1.5-ACCEPTANCE-CLOSURE (imports): "Mark release as reviewed" on the
// Import Review page and its confirmation sheet.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/import/presentation/pages/import_review_page.dart';

import '../../support/release_review_fixture.dart';

void main() {
  Future<ReleaseReviewFixture> pumpPage(
    WidgetTester tester, {
    ReleaseReviewFixture? fixture,
    bool withReleaseReview = true,
    double textScale = 1,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    // Tall enough that the page and the sheet build every row.
    Size? surface = const Size(420, 2600),
  }) async {
    final data = fixture ?? ReleaseReviewFixture();
    if (surface != null) {
      await tester.binding.setSurfaceSize(surface);
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(spec),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ImportReviewPage(
          service: data.service(withReleaseReview: withReleaseReview),
          userId: null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return data;
  }

  final markButton = find.byKey(
    const ValueKey<String>('import-review-mark-release-button'),
  );
  final sheet = find.byKey(
    const ValueKey<String>('import-release-review-sheet'),
  );
  final summary = find.byKey(
    const ValueKey<String>('import-release-review-summary'),
  );
  final confirm = find.byKey(
    const ValueKey<String>('import-release-review-confirm'),
  );

  Future<void> openSheet(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      markButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(markButton);
    await tester.pumpAndSettle();
  }

  String countText(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('import-review-count')))
      .data!;

  testWidgets('the release card names the release and its songs in review', (
    tester,
  ) async {
    await pumpPage(tester);

    final card = find.byKey(
      const ValueKey<String>('import-review-release-card'),
    );
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('This release')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Night Bloom')),
      findsOneWidget,
    );
    expect(find.text('5 songs from this release need review'), findsOneWidget);
    expect(markButton, findsOneWidget);
  });

  testWidgets('without the release action the page is as before', (
    tester,
  ) async {
    await pumpPage(tester, withReleaseReview: false);

    expect(
      find.byKey(const ValueKey<String>('import-review-release-card')),
      findsNothing,
    );
  });

  testWidgets('the sheet shows the release, the values confirmed and every '
      'song with what happens to it', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);

    expect(sheet, findsOneWidget);
    Finder inSheet(String text) =>
        find.descendant(of: sheet, matching: find.text(text));
    expect(inSheet('Mark release as reviewed'), findsNWidgets(2));
    expect(inSheet('What you are confirming'), findsOneWidget);
    expect(inSheet('Album'), findsOneWidget);
    expect(inSheet('Album artist'), findsOneWidget);
    expect(inSheet('Artist'), findsOneWidget);
    expect(inSheet('Night Bloom'), findsOneWidget);
    expect(inSheet('Mara Vale'), findsNWidgets(2));
    expect(inSheet('1. Glasshouse'), findsOneWidget);
    expect(inSheet('Paper Moons'), findsOneWidget);
    expect(inSheet('Leaves Import Review'), findsNWidgets(2));
    expect(
      inSheet('Stays in review: Song title guessed from file name'),
      findsOneWidget,
    );
    expect(
      inSheet('Clears: Metadata guessed from file or folder'),
      findsOneWidget,
    );
    expect(inSheet('Stays in review: Missing track number'), findsOneWidget);
    expect(
      inSheet(
        'Not changed. Stays in review: Possibly a different recording of '
        'an existing song',
      ),
      findsOneWidget,
    );
    // The other release is never listed.
    expect(inSheet('1. Harbour Lights'), findsNothing);
    expect(
      tester.widget<Text>(summary).data,
      '2 songs leave Import Review. 3 stay in review for other reasons.',
    );
  });

  testWidgets('including titles is the user\'s explicit choice and updates '
      'what the sheet says', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);

    final titles = find.byKey(
      const ValueKey<String>('import-release-review-titles'),
    );
    expect(tester.widget<SwitchListTile>(titles).value, isFalse);
    // The switch says plainly that the owner vouches for the guessed titles.
    expect(
      find.textContaining('you confirm that the guessed title'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Leave it off if a title still needs fixing.'),
      findsOneWidget,
    );

    await tester.tap(titles);
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(summary).data,
      '3 songs leave Import Review. 2 stay in review for other reasons.',
    );
    expect(
      find.text('Stays in review: Song title guessed from file name'),
      findsNothing,
    );
  });

  testWidgets('cancel changes nothing', (tester) async {
    final fixture = await pumpPage(tester);
    await openSheet(tester);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('import-release-review-cancel')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('import-release-review-cancel')),
    );
    await tester.pumpAndSettle();

    expect(sheet, findsNothing);
    expect(countText(tester), '6 songs need review');
    expect(await fixture.reviews.countUnresolved(), 6);
  });

  testWidgets('confirming updates the count at once and says what happened', (
    tester,
  ) async {
    final fixture = await pumpPage(tester);
    await openSheet(tester);

    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(sheet, findsNothing);
    expect(
      find.text('Release marked as reviewed. 2 songs left Import Review.'),
      findsOneWidget,
    );
    expect(countText(tester), '4 songs need review');
    expect(await fixture.reviews.countUnresolved(), 4);
    expect(fixture.reviews.byId['harbour']!.needsReview, isTrue);
    // Northern Line (title still a guess), Paper Moons and Undertow.
    expect(find.text('3 songs from this release need review'), findsOneWidget);
  });

  testWidgets('after a confirmation without titles the remaining reason '
      'says only the title is a guess', (tester) async {
    final fixture = await pumpPage(tester);
    await openSheet(tester);
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    // Glasshouse left; Northern Line is now the current song.
    expect(find.text('Northern Line'), findsOneWidget);
    expect(find.text('Song title guessed from file name'), findsOneWidget);
    expect(
      fixture.reviews.byId['northern-line']!.payload!.identityConfirmation,
      isNotNull,
    );
  });

  testWidgets('a release that changed meanwhile is reported and nothing is '
      'saved', (tester) async {
    final fixture = ReleaseReviewFixture()..releaseChanged = true;
    await pumpPage(tester, fixture: fixture);
    await openSheet(tester);

    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'This release changed while you were checking it. Nothing was '
        'saved. Try again.',
      ),
      findsOneWidget,
    );
    expect(countText(tester), '6 songs need review');
  });

  testWidgets('an unnamed release cannot be marked and says why', (
    tester,
  ) async {
    await pumpPage(
      tester,
      fixture: ReleaseReviewFixture(albumArtistName: 'Unknown Artist'),
    );

    expect(markButton, findsNothing);
    expect(
      find.text(
        'Name this album and its artist before marking the release as '
        'reviewed.',
      ),
      findsOneWidget,
    );
  });

  for (final (name, spec) in const [
    ('Default', SonusAppearanceSpec()),
    ('High Contrast', SonusAppearanceSpec(highContrast: true)),
    ('Daylight', SonusAppearanceSpec(themeId: SonusThemeId.daylight)),
  ]) {
    testWidgets('$name: the sheet fits 320dp at 2x text and scrolls to its '
        'end', (tester) async {
      await pumpPage(
        tester,
        textScale: 2,
        spec: spec,
        surface: const Size(320, 700),
      );
      await openSheet(tester);

      expect(tester.takeException(), isNull);
      // The confirm button stays reachable below the scrolling list.
      expect(confirm.hitTestable(), findsOneWidget);

      final note = find.text(
        "Only these songs' review status changes. No song details are "
        'edited, and other releases are not affected.',
      );
      await tester.scrollUntilVisible(
        note,
        200,
        scrollable: find
            .descendant(of: sheet, matching: find.byType(Scrollable))
            .first,
      );
      expect(note, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('screen readers get headings, whole values and whole songs', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPage(tester);
    await openSheet(tester);

    expect(
      tester.getSemantics(find.text('What you are confirming')),
      matchesSemantics(label: 'What you are confirming', isHeader: true),
    );
    expect(
      tester.getSemantics(find.text('Songs in review on this release')),
      matchesSemantics(
        label: 'Songs in review on this release',
        isHeader: true,
      ),
    );

    final album = tester.getSemantics(
      find.byKey(const ValueKey<String>('import-release-review-album')),
    );
    expect(album.label, 'Album\nNight Bloom');

    final song = tester.getSemantics(
      find.byKey(
        const ValueKey<String>('import-release-review-track-paper-moons'),
      ),
    );
    expect(
      song.label,
      'Paper Moons\nClears: Metadata guessed from file or folder\n'
      'Stays in review: Missing track number',
    );

    final summaryNode = tester.getSemantics(summary);
    expect(summaryNode.flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });
}

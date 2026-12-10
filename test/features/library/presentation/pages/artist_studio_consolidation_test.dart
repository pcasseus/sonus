import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/library/presentation/controllers/artist_profile_controller.dart';

import 'artist_studio_page_test.dart' as studio;

// App Update 1.5 Expression, B6: Artist Studio is the one place where an
// artist is edited. Every action the Artist Profile's menu offered is here,
// with the same enabled rules.
void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  Future<ArtistProfileController> pumpStudio(
    WidgetTester tester, {
    bool editing = true,
    String? headerArtworkPath,
  }) async {
    final repository = studio.FakeLibraryQueryRepository(
      artist: studio.createArtist(),
      albums: [studio.createAlbum()],
    );
    final controller = ArtistProfileController(
      repository: repository,
      artistId: 'artist-1',
      artistProfileEditingService: editing
          ? studio.FakeArtistProfileEditingService()
          : null,
    );
    addTearDown(controller.dispose);
    await controller.load();
    await tester.pumpWidget(
      studio.buildSubject(controller: controller, repository: repository),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  Future<Finder> show(WidgetTester tester, String value) async {
    await tester.scrollUntilVisible(
      key(value),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    return key(value);
  }

  testWidgets('holds every artist edit, in order: identity, artwork, '
      'metadata, manage', (tester) async {
    await pumpStudio(tester);

    final order = <String>[
      'artist-studio-edit-name',
      'artist-studio-merge-artist',
      'artist-studio-library-placement',
      'artist-studio-change-header',
      'artist-studio-change-top-artists',
      'artist-studio-search-musicbrainz',
      'artist-studio-remove-artist',
      'artist-studio-delete-permanently',
    ];
    final tops = <double>[];
    for (final name in order) {
      final finder = await show(tester, name);
      expect(finder, findsOneWidget, reason: name);
      // Measured in list coordinates: on screen plus the scroll offset.
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      tops.add(tester.getTopLeft(finder).dy + scroll);
    }
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: order[i]);
    }
  });

  testWidgets('the preview names the artist and explains banner and '
      'portrait', (tester) async {
    await pumpStudio(tester);

    expect(key('artist-studio-preview'), findsOneWidget);
    expect(key('artist-studio-heading'), findsOneWidget);
    expect(find.text('Test Artist'), findsOneWidget);
    expect(find.text('No banner photo'), findsOneWidget);

    await show(tester, 'artist-studio-slot-portrait');
    expect(find.text('Banner photo'), findsOneWidget);
    expect(find.text('Portrait'), findsOneWidget);
    expect(
      find.textContaining('The round picture in Top Artists'),
      findsOneWidget,
    );
  });

  testWidgets('with nothing set, artwork offers Add only, and only where '
      'artwork can be edited', (tester) async {
    await pumpStudio(tester);

    await show(tester, 'artist-studio-change-header');
    final add = tester.widget<TextButton>(key('artist-studio-change-header'));
    expect(find.text('Add'), findsNWidgets(2));
    // No artwork service here: present but disabled.
    expect(add.onPressed, isNull);
    // Nothing to clear or reposition.
    expect(key('artist-studio-clear-header'), findsNothing);
    expect(key('artist-studio-reposition-header'), findsNothing);
    expect(key('artist-studio-clear-top-artists'), findsNothing);
  });

  testWidgets('placement waits for the organisation service; removal and '
      'renaming for the editing service', (tester) async {
    await pumpStudio(tester, editing: false);

    ListTile tile(String name) => tester.widget<ListTile>(key(name));

    await show(tester, 'artist-studio-library-placement');
    expect(tile('artist-studio-library-placement').onTap, isNull);
    expect(tile('artist-studio-edit-name').onTap, isNull);
    await show(tester, 'artist-studio-remove-artist');
    expect(tile('artist-studio-remove-artist').onTap, isNull);
    // Permanent deletion keeps its own flow and confirmation.
    expect(tile('artist-studio-delete-permanently').onTap, isNotNull);
  });

  testWidgets('removal keeps its confirmation; cancelling changes nothing', (
    tester,
  ) async {
    final controller = await pumpStudio(tester);

    await show(tester, 'artist-studio-remove-artist');
    await tester.tap(key('artist-studio-remove-artist'));
    await tester.pumpAndSettle();

    expect(key('artist-remove-confirmation-dialog'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(key('artist-studio-page'), findsOneWidget);
    expect(controller.artist, isNotNull);
  });

  testWidgets('a blank name is explained, not silently ignored', (
    tester,
  ) async {
    await pumpStudio(tester);

    await tester.tap(key('artist-studio-edit-name'));
    await tester.pumpAndSettle();
    await tester.enterText(key('artist-studio-name-field'), '  ');
    await tester.tap(key('artist-studio-name-save'));
    await tester.pumpAndSettle();

    expect(find.text('Artist name cannot be blank.'), findsOneWidget);
    expect(key('artist-studio-name-dialog'), findsOneWidget);
  });
}

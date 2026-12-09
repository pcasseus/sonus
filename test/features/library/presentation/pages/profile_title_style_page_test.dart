// Profile Title Typography: the Title style editor, its Studio entry
// points, and the live redraw of the three heroes within a session.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_font_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/library/presentation/controllers/album_profile_controller.dart';
import 'package:sonus_next/features/library/presentation/pages/profile_title_style_page.dart';
import 'package:sonus_next/features/library/presentation/pages/release_studio_page.dart';
import 'package:sonus_next/features/library/presentation/pages/track_studio_page.dart';

import 'album_profile_page_test.dart' as album_base;
import 'artist_profile_page_test.dart' as artist_base;

Finder _key(String value) => find.byKey(ValueKey<String>(value));

ProfileTitleStyle _face(String family) =>
    ProfileTitleStyle(source: ProfileTitleSource.bundledFamily, family: family);

Widget _provide(ProfileTitleStyleRepository repository, Widget child) =>
    ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
      value: repository,
      child: child,
    );

Widget _app(Widget home, {bool highContrast = false}) => MaterialApp(
  theme: SonusThemeFactory.build(
    SonusAppearanceSpec(highContrast: highContrast),
  ),
  home: home,
);

Text _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(_key(key).first);

Future<void> _scrollTo(WidgetTester tester, Finder target, Finder list) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first,
  );
  await tester.pumpAndSettle();
}

/// Scrolls the gallery card for [family] into view.
Future<void> _revealFace(WidgetTester tester, String family) async {
  final card = _key('title-style-face-$family');
  final group = family == 'Sonus default'
      ? 'Sonus'
      : SonusFontCatalog.of(family)!.readability.label;
  final row = _key('title-style-faces-$group');
  await _scrollTo(tester, row, _key('title-style-list'));
  await tester.dragUntilVisible(card, row, const Offset(-150, 0));
  await tester.pumpAndSettle();
}

/// Taps the gallery card for [family], scrolling its row into view.
Future<void> _chooseFace(WidgetTester tester, String family) async {
  await _revealFace(tester, family);
  await tester.tap(_key('title-style-face-$family'));
  await tester.pumpAndSettle();
}

ReleaseTitleSubject _locketDeluxe() => const ReleaseTitleSubject(
  albumId: 'album-1',
  editionId: 'edition-deluxe',
  title: 'locket (deluxe)',
  artistName: 'Madison Beer',
);

Future<InMemoryProfileTitleStyleRepository> _pumpEditor(
  WidgetTester tester,
  ProfileTitleSubject subject, {
  InMemoryProfileTitleStyleRepository? repository,
  Size size = const Size(411, 1400),
  bool highContrast = false,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final styles = repository ?? InMemoryProfileTitleStyleRepository();
  await tester.pumpWidget(
    _provide(
      styles,
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => openProfileTitleStyleEditor(
                  context,
                  repository: styles,
                  subject: subject,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
        highContrast: highContrast,
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return styles;
}

void main() {
  group('Title style editor', () {
    testWidgets('every card draws the real name; saving stores the style', (
      tester,
    ) async {
      final styles = await _pumpEditor(
        tester,
        const SongTitleSubject(
          songId: 'song-1',
          title: 'Healthy Habit',
          creditLine: 'Tate McRae',
        ),
      );

      expect(find.text('Title style'), findsOneWidget);
      // The default card first, then the catalog's faces, each with the
      // song's own title.
      expect(_key('title-style-face-Sonus default'), findsOneWidget);
      expect(find.text('Healthy Habit'), findsWidgets);
      final save = tester.widget<FilledButton>(_key('title-style-save'));
      expect(save.onPressed, isNull);

      await _chooseFace(tester, 'Cinzel');
      expect(
        tester.getSemantics(_key('title-style-face-Cinzel')),
        isSemantics(isSelected: true),
      );

      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      expect(_key('title-style-page'), findsNothing);
      expect(
        styles.stored(const ProfileTitleStyleKey.song('song-1')),
        _face('Cinzel'),
      );
    });

    testWidgets('adjustments apply to the live preview before saving', (
      tester,
    ) async {
      final styles = await _pumpEditor(
        tester,
        const SongTitleSubject(
          songId: 'song-1',
          title: 'Healthy Habit',
          creditLine: 'Tate McRae',
        ),
      );
      await _chooseFace(tester, 'Playfair Display');
      final list = _key('title-style-list');
      for (final chip in [
        'title-style-weight-700',
        'title-style-align-center',
        'title-style-case-upper',
      ]) {
        await _scrollTo(tester, _key(chip), list);
        await tester.tap(_key(chip));
        await tester.pumpAndSettle();
      }
      final preview = find.descendant(
        of: _key('title-style-preview'),
        matching: find.text('HEALTHY HABIT'),
      );
      expect(preview, findsOneWidget);
      final text = tester.widget<Text>(preview);
      expect(text.style?.fontFamily, 'Playfair Display');
      expect(text.style?.fontWeight, FontWeight.w700);
      expect(text.textAlign, TextAlign.center);
      // Nothing is stored until Save.
      expect(styles.styles, isEmpty);
    });

    testWidgets('only real weights are offered', (tester) async {
      await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
      );
      await _chooseFace(tester, 'Anton');
      await _scrollTo(
        tester,
        _key('title-style-weight-default'),
        _key('title-style-list'),
      );
      expect(_key('title-style-weight-400'), findsOneWidget);
      expect(_key('title-style-weight-700'), findsNothing);
    });

    testWidgets('preview modes show the fallbacks those users get', (
      tester,
    ) async {
      await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
      );
      await _chooseFace(tester, 'Shrikhand');
      expect(_key('title-style-note'), findsNothing);

      await tester.tap(_key('title-style-preview-largest'));
      await tester.pumpAndSettle();
      expect(find.textContaining('showpiece faces give way'), findsOneWidget);

      await tester.tap(_key('title-style-preview-highContrast'));
      await tester.pumpAndSettle();
      expect(find.text(profileTitleHighContrastNotice), findsOneWidget);
      final preview = tester.widget<Text>(
        find.descendant(
          of: _key('title-style-preview'),
          matching: find.text('Gloss'),
        ),
      );
      expect(preview.style?.fontFamily, isNot('Shrikhand'));

      await tester.tap(_key('title-style-preview-normal'));
      await tester.pumpAndSettle();
      expect(_key('title-style-note'), findsNothing);
    });

    group('High contrast notice', () {
      const subject = SongTitleSubject(
        songId: 's',
        title: 'Gloss',
        creditLine: '',
      );
      InMemoryProfileTitleStyleRepository styled() =>
          InMemoryProfileTitleStyleRepository({
            const ProfileTitleStyleKey.song('s'): _face('Playfair Display'),
          });
      Text previewTitle(WidgetTester tester) => tester.widget<Text>(
        find.descendant(
          of: _key('title-style-preview'),
          matching: find.text('Gloss'),
        ),
      );
      Future<void> preview(WidgetTester tester, String mode) async {
        await tester.tap(_key('title-style-preview-$mode'));
        await tester.pumpAndSettle();
      }

      testWidgets('shows in the High contrast preview mode only', (
        tester,
      ) async {
        await _pumpEditor(tester, subject, repository: styled());
        for (final mode in ['normal', 'larger', 'largest']) {
          await preview(tester, mode);
          expect(
            find.text(profileTitleHighContrastNotice),
            findsNothing,
            reason: mode,
          );
          expect(previewTitle(tester).style?.fontFamily, 'Playfair Display');
        }
        await preview(tester, 'highContrast');
        expect(find.text(profileTitleHighContrastNotice), findsOneWidget);
        expect(
          previewTitle(tester).style?.fontFamily,
          isNot('Playfair Display'),
        );
      });

      testWidgets('shows in every mode while the device setting is on; the '
          'other modes still preview the style', (tester) async {
        await _pumpEditor(
          tester,
          subject,
          repository: styled(),
          highContrast: true,
        );
        for (final mode in ['normal', 'larger', 'largest']) {
          await preview(tester, mode);
          expect(
            find.text(profileTitleHighContrastNotice),
            findsOneWidget,
            reason: mode,
          );
          expect(previewTitle(tester).style?.fontFamily, 'Playfair Display');
        }
        await preview(tester, 'highContrast');
        expect(find.text(profileTitleHighContrastNotice), findsOneWidget);
        expect(
          previewTitle(tester).style?.fontFamily,
          isNot('Playfair Display'),
        );
      });

      testWidgets('says nothing for the Sonus default title', (tester) async {
        await _pumpEditor(tester, subject, highContrast: true);
        expect(find.text(profileTitleHighContrastNotice), findsNothing);
        await preview(tester, 'highContrast');
        expect(find.text(profileTitleHighContrastNotice), findsNothing);
      });
    });

    testWidgets('a face that cannot draw the name says so and falls back', (
      tester,
    ) async {
      await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Земфира', creditLine: ''),
      );
      await _revealFace(tester, 'Bebas Neue');
      final bebas = tester.getSemantics(_key('title-style-face-Bebas Neue'));
      expect(bebas.label, contains("Can't draw every character"));
      await _chooseFace(tester, 'Bebas Neue');
      expect(find.textContaining("can't draw every character"), findsOneWidget);
    });

    testWidgets('faint colours cannot be chosen', (tester) async {
      final styles = await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
      );
      final list = _key('title-style-list');
      // The default theme's song card is dark: black is far too faint.
      await _scrollTo(tester, _key('title-style-colour-Black'), list);
      expect(
        tester.getSemantics(_key('title-style-colour-Black')).label,
        'Black, too faint here',
      );
      await tester.tap(_key('title-style-colour-Black'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(_key('title-style-save')).onPressed,
        isNull,
      );
      await tester.tap(_key('title-style-colour-White'));
      await tester.pumpAndSettle();
      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      expect(
        styles.stored(const ProfileTitleStyleKey.song('s'))?.colorValue,
        0xFFFFFFFF,
      );
    });

    testWidgets('Reset returns the title to the Sonus default', (tester) async {
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.song('s'): _face('Anton'),
      });
      await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
        repository: styles,
      );
      await _revealFace(tester, 'Anton');
      expect(
        tester.getSemantics(_key('title-style-face-Anton')),
        isSemantics(isSelected: true),
      );
      await tester.tap(_key('title-style-reset'));
      await tester.pumpAndSettle();
      expect(styles.styles, isEmpty);
      await _revealFace(tester, 'Sonus default');
      expect(
        tester.getSemantics(_key('title-style-face-Sonus default')),
        isSemantics(isSelected: true),
      );
    });

    testWidgets('leaving with changes asks first', (tester) async {
      final styles = await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
      );
      await _chooseFace(tester, 'Cinzel');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard title style changes?'), findsOneWidget);
      await tester.tap(_key('title-style-keep-editing'));
      await tester.pumpAndSettle();
      expect(_key('title-style-page'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(_key('title-style-discard'));
      await tester.pumpAndSettle();
      expect(_key('title-style-page'), findsNothing);
      expect(styles.styles, isEmpty);
    });

    testWidgets('an edition follows its release until it has its own', (
      tester,
    ) async {
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.album('album-1'): _face('Anton'),
      });
      await _pumpEditor(tester, _locketDeluxe(), repository: styles);
      expect(find.text('Title style for this edition'), findsOneWidget);
      expect(
        find.textContaining("follows the release's title"),
        findsOneWidget,
      );
      await _revealFace(tester, 'Anton');
      expect(
        tester.getSemantics(_key('title-style-face-Anton')),
        isSemantics(isSelected: true),
      );

      // The edition may even keep the default while the release is styled.
      await _chooseFace(tester, 'Sonus default');
      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      expect(
        styles.stored(
          const ProfileTitleStyleKey.albumEdition('edition-deluxe'),
        ),
        ProfileTitleStyle.sonusDefault,
      );
      expect(
        styles
            .resolve(
              const ProfileTitleTarget.release(
                'album-1',
                editionId: 'edition-deluxe',
              ),
            )
            .style
            .isDefault,
        isTrue,
      );

      // "Use the release's style" removes only the edition's own.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(_key('title-style-reset'));
      await tester.pumpAndSettle();
      expect(
        styles.stored(
          const ProfileTitleStyleKey.albumEdition('edition-deluxe'),
        ),
        isNull,
      );
      expect(
        styles.stored(const ProfileTitleStyleKey.album('album-1')),
        _face('Anton'),
      );
    });

    testWidgets('gallery cards and preview modes are keyboard reachable', (
      tester,
    ) async {
      await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
      );
      var reachedCard = false;
      var reachedMode = false;
      for (var i = 0; i < 30 && !(reachedCard && reachedMode); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused == null) continue;
        bool within(String prefix) {
          var found = false;
          focused.visitAncestorElements((element) {
            final key = element.widget.key;
            if (key is ValueKey<String> && key.value.startsWith(prefix)) {
              found = true;
              return false;
            }
            return true;
          });
          return found;
        }

        reachedCard |= within('title-style-face-');
        reachedMode |= within('title-style-preview-');
      }
      expect(reachedMode, isTrue);
      expect(reachedCard, isTrue);
    });
  });

  group('Studios', () {
    testWidgets(
      'Artist Studio: Title style after Edit artist name; the profile redraws',
      (tester) async {
        final styles = InMemoryProfileTitleStyleRepository();
        final repository = artist_base.FakeLibraryQueryRepository(
          artist: artist_base.createArtist(name: 'Madison Beer'),
        );
        await tester.binding.setSurfaceSize(const Size(411, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          _provide(styles, artist_base.buildSubject(repository: repository)),
        );
        await tester.pumpAndSettle();
        const name = 'artist-profile-name-artist-1';
        expect(_textOf(tester, name).style?.fontFamily, isNot('Cinzel'));

        await artist_base.openStudio(tester);
        final row = await artist_base.showStudioAction(tester, 'Title style');
        // Right after "Edit artist name" in Identity.
        expect(
          tester.getTopLeft(row).dy,
          greaterThan(tester.getTopLeft(find.text('Edit artist name')).dy),
        );
        expect(
          tester.getTopLeft(row).dy,
          lessThan(tester.getTopLeft(find.text('Merge artist')).dy),
        );
        expect(find.text('Sonus default'), findsOneWidget);

        await tester.tap(row);
        await tester.pumpAndSettle();
        // The editor's preview is the real Artist Profile header.
        expect(
          find.descendant(
            of: _key('title-style-preview'),
            matching: _key(name),
          ),
          findsOneWidget,
        );
        await _chooseFace(tester, 'Cinzel');
        await tester.tap(_key('title-style-save'));
        await tester.pumpAndSettle();

        expect(find.text('Cinzel'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(_textOf(tester, name).style?.fontFamily, 'Cinzel');
      },
    );

    testWidgets('Track Studio: saves on its own, never dirtying the draft', (
      tester,
    ) async {
      final styles = InMemoryProfileTitleStyleRepository();
      final track = album_base.createTrack(
        songId: 'song-1',
        title: 'Healthy Habit',
      );
      await tester.binding.setSurfaceSize(const Size(411, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _provide(
          styles,
          _app(
            Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TrackStudioPage(track: track),
                    ),
                  ),
                  child: const Text('Open studio'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open studio'));
      await tester.pumpAndSettle();

      await tester.tap(_key('track-studio-title-style'));
      await tester.pumpAndSettle();
      await _chooseFace(tester, 'Anton');
      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      expect(
        styles.stored(const ProfileTitleStyleKey.song('song-1')),
        _face('Anton'),
      );
      expect(
        find.descendant(
          of: _key('track-studio-title-style'),
          matching: find.text('Anton'),
        ),
        findsOneWidget,
      );
      // The Track Studio heading stays plain.
      expect(
        _textOf(tester, 'track-studio-heading').style?.fontFamily,
        isNot('Anton'),
      );

      // No unsaved song edits: back leaves without asking.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_key('track-studio-page'), findsNothing);
    });

    Future<AlbumProfileController> pumpReleaseStudio(
      WidgetTester tester,
      ProfileTitleStyleRepository styles,
    ) async {
      await tester.binding.setSurfaceSize(const Size(411, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = album_base.FakeEditionAwareLibraryQueryRepository(
        album: album_base.createAlbum(
          title: 'locket',
          artistName: 'Madison Beer',
          primaryEditionId: 'edition-standard',
          primaryEditionTitle: 'Standard',
        ),
        editions: [
          album_base.createLibraryEdition(
            editionId: 'edition-standard',
            title: 'Standard',
            type: AlbumEditionType.standard,
            isPrimary: true,
          ),
          album_base.createLibraryEdition(
            editionId: 'edition-deluxe',
            title: 'locket (deluxe)',
            type: AlbumEditionType.deluxe,
          ),
        ],
        editionTracks: {
          'edition-standard': <LibraryTrack>[],
          'edition-deluxe': <LibraryTrack>[],
        },
      );
      final controller = AlbumProfileController(
        repository: repository,
        albumId: 'album-1',
      );
      addTearDown(controller.dispose);
      await controller.load();
      await tester.pumpWidget(
        _provide(
          styles,
          _app(
            ReleaseStudioPage(
              controller: controller,
              userId: 'user-1',
              initialSection: ReleaseStudioSection.editions,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    testWidgets('Release Studio: a release row and a per-edition row', (
      tester,
    ) async {
      final styles = InMemoryProfileTitleStyleRepository();
      final controller = await pumpReleaseStudio(tester, styles);
      if (_key('release-studio-details').evaluate().isEmpty) {
        await tester.tap(_key('release-studio-section-shared'));
        await tester.pumpAndSettle();
      }
      expect(_key('release-studio-title-style'), findsOneWidget);
      expect(_key('release-studio-edition-title-style'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('release-studio-edition-title-style'),
          matching: find.text('Same as release'),
        ),
        findsOneWidget,
      );

      await controller.selectEdition('edition-deluxe');
      await tester.pumpAndSettle();
      await tester.tap(_key('release-studio-edition-title-style'));
      await tester.pumpAndSettle();
      expect(find.text('Title style for this edition'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('title-style-preview'),
          matching: find.text('locket (deluxe)'),
        ),
        findsOneWidget,
      );
      await _chooseFace(tester, 'Cinzel');
      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      expect(
        styles.stored(
          const ProfileTitleStyleKey.albumEdition('edition-deluxe'),
        ),
        _face('Cinzel'),
      );
      expect(
        styles.stored(const ProfileTitleStyleKey.album('album-1')),
        isNull,
      );
    });
  });

  group('Album Profile', () {
    testWidgets('switching edition redraws with that edition\'s style', (
      tester,
    ) async {
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.album('album-1'): _face('Anton'),
        const ProfileTitleStyleKey.albumEdition('edition-deluxe'): _face(
          'Cinzel',
        ),
      });
      final repository = album_base.FakeEditionAwareLibraryQueryRepository(
        album: album_base.createAlbum(
          title: 'locket',
          primaryEditionId: 'edition-standard',
          primaryEditionTitle: 'Standard',
        ),
        editions: [
          album_base.createLibraryEdition(
            editionId: 'edition-standard',
            title: 'Standard',
            type: AlbumEditionType.standard,
            isPrimary: true,
          ),
          album_base.createLibraryEdition(
            editionId: 'edition-deluxe',
            title: 'Deluxe',
            type: AlbumEditionType.deluxe,
          ),
        ],
        editionTracks: {
          'edition-standard': [
            album_base.createTrack(
              songId: 's1',
              title: 'Standard Song',
              albumEditionId: 'edition-standard',
            ),
          ],
          'edition-deluxe': [
            album_base.createTrack(
              songId: 's2',
              title: 'Deluxe Song',
              albumEditionId: 'edition-deluxe',
            ),
          ],
        },
      );
      await tester.pumpWidget(
        _provide(styles, album_base.buildSubject(repository: repository)),
      );
      await tester.pumpAndSettle();
      const title = 'album-profile-title-album-1';
      expect(_textOf(tester, title).style?.fontFamily, 'Anton');

      final selector = _key('album-profile-edition-segmented-button');
      await tester.tap(
        find.descendant(of: selector, matching: find.text('Deluxe')),
      );
      await tester.pumpAndSettle();
      expect(_textOf(tester, title).style?.fontFamily, 'Cinzel');

      // The collapsed toolbar title stays plain.
      final toolbar = find.descendant(
        of: _key('album-profile-toolbar-title'),
        matching: find.byType(Text),
      );
      for (final element in toolbar.evaluate()) {
        final text = element.widget as Text;
        expect(text.style?.fontFamily, isNot(anyOf('Anton', 'Cinzel')));
      }
    });
  });
}

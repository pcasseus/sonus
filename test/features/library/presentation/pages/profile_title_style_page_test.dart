// Profile Title Typography: the Title style editor, its Studio entry
// points, and the live redraw of the three heroes within a session.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_font_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_type_roles.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/library/presentation/controllers/album_profile_controller.dart';
import 'package:sonus_next/features/library/presentation/pages/profile_title_style_page.dart';
import 'package:sonus_next/features/library/presentation/pages/release_studio_page.dart';
import 'package:sonus_next/features/library/presentation/pages/track_studio_page.dart';

import '../../../../support/bundled_fonts.dart';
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

/// Scrolls "Your style" (the current style, and Reset) at the end of the
/// editor's list into view.
Future<void> _toYourStyle(WidgetTester tester) async {
  await _scrollTo(tester, _key('title-style-reset'), _key('title-style-list'));
  await tester.ensureVisible(_key('title-style-reset'));
  await tester.pumpAndSettle();
}

/// Scrolls the editor's list back to its start (the notes, then the
/// Typeface heading and the Sonus default row).
Future<void> _toTop(WidgetTester tester) async {
  final list = find
      .descendant(
        of: _key('title-style-list'),
        matching: find.byType(Scrollable),
      )
      .first;
  final position = tester.state<ScrollableState>(list).position;
  // A long jump lands on estimated row heights; the list corrects its
  // offset once the real rows are laid out, so jump until it is at 0.
  for (var i = 0; i < 5 && position.pixels > 0; i++) {
    position.jumpTo(0);
    await tester.pumpAndSettle();
  }
}

/// Scrolls the face row for [family] into view (the Fonts list, or the
/// Sonus default row above it).
Future<void> _revealFace(WidgetTester tester, String family) async {
  await _toTop(tester);
  await _scrollTo(
    tester,
    _key('title-style-face-$family'),
    _key('title-style-list'),
  );
}

/// Draws the preview in [mode] (from the menu on the preview).
Future<void> _previewMode(WidgetTester tester, String mode) async {
  await tester.tap(_key('title-style-preview-mode'));
  await tester.pumpAndSettle();
  await tester.tap(_key('title-style-preview-$mode'));
  await tester.pumpAndSettle();
}

/// Opens Adjust (closed at first), scrolling to it.
Future<void> _openAdjust(WidgetTester tester) async {
  await _scrollTo(tester, _key('title-style-adjust'), _key('title-style-list'));
  await tester.tap(_key('title-style-adjust'));
  await tester.pumpAndSettle();
}

/// Taps the face row for [family], scrolling it into view.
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
      await _openAdjust(tester);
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
      await _openAdjust(tester);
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

      await _previewMode(tester, 'largest');
      expect(find.textContaining('showpiece faces give way'), findsOneWidget);
      expect(find.text('Preview: 2×'), findsOneWidget);

      await _previewMode(tester, 'highContrast');
      expect(find.text(profileTitleHighContrastNotice), findsOneWidget);
      final preview = tester.widget<Text>(
        find.descendant(
          of: _key('title-style-preview'),
          matching: find.text('Gloss'),
        ),
      );
      expect(preview.style?.fontFamily, isNot('Shrikhand'));

      await _previewMode(tester, 'normal');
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
      Future<void> preview(WidgetTester tester, String mode) =>
          _previewMode(tester, mode);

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
      // The note leads the list, under the preview.
      await _toTop(tester);
      expect(find.textContaining("can't draw every character"), findsOneWidget);
    });

    testWidgets('faint colours cannot be chosen', (tester) async {
      final styles = await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
      );
      final list = _key('title-style-list');
      await _openAdjust(tester);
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
      // Reset ends the list, under "Your style".
      await _toYourStyle(tester);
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
      expect(find.text('Title style'), findsOneWidget);
      expect(
        find.text('For this edition · follows the release'),
        findsOneWidget,
      );
      // "Your style" says so too.
      await _toYourStyle(tester);
      expect(
        find.descendant(
          of: _key('title-style-current'),
          matching: find.text('Same as release'),
        ),
        findsOneWidget,
      );
      expect(
        find.text('Saving gives this edition its own style.'),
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
      // Saved, the edition has its own style.
      expect(find.text('For this edition'), findsOneWidget);
      await _toYourStyle(tester);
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

    testWidgets('keyboard traversal reaches Save, the preview modes, the '
        'search, the filters, the face rows and Adjust', (tester) async {
      await _pumpEditor(
        tester,
        const SongTitleSubject(songId: 's', title: 'Gloss', creditLine: ''),
      );
      // A change, so Save is enabled (a disabled button takes no focus).
      await _chooseFace(tester, 'Cinzel');
      await _toTop(tester);
      final reached = <String>{};
      const targets = [
        'title-style-save',
        'title-style-preview-mode',
        'title-style-search',
        'title-style-category-',
        'title-style-face-',
        'title-style-adjust',
      ];
      for (var i = 0; i < 90 && reached.length < targets.length; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused == null) continue;
        focused.visitAncestorElements((element) {
          final key = element.widget.key;
          if (key is! ValueKey<String>) return true;
          for (final target in targets) {
            if (key.value.startsWith(target)) reached.add(target);
          }
          return true;
        });
      }
      expect(reached, containsAll(targets));
    });
  });

  group('Finding a face', () {
    const subject = SongTitleSubject(
      songId: 's',
      title: 'Gloss',
      creditLine: '',
    );
    final titleFaces = SonusFontCatalog.choicesFor(SonusTypeRole.display);

    /// Every face row the list holds now (the surface is tall enough for
    /// the whole list to be built).
    Set<String> shownFaces() => {
      for (final family in titleFaces)
        if (_key('title-style-face-${family.family}').evaluate().isNotEmpty)
          family.family,
    };

    testWidgets('search narrows the list by name and by mood, says when '
        'nothing matches, and clears', (tester) async {
      await _pumpEditor(tester, subject, size: const Size(411, 5200));
      expect(shownFaces(), hasLength(titleFaces.length));

      await tester.enterText(_key('title-style-search'), 'bebas');
      await tester.pumpAndSettle();
      expect(shownFaces(), {'Bebas Neue'});
      // The Sonus default stays one tap away whatever the search.
      expect(_key('title-style-face-Sonus default'), findsOneWidget);

      await tester.enterText(_key('title-style-search'), 'Retro');
      await tester.pumpAndSettle();
      expect(shownFaces(), {
        for (final family in titleFaces)
          if (family.aesthetics.contains(SonusFontAesthetic.retro))
            family.family,
      });
      expect(shownFaces(), isNot(contains('Inter')));

      await tester.enterText(_key('title-style-search'), 'zzz');
      await tester.pumpAndSettle();
      expect(shownFaces(), isEmpty);
      expect(find.text('No font matches "zzz".'), findsOneWidget);

      await tester.tap(_key('title-style-search-clear'));
      await tester.pumpAndSettle();
      expect(shownFaces(), hasLength(titleFaces.length));
      expect(_key('title-style-no-match'), findsNothing);
    });

    testWidgets('each category filter shows exactly its faces; All shows '
        'every face; search and filter combine', (tester) async {
      await _pumpEditor(tester, subject, size: const Size(411, 5200));
      final categories = {for (final family in titleFaces) family.category};
      expect(categories, {
        SonusFontCategory.serif,
        SonusFontCategory.sans,
        SonusFontCategory.display,
        SonusFontCategory.handwritten,
      });
      for (final category in categories) {
        await tester.tap(_key('title-style-category-${category.name}'));
        await tester.pumpAndSettle();
        expect(shownFaces(), {
          for (final family in titleFaces)
            if (family.category == category) family.family,
        }, reason: category.label);
        expect(
          tester
              .widget<ChoiceChip>(_key('title-style-category-${category.name}'))
              .selected,
          isTrue,
          reason: category.label,
        );
      }
      await tester.enterText(_key('title-style-search'), 'display');
      await tester.tap(_key('title-style-category-serif'));
      await tester.pumpAndSettle();
      expect(shownFaces(), {
        for (final family in titleFaces)
          if (family.category == SonusFontCategory.serif &&
              (family.family.toLowerCase().contains('display') ||
                  family.readability == SonusFontReadability.display))
            family.family,
      });
      await tester.enterText(_key('title-style-search'), '');
      await tester.tap(_key('title-style-category-all'));
      await tester.pumpAndSettle();
      expect(shownFaces(), hasLength(titleFaces.length));
    });

    testWidgets('the chosen face is marked (check, and selected to screen '
        'readers) and named by the current style; no other face is', (
      tester,
    ) async {
      await _pumpEditor(tester, subject);
      await _chooseFace(tester, 'Cinzel');
      final row = _key('title-style-face-Cinzel');
      expect(tester.getSemantics(row), isSemantics(isSelected: true));
      expect(
        find.descendant(
          of: row,
          matching: find.byIcon(Icons.check_circle_rounded),
        ),
        findsOneWidget,
      );
      // Exactly one face carries the check.
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      await _revealFace(tester, 'Sonus default');
      expect(
        tester.getSemantics(_key('title-style-face-Sonus default')),
        isNot(isSemantics(isSelected: true)),
      );
      // "Your style", at the end of the list, names it.
      await _toYourStyle(tester);
      expect(
        find.descendant(
          of: _key('title-style-current'),
          matching: find.text('Cinzel'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Save is disabled until there is a change, says the change '
        'is not saved yet, and is disabled again when the change is undone', (
      tester,
    ) async {
      final styles = await _pumpEditor(tester, subject);
      FilledButton save() =>
          tester.widget<FilledButton>(_key('title-style-save'));
      expect(save().onPressed, isNull);
      expect(_key('title-style-unsaved'), findsNothing);

      await _chooseFace(tester, 'Anton');
      expect(save().onPressed, isNotNull);
      await _toYourStyle(tester);
      expect(_key('title-style-unsaved'), findsOneWidget);
      expect(
        find.text('Not saved yet. Save to use it on the profile.'),
        findsOneWidget,
      );

      await _chooseFace(tester, 'Sonus default');
      expect(save().onPressed, isNull);
      await _toYourStyle(tester);
      expect(_key('title-style-unsaved'), findsNothing);

      // Adjust changes count too.
      await _openAdjust(tester);
      await _scrollTo(
        tester,
        _key('title-style-case-upper'),
        _key('title-style-list'),
      );
      await tester.tap(_key('title-style-case-upper'));
      await tester.pumpAndSettle();
      expect(save().onPressed, isNotNull);
      await _scrollTo(
        tester,
        _key('title-style-adjust'),
        _key('title-style-list'),
      );
      expect(
        find.descendant(
          of: _key('title-style-adjust'),
          matching: find.text('UPPER'),
        ),
        findsOneWidget,
      );
      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      expect(
        styles.stored(const ProfileTitleStyleKey.song('s'))?.letterCase,
        ProfileTitleCase.upper,
      );
    });

    testWidgets('Adjust is one section, closed at first, its header naming '
        'what is changed', (tester) async {
      await _pumpEditor(
        tester,
        subject,
        repository: InMemoryProfileTitleStyleRepository({
          const ProfileTitleStyleKey.song('s'): _face('Anton').copyWith(
            sizeScale: 1.1,
            alignment: () => ProfileTitleAlignment.center,
          ),
        }),
      );
      expect(_key('title-style-size'), findsNothing);
      await _scrollTo(
        tester,
        _key('title-style-adjust'),
        _key('title-style-list'),
      );
      expect(find.text('Size 110% · Centre'), findsOneWidget);
      expect(
        tester.getSemantics(_key('title-style-adjust')),
        isSemantics(isExpanded: false, isButton: true),
      );
      await tester.tap(_key('title-style-adjust'));
      await tester.pumpAndSettle();
      expect(_key('title-style-size'), findsOneWidget);
      for (final control in [
        'title-style-weight-default',
        'title-style-align-center',
        'title-style-spacing',
        'title-style-case-upper',
        'title-style-colour-White',
      ]) {
        expect(_key(control), findsOneWidget, reason: control);
      }
      // "Default" spacing is said once (the value), with no second button
      // until the spacing is changed.
      expect(_key('title-style-spacing-default'), findsNothing);
      await tester.tap(_key('title-style-adjust'));
      await tester.pumpAndSettle();
      expect(_key('title-style-size'), findsNothing);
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
      expect(
        find.text('For this edition · follows the release'),
        findsOneWidget,
      );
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
  // Last in the file: the real bundled faces stay loaded once they are,
  // and the tests above lay out with Flutter's square test glyphs.
  group('On the phone (device QA, DEFECT-2)', () {
    setUpAll(loadBundledSonusFonts);

    // Device QA (2026-12-09, DEFECT-2): with the mini-player showing, the
    // controls under the pinned preview were too short to show one face.
    for (final (label, size, scale) in [
      ('S26 at text 1.0', const Size(384, 832), 1.0),
      ('S26 at text 1.3', const Size(384, 832), 1.3),
      ('S26 at text 2.0', const Size(384, 832), 2.0),
      ('320 dp at text 1.3', const Size(320, 720), 1.3),
    ]) {
      for (final (kind, build, stored)
          in <
            (
              String,
              ProfileTitleSubject Function(),
              Map<ProfileTitleStyleKey, ProfileTitleStyle>,
            )
          >[
            (
              'artist',
              () => ArtistTitleSubject(
                artist: artist_base.createArtist(name: 'Madison Beer'),
              ),
              const {},
            ),
            (
              'release',
              () => const ReleaseTitleSubject(
                albumId: 'album-1',
                title: 'locket',
                artistName: 'Madison Beer',
              ),
              const {},
            ),
            (
              'edition following its release',
              _locketDeluxe,
              {const ProfileTitleStyleKey.album('album-1'): _face('Anton')},
            ),
          ]) {
        testWidgets('$label, $kind, with the mini-player: the preview, a '
            'whole face row and Save on the first screen; the rest in one '
            'vertical scroll; the title never cut', (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          // As measured in the shell: taller with large text.
          final miniPlayer = scale >= 2 ? 92.0 : 64.0;
          const navigationBar = 48.0;
          final styles = InMemoryProfileTitleStyleRepository(stored);
          final subject = build();
          await tester.pumpWidget(
            _provide(
              styles,
              MaterialApp(
                theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
                // As PlaybackHost does: the mini-player over the bottom of
                // every page, which is told to keep clear of it.
                builder: (context, child) {
                  final media = MediaQuery.of(context);
                  return Stack(
                    children: [
                      MediaQuery(
                        data: media.copyWith(
                          size: size,
                          textScaler: TextScaler.linear(scale),
                          padding: EdgeInsets.only(
                            top: 40,
                            bottom: navigationBar + miniPlayer,
                          ),
                        ),
                        child: child!,
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: navigationBar,
                        height: miniPlayer,
                        child: const ColoredBox(
                          key: ValueKey<String>('mini-player'),
                          color: Color(0xFF333344),
                        ),
                      ),
                    ],
                  );
                },
                home: ProfileTitleStylePage(
                  repository: styles,
                  subject: subject,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final miniTop = tester.getTopLeft(_key('mini-player')).dy;
          Rect rectOf(String key) => tester.getRect(_key(key));

          // The title: whole (never cut short), inside the header, and
          // clear of Save.
          final appBar = rectOf('title-style-header');
          for (final text in [
            'Title style',
            if (kind.startsWith('edition'))
              'For this edition · follows the release',
          ]) {
            final paragraph = tester.renderObject<RenderParagraph>(
              find.text(text),
            );
            expect(paragraph.didExceedMaxLines, isFalse, reason: text);
            final rect = tester.getRect(find.text(text));
            expect(
              appBar.inflate(0.5).contains(rect.topLeft) &&
                  appBar.inflate(0.5).contains(rect.bottomRight),
              isTrue,
              reason: '$text $rect in the header $appBar',
            );
            expect(
              rect.right,
              lessThanOrEqualTo(rectOf('title-style-save').left),
              reason: text,
            );
          }

          // Save: in the header, on screen, clear of the mini-player.
          final save = rectOf('title-style-save');
          expect(save.top, greaterThanOrEqualTo(0));
          expect(save.bottom, lessThanOrEqualTo(miniTop));
          expect(save.height, greaterThanOrEqualTo(40));

          // The preview: pinned under the header, whole, above the
          // mini-player.
          final preview = rectOf('title-style-preview');
          expect(preview.top, greaterThanOrEqualTo(appBar.bottom));
          expect(preview.bottom, lessThanOrEqualTo(miniTop));
          expect(preview.height, greaterThan(60));

          // The first screen, unscrolled: a whole face row (the Sonus
          // default face) between the preview and the mini-player.
          final listTop = tester.getTopLeft(_key('title-style-list')).dy;
          final first = rectOf('title-style-face-Sonus default');
          expect(first.top, greaterThanOrEqualTo(listTop));
          expect(first.bottom, lessThanOrEqualTo(miniTop));

          // One vertical scroll only: no nested scrolling traps.
          final vertical = [
            for (final element
                in find
                    .descendant(
                      of: _key('title-style-page'),
                      matching: find.byType(Scrollable),
                    )
                    .evaluate())
              if (axisDirectionToAxis(
                    (element.widget as Scrollable).axisDirection,
                  ) ==
                  Axis.vertical)
                element,
          ];
          expect(vertical, hasLength(1));

          // A bundled face, whole between the preview and the mini-player.
          await _scrollTo(
            tester,
            _key('title-style-face-Fraunces'),
            _key('title-style-list'),
          );
          await tester.ensureVisible(_key('title-style-face-Fraunces'));
          await tester.pumpAndSettle();
          final row = rectOf('title-style-face-Fraunces');
          expect(row.top, greaterThanOrEqualTo(listTop - 0.5));
          expect(row.bottom, lessThanOrEqualTo(miniTop));

          // Choosing it: Save is enabled where it was, the preview unmoved.
          await tester.tap(_key('title-style-face-Fraunces'));
          await tester.pumpAndSettle();
          expect(
            tester.widget<FilledButton>(_key('title-style-save')).onPressed,
            isNotNull,
          );
          expect(rectOf('title-style-save'), save);
          expect(rectOf('title-style-preview').top, preview.top);

          // The end of the list ("Your style" and Reset) also clears the
          // mini-player.
          await _toYourStyle(tester);
          expect(
            rectOf('title-style-reset').bottom,
            lessThanOrEqualTo(miniTop),
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}

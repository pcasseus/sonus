// Render evidence for Profile Title Typography (2026-12-09 refinement,
// non-persistent first steps): the Artist Profile, the Album/Release
// Profile (locket Standard and Deluxe with different edition styles,
// Housewife) and Song Stats, each with the default and three bundled
// styles at S26 text 1.0 / 1.3 / 2.0, High contrast and 320 dp; the Title
// style editor's gallery, controls and preview modes; and a name the chosen
// face cannot draw (whole-title fallback).
//
// Writes files only with --dart-define=SONUS_EVIDENCE_OUT=<folder> (plus
// facts.txt: the face each hero title was drawn in); never a golden;
// asserts only that nothing throws or overflows. Real covers only with
// --dart-define=SONUS_EVIDENCE_ART=<folder of named PNGs> (local, never
// committed).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/library/presentation/pages/profile_title_style_page.dart';

import '../features/library/presentation/pages/artist_profile_page_test.dart'
    as artist_base;
import '../support/device_layout.dart';
import '../visual_baselines/support/generated_artwork.dart';
import 'refine_typography_scenes.dart';

ProfileTitleStyle _face(
  String family, {
  int? weight,
  double size = 1,
  double? spacing,
  ProfileTitleCase? letterCase,
  int? colour,
}) => ProfileTitleStyle(
  source: ProfileTitleSource.bundledFamily,
  family: family,
  weight: weight,
  sizeScale: size,
  letterSpacing: spacing,
  letterCase: letterCase,
  colorValue: colour,
);

/// The three bundled styles shown beside the default.
final Map<String, ProfileTitleStyle> _variants = {
  'playfair': _face('Playfair Display', weight: 800, size: 1.05),
  'anton': _face(
    'Anton',
    size: 1.1,
    spacing: 0.04,
    letterCase: ProfileTitleCase.upper,
  ),
  'shrikhand': _face(
    'Shrikhand',
    letterCase: ProfileTitleCase.asTyped,
    colour: 0xFFFFC2E2,
  ),
};

/// locket's Deluxe edition gets its own style in each variant.
final Map<String, ProfileTitleStyle> _deluxeVariants = {
  'playfair': _face('Cinzel', weight: 700),
  'anton': _face('Bebas Neue', size: 1.2, spacing: 0.06),
  'shrikhand': _face('Young Serif'),
};

SceneWrap _with(ProfileTitleStyleRepository repository) =>
    (app) => ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
      value: repository,
      child: app,
    );

final List<String> _facts = [];

void _fact(WidgetTester tester, String name, String key) {
  final finder = find.byKey(ValueKey<String>(key));
  if (finder.evaluate().isEmpty) {
    _facts.add('$name: title not found');
    return;
  }
  final text = tester.widget<Text>(finder.first);
  final style = text.style;
  _facts.add(
    '$name: "${text.data}" in ${style?.fontFamily ?? 'theme default'} '
    '${style?.fontWeight?.value ?? ''} '
    '${style?.fontSize?.toStringAsFixed(1) ?? ''} sp',
  );
}

void main() {
  setUpAll(loadRealRoboto);

  tearDownAll(() {
    if (evidenceOut.isEmpty) return;
    File('$evidenceOut/facts.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('${_facts.join('\n')}\n');
  });

  final variants = ['default', ..._variants.keys];

  for (final condition in sceneConditions) {
    for (final variant in variants) {
      for (final artist in [madisonBeer, tateMcRae]) {
        final name = '${artist.name}__${condition.name}__$variant';
        testWidgets(name, (tester) async {
          final styles = InMemoryProfileTitleStyleRepository({
            const ProfileTitleStyleKey.artist('artist-1'): ?_variants[variant],
          });
          await pumpArtistScene(tester, artist, condition, wrap: _with(styles));
          _fact(tester, name, 'artist-profile-name-artist-1');
          await captureScene(tester, name);
        });
      }
      for (final release in [locketStandard, locketDeluxe, housewife]) {
        final name = '${release.name}__${condition.name}__$variant';
        testWidgets(name, (tester) async {
          final styles = InMemoryProfileTitleStyleRepository({
            const ProfileTitleStyleKey.album('album-1'): ?_variants[variant],
            if (_deluxeVariants[variant] case final style?
                when release.deluxe != null)
              const ProfileTitleStyleKey.albumEdition('edition-deluxe'): style,
          });
          await pumpReleaseScene(
            tester,
            release,
            condition,
            wrap: _with(styles),
          );
          _fact(tester, name, 'album-profile-title-album-1');
          await captureScene(tester, name);
        });
      }
      final name = '${songSceneName}__${condition.name}__$variant';
      testWidgets(name, (tester) async {
        final styles = InMemoryProfileTitleStyleRepository({
          ProfileTitleStyleKey.song(songSceneTrack().songId):
              ?_variants[variant],
        });
        await pumpSongScene(tester, condition, wrap: _with(styles));
        _fact(tester, name, 'song-stats-title');
        await captureScene(tester, name);
      });
    }
  }

  // A name the chosen face cannot draw: Bebas Neue has no Cyrillic, so the
  // whole title falls back; Playfair Display draws it.
  const cyrillic = 'Ночные Огни';
  for (final (variant, family) in [
    ('bebas_neue_falls_back', 'Bebas Neue'),
    ('playfair_draws_it', 'Playfair Display'),
  ]) {
    final name = 'glyph_fallback__s26_text1.0__$variant';
    testWidgets(name, (tester) async {
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): _face(family),
      });
      await pumpArtistScene(
        tester,
        tateMcRae,
        sceneConditions.first,
        wrap: _with(styles),
        artistName: cyrillic,
        systemFallback: true,
      );
      _fact(tester, name, 'artist-profile-name-artist-1');
      await captureScene(tester, name);
    });
  }

  group('Title style editor', () {
    Future<InMemoryProfileTitleStyleRepository> pumpEditor(
      WidgetTester tester,
      ProfileTitleSubject subject, {
      Map<ProfileTitleStyleKey, ProfileTitleStyle> stored = const {},
      Size size = s26UltraSize,
      double textScale = 1,
      bool systemFallback = false,
    }) async {
      setDevice(tester, size: size, ratio: s26UltraRatio);
      await warmPalette(tester, [subject.artworkPath]);
      final styles = InMemoryProfileTitleStyleRepository(stored);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _with(styles)(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            themeAnimationDuration: Duration.zero,
            theme: sceneTheme(
              highContrast: false,
              systemFallback: systemFallback,
            ),
            builder: sceneFrame(textScale),
            home: ProfileTitleStylePage(repository: styles, subject: subject),
          ),
        ),
      );
      await settleScene(tester);
      return styles;
    }

    ArtistTitleSubject madison({String? name}) => ArtistTitleSubject(
      artist: artist_base.createArtist(name: name ?? 'Madison Beer'),
      bannerPath: evidenceArtwork(
        'artist_madison_header',
        BaselineArtwork.warmPortrait,
      ),
      portraitPath: evidenceArtwork(
        'artist_madison_portrait',
        BaselineArtwork.coolPortrait,
      ),
    );

    Future<void> scrollList(WidgetTester tester, Finder target) async {
      await tester.scrollUntilVisible(
        target,
        150,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey<String>('title-style-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('editor preview modes, Madison Beer in Playfair Display', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        madison(),
        stored: {
          const ProfileTitleStyleKey.artist('artist-1'): _variants['playfair']!,
        },
      );
      for (final mode in ProfileTitlePreviewMode.values) {
        await tester.tap(
          find.byKey(const ValueKey<String>('title-style-preview-mode')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(ValueKey<String>('title-style-preview-${mode.name}')),
        );
        await settleScene(tester);
        await captureScene(tester, 'editor_madison__preview_${mode.name}');
      }
    });

    testWidgets('editor gallery and controls', (tester) async {
      await pumpEditor(
        tester,
        madison(),
        stored: {
          const ProfileTitleStyleKey.artist('artist-1'): _variants['playfair']!,
        },
      );
      await captureScene(tester, 'editor_madison__gallery_top');
      await scrollList(
        tester,
        find.byKey(const ValueKey<String>('title-style-face-Playfair Display')),
      );
      await captureScene(tester, 'editor_madison__gallery_display');
      await scrollList(
        tester,
        find.byKey(const ValueKey<String>('title-style-face-Shrikhand')),
      );
      await captureScene(tester, 'editor_madison__gallery_showpiece');
      // Adjust opens on request.
      await scrollList(
        tester,
        find.byKey(const ValueKey<String>('title-style-adjust')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('title-style-adjust')),
      );
      await tester.pumpAndSettle();
      await scrollList(
        tester,
        find.byKey(const ValueKey<String>('title-style-colour-White')),
      );
      await captureScene(tester, 'editor_madison__controls');
    });

    testWidgets('editor overview, tall', (tester) async {
      await pumpEditor(
        tester,
        madison(),
        size: const Size(384, 2600),
        stored: {
          const ProfileTitleStyleKey.artist('artist-1'): _variants['anton']!,
        },
      );
      await captureScene(tester, 'editor_madison__overview_tall');
    });

    testWidgets('editor at text 2.0, Song Stats subject', (tester) async {
      final track = songSceneTrack();
      await pumpEditor(
        tester,
        SongTitleSubject(
          songId: track.songId,
          title: track.displayTitle,
          creditLine: track.creditLine,
          albumTitle: track.albumDisplayTitle,
          artworkPath: track.artworkPath,
        ),
        textScale: 2,
        stored: {
          ProfileTitleStyleKey.song(track.songId): _variants['shrikhand']!,
        },
      );
      await captureScene(tester, 'editor_song__text2.0');
    });

    testWidgets('editor for one edition: locket (deluxe)', (tester) async {
      await pumpEditor(
        tester,
        ReleaseTitleSubject(
          albumId: 'album-1',
          editionId: 'edition-deluxe',
          title: 'locket (deluxe)',
          artistName: 'Madison Beer',
          artworkPath: evidenceArtwork(
            'album_locket_deluxe',
            BaselineArtwork.coolCover,
          ),
        ),
        stored: {const ProfileTitleStyleKey.album('album-1'): _face('Anton')},
      );
      await captureScene(tester, 'editor_locket_deluxe__follows_release');
    });

    testWidgets('editor with a name a face cannot draw', (tester) async {
      await pumpEditor(
        tester,
        madison(name: cyrillic),
        systemFallback: true,
        stored: {
          const ProfileTitleStyleKey.artist('artist-1'): _face('Bebas Neue'),
        },
      );
      await captureScene(tester, 'editor_glyph_fallback__top');
      await scrollList(
        tester,
        find.byKey(const ValueKey<String>('title-style-face-Bebas Neue')),
      );
      await captureScene(tester, 'editor_glyph_fallback__gallery');
    });
  });
}

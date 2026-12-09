// Profile Title Typography (owner decisions 4 and 5, 2026-12-09): titles
// drawn with an imported font or a PNG wordmark, and every way they fall
// back. Fonts are OFL files from the bundled set; wordmarks are generated
// here (never a real logo).
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/core/design/widgets/profile/sonus_immersive_profile.dart';
import 'package:sonus_next/core/typography/sfnt_font_reader.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_asset_library.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/library/domain/profile_title/typography_asset.dart';
import 'package:sonus_next/features/library/presentation/widgets/profile_title/sonus_styled_profile_title.dart';

import '../../../../../support/bundled_fonts.dart';
import '../../../../../support/typography_fixtures.dart';

const _ground = Color(0xFF14101C);
final _confirmed = DateTime.utc(2026, 12, 9, 12);

class _Fixture {
  _Fixture(this.store, this.assets, this.styles);

  final InMemoryTypographyAssetStore store;
  final TypographyAssetLibrary assets;
  final InMemoryProfileTitleStyleRepository styles;

  late TypographyAsset font;
  late TypographyAsset wordmark;
}

Future<_Fixture> _fixture(
  WidgetTester tester, {
  String wordmarkTitle = 'Madison Beer',
}) async {
  final store = InMemoryTypographyAssetStore();
  final assets = TypographyAssetLibrary.inMemory(store);
  final fixture = _Fixture(
    store,
    assets,
    InMemoryProfileTitleStyleRepository(const {}, assets),
  );
  await tester.runAsync(() async {
    final bytes = await bundledFontBytes(
      'permanentmarker',
      'PermanentMarker-Regular.ttf',
    );
    fixture.font = await assets.addFont(
      bytes: bytes,
      extension: 'ttf',
      info: readSfntFont(bytes),
      confirmedAt: _confirmed,
    );
    fixture.wordmark = await assets.addWordmark(
      bytes: testPng(width: 640, height: 160),
      width: 640,
      height: 160,
      title: wordmarkTitle,
      confirmedAt: _confirmed,
    );
    await assets.prepare(fixture.font.id);
    await assets.prepare(fixture.wordmark.id);
  });
  return fixture;
}

Widget _host(
  ProfileTitleStyleRepository repository, {
  String text = 'Madison Beer',
  ProfileTitleTarget target = const ProfileTitleTarget.artist('artist-1'),
  ProfileTitleSurface surface = ProfileTitleSurface.artistHero,
  bool highContrast = false,
  double textScale = 1,
}) => ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
  value: repository,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    themeAnimationDuration: Duration.zero,
    theme: SonusThemeFactory.build(
      SonusAppearanceSpec(
        themeId: SonusThemeId.y2kReplay,
        typography: SonusTypographyPreset.editorial,
        highContrast: highContrast,
      ),
    ),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(384, 500),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        backgroundColor: _ground,
        body: Center(
          child: SizedBox(
            width: 344,
            child: Builder(
              builder: (context) => SonusStyledProfileTitle(
                text,
                target: target,
                surface: surface,
                textKey: const ValueKey<String>('title-text'),
                style: surface.baseStyle(context),
                grounds: const [_ground],
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

final _wordmarkFinder = find.byKey(
  const ValueKey<String>('profile-title-wordmark'),
);

/// How the artist's title draws as [text], as the widget decides it.
ProfileTitleRendering _rendering(
  ProfileTitleStyleRepository styles,
  String text,
) => ProfileTitleRendering.of(
  styles.resolve(const ProfileTitleTarget.artist('artist-1')).style,
  text: text,
  highContrast: false,
  textScale: 1,
  grounds: const [_ground],
  assets: styles.assets,
);

Text _text(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey<String>('title-text')));

void main() {
  setUpAll(loadBundledSonusFonts);

  group('an imported font', () {
    testWidgets('draws the title in its registered family, with the plain '
        'name for screen readers', (tester) async {
      final semantics = tester.ensureSemantics();
      final f = await _fixture(tester);
      await f.styles.save(
        const ProfileTitleStyleKey.artist('artist-1'),
        ProfileTitleStyle(
          source: ProfileTitleSource.importedFont,
          fontAssetId: f.font.id,
        ),
      );
      await tester.pumpWidget(_host(f.styles));
      expect(
        _text(tester).style?.fontFamily,
        TypographyAssetLibrary.fontFamilyFor(f.font.sha256),
      );
      expect(find.byType(SonusProfileTitle), findsNothing);
      final node = tester.getSemantics(find.byType(SonusStyledProfileTitle));
      expect(node.label, 'Madison Beer');
      expect(node.flagsCollection.isHeader, isTrue);
      semantics.dispose();
    });

    testWidgets('keeps its face at large text (with the size cap), and gives '
        'way under High contrast', (tester) async {
      final f = await _fixture(tester);
      await f.styles.save(
        const ProfileTitleStyleKey.artist('artist-1'),
        ProfileTitleStyle(
          source: ProfileTitleSource.importedFont,
          fontAssetId: f.font.id,
        ),
      );
      await tester.pumpWidget(_host(f.styles, textScale: 2));
      expect(
        _text(tester).style?.fontFamily,
        TypographyAssetLibrary.fontFamilyFor(f.font.sha256),
      );
      await tester.pumpWidget(_host(f.styles, highContrast: true));
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });

    testWidgets('a name it cannot draw falls back to the whole default title', (
      tester,
    ) async {
      final f = await _fixture(tester);
      await f.styles.save(
        const ProfileTitleStyleKey.artist('artist-1'),
        ProfileTitleStyle(
          source: ProfileTitleSource.importedFont,
          fontAssetId: f.font.id,
        ),
      );
      await tester.pumpWidget(_host(f.styles, text: 'Земфира'));
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });

    testWidgets('a missing file falls back to the default title', (
      tester,
    ) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset font;
      await tester.runAsync(() async {
        final seed = TypographyAssetLibrary.inMemory(store);
        final bytes = await bundledFontBytes();
        font = await seed.addFont(
          bytes: bytes,
          extension: 'ttf',
          info: readSfntFont(bytes),
          confirmedAt: _confirmed,
        );
        // The file is gone (a restore without it, or storage cleared).
        store.files.clear();
      });
      final assets = TypographyAssetLibrary.inMemory(store);
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): ProfileTitleStyle(
          source: ProfileTitleSource.importedFont,
          fontAssetId: font.id,
        ),
      }, assets);
      // Read before the first frame, as at app start.
      await tester.runAsync(() => assets.prepare(font.id));
      await tester.pumpWidget(_host(styles));
      expect(assets.status(font.id), TypographyAssetStatus.unavailable);
      expect(find.byType(SonusProfileTitle), findsOneWidget);
      expect(
        _rendering(styles, 'Madison Beer').fallback,
        ProfileTitleFallback.unavailable,
      );
    });
  });

  group('a wordmark', () {
    Future<_Fixture> pumpWordmark(
      WidgetTester tester, {
      String text = 'Madison Beer',
      ProfileTitleStyle? face,
      bool highContrast = false,
      double textScale = 1,
      ProfileTitleSurface surface = ProfileTitleSurface.artistHero,
    }) async {
      final f = await _fixture(tester);
      await f.styles.save(
        const ProfileTitleStyleKey.artist('artist-1'),
        (face ?? ProfileTitleStyle.sonusDefault).copyWith(
          wordmarkAssetId: () => f.wordmark.id,
        ),
      );
      await tester.pumpWidget(
        _host(
          f.styles,
          text: text,
          surface: surface,
          highContrast: highContrast,
          textScale: textScale,
        ),
      );
      return f;
    }

    testWidgets('draws the picture for its exact title, hidden from screen '
        'readers, which hear the plain title once as a heading', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpWordmark(tester);
      expect(_wordmarkFinder, findsOneWidget);
      final image = tester.widget<Image>(_wordmarkFinder);
      expect(image.excludeFromSemantics, isTrue);
      final node = tester.getSemantics(find.byType(SonusStyledProfileTitle));
      expect(node.label, 'Madison Beer');
      expect(node.flagsCollection.isHeader, isTrue);
      expect(find.bySemanticsLabel('Madison Beer'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('fits the width and at most two title lines tall, keeping its '
        'proportions, on every surface', (tester) async {
      for (final surface in ProfileTitleSurface.values) {
        await pumpWordmark(tester, surface: surface);
        final size = tester.getSize(
          find.byKey(const ValueKey<String>('title-text')),
        );
        expect(size.width / size.height, closeTo(4, 0.01));
        expect(size.width, lessThanOrEqualTo(344));
        final base = tester
            .widget<SonusStyledProfileTitle>(
              find.byType(SonusStyledProfileTitle),
            )
            .style;
        expect(
          size.height,
          lessThanOrEqualTo(ProfileTitleSurface.wordmarkMaxHeight(base) + 0.01),
        );
      }
    });

    testWidgets('after a rename, the letters are drawn in the style face and '
        'the wordmark waits (it is never stretched to a new title)', (
      tester,
    ) async {
      final f = await pumpWordmark(
        tester,
        text: 'Madison Beer (Deluxe)',
        face: ProfileTitleStyle(
          source: ProfileTitleSource.bundledFamily,
          family: 'Playfair Display',
        ),
      );
      expect(_wordmarkFinder, findsNothing);
      expect(_text(tester).style?.fontFamily, 'Playfair Display');
      expect(
        _rendering(f.styles, 'Madison Beer (Deluxe)').wordmarkIssue,
        ProfileTitleWordmarkIssue.outdated,
      );
      // Renamed back: the wordmark is drawn again.
      await tester.pumpWidget(_host(f.styles));
      expect(_wordmarkFinder, findsOneWidget);
    });

    testWidgets('after a rename with no face, the default title is drawn', (
      tester,
    ) async {
      await pumpWordmark(tester, text: 'Madison');
      expect(_wordmarkFinder, findsNothing);
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });

    testWidgets('High contrast draws the default title', (tester) async {
      await pumpWordmark(
        tester,
        highContrast: true,
        face: ProfileTitleStyle(
          source: ProfileTitleSource.bundledFamily,
          family: 'Playfair Display',
        ),
      );
      expect(_wordmarkFinder, findsNothing);
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });

    testWidgets('large text draws the letters, which can grow', (tester) async {
      await pumpWordmark(tester, textScale: 1.6);
      expect(_wordmarkFinder, findsNothing);
      expect(find.byType(SonusProfileTitle), findsOneWidget);
      await pumpWordmark(tester, textScale: 1.3);
      expect(_wordmarkFinder, findsOneWidget);
    });

    testWidgets('a missing file draws the letters', (tester) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset mark;
      await tester.runAsync(() async {
        mark = await TypographyAssetLibrary.inMemory(store).addWordmark(
          bytes: testPng(),
          width: 320,
          height: 96,
          title: 'Madison Beer',
          confirmedAt: _confirmed,
        );
        store.files.clear();
      });
      final assets = TypographyAssetLibrary.inMemory(store);
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): ProfileTitleStyle(
          wordmarkAssetId: mark.id,
        ),
      }, assets);
      // Read before the first frame, as at app start.
      await tester.runAsync(() => assets.prepare(mark.id));
      await tester.pumpWidget(_host(styles));
      expect(_wordmarkFinder, findsNothing);
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });
  });

  testWidgets('an edition draws its own wordmark, the release its own '
      'typography, and switching editions switches them', (tester) async {
    final f = await _fixture(tester, wordmarkTitle: 'locket');
    await f.styles.save(
      const ProfileTitleStyleKey.album('album-1'),
      ProfileTitleStyle(
        source: ProfileTitleSource.importedFont,
        fontAssetId: f.font.id,
      ),
    );
    await f.styles.save(
      const ProfileTitleStyleKey.albumEdition('edition-deluxe'),
      ProfileTitleStyle(wordmarkAssetId: f.wordmark.id),
    );
    Future<void> show(String? edition) => tester.pumpWidget(
      _host(
        f.styles,
        text: 'locket',
        surface: ProfileTitleSurface.releaseHero,
        target: ProfileTitleTarget.release('album-1', editionId: edition),
      ),
    );

    await show('edition-deluxe');
    expect(_wordmarkFinder, findsOneWidget);
    await show('edition-standard');
    expect(_wordmarkFinder, findsNothing);
    expect(
      _text(tester).style?.fontFamily,
      TypographyAssetLibrary.fontFamilyFor(f.font.sha256),
    );
    await show(null);
    expect(
      _text(tester).style?.fontFamily,
      TypographyAssetLibrary.fontFamilyFor(f.font.sha256),
    );
    await show('edition-deluxe');
    expect(_wordmarkFinder, findsOneWidget);
  });

  testWidgets('removing an asset takes it out of every style that used it', (
    tester,
  ) async {
    final f = await _fixture(tester);
    await f.styles.save(
      const ProfileTitleStyleKey.artist('artist-1'),
      ProfileTitleStyle(
        source: ProfileTitleSource.importedFont,
        fontAssetId: f.font.id,
        wordmarkAssetId: f.wordmark.id,
        sizeScale: 1.1,
      ),
    );
    await tester.pumpWidget(_host(f.styles));
    expect(_wordmarkFinder, findsOneWidget);
    await tester.runAsync(() => f.styles.removeAsset(f.wordmark.id));
    await tester.pump();
    expect(_wordmarkFinder, findsNothing);
    expect(
      _text(tester).style?.fontFamily,
      TypographyAssetLibrary.fontFamilyFor(f.font.sha256),
    );
    await tester.runAsync(() => f.styles.removeAsset(f.font.id));
    await tester.pump();
    final stored = f.styles.stored(
      const ProfileTitleStyleKey.artist('artist-1'),
    )!;
    expect(stored.source, ProfileTitleSource.sonusDefault);
    expect(stored.assetIds, isEmpty);
    expect(stored.sizeScale, 1.1);
    expect(f.assets.assets, isEmpty);
    expect(f.store.files, isEmpty);
  });

  testWidgets('a removed font is never drawn again, even by a style still '
      'naming it', (tester) async {
    final f = await _fixture(tester);
    final style = ProfileTitleStyle(
      source: ProfileTitleSource.importedFont,
      fontAssetId: f.font.id,
    );
    final styles = InMemoryProfileTitleStyleRepository({
      const ProfileTitleStyleKey.artist('artist-1'): style,
    }, f.assets);
    await tester.pumpWidget(_host(styles));
    expect(
      _text(tester).style?.fontFamily,
      TypographyAssetLibrary.fontFamilyFor(f.font.sha256),
    );
    // Its row goes, the style is left naming it; the family stays
    // registered with Flutter, but nothing draws it.
    await tester.runAsync(() => f.assets.remove(f.font.id));
    await tester.pump();
    expect(find.byType(SonusProfileTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('profile-title-custom')),
      findsNothing,
    );
    expect(
      _rendering(styles, 'Madison Beer').fallback,
      ProfileTitleFallback.unavailable,
    );
    await tester.runAsync(() => f.assets.prepare(f.font.id));
    expect(f.assets.status(f.font.id), TypographyAssetStatus.unavailable);
  });

  test('a font removed while its file is read keeps nothing of it', () async {
    final bytes = await bundledFontBytes(
      'permanentmarker',
      'PermanentMarker-Regular.ttf',
    );
    final store = _GatedStore();
    final font =
        await TypographyAssetLibrary.inMemory(
          store,
          registerFont: (_, _) async {},
        ).addFont(
          bytes: bytes,
          extension: 'ttf',
          info: readSfntFont(bytes),
          confirmedAt: _confirmed,
        );
    final library = TypographyAssetLibrary.inMemory(
      store,
      registerFont: (_, _) async {},
    );
    final reading = library.prepare(font.id);
    expect(library.status(font.id), TypographyAssetStatus.loading);
    await library.remove(font.id);
    store.open();
    await reading;
    expect(library.status(font.id), TypographyAssetStatus.unavailable);
    expect(library.fontFamily(font.id), isNull);
    expect(library.fontInfo(font.id), isNull);
    // Asking again reads nothing.
    await library.prepare(font.id);
    expect(library.status(font.id), TypographyAssetStatus.unavailable);
  });

  test('the bytes of a generated wordmark are a PNG', () {
    expect(testPng().sublist(0, 4), Uint8List.fromList([137, 80, 78, 71]));
  });
}

/// A store whose file reads wait until [open] (a slow read).
class _GatedStore extends InMemoryTypographyAssetStore {
  final Completer<void> _open = Completer<void>();

  void open() => _open.complete();

  /// Reads the file at once, then hands it over only when opened.
  @override
  Future<Uint8List?> readFile(TypographyAsset asset) async {
    final read = super.readFile(asset);
    await _open.future;
    return read;
  }
}

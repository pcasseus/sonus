// Profile Title Typography: importing fonts and wordmarks in the Title
// style editor (owner decisions 4 and 5, 2026-12-09). Each file is checked,
// then the listener confirms they may use it; the confirmation time is
// kept with the asset. Fonts are OFL files from the bundled set; wordmarks
// are generated here.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/typography/sfnt_font_reader.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_asset_library.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_import.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/library/domain/profile_title/typography_asset.dart';
import 'package:sonus_next/features/library/presentation/pages/profile_title_style_page.dart';
import 'package:sonus_next/features/library/presentation/widgets/profile_title/sonus_styled_profile_title.dart';

import '../../../../support/typography_fixtures.dart';

Finder _key(String value) => find.byKey(ValueKey<String>(value));

final _confirmedAt = DateTime.utc(2026, 12, 9, 14, 30);
const _artist = ProfileTitleStyleKey.artist('artist-1');

class _Picker implements TypographyFilePicker {
  PickedTypographyFile? font;
  PickedTypographyFile? wordmark;
  int fontPicks = 0;
  int wordmarkPicks = 0;

  @override
  Future<PickedTypographyFile?> pickFont() async {
    fontPicks++;
    return font;
  }

  @override
  Future<PickedTypographyFile?> pickWordmark() async {
    wordmarkPicks++;
    return wordmark;
  }
}

PickedTypographyFile _file(Uint8List bytes, String name) =>
    PickedTypographyFile(
      name: name,
      byteSize: bytes.length,
      readBytes: () async => bytes,
    );

/// Pixels for the flow (the engine's decoding is covered by the import
/// checks): a transparent border around visible lettering.
Future<({int width, int height, Uint8List rgba})> _decode(
  Uint8List bytes,
) async {
  const width = 320, height = 96;
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < width * height; i++) {
    final x = i % width;
    if (x > 40 && x < 280) rgba[i * 4 + 3] = 255;
  }
  return (width: width, height: height, rgba: rgba);
}

/// Titles named as the Remove confirmation shows them.
class _Styles extends InMemoryProfileTitleStyleRepository {
  _Styles(super.initial, super.assets);

  @override
  Future<List<String>> titlesUsing(String id) async => [
    for (final key in keysUsing(id)) key == _artist ? 'Madison Beer' : key.id,
  ];
}

class _Harness {
  _Harness(this.styles, this.store, this.picker);

  final _Styles styles;
  final InMemoryTypographyAssetStore store;
  final _Picker picker;

  TypographyAssetLibrary get assets => styles.assets;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  Map<ProfileTitleStyleKey, ProfileTitleStyle> initial = const {},
  InMemoryTypographyAssetStore? store,
  String title = 'Madison Beer',
}) async {
  await tester.binding.setSurfaceSize(const Size(411, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final files = store ?? InMemoryTypographyAssetStore();
  final registered = <String>[];
  final assets = TypographyAssetLibrary.inMemory(
    files,
    registerFont: (family, _) async => registered.add(family),
  );
  final harness = _Harness(_Styles(initial, assets), files, _Picker());
  final subject = ArtistTitleSubjectForTest(title);
  await tester.pumpWidget(
    ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
      value: harness.styles,
      child: MaterialApp(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ProfileTitleStylePage(
                      repository: harness.styles,
                      subject: subject.subject,
                      filePicker: harness.picker,
                      importChecker: const TypographyImportChecker(
                        decode: _decode,
                      ),
                      now: () => _confirmedAt,
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return harness;
}

/// A song subject stands in for any title (same editor, smaller hero).
class ArtistTitleSubjectForTest {
  ArtistTitleSubjectForTest(this.title);
  final String title;
  ProfileTitleSubject get subject =>
      SongTitleSubject(songId: 'song-1', title: title, creditLine: '');
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find
        .descendant(
          of: _key('title-style-list'),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

/// Shows the Imported or Lettering list (the switch sits near the top of
/// the editor's list).
Future<void> _openSource(WidgetTester tester, String source) async {
  final list = find
      .descendant(
        of: _key('title-style-list'),
        matching: find.byType(Scrollable),
      )
      .first;
  tester.state<ScrollableState>(list).position.jumpTo(0);
  await tester.pumpAndSettle();
  await _reveal(tester, _key('title-style-source-$source'));
  await tester.tap(_key('title-style-source-$source'));
  await tester.pumpAndSettle();
}

Future<void> _importFont(WidgetTester tester) async {
  await _openSource(tester, 'imported');
  await _reveal(tester, _key('title-style-import-font'));
  await tester.tap(_key('title-style-import-font'));
  await tester.pumpAndSettle();
}

Future<void> _importWordmark(WidgetTester tester) async {
  await _openSource(tester, 'lettering');
  await _reveal(tester, _key('title-style-import-wordmark'));
  await tester.tap(_key('title-style-import-wordmark'));
  await tester.pumpAndSettle();
}

void main() {
  late Uint8List anton;
  setUpAll(() async => anton = await bundledFontBytes());

  // The styles here belong to a song subject.
  const song = ProfileTitleStyleKey.song('song-1');

  group('importing a font', () {
    testWidgets('asks for permission, keeps the confirmation time and '
        'applies the font; Save stores it', (tester) async {
      final h = await _pump(tester);
      h.picker.font = _file(anton, 'Anton-Regular.ttf');
      await _importFont(tester);

      expect(_key('title-style-permission'), findsOneWidget);
      expect(find.text('Use this font?'), findsOneWidget);
      expect(find.text('Anton Regular'), findsOneWidget);
      expect(
        find.textContaining('Only import fonts you have permission to use.'),
        findsOneWidget,
      );
      // Nothing is kept before the confirmation.
      expect(h.assets.assets, isEmpty);
      await tester.tap(_key('title-style-permission-confirm'));
      await tester.pumpAndSettle();

      final asset = h.assets.assets.single;
      expect(asset.kind, TypographyAssetKind.font);
      expect(asset.permissionConfirmedAt, _confirmedAt);
      expect(asset.familyName, 'Anton');
      expect(h.store.files.keys.single, asset.fileName);
      expect(_key('title-style-face-Anton Regular'), findsOneWidget);

      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      final saved = h.styles.stored(song)!;
      expect(saved.source, ProfileTitleSource.importedFont);
      expect(saved.fontAssetId, asset.id);
    });

    testWidgets('cancelling the permission keeps nothing', (tester) async {
      final h = await _pump(tester);
      h.picker.font = _file(anton, 'Anton-Regular.ttf');
      await _importFont(tester);
      await tester.tap(_key('title-style-permission-cancel'));
      await tester.pumpAndSettle();
      expect(h.assets.assets, isEmpty);
      expect(h.store.files, isEmpty);
      // Nothing to save.
      expect(
        tester.widget<ButtonStyleButton>(_key('title-style-save')).onPressed,
        isNull,
      );
    });

    testWidgets('cancelling the picker asks nothing', (tester) async {
      final h = await _pump(tester);
      await _importFont(tester);
      expect(h.picker.fontPicks, 1);
      expect(_key('title-style-permission'), findsNothing);
      expect(h.assets.assets, isEmpty);
    });

    testWidgets('a file that is not a font is refused with the reason, '
        'before any permission is asked', (tester) async {
      final h = await _pump(tester);
      h.picker.font = _file(testPng(), 'logo.ttf');
      await _importFont(tester);
      expect(_key('title-style-permission'), findsNothing);
      expect(_key('title-style-import-refused'), findsOneWidget);
      expect(find.text("Can't use this file"), findsOneWidget);
      expect(find.text("This file isn't a TTF or OTF font."), findsOneWidget);
      await tester.tap(_key('title-style-import-refused-ok'));
      await tester.pumpAndSettle();
      expect(h.assets.assets, isEmpty);
    });

    testWidgets('a font without a character map is refused with the reason', (
      tester,
    ) async {
      final h = await _pump(tester);
      h.picker.font = _file(
        renamedSfntTable(anton, from: 'cmap', to: 'xmap'),
        'Broken.ttf',
      );
      await _importFont(tester);
      expect(
        find.text(
          "This font has no character map, so Sonus can't tell which letters "
          'it draws.',
        ),
        findsOneWidget,
      );
      expect(h.assets.assets, isEmpty);
    });

    testWidgets('Remove font says which titles use it, then every style '
        'using it goes back to the default face', (tester) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset font;
      await tester.runAsync(() async {
        font =
            await TypographyAssetLibrary.inMemory(
              store,
              registerFont: (_, _) async {},
            ).addFont(
              bytes: anton,
              extension: 'ttf',
              info: readSfntFont(anton),
              confirmedAt: _confirmedAt,
            );
      });
      final style = ProfileTitleStyle(
        source: ProfileTitleSource.importedFont,
        fontAssetId: font.id,
        sizeScale: 1.1,
      );
      final h = await _pump(
        tester,
        store: store,
        initial: {_artist: style, song: style},
      );
      // A style in an imported font opens on the Imported list.
      await _reveal(tester, _key('title-style-remove-Anton Regular'));
      await tester.tap(_key('title-style-remove-Anton Regular'));
      await tester.pumpAndSettle();
      expect(find.text('Remove Anton Regular?'), findsOneWidget);
      expect(
        find.textContaining('Used by Madison Beer, song-1.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('They go back to the Sonus default face.'),
        findsOneWidget,
      );
      await tester.tap(_key('title-style-remove-asset-confirm'));
      await tester.pumpAndSettle();

      expect(h.assets.assets, isEmpty);
      expect(h.store.files, isEmpty);
      for (final key in [_artist, song]) {
        final kept = h.styles.stored(key)!;
        expect(kept.source, ProfileTitleSource.sonusDefault);
        expect(kept.sizeScale, 1.1);
      }
      expect(_key('title-style-face-Anton Regular'), findsNothing);
    });

    testWidgets('a removed font is never offered or drawn again this '
        'session, though its family stays registered; the same file '
        'imports again', (tester) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset font;
      await tester.runAsync(() async {
        font =
            await TypographyAssetLibrary.inMemory(
              store,
              registerFont: (_, _) async {},
            ).addFont(
              bytes: anton,
              extension: 'ttf',
              info: readSfntFont(anton),
              confirmedAt: _confirmedAt,
            );
      });
      final family = TypographyAssetLibrary.fontFamilyFor(font.sha256);
      final style = ProfileTitleStyle(
        source: ProfileTitleSource.importedFont,
        fontAssetId: font.id,
        sizeScale: 1.1,
      );
      final h = await _pump(tester, store: store, initial: {song: style});
      List<String?> previewFamilies() => [
        for (final text in tester.widgetList<Text>(
          find.descendant(
            of: _key('title-style-preview'),
            matching: find.byType(Text),
          ),
        ))
          text.style?.fontFamily,
      ];
      expect(previewFamilies(), contains(family));

      // A style in an imported font opens on the Imported list.
      await _reveal(tester, _key('title-style-remove-Anton Regular'));
      await tester.tap(_key('title-style-remove-Anton Regular'));
      await tester.pumpAndSettle();
      await tester.tap(_key('title-style-remove-asset-confirm'));
      await tester.pumpAndSettle();

      // Not offered: the Imported list holds only the import button.
      expect(_key('title-style-face-Anton Regular'), findsNothing);
      expect(_key('title-style-import-font'), findsOneWidget);
      expect(_key('title-style-imported-empty'), findsOneWidget);
      // Not drawn: the preview, nor any style still naming it.
      expect(previewFamilies(), isNot(contains(family)));
      expect(h.assets.status(font.id), TypographyAssetStatus.unavailable);
      expect(h.assets.fontFamily(font.id), isNull);
      expect(h.assets.fontInfo(font.id), isNull);
      final stale = ProfileTitleRendering.of(
        style,
        text: 'Madison Beer',
        highContrast: false,
        textScale: 1,
        grounds: const [Color(0xFF14101C)],
        assets: h.assets,
      );
      expect(stale.isDefault, isTrue);
      expect(stale.fallback, ProfileTitleFallback.unavailable);
      expect(stale.importedFamily, isNull);
      // Not described: Studio rows name no removed font.
      expect(
        profileTitleStyleSummary(h.styles, song),
        'Sonus default · adjusted',
      );
      expect(
        profileTitleStyleSummary(
          InMemoryProfileTitleStyleRepository({song: style}, h.assets),
          song,
        ),
        'Sonus default · adjusted',
      );

      // The same file again: a new row, offered and drawn again.
      h.picker.font = _file(anton, 'Anton-Regular.ttf');
      await _importFont(tester);
      await tester.tap(_key('title-style-permission-confirm'));
      await tester.pumpAndSettle();
      final again = h.assets.assets.single;
      expect(again.id, isNot(font.id));
      expect(again.sha256, font.sha256);
      expect(h.assets.status(again.id), TypographyAssetStatus.ready);
      expect(h.assets.fontFamily(again.id), family);
      expect(_key('title-style-face-Anton Regular'), findsOneWidget);
      expect(previewFamilies(), contains(family));
    });
  });

  group('Imported and Lettering lists', () {
    testWidgets('open where the style is; list, select and remove their '
        'files', (tester) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset font;
      late TypographyAsset mark;
      await tester.runAsync(() async {
        final library = TypographyAssetLibrary.inMemory(
          store,
          registerFont: (_, _) async {},
        );
        font = await library.addFont(
          bytes: anton,
          extension: 'ttf',
          info: readSfntFont(anton),
          confirmedAt: _confirmedAt,
        );
        mark = await library.addWordmark(
          bytes: testPng(),
          width: 320,
          height: 96,
          title: 'Madison Beer',
          confirmedAt: _confirmedAt,
        );
      });
      final h = await _pump(
        tester,
        store: store,
        initial: {
          song: ProfileTitleStyle(
            source: ProfileTitleSource.importedFont,
            fontAssetId: font.id,
          ),
        },
      );
      // An imported face in use: the Imported list is open, the font
      // marked as chosen, with its own Remove.
      expect(
        tester.getSemantics(_key('title-style-source-imported')),
        isSemantics(isSelected: true, isButton: true),
      );
      await _reveal(tester, _key('title-style-face-Anton Regular'));
      expect(
        tester.getSemantics(_key('title-style-face-Anton Regular')),
        isSemantics(isSelected: true),
      );
      expect(_key('title-style-remove-Anton Regular'), findsOneWidget);
      // Bundled faces are not mixed in.
      expect(_key('title-style-face-Cinzel'), findsNothing);

      // Lettering: the letters and this title's wordmark; choosing it
      // keeps the imported face for the letters.
      await _openSource(tester, 'lettering');
      expect(_key('title-style-face-Anton Regular'), findsNothing);
      await _reveal(tester, _key('title-style-wordmark-${mark.id}'));
      await tester.tap(_key('title-style-wordmark-${mark.id}'));
      await tester.pumpAndSettle();
      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      final saved = h.styles.stored(song)!;
      expect(saved.wordmarkAssetId, mark.id);
      expect(saved.fontAssetId, font.id);
    });

    testWidgets('a wordmark in use opens on Lettering, where it is removed', (
      tester,
    ) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset mark;
      await tester.runAsync(() async {
        mark = await TypographyAssetLibrary.inMemory(store).addWordmark(
          bytes: testPng(),
          width: 320,
          height: 96,
          title: 'Madison Beer',
          confirmedAt: _confirmedAt,
        );
      });
      final h = await _pump(
        tester,
        store: store,
        initial: {song: ProfileTitleStyle(wordmarkAssetId: mark.id)},
      );
      expect(
        tester.getSemantics(_key('title-style-source-lettering')),
        isSemantics(isSelected: true, isButton: true),
      );
      await _reveal(tester, _key('title-style-remove-wordmark-Madison Beer'));
      await tester.tap(_key('title-style-remove-wordmark-Madison Beer'));
      await tester.pumpAndSettle();
      expect(find.text('Remove this wordmark?'), findsOneWidget);
      await tester.tap(_key('title-style-remove-asset-confirm'));
      await tester.pumpAndSettle();
      expect(h.assets.assets, isEmpty);
      expect(_key('title-style-wordmark-${mark.id}'), findsNothing);
      // The letters again.
      expect(
        tester.getSemantics(_key('title-style-wordmark-none')),
        isSemantics(isSelected: true),
      );
    });
  });

  group('importing a wordmark', () {
    testWidgets('is tied to the exact title, asks for permission and keeps '
        'its time; Save stores it over the style face', (tester) async {
      final h = await _pump(
        tester,
        initial: {
          song: ProfileTitleStyle(
            source: ProfileTitleSource.bundledFamily,
            family: 'Playfair Display',
          ),
        },
      );
      h.picker.wordmark = _file(testPng(), 'lettering.png');
      await _importWordmark(tester);
      expect(find.text('Use this wordmark?'), findsOneWidget);
      expect(
        find.text("Shown only while the title is exactly 'Madison Beer'."),
        findsOneWidget,
      );
      await tester.tap(_key('title-style-permission-confirm'));
      await tester.pumpAndSettle();

      final mark = h.assets.assets.single;
      expect(mark.kind, TypographyAssetKind.wordmark);
      expect(mark.titleSnapshot, 'Madison Beer');
      expect((mark.pixelWidth, mark.pixelHeight), (320, 96));
      expect(mark.permissionConfirmedAt, _confirmedAt);
      expect(_key('title-style-wordmark-${mark.id}'), findsOneWidget);

      await _reveal(tester, _key('title-style-save'));
      await tester.tap(_key('title-style-save'));
      await tester.pumpAndSettle();
      final saved = h.styles.stored(song)!;
      expect(saved.wordmarkAssetId, mark.id);
      expect(saved.family, 'Playfair Display');
    });

    testWidgets('an opaque image is refused with the reason', (tester) async {
      final h = await _pump(tester);
      h.picker.wordmark = _file(testPng(transparent: false), 'photo.png');
      await _importWordmark(tester);
      expect(
        find.text(
          'This image has no transparent background. Use a PNG with '
          'transparency.',
        ),
        findsOneWidget,
      );
      expect(h.assets.assets, isEmpty);
    });

    testWidgets('a short image is refused with the reason', (tester) async {
      final h = await _pump(tester);
      h.picker.wordmark = _file(testPng(height: 40), 'small.png');
      await _importWordmark(tester);
      expect(
        find.text('This image is less than 64 pixels tall.'),
        findsOneWidget,
      );
      expect(h.assets.assets, isEmpty);
    });

    testWidgets('the remove button sits beside the picture, never over '
        'it, with a 48 dp target and its label', (tester) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset mark;
      await tester.runAsync(() async {
        mark = await TypographyAssetLibrary.inMemory(store).addWordmark(
          bytes: testPng(),
          width: 320,
          height: 96,
          title: 'Madison Beer',
          confirmedAt: _confirmedAt,
        );
      });
      await _pump(
        tester,
        store: store,
        initial: {song: ProfileTitleStyle(wordmarkAssetId: mark.id)},
      );
      final tile = _key('title-style-wordmark-${mark.id}');
      await _reveal(tester, tile);
      final image = tester.getRect(
        find.descendant(of: tile, matching: find.byType(Image)),
      );
      final remove = _key('title-style-remove-wordmark-Madison Beer');
      final button = tester.getRect(remove);
      expect(button.width, greaterThanOrEqualTo(48));
      expect(button.height, greaterThanOrEqualTo(48));
      expect(image.overlaps(button), isFalse);
      // The button belongs to its tile.
      expect(tester.getRect(tile).contains(button.center), isTrue);
      final semantics = tester.ensureSemantics();
      expect(find.byTooltip('Remove wordmark'), findsOneWidget);
      expect(
        tester.getSemantics(find.byTooltip('Remove wordmark')),
        isSemantics(
          tooltip: 'Remove wordmark',
          isButton: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.text('Remove this wordmark?'), findsOneWidget);
    });

    testWidgets('after a rename the editor and the Studio row say so', (
      tester,
    ) async {
      final store = InMemoryTypographyAssetStore();
      late TypographyAsset mark;
      await tester.runAsync(() async {
        mark = await TypographyAssetLibrary.inMemory(store).addWordmark(
          bytes: testPng(),
          width: 320,
          height: 96,
          title: 'Madison',
          confirmedAt: _confirmedAt,
        );
      });
      final h = await _pump(
        tester,
        store: store,
        initial: {song: ProfileTitleStyle(wordmarkAssetId: mark.id)},
      );
      const notice = "Lettering is for 'Madison' — update or remove";
      expect(find.text(notice), findsWidgets);
      await _reveal(tester, _key('title-style-wordmark-outdated'));
      expect(
        find.descendant(
          of: _key('title-style-wordmark-outdated'),
          matching: find.text(notice),
        ),
        findsOneWidget,
      );
      expect(
        profileTitleStyleSummary(h.styles, song, title: 'Madison Beer'),
        notice,
      );
      expect(
        profileTitleStyleSummary(h.styles, song, title: 'Madison'),
        'Wordmark',
      );

      // Remove: the letters again, and the notice is gone.
      await tester.tap(_key('title-style-wordmark-none'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsNothing);
    });
  });
}

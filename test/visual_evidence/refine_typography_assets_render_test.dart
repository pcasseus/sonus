// Render evidence for Profile Title Typography persistence and assets
// (owner decisions 1-5, 2026-12-09): the Artist Profile, the Album/Release
// Profile (locket: the release in an imported font, the Deluxe edition
// with its own wordmark) and Song Stats, each with an imported font and
// with a PNG wordmark, at S26 text 1.0 / 1.3 / 2.0, High contrast and 320 dp
// at 1.3; the rename and missing-file fallbacks; the Title style editor's
// import flows (permission confirmation, refused files, the outdated
// wordmark notice); and the editor inside the real shell (PlaybackHost,
// dock and mini-player) at S26 text 1.0 / 2.0 and 320 dp at 1.3.
//
// The imported font is an OFL font from the bundled set copied to a
// temporary path and imported through the real checks; the wordmark is
// lettering drawn here (never a real artist's logo).
//
// Writes files only with --dart-define=SONUS_EVIDENCE_OUT=<folder> (plus
// facts.txt); never a golden; asserts only that nothing throws or
// overflows (and the shell layout facts). Real covers only with
// --dart-define=SONUS_EVIDENCE_ART=<folder of named PNGs>.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_mini_player.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_asset_library.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_import.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/library/domain/profile_title/typography_asset.dart';
import 'package:sonus_next/features/library/presentation/pages/profile_title_style_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_service.dart';

import '../features/library/presentation/pages/artist_profile_page_test.dart'
    as artist_base;
import '../support/device_layout.dart';
import '../support/typography_fixtures.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';
import 'refine_typography_scenes.dart';

final List<String> _facts = [];
final _confirmedAt = DateTime.utc(2026, 12, 9, 15);

/// The OFL font file imported in every scene (copied out of the bundled
/// set to a temporary path first, as a downloaded file would be).
const _fontFolder = 'permanentmarker';
const _fontFile = 'PermanentMarker-Regular.ttf';

class _Picker implements TypographyFilePicker {
  PickedTypographyFile? font;
  PickedTypographyFile? wordmark;

  @override
  Future<PickedTypographyFile?> pickFont() async => font;

  @override
  Future<PickedTypographyFile?> pickWordmark() async => wordmark;
}

PickedTypographyFile _picked(File file) => PickedTypographyFile(
  name: path.basename(file.path),
  byteSize: file.lengthSync(),
  readBytes: file.readAsBytes,
);

/// The OFL font, copied to a temporary file.
Future<File> _fontCopy() async {
  final dir = await Directory.systemTemp.createTemp('sonus_font_import_');
  final copy = File(path.join(dir.path, _fontFile));
  await copy.writeAsBytes(await bundledFontBytes(_fontFolder, _fontFile));
  return copy;
}

/// Lettering for [text], drawn here on a transparent ground (a stand-in
/// for a listener's own wordmark), saved as a PNG file.
Future<File> _lettering(
  String text, {
  String family = 'Shrikhand',
  Color colour = const Color(0xFFFFC2E2),
  Color outline = const Color(0xFF7A1F5C),
}) async {
  ui.Paragraph paragraph(Paint? stroke) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(fontFamily: family, fontSize: 180, maxLines: 1),
          )
          ..pushStyle(
            ui.TextStyle(
              color: stroke == null ? colour : null,
              foreground: stroke,
              fontFamily: family,
              fontSize: 180,
              letterSpacing: -2,
            ),
          )
          ..addText(text);
    return builder.build()..layout(const ui.ParagraphConstraints(width: 4000));
  }

  final fill = paragraph(null);
  final stroke = paragraph(
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeJoin = StrokeJoin.round
      ..color = outline,
  );
  const pad = 24.0;
  final width = (fill.maxIntrinsicWidth + pad * 2).ceil();
  final height = (fill.height + pad * 2).ceil();
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawParagraph(stroke, const Offset(pad, pad))
    ..drawParagraph(fill, const Offset(pad, pad));
  final image = await recorder.endRecording().toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final dir = await Directory.systemTemp.createTemp('sonus_wordmark_');
  final file = File(path.join(dir.path, 'lettering.png'));
  await file.writeAsBytes(png!.buffer.asUint8List());
  return file;
}

/// Imported assets, through the real checks (FontLoader, PNG decoding).
class _Assets {
  _Assets(this.store, this.library);

  final InMemoryTypographyAssetStore store;
  final TypographyAssetLibrary library;
  late TypographyAsset font;
  final Map<String, TypographyAsset> wordmarks = {};

  static Future<_Assets> build(
    WidgetTester tester, {
    List<String> wordmarkTitles = const [],
  }) async {
    final store = InMemoryTypographyAssetStore();
    final library = TypographyAssetLibrary.inMemory(store);
    final assets = _Assets(store, library);
    await tester.runAsync(() async {
      const checker = TypographyImportChecker();
      final font = await checker.checkFont(_picked(await _fontCopy()), library);
      assets.font = await library.addFont(
        bytes: font.bytes,
        extension: font.extension,
        info: font.info,
        confirmedAt: _confirmedAt,
      );
      for (final title in wordmarkTitles) {
        final mark = await checker.checkWordmark(
          _picked(await _lettering(title)),
        );
        assets.wordmarks[title] = await library.addWordmark(
          bytes: mark.bytes,
          width: mark.width,
          height: mark.height,
          title: title,
          confirmedAt: _confirmedAt,
        );
      }
      for (final asset in library.assets) {
        await library.prepare(asset.id);
      }
    });
    return assets;
  }

  ProfileTitleStyle get fontStyle => ProfileTitleStyle(
    source: ProfileTitleSource.importedFont,
    fontAssetId: font.id,
  );

  ProfileTitleStyle wordmark(String title) =>
      ProfileTitleStyle(wordmarkAssetId: wordmarks[title]!.id);
}

SceneWrap _with(ProfileTitleStyleRepository repository) =>
    (app) => ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
      value: repository,
      child: app,
    );

void _fact(WidgetTester tester, String name, String key) {
  final finder = find.byKey(ValueKey<String>(key));
  final mark = find.byKey(const ValueKey<String>('profile-title-wordmark'));
  if (mark.evaluate().isNotEmpty) {
    final size = tester.getSize(mark.first);
    _facts.add(
      '$name: wordmark ${size.width.toStringAsFixed(0)} x '
      '${size.height.toStringAsFixed(0)} dp',
    );
    return;
  }
  if (finder.evaluate().isEmpty) {
    _facts.add('$name: title not found');
    return;
  }
  final widget = tester.widget(finder.first);
  if (widget is! Text) {
    _facts.add('$name: ${widget.runtimeType}');
    return;
  }
  final family = widget.style?.fontFamily ?? 'theme default';
  _facts.add(
    '$name: "${widget.data}" in '
    '${family.startsWith('SonusImportedFont_') ? 'imported $_fontFile ($family)' : family} '
    '${widget.style?.fontSize?.toStringAsFixed(1) ?? ''} sp',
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

  for (final condition in sceneConditions) {
    for (final variant in ['imported_font', 'wordmark']) {
      final font = variant == 'imported_font';

      final artistName = '${madisonBeer.name}__${condition.name}__$variant';
      testWidgets(artistName, (tester) async {
        final assets = await _Assets.build(
          tester,
          wordmarkTitles: ['Madison Beer'],
        );
        final styles = InMemoryProfileTitleStyleRepository({
          const ProfileTitleStyleKey.artist('artist-1'): font
              ? assets.fontStyle
              : assets.wordmark('Madison Beer'),
        }, assets.library);
        await pumpArtistScene(
          tester,
          madisonBeer,
          condition,
          wrap: _with(styles),
        );
        _fact(tester, artistName, 'artist-profile-name-artist-1');
        await captureScene(tester, artistName);
      });

      // The release in the imported font; the Deluxe edition with its own
      // wordmark (font variant: the edition in the release's font).
      for (final release in [locketStandard, locketDeluxe]) {
        final name = '${release.name}__${condition.name}__$variant';
        testWidgets(name, (tester) async {
          // The Deluxe hero reads "locket (deluxe)": its wordmark is made
          // for exactly that title.
          final assets = await _Assets.build(
            tester,
            wordmarkTitles: ['locket (deluxe)'],
          );
          final styles = InMemoryProfileTitleStyleRepository({
            const ProfileTitleStyleKey.album('album-1'): assets.fontStyle,
            if (!font)
              const ProfileTitleStyleKey.albumEdition('edition-deluxe'): assets
                  .wordmark('locket (deluxe)'),
          }, assets.library);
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

      final songName = '${songSceneName}__${condition.name}__$variant';
      testWidgets(songName, (tester) async {
        final assets = await _Assets.build(
          tester,
          wordmarkTitles: ['Sports car'],
        );
        final styles = InMemoryProfileTitleStyleRepository({
          ProfileTitleStyleKey.song(songSceneTrack().songId): font
              ? assets.fontStyle
              : assets.wordmark('Sports car'),
        }, assets.library);
        await pumpSongScene(tester, condition, wrap: _with(styles));
        _fact(tester, songName, 'song-stats-title');
        await captureScene(tester, songName);
      });
    }
  }

  group('fallbacks', () {
    final condition = sceneConditions.first;

    testWidgets('rename__wordmark_for_old_title_with_font', (tester) async {
      const name = 'fallback_rename__s26_text1.0__font_draws_letters';
      // The wordmark was made for "Madison"; the artist is now "Madison
      // Beer": the letters are drawn in the style's imported font.
      final assets = await _Assets.build(tester, wordmarkTitles: ['Madison']);
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): assets.fontStyle
            .copyWith(wordmarkAssetId: () => assets.wordmarks['Madison']!.id),
      }, assets.library);
      await pumpArtistScene(
        tester,
        madisonBeer,
        condition,
        wrap: _with(styles),
      );
      _fact(tester, name, 'artist-profile-name-artist-1');
      await captureScene(tester, name);
    });

    testWidgets('rename__wordmark_for_old_title_default', (tester) async {
      const name = 'fallback_rename__s26_text1.0__default_title';
      final assets = await _Assets.build(tester, wordmarkTitles: ['Madison']);
      final styles = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): assets.wordmark(
          'Madison',
        ),
      }, assets.library);
      await pumpArtistScene(
        tester,
        madisonBeer,
        condition,
        wrap: _with(styles),
      );
      _fact(tester, name, 'artist-profile-name-artist-1');
      await captureScene(tester, name);
    });

    for (final kind in ['font', 'wordmark']) {
      final name = 'fallback_missing_file__s26_text1.0__$kind';
      testWidgets(name, (tester) async {
        final built = await _Assets.build(
          tester,
          wordmarkTitles: ['Madison Beer'],
        );
        // The rows are here, their files are not (restored without them,
        // or storage cleared): a fresh library reads the same store.
        built.store.files.clear();
        final library = TypographyAssetLibrary.inMemory(built.store);
        // Read before the first frame (as at app start), so the titles
        // already know the files are missing.
        await tester.runAsync(() async {
          for (final asset in library.assets) {
            await library.prepare(asset.id);
          }
        });
        final styles = InMemoryProfileTitleStyleRepository({
          const ProfileTitleStyleKey.artist('artist-1'): kind == 'font'
              ? built.fontStyle
              : built.wordmark('Madison Beer'),
        }, library);
        await pumpArtistScene(
          tester,
          madisonBeer,
          condition,
          wrap: _with(styles),
        );
        _fact(tester, name, 'artist-profile-name-artist-1');
        await captureScene(tester, name);
      });
    }
  });

  group('Title style editor imports', () {
    ArtistTitleSubject madison({String name = 'Madison Beer'}) =>
        ArtistTitleSubject(
          artist: artist_base.createArtist(name: name),
          bannerPath: evidenceArtwork(
            'artist_madison_header',
            BaselineArtwork.warmPortrait,
          ),
          portraitPath: evidenceArtwork(
            'artist_madison_portrait',
            BaselineArtwork.coolPortrait,
          ),
        );

    Future<(InMemoryProfileTitleStyleRepository, _Picker)> pumpEditor(
      WidgetTester tester, {
      Map<ProfileTitleStyleKey, ProfileTitleStyle> stored = const {},
      TypographyAssetLibrary? library,
      Size size = s26UltraSize,
      double ratio = s26UltraRatio,
      double textScale = 1,
      String name = 'Madison Beer',
      bool highContrast = false,
    }) async {
      setDevice(tester, size: size, ratio: ratio);
      final subject = madison(name: name);
      await warmPalette(tester, [subject.artworkPath]);
      final styles = InMemoryProfileTitleStyleRepository(
        stored,
        library ??
            TypographyAssetLibrary.inMemory(InMemoryTypographyAssetStore()),
      );
      final picker = _Picker();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _with(styles)(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            themeAnimationDuration: Duration.zero,
            theme: sceneTheme(highContrast: highContrast),
            builder: sceneFrame(textScale),
            home: ProfileTitleStylePage(
              repository: styles,
              subject: subject,
              filePicker: picker,
              now: () => _confirmedAt,
            ),
          ),
        ),
      );
      await settleScene(tester);
      return (styles, picker);
    }

    Future<void> reveal(
      WidgetTester tester,
      Finder target, {
      bool up = false,
    }) async {
      await tester.scrollUntilVisible(
        target,
        up ? -150 : 150,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey<String>('title-style-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(target);
      // Pictures built as they scroll in are decoded for real.
      await settleScene(tester);
    }

    /// Taps [target] and lets the real file reads, font loading and
    /// decoding of an import finish (the progress indicator spins until
    /// then, so this pumps frames instead of settling).
    Future<void> tapAndSettle(WidgetTester tester, Finder target) async {
      await tester.tap(target);
      for (var round = 0; round < 60; round++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        if (round > 5 &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
      await settleScene(tester);
    }

    Finder key(String value) => find.byKey(ValueKey<String>(value));

    /// Shows the Imported or Lettering list (its switch is near the top of
    /// the editor's list).
    Future<void> openSource(WidgetTester tester, String source) async {
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: key('title-style-list'),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      await reveal(tester, key('title-style-source-$source'));
      await tester.tap(key('title-style-source-$source'));
      await settleScene(tester);
    }

    testWidgets('import a font: permission, then the font applied', (
      tester,
    ) async {
      final (_, picker) = await pumpEditor(tester);
      late File copy;
      await tester.runAsync(() async => copy = await _fontCopy());
      picker.font = _picked(copy);
      await openSource(tester, 'imported');
      await reveal(tester, key('title-style-import-font'));
      await captureScene(tester, 'editor_import_font__1_imported_row');
      await tapAndSettle(tester, key('title-style-import-font'));
      await captureScene(tester, 'editor_import_font__2_permission');
      await tapAndSettle(tester, key('title-style-permission-confirm'));
      await reveal(tester, key('title-style-import-font'));
      await captureScene(tester, 'editor_import_font__3_applied');
      await tester.scrollUntilVisible(
        key('title-style-preview'),
        -300,
        scrollable: find
            .descendant(
              of: key('title-style-list'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await settleScene(tester);
      await captureScene(tester, 'editor_import_font__4_preview');
    });

    testWidgets('import a wordmark: permission tied to the title', (
      tester,
    ) async {
      final (_, picker) = await pumpEditor(tester);
      late File png;
      await tester.runAsync(() async => png = await _lettering('Madison Beer'));
      picker.wordmark = _picked(png);
      await openSource(tester, 'lettering');
      await reveal(tester, key('title-style-import-wordmark'));
      await captureScene(tester, 'editor_import_wordmark__1_section');
      await tapAndSettle(tester, key('title-style-import-wordmark'));
      await captureScene(tester, 'editor_import_wordmark__2_permission');
      await tapAndSettle(tester, key('title-style-permission-confirm'));
      await reveal(tester, key('title-style-import-wordmark'));
      await captureScene(tester, 'editor_import_wordmark__3_chosen');
    });

    for (final (name, file, isFont) in [
      ('editor_refused__png_named_ttf', 'png', true),
      ('editor_refused__font_without_cmap', 'nocmap', true),
      ('editor_refused__opaque_png', 'opaque', false),
      ('editor_refused__short_png', 'short', false),
    ]) {
      testWidgets(name, (tester) async {
        final (_, picker) = await pumpEditor(tester);
        late File picked;
        await tester.runAsync(() async {
          final dir = await Directory.systemTemp.createTemp('sonus_refused_');
          final bytes = switch (file) {
            'png' => testPng(),
            'nocmap' => renamedSfntTable(
              await bundledFontBytes(),
              from: 'cmap',
              to: 'xmap',
            ),
            'opaque' => testPng(transparent: false),
            _ => testPng(height: 40),
          };
          picked = File(
            path.join(dir.path, file == 'png' ? 'logo.ttf' : 'file.$file'),
          );
          await picked.writeAsBytes(bytes);
        });
        if (isFont) {
          picker.font = _picked(picked);
          await openSource(tester, 'imported');
          await reveal(tester, key('title-style-import-font'));
          await tapAndSettle(tester, key('title-style-import-font'));
        } else {
          picker.wordmark = _picked(picked);
          await openSource(tester, 'lettering');
          await reveal(tester, key('title-style-import-wordmark'));
          await tapAndSettle(tester, key('title-style-import-wordmark'));
        }
        expect(key('title-style-import-refused'), findsOneWidget);
        await captureScene(tester, name);
      });
    }

    testWidgets('outdated wordmark notice and Remove font', (tester) async {
      final assets = await _Assets.build(tester, wordmarkTitles: ['Madison']);
      await pumpEditor(
        tester,
        library: assets.library,
        stored: {
          const ProfileTitleStyleKey.artist('artist-1'): assets.fontStyle
              .copyWith(wordmarkAssetId: () => assets.wordmarks['Madison']!.id),
        },
      );
      await captureScene(tester, 'editor_outdated_wordmark__1_preview');
      await reveal(tester, key('title-style-wordmark-outdated'));
      await captureScene(tester, 'editor_outdated_wordmark__2_section');
      await openSource(tester, 'imported');
      await reveal(
        tester,
        key('title-style-remove-${assets.font.displayName}'),
      );
      await tapAndSettle(
        tester,
        key('title-style-remove-${assets.font.displayName}'),
      );
      await captureScene(tester, 'editor_remove_font__confirmation');
    });

    // The three owner-identified fixes (2026-12-09): the wordmark remove
    // button beside the picture, a removed font gone for the session, and
    // the High contrast notice.
    group('Title style editor fixes', () {
      testWidgets('fix1 wordmark remove button', (tester) async {
        final assets = await _Assets.build(tester, wordmarkTitles: ['Madison']);
        await pumpEditor(
          tester,
          library: assets.library,
          stored: {
            const ProfileTitleStyleKey.artist('artist-1'): assets.fontStyle
                .copyWith(
                  wordmarkAssetId: () => assets.wordmarks['Madison']!.id,
                ),
          },
        );
        await reveal(tester, key('title-style-wordmark-outdated'));
        await captureScene(tester, 'fix1_editor_outdated_wordmark__section');
      });

      testWidgets('fix2 removed font', (tester) async {
        final assets = await _Assets.build(tester);
        await pumpEditor(
          tester,
          library: assets.library,
          stored: {
            const ProfileTitleStyleKey.artist('artist-1'): assets.fontStyle,
          },
        );
        await reveal(
          tester,
          key('title-style-remove-${assets.font.displayName}'),
        );
        await tapAndSettle(
          tester,
          key('title-style-remove-${assets.font.displayName}'),
        );
        await tapAndSettle(tester, key('title-style-remove-asset-confirm'));
        await reveal(tester, key('title-style-import-font'));
        await captureScene(tester, 'fix2_editor_after_remove__imported_row');
        await tester.scrollUntilVisible(
          key('title-style-preview'),
          -300,
          scrollable: find
              .descendant(
                of: key('title-style-list'),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await settleScene(tester);
        await captureScene(tester, 'fix2_editor_after_remove__preview');
      });

      for (final device in [false, true]) {
        final name = device
            ? 'fix3_editor_device_high_contrast__normal_mode'
            : 'fix3_editor_high_contrast_mode';
        testWidgets(name, (tester) async {
          final assets = await _Assets.build(tester);
          await pumpEditor(
            tester,
            library: assets.library,
            highContrast: device,
            stored: {
              const ProfileTitleStyleKey.artist('artist-1'): assets.fontStyle,
            },
          );
          if (!device) {
            await tester.tap(key('title-style-preview-mode'));
            await tester.pumpAndSettle();
            await tester.tap(key('title-style-preview-highContrast'));
            await settleScene(tester);
          }
          expect(find.text(profileTitleHighContrastNotice), findsOneWidget);
          await captureScene(tester, name);
        });
      }
    });
  });

  group('Title style editor in the shell (mini-player and dock)', () {
    for (final (scene, size, ratio, scale) in [
      ('s26_text1.0', s26UltraSize, s26UltraRatio, 1.0),
      ('s26_text2.0', s26UltraSize, s26UltraRatio, 2.0),
      ('w320_text1.3', const Size(320, 720), 3.0, 1.3),
    ]) {
      final name = 'editor_in_shell__$scene';
      testWidgets(name, (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        final art = BaselineArtworkFiles.ensure();
        final library = BaselineLibrary(art);
        final subject = ArtistTitleSubject(
          artist: artist_base.createArtist(name: 'Madison Beer'),
          bannerPath: evidenceArtwork(
            'artist_madison_header',
            BaselineArtwork.warmPortrait,
          ),
          portraitPath: evidenceArtwork(
            'artist_madison_portrait',
            BaselineArtwork.coolPortrait,
          ),
        );
        await tester.runAsync(() async {
          for (final p in {
            ...art.allPaths,
            ?subject.artworkPath,
            ?library.playingTrack.artworkPath,
          }) {
            await SonusArtworkPalette.shared.colorsFor(
              p,
              brightness: Brightness.dark,
            );
          }
        });
        final engine = FixtureEngine(library.playingTrack);
        final coordinator = PlaybackCoordinator(engine: engine);
        final playback = PlaybackStateController(coordinator: coordinator);
        addTearDown(engine.dispose);
        final styles = InMemoryProfileTitleStyleRepository({
          const ProfileTitleStyleKey.artist('artist-1'): ProfileTitleStyle(
            source: ProfileTitleSource.bundledFamily,
            family: 'Playfair Display',
          ),
        });
        final navigatorKey = GlobalKey<NavigatorState>();
        final routes = PlaybackHostRouteObserver();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<PlaybackCoordinator>.value(value: coordinator),
              Provider<PlaybackCoordinator?>.value(value: coordinator),
              ChangeNotifierProvider<PlaybackStateController>.value(
                value: playback,
              ),
              ChangeNotifierProvider<LyricsController?>.value(value: null),
              Provider<SongStatsLoader?>.value(value: null),
              ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
                value: styles,
              ),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              themeAnimationDuration: Duration.zero,
              theme: sceneTheme(highContrast: false),
              navigatorKey: navigatorKey,
              navigatorObservers: [routes],
              builder: (context, navigator) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  boldText: true,
                ),
                child: PlaybackHost(
                  navigatorKey: navigatorKey,
                  routes: routes,
                  child: navigator!,
                ),
              ),
              home: AppShellPage(
                homeFullBleed: true,
                pageBuilder: (destination) => ColoredBox(
                  color: const Color(0xFF14101C),
                  child: Center(child: Text(destination.name)),
                ),
              ),
            ),
          ),
        );
        await settleArtwork(tester);
        // Pushed on the root navigator, as Artist Studio does.
        navigatorKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) =>
                ProfileTitleStylePage(repository: styles, subject: subject),
          ),
        );
        await settleArtwork(tester);
        await settleArtwork(tester);

        // What the first screen shows between the header and the
        // mini-player.
        final top = tester
            .getBottomLeft(
              find.byKey(const ValueKey<String>('title-style-header')),
            )
            .dy;
        final mini = find.byType(SonusMiniPlayer);
        expect(mini, findsOneWidget, reason: name);
        final bottom = tester.getTopLeft(mini).dy;
        final visible = <String>[];
        for (final group in [
          'title-style-face-Sonus default',
          'title-style-face-Fraunces',
          'title-style-face-Playfair Display',
          'title-style-face-Shrikhand',
        ]) {
          final finder = find.byKey(ValueKey<String>(group));
          if (finder.evaluate().isEmpty) continue;
          final rect = tester.getRect(finder);
          if (rect.top >= top && rect.bottom <= bottom) visible.add(group);
        }
        final preview = tester.getRect(
          find.byKey(const ValueKey<String>('title-style-preview')),
        );
        _facts.add(
          '$name: content ${top.toStringAsFixed(0)}-'
          '${bottom.toStringAsFixed(0)} dp (mini-player top), preview '
          '${preview.top.toStringAsFixed(0)}-'
          '${preview.bottom.toStringAsFixed(0)}, whole face rows on the '
          'first screen: ${visible.isEmpty ? 'none' : visible.join(', ')}',
        );
        await captureScene(tester, name);
        expect(visible, isNotEmpty, reason: name);

        // Scrolled: the controls under the faces.
        await tester.drag(
          find.byKey(const ValueKey<String>('title-style-list')),
          const Offset(0, -500),
        );
        await settleArtwork(tester);
        await captureScene(tester, '${name}__scrolled');
      });
    }
  });
}

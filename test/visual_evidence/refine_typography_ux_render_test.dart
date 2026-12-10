// Render evidence for the Title style editor's usability refinement
// (EXPR-1.5-REFINEMENT, owner-approved direction, 2026-12-09): the editor
// for Madison Beer (artist), locket (deluxe) (one edition) and Sports car
// (Song Stats), in each state the owner named (at rest, a search, a
// category filter, Adjust open, the Imported tab with one font, Lettering
// with one wordmark, an unsaved change), at S26 text 1.0 / 1.3 / 2.0, High
// contrast, 360 dp at 1.0 and 320 dp at 1.3; then inside the real shell with
// the mini-player.
//
// The "before" set (20c4247: rails, no search or filters) was rendered by
// the first version of this file, before the refinement; this one drives
// the refined editor.
//
// Writes files only with --dart-define=SONUS_EVIDENCE_OUT=<folder> (plus
// facts.txt); never a golden; asserts only that nothing throws or
// overflows. Real covers only with --dart-define=SONUS_EVIDENCE_ART.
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

const List<SceneCondition> _conditions = [
  SceneCondition('s26_text1.0'),
  SceneCondition('s26_text1.3', textScale: 1.3),
  SceneCondition('s26_text2.0', textScale: 2),
  SceneCondition('s26_high_contrast', highContrast: true),
  SceneCondition('w360_text1.0', size: Size(360, 780), ratio: 3),
  SceneCondition(
    'w320_text1.3',
    size: Size(320, 720),
    ratio: 3,
    textScale: 1.3,
  ),
];

// ------------------------------------------------------------- subjects

class _Subject {
  const _Subject(this.name, this.build, this.key, {this.stored = const {}});

  final String name;
  final ProfileTitleSubject Function() build;
  final ProfileTitleStyleKey key;

  /// What is stored before the editor opens (the release's own style for
  /// an edition).
  final Map<ProfileTitleStyleKey, ProfileTitleStyle> stored;
}

ArtistTitleSubject _madison() => ArtistTitleSubject(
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

ReleaseTitleSubject _locketDeluxe() => ReleaseTitleSubject(
  albumId: 'album-1',
  editionId: 'edition-deluxe',
  title: 'locket (deluxe)',
  artistName: 'Madison Beer',
  artworkPath: evidenceArtwork(
    'album_locket_deluxe',
    BaselineArtwork.coolCover,
  ),
);

SongTitleSubject _sportsCar() {
  final track = songSceneTrack();
  return SongTitleSubject(
    songId: track.songId,
    title: track.displayTitle,
    creditLine: track.creditLine,
    albumTitle: track.albumDisplayTitle,
    artworkPath: track.artworkPath,
  );
}

/// The whole release (not an edition), for the shell scenes.
final _releaseSubject = _Subject(
  'release_locket',
  () => ReleaseTitleSubject(
    albumId: 'album-1',
    title: 'locket',
    artistName: 'Madison Beer',
    artworkPath: evidenceArtwork('album_locket', BaselineArtwork.warmCover),
  ),
  const ProfileTitleStyleKey.album('album-1'),
);

final List<_Subject> _subjects = [
  const _Subject(
    'artist_madison_beer',
    _madison,
    ProfileTitleStyleKey.artist('artist-1'),
  ),
  _Subject(
    'edition_locket_deluxe',
    _locketDeluxe,
    const ProfileTitleStyleKey.albumEdition('edition-deluxe'),
    stored: {
      const ProfileTitleStyleKey.album('album-1'): ProfileTitleStyle(
        source: ProfileTitleSource.bundledFamily,
        family: 'Anton',
      ),
    },
  ),
  _Subject(
    'song_sports_car',
    _sportsCar,
    ProfileTitleStyleKey.song(songSceneTrack().songId),
  ),
];

// --------------------------------------------------------------- assets

const _fontFolder = 'permanentmarker';
const _fontFile = 'PermanentMarker-Regular.ttf';

PickedTypographyFile _picked(File file) => PickedTypographyFile(
  name: path.basename(file.path),
  byteSize: file.lengthSync(),
  readBytes: file.readAsBytes,
);

Future<File> _fontCopy() async {
  final dir = await Directory.systemTemp.createTemp('sonus_font_import_');
  final copy = File(path.join(dir.path, _fontFile));
  await copy.writeAsBytes(await bundledFontBytes(_fontFolder, _fontFile));
  return copy;
}

/// Lettering for [text] on a transparent ground (a stand-in for a
/// listener's own wordmark, never a real logo), saved as a PNG file.
Future<File> _lettering(String text) async {
  ui.Paragraph paragraph(Paint? stroke) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontFamily: 'Shrikhand',
              fontSize: 180,
              maxLines: 1,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: stroke == null ? const Color(0xFFFFC2E2) : null,
              foreground: stroke,
              fontFamily: 'Shrikhand',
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
      ..color = const Color(0xFF7A1F5C),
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

/// A library holding one imported font and/or one wordmark for [title],
/// through the real checks.
Future<(TypographyAssetLibrary, TypographyAsset?)> _library(
  WidgetTester tester, {
  bool font = false,
  String? wordmarkFor,
}) async {
  final library = TypographyAssetLibrary.inMemory(
    InMemoryTypographyAssetStore(),
  );
  TypographyAsset? added;
  await tester.runAsync(() async {
    const checker = TypographyImportChecker();
    if (font) {
      final checked = await checker.checkFont(
        _picked(await _fontCopy()),
        library,
      );
      added = await library.addFont(
        bytes: checked.bytes,
        extension: checked.extension,
        info: checked.info,
        confirmedAt: _confirmedAt,
      );
    }
    if (wordmarkFor != null) {
      final mark = await checker.checkWordmark(
        _picked(await _lettering(wordmarkFor)),
      );
      added = await library.addWordmark(
        bytes: mark.bytes,
        width: mark.width,
        height: mark.height,
        title: wordmarkFor,
        confirmedAt: _confirmedAt,
      );
    }
    for (final asset in library.assets) {
      await library.prepare(asset.id);
    }
  });
  return (library, added);
}

// --------------------------------------------------------------- states

enum _State { rest, search, filter, adjust, imported, lettering, unsaved }

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Future<void> _reveal(
  WidgetTester tester,
  Finder target, {
  bool up = false,
}) async {
  await tester.scrollUntilVisible(
    target,
    up ? -150 : 150,
    scrollable: find
        .descendant(
          of: _key('title-style-list'),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(target);
  await settleScene(tester);
}

Future<void> _top(WidgetTester tester) async {
  final list = find
      .descendant(
        of: _key('title-style-list'),
        matching: find.byType(Scrollable),
      )
      .first;
  final state = tester.state<ScrollableState>(list);
  state.position.jumpTo(0);
  await settleScene(tester);
}

/// Brings [target] to the top of the editor's list.
Future<void> _showAtTop(WidgetTester tester, Finder target) async {
  await _reveal(tester, target);
  await tester.ensureVisible(target);
  await settleScene(tester);
}

/// Brings the editor into [state]; false when the editor has no such
/// state.
Future<bool> _drive(WidgetTester tester, _State state) async {
  switch (state) {
    case _State.rest:
      return true;
    case _State.search:
      await _showAtTop(tester, _key('title-style-search'));
      await tester.enterText(_key('title-style-search'), 'retro');
      await settleScene(tester);
      await tester.ensureVisible(_key('title-style-search'));
      await settleScene(tester);
      return true;
    case _State.filter:
      await _showAtTop(tester, _key('title-style-category-display'));
      await tester.tap(_key('title-style-category-display'));
      await settleScene(tester);
      await tester.ensureVisible(_key('title-style-search'));
      await settleScene(tester);
      return true;
    case _State.adjust:
      await _reveal(tester, _key('title-style-adjust'));
      await tester.tap(_key('title-style-adjust'));
      await settleScene(tester);
      await tester.ensureVisible(_key('title-style-adjust'));
      await settleScene(tester);
      return true;
    case _State.imported:
      // A style in an imported font opens on the Imported list.
      await _showAtTop(tester, _key('title-style-source-imported'));
      return true;
    case _State.lettering:
      // A style with a wordmark opens on Lettering.
      await _showAtTop(tester, _key('title-style-source-lettering'));
      return true;
    case _State.unsaved:
      final face = _key('title-style-face-Playfair Display');
      await _reveal(tester, face);
      await tester.tap(face);
      await settleScene(tester);
      await _top(tester);
      return true;
  }
}

Future<void> _pumpEditor(
  WidgetTester tester,
  _Subject subject,
  SceneCondition condition,
  _State state,
) async {
  setDevice(tester, size: condition.size, ratio: condition.ratio);
  final title = subject.build();
  await warmPalette(tester, [title.artworkPath]);
  final (library, added) = await _library(
    tester,
    font: state == _State.imported,
    wordmarkFor: state == _State.lettering ? title.title : null,
  );
  final stored = {
    ...subject.stored,
    if (added != null)
      subject.key: added.isFont
          ? ProfileTitleStyle(
              source: ProfileTitleSource.importedFont,
              fontAssetId: added.id,
            )
          : ProfileTitleStyle(wordmarkAssetId: added.id),
  };
  final styles = InMemoryProfileTitleStyleRepository(stored, library);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
      value: styles,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: Duration.zero,
        theme: sceneTheme(highContrast: condition.highContrast),
        builder: sceneFrame(condition.textScale),
        home: ProfileTitleStylePage(repository: styles, subject: title),
      ),
    ),
  );
  await settleScene(tester);
}

void main() {
  setUpAll(loadRealRoboto);

  tearDownAll(() {
    if (evidenceOut.isEmpty) return;
    File('$evidenceOut/facts.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('${_facts.join('\n')}\n');
  });

  for (final subject in _subjects) {
    for (final condition in _conditions) {
      for (final state in _State.values) {
        final name = '${subject.name}__${condition.name}__${state.name}';
        testWidgets(name, (tester) async {
          await _pumpEditor(tester, subject, condition, state);
          if (!await _drive(tester, state)) {
            _facts.add('$name: no such state');
            return;
          }
          await captureScene(tester, name);
        });
      }
    }
  }

  group('in the shell with the mini-player', () {
    for (final (scene, size, ratio, scale) in [
      ('s26_text1.0', s26UltraSize, s26UltraRatio, 1.0),
      ('s26_text1.3', s26UltraSize, s26UltraRatio, 1.3),
      ('s26_text2.0', s26UltraSize, s26UltraRatio, 2.0),
      ('w320_text1.3', const Size(320, 720), 3.0, 1.3),
    ]) {
      for (final (subjectSpec, state) in [
        (_subjects[0], _State.rest),
        (_subjects[0], _State.unsaved),
        (_releaseSubject, _State.rest),
        (_subjects[1], _State.rest),
        (_subjects[2], _State.rest),
      ]) {
        final name = 'shell_${subjectSpec.name}__${scene}__${state.name}';
        testWidgets(name, (tester) async {
          setDevice(tester, size: size, ratio: ratio);
          final art = BaselineArtworkFiles.ensure();
          final library = BaselineLibrary(art);
          final subject = subjectSpec.build();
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
          final styles = InMemoryProfileTitleStyleRepository(
            subjectSpec.stored,
          );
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
          navigatorKey.currentState!.push<void>(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ProfileTitleStylePage(repository: styles, subject: subject),
            ),
          );
          await settleArtwork(tester);
          await settleArtwork(tester);
          await _drive(tester, state);

          final mini = find.byType(SonusMiniPlayer);
          expect(mini, findsOneWidget, reason: name);
          final bottom = tester.getTopLeft(mini).dy;
          final save = tester.getRect(_key('title-style-save'));
          final preview = tester.getRect(_key('title-style-preview'));
          final listTop = tester.getTopLeft(_key('title-style-list')).dy;
          final firstRow = find.byKey(
            const ValueKey<String>('title-style-face-Sonus default'),
          );
          final row = firstRow.evaluate().isEmpty
              ? null
              : tester.getRect(firstRow);
          final rowShown =
              row != null && row.top >= listTop && row.bottom <= bottom;
          _facts.add(
            '$name: list ${listTop.toStringAsFixed(0)}-'
            '${bottom.toStringAsFixed(0)} dp '
            '(${(bottom - listTop).toStringAsFixed(0)} dp); first face row '
            '${rowShown ? 'WHOLE on the first screen' : 'NOT whole on the first screen'}',
          );
          _facts.add(
            '$name: mini-player top ${bottom.toStringAsFixed(0)} dp; Save '
            '${save.top.toStringAsFixed(0)}-${save.bottom.toStringAsFixed(0)} '
            '(${save.bottom <= bottom ? 'clear of' : 'UNDER'} the mini-player); '
            'preview ${preview.top.toStringAsFixed(0)}-'
            '${preview.bottom.toStringAsFixed(0)}',
          );
          await captureScene(tester, name);
        });
      }
    }
  });
}

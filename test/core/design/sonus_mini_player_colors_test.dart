// EXPR-1.5-ACCEPTANCE-CLOSURE (owner decision): the mini-player's part of
// the dock takes a restrained tint of the artwork's selected colour, Play
// or pause and the progress line take its accent, and the navigation row
// stays the theme's. Text keeps the theme's contrast on the tint, the
// accent keeps 3:1 or falls back to the theme, and High contrast, Low
// effects, greyscale artwork and the theme fallback behave as before.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_mini_player.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_mini_player_colors.dart';

/// Covers drawn as bands of flat colour: (colour, share of the height).
const Map<String, List<(Color, double)>> _covers = {
  'cool': [(Color(0xFF0D47A1), 0.6), (Color(0xFF42A5F5), 0.4)],
  'warm': [(Color(0xFFBF360C), 0.55), (Color(0xFFFFB74D), 0.45)],
  'cream_red': [
    (Color(0xFFE8DCC4), 0.46),
    (Color(0xFF8B6B4A), 0.28),
    (Color(0xFFC62828), 0.14),
    (Color(0xFF2E7D32), 0.12),
  ],
  'black_pink': [(Color(0xFF0A0A0A), 0.84), (Color(0xFFE91E63), 0.16)],
  'near_white': [(Color(0xFFF6F3EC), 0.86), (Color(0xFFB9B2A6), 0.14)],
  'greyscale': [
    (Color(0xFF2B2B2B), 0.4),
    (Color(0xFF8A8A8A), 0.35),
    (Color(0xFFDADADA), 0.25),
  ],
};

/// Covers with a colour of their own (the others have none to borrow).
const _colourful = {'cool', 'warm', 'cream_red', 'black_pink'};

const Map<String, SonusAppearanceSpec> _specs = {
  'default': SonusAppearanceSpec(),
  'monochrome': SonusAppearanceSpec(themeId: SonusThemeId.monochrome),
  'daylight': SonusAppearanceSpec(themeId: SonusThemeId.daylight),
  'high_contrast': SonusAppearanceSpec(highContrast: true),
  'low_effects': SonusAppearanceSpec(lowEffects: true),
};

Future<String> _draw(Directory dir, String file, String name) async {
  const size = 400.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  var top = 0.0;
  for (final (colour, share) in _covers[name]!) {
    canvas.drawRect(
      Rect.fromLTWH(0, top, size, size * share),
      Paint()..color = colour,
    );
    top += size * share;
  }
  final image = await recorder.endRecording().toImage(400, 400);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final out = File('${dir.path}/$file.png')
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
  return out.path;
}

Future<SonusThemeData> _tokens(WidgetTester tester, ThemeData theme) async {
  late SonusThemeData tokens;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) {
          tokens = SonusTheme.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return tokens;
}

void main() {
  late Directory dir;
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('sonus_mini_player_colours');
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  for (final MapEntry(key: specName, value: spec) in _specs.entries) {
    testWidgets('$specName: tint, Play or pause and progress for every cover '
        'keep their contrast', (tester) async {
      final theme = SonusThemeFactory.build(spec);
      final tokens = await _tokens(tester, theme);
      final colors = tokens.colors;
      final palette = SonusArtworkPalette();

      for (final cover in _covers.keys) {
        final artwork = await tester.runAsync(() async {
          final path = await _draw(dir, '${specName}_$cover', cover);
          return palette.colorsFor(path, brightness: theme.brightness);
        });
        final resolved = SonusMiniPlayerColors.resolve(
          tokens,
          artwork: artwork,
        );
        final ground = SonusMiniPlayerColors.dockGround(tokens);
        final reason = '$specName / $cover';

        expect(resolved.ground, ground, reason: reason);
        // Text and the Previous and Next icons on the tint.
        for (final text in [colors.textPrimary, colors.textSecondary]) {
          final required = SonusContrast.ratio(text, ground).clamp(1.0, 4.5);
          expect(
            SonusContrast.ratio(text, resolved.tint),
            greaterThanOrEqualTo(required),
            reason: reason,
          );
        }
        // Play or pause: the artwork's accent with at least 3:1 on the
        // tint and on the plain dock, or the theme's own playback colour.
        if (resolved.playAccent != colors.playbackControl) {
          expect(artwork, isNotNull, reason: reason);
          expect(resolved.playAccent, artwork!.accent, reason: reason);
          expect(
            SonusContrast.ratio(resolved.playAccent, resolved.tint),
            greaterThanOrEqualTo(3),
            reason: reason,
          );
          expect(
            SonusContrast.ratio(resolved.playAccent, ground),
            greaterThanOrEqualTo(3),
            reason: reason,
          );
          // The progress line shows the same artwork colour.
          expect(resolved.progress, resolved.playAccent, reason: reason);
        } else {
          expect(resolved.progress, colors.progressActive, reason: reason);
        }

        switch (specName) {
          case 'high_contrast':
            // No tint and the theme's colours, whatever the artwork.
            expect(resolved.isTinted, isFalse, reason: reason);
            expect(resolved.playAccent, colors.playbackControl);
          case _ when cover == 'greyscale':
            // No colour to borrow: the theme's fallback.
            expect(artwork, isNull, reason: reason);
            expect(resolved.isTinted, isFalse, reason: reason);
            expect(resolved.playAccent, colors.playbackControl);
          case 'default' || 'low_effects' when _colourful.contains(cover):
            // Expressive per-song colour.
            expect(resolved.isTinted, isTrue, reason: reason);
            expect(resolved.strength, greaterThan(0.1), reason: reason);
            expect(
              resolved.playAccent,
              isNot(colors.playbackControl),
              reason: reason,
            );
        }
        // Low effects keeps the tint but draws it flat.
        if (specName == 'default') expect(resolved.flat, isFalse);
        if (specName == 'low_effects') expect(resolved.flat, isTrue);
      }
    });
  }

  testWidgets('no artwork: the plain dock and the theme colours', (
    tester,
  ) async {
    final tokens = await _tokens(
      tester,
      SonusThemeFactory.build(const SonusAppearanceSpec()),
    );
    expect(
      SonusMiniPlayerColors.resolve(tokens),
      SonusMiniPlayerColors.theme(tokens),
    );
    expect(SonusMiniPlayerColors.resolve(tokens).isTinted, isFalse);
  });

  group('in the dock', () {
    const artwork = SonusArtworkColors(
      accent: Color(0xFFFF8A65),
      container: Color(0xFF7A2E14),
    );

    Future<void> pump(
      WidgetTester tester, {
      SonusAppearanceSpec spec = const SonusAppearanceSpec(),
      required String? path,
      SonusArtworkPalette? palette,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(spec),
          home: Scaffold(
            body: Center(
              child: SonusMiniPlayerColorsBuilder(
                artworkPath: path,
                palette: palette,
                builder: (context, colors) => Text(
                  '${colors.tint.toARGB32()}',
                  key: const ValueKey<String>('tint'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    String tint(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey<String>('tint'))).data!;

    testWidgets('a new track keeps the previous colours until its own '
        'arrive (no flicker)', (tester) async {
      final second = Completer<SonusArtworkColors?>();
      final palette = _FakePalette({
        '/a.png': Future.value(artwork),
        '/b.png': second.future,
      });
      await pump(tester, path: '/a.png', palette: palette);
      await tester.pumpAndSettle();
      final first = tint(tester);

      await pump(tester, path: '/b.png', palette: palette);
      await tester.pumpAndSettle();
      expect(tint(tester), first);

      second.complete(
        const SonusArtworkColors(
          accent: Color(0xFF64B5F6),
          container: Color(0xFF0D3A6B),
        ),
      );
      await tester.pumpAndSettle();
      expect(tint(tester), isNot(first));
    });

    for (final (name, spec, tinted) in const [
      ('default', SonusAppearanceSpec(), true),
      ('Low effects', SonusAppearanceSpec(lowEffects: true), true),
      ('High contrast', SonusAppearanceSpec(highContrast: true), false),
    ]) {
      testWidgets(
        '$name: the embedded mini-player ${tinted ? 'draws' : 'has no'} '
        'tint; Play or pause and progress use the resolved colours',
        (tester) async {
          final theme = SonusThemeFactory.build(spec);
          final path = (await tester.runAsync(() async {
            final path = await _draw(
              dir,
              'dock_${name.replaceAll(' ', '_')}',
              'warm',
            );
            await SonusArtworkPalette.shared.colorsFor(
              path,
              brightness: theme.brightness,
            );
            return path;
          }))!;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 380,
                    child: SonusMiniPlayer(
                      title: 'Song',
                      artist: 'Artist',
                      isPlaying: false,
                      embedded: true,
                      progress: 0.4,
                      artworkPath: path,
                      artwork: const SizedBox.square(dimension: 44),
                    ),
                  ),
                ),
              ),
            ),
          );
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 30)),
            );
            await tester.pumpAndSettle();
          }
          final element = tester.element(
            find.byKey(const ValueKey<String>('sonus-mini-player-play-pause')),
          );
          final colours = await tester.runAsync(
            () => SonusArtworkPalette.shared.colorsFor(
              path,
              brightness: theme.brightness,
            ),
          );
          final expected = SonusMiniPlayerColors.resolve(
            SonusTheme.of(element),
            artwork: colours,
          );
          expect(expected.isTinted, tinted);
          expect(
            find.byKey(const ValueKey<String>('sonus-mini-player-tint')),
            tinted ? findsOneWidget : findsNothing,
          );
          final play = tester.widget<IconButton>(
            find.byKey(const ValueKey<String>('sonus-mini-player-play-pause')),
          );
          expect(play.color, expected.playAccent);
          final progress = tester.widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          );
          expect(progress.color, expected.progress);
        },
      );
    }

    testWidgets('the embedded bar paints no tint without artwork', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 380,
                child: SonusMiniPlayer(
                  title: 'Song',
                  artist: 'Artist',
                  isPlaying: false,
                  embedded: true,
                  progress: 0.4,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sonus-mini-player-tint')),
        findsNothing,
      );
      final play = tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('sonus-mini-player-play-pause')),
      );
      final tokens = SonusTheme.of(
        tester.element(
          find.byKey(const ValueKey<String>('sonus-mini-player-play-pause')),
        ),
      );
      expect(play.color, tokens.colors.playbackControl);
    });
  });
}

class _FakePalette extends SonusArtworkPalette {
  _FakePalette(this.colours);

  final Map<String?, Future<SonusArtworkColors?>> colours;

  @override
  Future<SonusArtworkColors?> colorsFor(
    String? artworkPath, {
    required Brightness brightness,
  }) => colours[artworkPath] ?? Future.value();
}

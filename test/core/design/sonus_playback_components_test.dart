import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_definition.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_lyrics_view.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_now_playing_view.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_playback_controls.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_playback_progress.dart';

// SN-48E: playback presentation components. Fictional values only.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = const Size(411, 900),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(spec),
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: app!,
        ),
        home: Scaffold(body: child),
      ),
    );
    await tester.pump();
  }

  const minute = Duration(minutes: 4);

  group('SonusPlaybackProgress', () {
    Widget progress({
      Duration position = const Duration(minutes: 1),
      Duration? duration = minute,
      ValueChanged<Duration>? onSeek,
      SonusProgressStyle? style,
    }) => Padding(
      padding: const EdgeInsets.all(20),
      child: SonusPlaybackProgress(
        position: position,
        duration: duration,
        onSeek: onSeek,
        style: style,
      ),
    );

    Finder track() => find.byType(CustomPaint).last;

    testWidgets('tapping seeks to that point of the song', (tester) async {
      Duration? sought;
      await pump(tester, progress(onSeek: (value) => sought = value));

      final rect = tester.getRect(track());
      await tester.tapAt(Offset(rect.left + rect.width * 0.75, rect.center.dy));

      expect(
        sought!.inMilliseconds,
        closeTo(minute.inMilliseconds * 0.75, 2000),
      );
    });

    testWidgets('dragging previews, then seeks once on release', (
      tester,
    ) async {
      final sought = <Duration>[];
      await pump(tester, progress(onSeek: sought.add));

      final rect = tester.getRect(track());
      final gesture = await tester.startGesture(
        Offset(rect.left + rect.width * 0.2, rect.center.dy),
      );
      await gesture.moveBy(Offset(rect.width * 0.3, 0));
      await tester.pump();
      expect(sought, isEmpty);
      await gesture.up();

      expect(sought, hasLength(1));
      expect(
        sought.single.inMilliseconds,
        closeTo(minute.inMilliseconds * 0.5, 4000),
      );
    });

    testWidgets('arrow keys step by five seconds', (tester) async {
      Duration? sought;
      await pump(tester, progress(onSeek: (value) => sought = value));

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);

      expect(sought, const Duration(minutes: 1, seconds: 5));
    });

    testWidgets('screen readers get a slider with step actions', (
      tester,
    ) async {
      Duration? sought;
      final handle = tester.ensureSemantics();
      await pump(tester, progress(onSeek: (value) => sought = value));

      final node = tester.getSemantics(find.byType(SonusPlaybackProgress));
      expect(node.flagsCollection.isSlider, isTrue);
      expect(node.value, '1 minute 0 seconds of 4 minutes 0 seconds');

      tester.semantics.decrease(find.semantics.byLabel('Playback position'));
      expect(sought, const Duration(seconds: 55));
      handle.dispose();
    });

    testWidgets('unknown length reads --:-- and cannot seek', (tester) async {
      var seeks = 0;
      await pump(tester, progress(duration: null, onSeek: (_) => seeks++));

      expect(find.text('--:--'), findsOneWidget);
      await tester.tap(track());
      expect(seeks, 0);
    });

    testWidgets('never animates by itself', (tester) async {
      await pump(tester, progress());
      await tester.pump(const Duration(seconds: 1));

      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    test('equal inputs never repaint', () {
      const painter = SonusProgressPainter(
        style: SonusProgressStyle.sprayWave,
        fraction: 0.4,
        active: Colors.red,
        inactive: Colors.grey,
        thumb: Colors.red,
        gradients: true,
        known: true,
      );
      expect(painter.shouldRepaint(painter), isFalse);
    });

    for (final style in SonusProgressStyle.values) {
      testWidgets('${style.name} paints at 320dp and 2x', (tester) async {
        await pump(
          tester,
          progress(style: style, onSeek: (_) {}),
          size: const Size(320, 400),
          textScale: 2,
        );

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('follows the theme treatment by default', (tester) async {
      await pump(
        tester,
        progress(),
        spec: const SonusAppearanceSpec(themeId: SonusThemeId.kickflip),
      );

      final paint = tester.widget<CustomPaint>(track());
      expect(
        (paint.painter! as SonusProgressPainter).style,
        SonusProgressStyle.tapeStrip,
      );
    });
  });

  group('SonusPlaybackControls', () {
    testWidgets('each button runs its action and says what it does', (
      tester,
    ) async {
      final calls = <String>[];
      await pump(
        tester,
        SonusPlaybackControls(
          isPlaying: true,
          shuffleEnabled: true,
          repeat: SonusRepeatDisplay.one,
          onPlayPause: () => calls.add('play'),
          onPrevious: () => calls.add('previous'),
          onNext: () => calls.add('next'),
          onToggleShuffle: () => calls.add('shuffle'),
          onCycleRepeat: () => calls.add('repeat'),
        ),
      );

      for (final tooltip in [
        'Pause',
        'Previous',
        'Next',
        'Shuffle on',
        'Repeat one',
      ]) {
        await tester.tap(find.byTooltip(tooltip));
      }
      expect(calls, ['play', 'previous', 'next', 'shuffle', 'repeat']);
    });

    testWidgets('loading disables play and shows progress', (tester) async {
      await pump(
        tester,
        SonusPlaybackControls(
          isPlaying: false,
          isLoading: true,
          onPlayPause: () {},
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final button = tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('sonus-play-pause-button')),
      );
      expect(button.onPressed, isNull);
    });
  });

  group('SonusNowPlayingView', () {
    Widget view({
      VoidCallback? onQueue,
      VoidCallback? onLyrics,
      SonusNowPlayingArtworkTones? tones,
    }) => SonusNowPlayingView(
      title: 'An Exceptionally Long Fixture Song Title That Has To Wrap',
      artist: 'The Extraordinarily Long Fixture Ensemble',
      album: 'Fixture Album (Deluxe Edition)',
      artworkPath: '/art/cover.png',
      artworkPalette: _FakePalette(),
      position: const Duration(minutes: 1),
      duration: minute,
      isPlaying: true,
      onSeek: (_) {},
      onPlayPause: () {},
      onPrevious: () {},
      onNext: () {},
      onOpenQueue: onQueue,
      onOpenLyrics: onLyrics,
      artworkTones: tones,
    );

    // A square cover whose top is plain (sky, a gradient): no detail.
    const plainTop = SonusNowPlayingArtworkTones(
      aspect: 1,
      brightest: [Color(0xFF808080)],
      top: Color(0xFF808080),
      foot: Color(0xFF808080),
      detail: [0.01, 0.01, 0.01, 0.01, 0.01, 0.01, 0.01, 0.01, 0.01, 0.01],
    );

    for (final id in SonusThemeId.values) {
      testWidgets('${id.label} fits 320dp at 2x text', (tester) async {
        await pump(
          tester,
          view(),
          spec: SonusAppearanceSpec(themeId: id),
          size: const Size(320, 700),
          textScale: 2,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }

    for (final level in SonusDecorationIntensity.values) {
      testWidgets('Decoration ${level.label} renders cleanly', (tester) async {
        await pump(
          tester,
          view(),
          spec: SonusAppearanceSpec(decoration: level),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('queue and lyrics open from the view', (tester) async {
      final opened = <String>[];
      await pump(
        tester,
        view(
          onQueue: () => opened.add('queue'),
          onLyrics: () => opened.add('lyrics'),
        ),
        size: const Size(411, 1400),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('sonus-now-playing-queue')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sonus-now-playing-lyrics')),
      );
      expect(opened, ['queue', 'lyrics']);
    });

    // Q2: the narrow layout sized its artwork without the details below it
    // or the bottom inset, so on ordinary phones the page scrolled by a few
    // pixels. It now scrolls only when the content cannot fit.
    Widget withInsets(Widget child) => Builder(
      builder: (context) => MediaQuery(
        // A clear app bar over the view and a gesture-navigation bar.
        data: MediaQuery.of(
          context,
        ).copyWith(padding: const EdgeInsets.only(top: 80, bottom: 24)),
        child: child,
      ),
    );

    ScrollPosition scrollOf(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('sonus-now-playing-top-fade'),
            ),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    for (final size in const [
      Size(360, 800),
      Size(384, 854),
      Size(393, 852),
      Size(412, 915),
    ]) {
      testWidgets('does not scroll on a ${size.width.toInt()}x'
          '${size.height.toInt()} phone at normal text size', (tester) async {
        await pump(tester, withInsets(view()), size: size);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(scrollOf(tester).maxScrollExtent, 0);
        // Everything is on screen without scrolling.
        final lyrics = tester.getRect(
          find.byKey(const ValueKey<String>('sonus-now-playing-lyrics')),
        );
        expect(lyrics.bottom, lessThanOrEqualTo(size.height));
      });
    }

    // EXPR-1.5-ACCEPTANCE-CLOSURE: the artwork is the screen. It keeps a
    // floor (the details scroll below it) rather than shrinking to a
    // thumbnail, and narrows rather than cropping more than its edges.
    testWidgets('still scrolls, with every control reachable, at 320dp and '
        '2x text; the artwork keeps its floor', (tester) async {
      final opened = <String>[];
      await pump(
        tester,
        withInsets(
          view(
            onQueue: () => opened.add('queue'),
            onLyrics: () => opened.add('lyrics'),
            tones: plainTop,
          ),
        ),
        size: const Size(320, 640),
        textScale: 2,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(scrollOf(tester).maxScrollExtent, greaterThan(0));
      final art = tester.getRect(
        find.byKey(const ValueKey<String>('sonus-now-playing-artwork')),
      );
      expect(art.top, 0, reason: 'a plain top: from the top edge');
      expect(art.height, greaterThanOrEqualTo(200));
      expect(
        art.width,
        closeTo(art.height, 0.01),
        reason: 'whole: narrowed, never cropped',
      );

      final lyrics = find.byKey(
        const ValueKey<String>('sonus-now-playing-lyrics'),
      );
      await tester.ensureVisible(lyrics);
      await tester.pumpAndSettle();
      await tester.tap(lyrics);
      expect(opened, ['lyrics']);
    });

    testWidgets('a square cover runs the full width from the top edge, and '
        'grows into a tall screen by at most its sides', (tester) async {
      const size = Size(411, 1400);
      await pump(tester, withInsets(view(tones: plainTop)), size: size);
      await tester.pumpAndSettle();

      final art = tester.getRect(
        find.byKey(const ValueKey<String>('sonus-now-playing-artwork')),
      );
      expect(art.left, 0);
      expect(art.top, 0);
      expect(art.width, size.width);
      expect(art.height, greaterThanOrEqualTo(size.width));
      expect(
        art.height,
        lessThanOrEqualTo(
          size.width / (1 - RenderNowPlayingStage.maxGrowthCrop) + 0.01,
        ),
      );
      expect(scrollOf(tester).maxScrollExtent, 0);
    });

    testWidgets('wide screens place the artwork beside the controls', (
      tester,
    ) async {
      await pump(tester, view(), size: const Size(1000, 600));
      await tester.pumpAndSettle();

      // The cover itself (B6: the backdrop behind it is an image too).
      final art = tester.getRect(
        find.byKey(const ValueKey<String>('sonus-now-playing-artwork')),
      );
      final title = tester.getRect(
        find.byKey(const ValueKey<String>('sonus-now-playing-title')),
      );
      expect(title.left, greaterThan(art.right));
    });

    // EXPR-1.5-ACCEPTANCE item 12 (Now Playing V2), and the closure review:
    // the artwork as the screen.
    group('V2 artwork environment', () {
      final environment = find.byKey(
        const ValueKey<String>('sonus-now-playing-environment'),
      );
      final topScrim = find.byKey(
        const ValueKey<String>('sonus-now-playing-top-scrim'),
      );
      RenderNowPlayingStage stage(WidgetTester tester) => tester
          .allRenderObjects
          .whereType<RenderNowPlayingStage>()
          .toSet()
          .single;

      testWidgets('the artwork is the screen: below Close and More while '
          'its top is unknown, with no frame; its continuation fills the '
          'screen and the title sits where it dissolves', (tester) async {
        const size = Size(384, 832);
        await pump(tester, withInsets(view()), size: size);
        await tester.pumpAndSettle();

        expect(environment, findsOneWidget);
        expect(topScrim, findsOneWidget);
        final field = tester.getRect(environment);
        expect(field, Offset.zero & size, reason: 'the whole screen');

        final art = tester.getRect(
          find.byKey(const ValueKey<String>('sonus-now-playing-artwork')),
        );
        // Tones unknown here: the top counts as content, so the picture
        // starts below Close and More (80 dp here), never under them.
        expect(art.top, 80, reason: 'below Close and More');
        // Three lines of title and two of artist here, below the
        // controls: the whole square narrows (to about 82%) rather than
        // being cropped or pushing the controls off screen; it stays
        // centred.
        expect(art.width, greaterThan(size.width * 0.8));
        expect(art.width, closeTo(art.height, 0.01));
        expect(scrollOf(tester).maxScrollExtent, 0);
        expect(art.center.dx, closeTo(size.width / 2, 0.01));
        // No card: no frame, corner or shadow around the picture.
        expect(
          find.ancestor(
            of: find.byKey(const ValueKey<String>('sonus-now-playing-artwork')),
            matching: find.byType(ClipRRect),
          ),
          findsNothing,
        );

        final geometry = stage(tester).laidOut!;
        final title = tester.getRect(
          find.byKey(const ValueKey<String>('sonus-now-playing-title')),
        );
        // The picture ends in a thin feather at its foot; the title
        // begins below it, over the continuation.
        expect(geometry.textTop, closeTo(title.top, 0.01));
        expect(geometry.fadeEnd, closeTo(art.bottom, 0.01));
        expect(geometry.fadeStart, lessThan(geometry.fadeEnd));
        expect(title.top, greaterThanOrEqualTo(art.bottom));
        expect(geometry.scrimStart, greaterThanOrEqualTo(art.bottom - 0.01));
        // The scrim is whole from the title down, and no stronger than
        // text on the brightest cover needs (tones unknown here).
        expect(
          geometry.scrim,
          closeTo(
            NowPlayingStageContrast.scrimFor(
              NowPlayingStageContrast.text,
              minText:
                  SonusNowPlayingView.minTextContrast +
                  NowPlayingStageContrast.roundingMargin,
            ),
            1e-9,
          ),
        );
        expect(geometry.scrimStart, lessThan(geometry.textTop));
        expect(stage(tester).mode, NowPlayingStageMode.soft);
      });

      testWidgets('the scrim follows the cover: none for a dark one, more '
          'for a bright one', (tester) async {
        SonusNowPlayingView toned(Color colour) => SonusNowPlayingView(
          title: 'Fixture',
          artist: 'Fixture Artist',
          artworkPath: '/art/cover.png',
          artworkPalette: _FakePalette(),
          position: Duration.zero,
          duration: minute,
          isPlaying: false,
          artworkTones: SonusNowPlayingArtworkTones(
            aspect: 1,
            brightest: List.filled(20, colour),
            top: colour,
            foot: colour,
          ),
        );

        await pump(tester, withInsets(toned(const Color(0xFF141018))));
        await tester.pumpAndSettle();
        expect(stage(tester).laidOut!.scrim, 0);

        await pump(tester, withInsets(toned(const Color(0xFFF2EEE8))));
        await tester.pumpAndSettle();
        final bright = stage(tester).laidOut!.scrim;
        expect(bright, greaterThan(0.3));
        // A scrim, not a wash: the continuation still shows through.
        expect(bright, lessThan(0.75));
      });

      testWidgets('a wide cover keeps its own shape, full width, with its '
          'continuation above and below it', (tester) async {
        await pump(
          tester,
          withInsets(
            SonusNowPlayingView(
              title: 'Fixture',
              artist: 'Fixture Artist',
              artworkPath: '/art/cover.png',
              artworkPalette: _FakePalette(),
              position: Duration.zero,
              duration: minute,
              isPlaying: false,
              artworkTones: const SonusNowPlayingArtworkTones(
                aspect: 16 / 9,
                brightest: [Color(0xFF808080)],
                top: Color(0xFF808080),
                foot: Color(0xFF808080),
              ),
            ),
          ),
          size: const Size(384, 832),
        );
        await tester.pumpAndSettle();

        final art = tester.getRect(
          find.byKey(const ValueKey<String>('sonus-now-playing-artwork')),
        );
        expect(art.width, 384);
        expect(art.height, closeTo(384 * 9 / 16, 0.01));
        expect(art.top, greaterThan(0), reason: 'continuation above');
        final title = tester.getRect(
          find.byKey(const ValueKey<String>('sonus-now-playing-title')),
        );
        expect(title.top, greaterThan(art.bottom), reason: 'and below');
      });

      // Closure follow-up: no artwork content is lost. Every shape is
      // whole (no crop top or foot), its foot feather at most 8%, and the
      // scrim and text strictly below the picture.
      for (final (shape, aspect) in const [
        ('square', 1.0),
        ('portrait 2:3', 2 / 3),
        ('poster 9:16', 9 / 16),
        ('wide 16:9', 16 / 9),
      ]) {
        for (final content in const [false, true]) {
          testWidgets('$shape${content ? ' with content at its edges' : ''}: '
              'whole, foot feather at most 8%, scrim and text below its '
              'foot, everything on screen', (tester) async {
            await pump(
              tester,
              withInsets(
                SonusNowPlayingView(
                  title: 'Fixture',
                  artist: 'Fixture Artist',
                  artworkPath: '/art/cover-$aspect.png',
                  artworkPalette: _FakePalette(),
                  position: Duration.zero,
                  duration: minute,
                  isPlaying: false,
                  onOpenQueue: () {},
                  artworkTones: SonusNowPlayingArtworkTones(
                    aspect: aspect,
                    brightest: const [Color(0xFF808080)],
                    top: const Color(0xFF808080),
                    foot: const Color(0xFF808080),
                    detail: List.filled(20, content ? 0.3 : 0.01),
                  ),
                ),
              ),
              size: const Size(384, 832),
            );
            await tester.pumpAndSettle();

            final geometry = stage(tester).laidOut!;
            final visible = geometry.visible;
            final picture = geometry.picture;
            // Never cropped top or foot (a square may lose a few percent
            // of its sides as it grows).
            expect(picture.top, closeTo(visible.top, 0.01));
            expect(picture.bottom, closeTo(visible.bottom, 0.01));
            expect(
              visible.width / picture.width,
              greaterThanOrEqualTo(1 - RenderNowPlayingStage.maxGrowthCrop),
            );
            expect(geometry.fadeEnd, closeTo(visible.bottom, 0.01));
            final feather = geometry.fadeEnd - geometry.fadeStart;
            expect(feather / visible.height, lessThanOrEqualTo(0.08));
            if (content) {
              expect(feather / visible.height, lessThanOrEqualTo(0.02));
            }
            expect(geometry.topFade / visible.height, lessThanOrEqualTo(0.08));
            expect(
              geometry.scrimStart,
              greaterThanOrEqualTo(visible.bottom - 0.01),
            );
            expect(geometry.textTop, greaterThanOrEqualTo(visible.bottom));
            if (content) {
              expect(
                visible.top,
                greaterThanOrEqualTo(80),
                reason:
                    'a picture with lettering at its top starts below '
                    'Close and More',
              );
            } else if (aspect < RenderNowPlayingStage.wideAspect) {
              expect(
                visible.top,
                0,
                reason: 'a plain top stays full bleed, behind the status bar',
              );
            }
            expect(scrollOf(tester).maxScrollExtent, 0);
            final queue = tester.getRect(
              find.byKey(const ValueKey<String>('sonus-now-playing-queue')),
            );
            expect(queue.bottom, lessThanOrEqualTo(832));
          });
        }
      }

      for (final (name, spec, mode) in const [
        (
          'High contrast',
          SonusAppearanceSpec(highContrast: true),
          NowPlayingStageMode.solid,
        ),
        (
          'Low effects',
          SonusAppearanceSpec(lowEffects: true),
          NowPlayingStageMode.flat,
        ),
        (
          'Decoration Off',
          SonusAppearanceSpec(decoration: SonusDecorationIntensity.off),
          NowPlayingStageMode.flat,
        ),
      ]) {
        testWidgets('$name: the artwork stays the screen, its continuation '
            'a static gradient with no blur', (tester) async {
          await pump(tester, view(), spec: spec);
          await tester.pumpAndSettle();

          expect(environment, findsOneWidget);
          expect(topScrim, findsOneWidget);
          expect(stage(tester).mode, mode);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);
          if (mode == NowPlayingStageMode.solid) {
            expect(stage(tester).laidOut!.scrim, 1, reason: 'solid ground');
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('no artwork, no extension', (tester) async {
        await pump(
          tester,
          const SonusNowPlayingView(
            title: 'Fixture',
            artist: 'Fixture Artist',
            position: Duration.zero,
            duration: minute,
            isPlaying: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(environment, findsNothing);
      });

      testWidgets('High contrast borders the cover and Queue and Lyrics', (
        tester,
      ) async {
        await pump(
          tester,
          view(onQueue: () {}, onLyrics: () {}),
          spec: const SonusAppearanceSpec(highContrast: true),
        );
        await tester.pumpAndSettle();

        for (final name in ['queue', 'lyrics']) {
          final button = tester.widget<TextButton>(
            find.byKey(ValueKey<String>('sonus-now-playing-$name')),
          );
          final shape =
              button.style!.shape!.resolve(<WidgetState>{})! as StadiumBorder;
          expect(shape.side.style, BorderStyle.solid, reason: name);
          expect(
            button.style!.backgroundColor!.resolve(<WidgetState>{})!.a,
            1,
            reason: '$name is opaque',
          );
        }
      });
    });

    testWidgets('Queue and Lyrics are compact: 48dp tall, quieter than the '
        'transport', (tester) async {
      await pump(tester, view(onQueue: () {}, onLyrics: () {}));
      await tester.pumpAndSettle();

      final play = tester.getSize(
        find.byKey(const ValueKey<String>('sonus-play-pause-button')),
      );
      for (final name in ['queue', 'lyrics']) {
        final size = tester.getSize(
          find.byKey(ValueKey<String>('sonus-now-playing-$name')),
        );
        expect(size.height, 48, reason: name);
        expect(size.height, lessThan(play.height), reason: name);
        final button = tester.widget<TextButton>(
          find.byKey(ValueKey<String>('sonus-now-playing-$name')),
        );
        // No filled capsule competing with the play button.
        expect(
          button.style!.backgroundColor?.resolve(<WidgetState>{}),
          isNull,
          reason: name,
        );
      }
    });

    testWidgets('without lyrics, Lyrics is gone and Queue keeps its place', (
      tester,
    ) async {
      Widget withLyrics(bool show) => SonusNowPlayingView(
        title: 'Fixture',
        artist: 'Fixture Artist',
        position: Duration.zero,
        duration: minute,
        isPlaying: false,
        onOpenQueue: () {},
        onOpenLyrics: () {},
        showLyrics: show,
      );
      final queue = find.byKey(
        const ValueKey<String>('sonus-now-playing-queue'),
      );
      final lyrics = find.byKey(
        const ValueKey<String>('sonus-now-playing-lyrics'),
      );

      await pump(tester, withLyrics(true));
      await tester.pumpAndSettle();
      expect(lyrics, findsOneWidget);
      final withRect = tester.getRect(queue);

      await pump(tester, withLyrics(false));
      await tester.pumpAndSettle();
      expect(lyrics, findsNothing);
      expect(find.text('Lyrics'), findsNothing);
      expect(tester.getRect(queue), withRect);
    });
  });

  group('SonusLyricsView', () {
    final synced = [
      for (var i = 0; i < 30; i++)
        SonusLyricLine(
          text: 'Fixture line $i',
          start: Duration(seconds: i * 4),
        ),
    ];

    testWidgets('highlights the line now playing', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        SonusLyricsView(lines: synced, position: const Duration(seconds: 9)),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .getSemantics(find.text('Fixture line 2'))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(
        tester
            .getSemantics(find.text('Fixture line 1'))
            .flagsCollection
            .isSelected,
        isNot(Tristate.isTrue),
      );
      handle.dispose();
    });

    testWidgets('tapping a line seeks to its time', (tester) async {
      Duration? sought;
      await pump(
        tester,
        SonusLyricsView(
          lines: synced,
          position: Duration.zero,
          onSeek: (value) => sought = value,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Fixture line 3'));
      expect(sought, const Duration(seconds: 12));
    });

    testWidgets('scrolling by hand pauses following until resumed', (
      tester,
    ) async {
      await pump(
        tester,
        SonusLyricsView(lines: synced, position: Duration.zero),
        size: const Size(411, 600),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sonus-lyrics-resume')),
        findsNothing,
      );

      await tester.drag(find.text('Fixture line 2'), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sonus-lyrics-resume')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('sonus-lyrics-resume')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sonus-lyrics-resume')),
        findsNothing,
      );
    });

    testWidgets('unsynchronised lyrics show plainly, missing ones explain', (
      tester,
    ) async {
      await pump(
        tester,
        const SonusLyricsView(
          lines: [SonusLyricLine(text: 'Plain fixture line')],
          position: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Plain fixture line'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('sonus-lyrics-resume')),
        findsNothing,
      );

      await pump(
        tester,
        const SonusLyricsView(lines: [], position: Duration.zero),
      );
      expect(find.text('No lyrics for this song'), findsOneWidget);
    });

    testWidgets('lines with no time stay in place among synced lines: never '
        'current, never tappable (AutoLyrics, owner decision 2026-12-14)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      Duration? sought;
      const mixed = [
        SonusLyricLine(text: '[Verse 1]'),
        SonusLyricLine(text: 'Timed one', start: Duration(seconds: 4)),
        SonusLyricLine(text: 'Untimed middle'),
        SonusLyricLine(text: 'Timed two', start: Duration(seconds: 12)),
      ];
      await pump(
        tester,
        SonusLyricsView(
          lines: mixed,
          position: const Duration(seconds: 9),
          onSeek: (value) => sought = value,
        ),
      );
      await tester.pumpAndSettle();

      for (final line in mixed) {
        expect(find.text(line.text), findsOneWidget);
      }
      // The current line is the last timed line that has started.
      expect(
        tester.getSemantics(find.text('Timed one')).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(
        tester
            .getSemantics(find.text('Untimed middle'))
            .flagsCollection
            .isSelected,
        isNot(Tristate.isTrue),
      );

      await tester.tap(find.text('Untimed middle'));
      expect(sought, isNull);
      await tester.tap(find.text('Timed two'));
      expect(sought, const Duration(seconds: 12));
      handle.dispose();
    });

    testWidgets('fits 320dp at 2x text', (tester) async {
      await pump(
        tester,
        SonusLyricsView(lines: synced, position: const Duration(seconds: 30)),
        size: const Size(320, 600),
        textScale: 2,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}

class _FakePalette extends SonusArtworkPalette {
  @override
  Future<SonusArtworkColors?> colorsFor(
    String? artworkPath, {
    required Brightness brightness,
  }) async => const SonusArtworkColors(
    accent: Color(0xFFFF8A80),
    container: Color(0xFF8C1D18),
  );
}

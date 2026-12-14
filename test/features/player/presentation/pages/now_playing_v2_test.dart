import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_now_playing_view.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/models/track_lyrics.dart';
import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';
import 'package:sonus_next/features/player/domain/models/editable_lyrics.dart';
import 'package:sonus_next/features/player/domain/repositories/lyrics_editing_repository.dart';
import 'package:sonus_next/features/player/domain/repositories/track_lyrics_repository.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/player/presentation/pages/now_playing_page.dart';

import '../../../../support/device_layout.dart';
import '../../../../visual_baselines/support/baseline_app.dart'
    show settleArtwork;
import '../../../../visual_evidence/support/now_playing_photo_art.dart';
import '../../../../visual_lab/support/lab_shaped_artwork.dart';
import '../../../shell/presentation/widgets/shell_playback_slot_test.dart'
    as shell;

// EXPR-1.5-ACCEPTANCE item 12: Now Playing V2 on the real page. Lyrics
// shows only for songs that have lyrics, no badge appears without metadata
// behind it, and 2x text never overflows on the S26 Ultra or a 360x780
// phone. Close, swipe, seek and Queue/Lyrics opening keep their own tests
// (now_playing_immersive_test.dart, shell_playback_slot_test.dart).
class _Lyrics implements TrackLyricsRepository {
  _Lyrics(this.lyrics);

  final TrackLyrics? lyrics;

  @override
  Future<TrackLyrics?> getBySongId(String songId) async => lyrics;
}

// Lyrics can be saved (App Update 1.7, L3); nothing here saves.
class _Editing implements LyricsEditingRepository {
  @override
  Future<EditableLyrics> read(String songId) => throw UnimplementedError();

  @override
  Future<void> saveText(String songId, LyricsTextKind kind, String? text) =>
      throw UnimplementedError();

  @override
  Future<void> setOffset(String songId, Duration offset) =>
      throw UnimplementedError();
}

void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  setUpAll(loadRealRoboto);

  Future<shell.FakePlaybackEngine> pumpPage(
    WidgetTester tester, {
    TrackLyricsRepository? lyrics,
    LyricsEditingRepository? editing,
    Size size = s26UltraSize,
    double textScale = 1,
    PlaybackTrack track = shell.track1,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Key? captureKey,
    double ratio = s26UltraRatio,
  }) async {
    setDevice(tester, size: size, ratio: ratio);
    final engine = shell.FakePlaybackEngine(
      initialState: PlaybackState(
        queue: PlaybackQueue(tracks: [track], currentIndex: 0),
        status: PlaybackStatus.paused,
        duration: const Duration(minutes: 3),
        position: const Duration(minutes: 1),
      ),
    );
    addTearDown(engine.dispose);
    final coordinator = PlaybackCoordinator(engine: engine);
    final lyricsController = lyrics == null
        ? null
        : LyricsController(
            playbackCoordinator: coordinator,
            repository: lyrics,
          );
    if (lyricsController != null) addTearDown(lyricsController.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<PlaybackStateController>.value(
            value: PlaybackStateController(coordinator: coordinator),
          ),
          ChangeNotifierProvider<LyricsController?>.value(
            value: lyricsController,
          ),
          Provider<LyricsEditingRepository?>.value(value: editing),
        ],
        child: MaterialApp(
          theme: withRealRoboto(SonusThemeFactory.build(spec)),
          builder: (context, child) => RepaintBoundary(
            key: captureKey,
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
          home: const NowPlayingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return engine;
  }

  group('Lyrics availability', () {
    testWidgets('a song with lyrics shows Lyrics beside Queue', (tester) async {
      await pumpPage(
        tester,
        lyrics: _Lyrics(
          const TrackLyrics(songId: 'song-1', plainText: 'A line'),
        ),
      );

      expect(key('now-playing-lyrics'), findsOneWidget);
      expect(key('now-playing-queue'), findsOneWidget);
    });

    testWidgets('a song without lyrics shows only Queue', (tester) async {
      await pumpPage(tester, lyrics: _Lyrics(null));

      expect(key('now-playing-lyrics'), findsNothing);
      expect(find.text('Lyrics'), findsNothing);
      expect(key('now-playing-queue'), findsOneWidget);
    });

    testWidgets('empty lyrics count as none', (tester) async {
      await pumpPage(
        tester,
        lyrics: _Lyrics(const TrackLyrics(songId: 'song-1', plainText: ' ')),
      );

      expect(key('now-playing-lyrics'), findsNothing);
    });

    // App Update 1.7 (L3): where lyrics can be saved, a song without them
    // keeps Lyrics, and its empty state offers ways to add them.
    testWidgets('where lyrics can be saved, a song without them keeps Lyrics', (
      tester,
    ) async {
      await pumpPage(tester, lyrics: _Lyrics(null), editing: _Editing());

      expect(key('now-playing-lyrics'), findsOneWidget);
      expect(key('now-playing-queue'), findsOneWidget);

      await tester.tap(key('now-playing-lyrics'));
      await tester.pumpAndSettle();

      expect(key('lyrics-empty'), findsOneWidget);
      expect(find.text('Import from file'), findsOneWidget);
      expect(find.text('Add lyrics'), findsOneWidget);
    });

    testWidgets('where lyrics can be saved, empty lyrics keep Lyrics too', (
      tester,
    ) async {
      await pumpPage(
        tester,
        lyrics: _Lyrics(const TrackLyrics(songId: 'song-1', plainText: ' ')),
        editing: _Editing(),
      );

      expect(key('now-playing-lyrics'), findsOneWidget);
    });
  });

  testWidgets('Queue and Lyrics are named buttons for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPage(
      tester,
      lyrics: _Lyrics(const TrackLyrics(songId: 'song-1', plainText: 'A')),
    );

    for (final label in ['Queue', 'Lyrics']) {
      expect(
        tester.getSemantics(find.widgetWithText(TextButton, label)),
        matchesSemantics(
          label: label,
          isButton: true,
          hasTapAction: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
    }
    handle.dispose();
  });

  testWidgets('no badge without metadata behind it: only the song, its '
      'artist and album, and the times are written', (tester) async {
    await pumpPage(tester);

    final page = key('now-playing-page');
    final texts = tester
        .widgetList<Text>(
          find.descendant(of: page, matching: find.byType(Text)),
        )
        .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
        .toSet();
    expect(texts, {
      shell.track1.title,
      shell.track1.artistName,
      shell.track1.albumTitle,
      '1:00',
      '-2:00',
      // No lyrics controller: availability is unknown, so Lyrics stays.
      'Lyrics',
      'Queue',
    });
    expect(
      find.descendant(of: page, matching: find.byType(Badge)),
      findsNothing,
    );
    expect(
      find.descendant(of: page, matching: find.byType(Chip)),
      findsNothing,
    );
    for (final word in const [
      'Hi-Res',
      'Lossless',
      'FLAC',
      'HQ',
      'Dolby',
      'Atmos',
      'kbps',
    ]) {
      expect(find.textContaining(word), findsNothing, reason: word);
    }
  });

  for (final (name, size) in const [
    ('S26 Ultra', s26UltraSize),
    ('360x780', Size(360, 780)),
  ]) {
    testWidgets('$name at 2x text: no overflow, every control reachable', (
      tester,
    ) async {
      await pumpPage(
        tester,
        size: size,
        textScale: 2,
        lyrics: _Lyrics(const TrackLyrics(songId: 'song-1', plainText: 'A')),
      );

      expect(tester.takeException(), isNull);
      for (final part in [
        'now-playing-close',
        'now-playing-title',
        'now-playing-seek',
        'now-playing-play-pause',
        'now-playing-shuffle',
        'now-playing-repeat',
        'now-playing-lyrics',
        'now-playing-queue',
      ]) {
        final finder = key(part);
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(0), reason: part);
        expect(rect.right, lessThanOrEqualTo(size.width), reason: part);
        expect(rect.bottom, lessThanOrEqualTo(size.height), reason: part);
        expect(rect.height, greaterThanOrEqualTo(48), reason: part);
      }
      expect(tester.takeException(), isNull);
    });
  }

  // EXPR-1.5-ACCEPTANCE-CLOSURE: the artwork is the screen, and the text
  // over it stays readable. Measured on the real page: the stage is drawn
  // without its text (the picture, its continuation and the scrim only),
  // and the brightest pixel behind each line of text is compared with the
  // text's colour.
  group('text keeps 4.5:1 against the composited artwork behind it', () {
    final photo = NowPlayingPhotoArt.ensure();
    final shaped = LabShapedArtwork.ensure();
    const capture = ValueKey<String>('np-contrast-capture');

    Future<void> measure(
      WidgetTester tester,
      String cover, {
      SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    }) async {
      const size = Size(412, 915);
      await pumpPage(
        tester,
        size: size,
        spec: spec,
        captureKey: capture,
        track: PlaybackTrack(
          songId: 'song-1',
          title: 'Harbour Theme',
          artistId: 'artist-1',
          artistName: 'Ayo Nova',
          albumId: 'album-1',
          albumTitle: 'Harbour Lights',
          filePath: '/music/first.mp3',
          duration: const Duration(minutes: 3),
          artworkPath: cover,
        ),
      );
      await settleArtwork(tester);

      final stage = tester.allRenderObjects
          .whereType<RenderNowPlayingStage>()
          .toSet()
          .single;
      final rects = {
        for (final part in const ['title', 'artist', 'album', 'elapsed'])
          part: tester.getRect(key('now-playing-$part')),
      };
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(capture),
      );
      RenderNowPlayingStage.debugPaintGroundOnly = true;
      ByteData? pixels;
      int width = 0;
      try {
        stage.markNeedsPaint();
        await tester.pump();
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          width = image.width;
          pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          image.dispose();
        });
      } finally {
        RenderNowPlayingStage.debugPaintGroundOnly = false;
        stage.markNeedsPaint();
        await tester.pump();
      }

      final solid = stage.mode == NowPlayingStageMode.solid;
      for (final MapEntry(key: part, value: rect) in rects.entries) {
        // The whole line, both sides included (the remaining time shares
        // the elapsed time's line).
        final left = rect.left.floor();
        final right = (size.width - rect.left).ceil();
        Color? brightest;
        for (var y = rect.top.floor(); y < rect.bottom.ceil(); y++) {
          for (var x = left; x < right; x++) {
            final i = (y * width + x) * 4;
            final colour = Color.fromARGB(
              255,
              pixels!.getUint8(i),
              pixels!.getUint8(i + 1),
              pixels!.getUint8(i + 2),
            );
            if (brightest == null ||
                colour.computeLuminance() > brightest.computeLuminance()) {
              brightest = colour;
            }
          }
        }
        final text = part == 'title' || solid
            ? NowPlayingStageContrast.text
            : NowPlayingStageContrast.secondaryText;
        final ratio = SonusContrast.ratio(
          Color.alphaBlend(text, brightest!),
          brightest,
        );
        expect(
          ratio,
          greaterThanOrEqualTo(solid ? 7 : 4.5),
          reason: '$part over $brightest',
        );
      }
    }

    for (final (name, cover) in [
      ('a bright photo', photo.photoSquare),
      ('a tall bright photo', photo.photoPortrait),
      ('a wide bright photo', photo.photoLandscape),
      ('a near-white cover', shaped.white),
      ('a dark cover', shaped.typographic),
    ]) {
      testWidgets(name, (tester) async {
        await measure(tester, cover);
      });
    }

    testWidgets('a bright photo under Low effects (no blur)', (tester) async {
      await measure(
        tester,
        photo.photoSquare,
        spec: const SonusAppearanceSpec(lowEffects: true),
      );
    });

    testWidgets('a bright photo under High contrast (solid ground, 7:1)', (
      tester,
    ) async {
      await measure(
        tester,
        photo.photoSquare,
        spec: const SonusAppearanceSpec(highContrast: true),
      );
    });

    testWidgets('a bright photo on a light theme (Daylight)', (tester) async {
      await measure(
        tester,
        photo.photoSquare,
        spec: const SonusAppearanceSpec(themeId: SonusThemeId.daylight),
      );
    });
  });

  // Closure follow-up: no artwork content is lost. A poster and a square
  // cover, each with a solid mark at its very top and its very foot, show
  // both whole: not cropped, not under Close and More (or their hit
  // areas), not dissolved and not under any scrim.
  group('covers keep their top and foot content', () {
    final art = NowPlayingPhotoArt.ensure();
    const capture = ValueKey<String>('np-marked-capture');

    for (final (shape, aspect, path) in [
      ('poster', 9 / 16, art.markedPoster),
      ('square', 1.0, art.markedSquare),
    ]) {
      for (final (device, size, ratio, textScale) in const [
        ('412x915', Size(412, 915), 2.625, 1.0),
        ('S26 Ultra', s26UltraSize, s26UltraRatio, 1.0),
        ('360x780', Size(360, 780), 3.0, 1.0),
        ('412x915 at 2x text', Size(412, 915), 2.625, 2.0),
        ('S26 Ultra at 2x text', s26UltraSize, s26UltraRatio, 2.0),
        ('360x780 at 2x text', Size(360, 780), 3.0, 2.0),
      ]) {
        testWidgets('$shape, $device', (tester) async {
          await pumpPage(
            tester,
            size: size,
            ratio: ratio,
            textScale: textScale,
            captureKey: capture,
            track: PlaybackTrack(
              songId: 'song-1',
              title: 'Harbour Theme',
              artistId: 'artist-1',
              artistName: 'Ayo Nova',
              albumId: 'album-1',
              albumTitle: 'Harbour Lights',
              filePath: '/music/first.mp3',
              duration: const Duration(minutes: 3),
              artworkPath: path,
            ),
          );
          await settleArtwork(tester);

          final picture = tester.getRect(key('now-playing-artwork'));
          // Whole: the picture's own shape (a square may lose a few
          // percent of its sides), on screen.
          expect(
            picture.width / picture.height,
            inInclusiveRange(aspect * 0.96 - 0.001, aspect + 0.001),
          );
          expect(picture.top, greaterThanOrEqualTo(0));
          expect(picture.bottom, lessThanOrEqualTo(size.height));

          // The marks' whole areas (x 15-85%; top 1.5-7%, foot 93-98.5%)
          // clear Close and More, hit areas included.
          Rect mark(double top, double bottom) => Rect.fromLTRB(
            picture.left + picture.width * 0.15,
            picture.top + picture.height * top,
            picture.left + picture.width * 0.85,
            picture.top + picture.height * bottom,
          );
          final topMark = mark(0.015, 0.07);
          for (final control in ['now-playing-close', 'now-playing-more']) {
            final hit = tester.getRect(key(control));
            expect(
              hit.overlaps(topMark),
              isFalse,
              reason: '$control $hit over the top mark $topMark',
            );
          }

          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(capture),
          );
          ByteData? pixels;
          var width = 0;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            width = image.width;
            pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
            image.dispose();
          });
          void expectMark(Rect area, (double, double, double) colour) {
            // Every sampled pixel inside the mark (a pixel in from its
            // edges, which are antialiased) is the mark itself.
            final want = [
              colour.$1,
              colour.$2,
              colour.$3,
            ].map((v) => (v * 255).round()).toList();
            final inner = area.deflate(2);
            for (var y = inner.top.ceil(); y <= inner.bottom.floor(); y += 2) {
              for (
                var x = inner.left.ceil();
                x <= inner.right.floor();
                x += 6
              ) {
                final i = (y * width + x) * 4;
                final got = [
                  pixels!.getUint8(i),
                  pixels!.getUint8(i + 1),
                  pixels!.getUint8(i + 2),
                ];
                for (var c = 0; c < 3; c++) {
                  expect(
                    (got[c] - want[c]).abs(),
                    lessThanOrEqualTo(16),
                    reason: 'mark $area at ($x, $y): $got, not $want',
                  );
                }
              }
            }
          }

          expectMark(topMark, markTop);
          expectMark(mark(0.93, 0.985), markFoot);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}

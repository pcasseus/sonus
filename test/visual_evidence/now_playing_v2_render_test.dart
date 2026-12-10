// Render evidence for EXPR-1.5-ACCEPTANCE item 12 (Now Playing V2): the real
// shell, playback host and Now Playing page, opened from the mini-player as
// on the phone, across artwork kinds and shapes, phone sizes, text sizes,
// accessibility settings, lyrics availability and play state. Also renders
// the protected Now Playing golden scenarios exactly as their baseline test
// builds them, into `protected/`, so a reviewer can compare old and new.
//
// Generated artwork only (the repository is public). Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<new folder>; never a golden. Without it
// every case still pumps once, as a smoke check.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/models/track_lyrics.dart';
import 'package:sonus_next/features/player/domain/repositories/track_lyrics_repository.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/player/presentation/pages/now_playing_page.dart';
import 'package:sonus_next/features/player/presentation/widgets/now_playing_artwork_tones.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';

import '../support/device_layout.dart';
import '../visual_baselines/now_playing_baseline_test.dart' as baseline;
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/baseline_fonts.dart';
import '../visual_lab/support/lab_artwork.dart';
import '../visual_lab/support/lab_shaped_artwork.dart';
import 'support/now_playing_photo_art.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

const ValueKey<String> _captureKey = ValueKey<String>('np-evidence-capture');

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

/// The protected scenarios are captured as their golden test captures them
/// (the whole app, at the golden density).
Future<void> _shotApp(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/protected/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

/// One fixed playback state; does nothing else.
class _Engine implements PlaybackEngine {
  _Engine(PlaybackTrack track, {required bool playing})
    : currentState = PlaybackState(
        queue: PlaybackQueue(tracks: [track], currentIndex: 0),
        status: playing ? PlaybackStatus.playing : PlaybackStatus.paused,
        position: const Duration(minutes: 1, seconds: 12),
        duration: track.duration,
      );

  final StreamController<PlaybackState> _states =
      StreamController<PlaybackState>.broadcast();

  @override
  Stream<PlaybackState> get states => _states.stream;

  @override
  final PlaybackState currentState;

  @override
  Future<void> dispose() async {
    if (!_states.isClosed) await _states.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Lyrics implements TrackLyricsRepository {
  const _Lyrics({required this.available});

  final bool available;

  @override
  Future<TrackLyrics?> getBySongId(String songId) async => available
      ? TrackLyrics(songId: songId, plainText: 'First line\nSecond line')
      : null;
}

class _Device {
  const _Device(this.name, this.size, this.ratio);

  final String name;
  final Size size;
  final double ratio;
}

const _s26 = _Device('s26', s26UltraSize, s26UltraRatio);
const _small = _Device('360x780', Size(360, 780), 3);
const _landscape = _Device('s26_landscape', Size(832, 384), s26UltraRatio);
const _phone = _Device('412x915', Size(412, 915), 2.625);

PlaybackTrack _track(String? artworkPath, {String? title, String? artist}) =>
    PlaybackTrack(
      songId: 'song-1',
      title: title ?? 'Harbour Theme',
      artistId: 'artist-1',
      artistName: artist ?? 'Ayo Nova',
      albumId: 'album-1',
      albumTitle: 'Harbour Lights',
      filePath: 'C:/Music/song-1.mp3',
      duration: const Duration(minutes: 3, seconds: 30),
      artworkPath: artworkPath,
    );

Future<void> _openPlayer(
  WidgetTester tester, {
  required PlaybackTrack track,
  _Device device = _s26,
  double textScale = 1,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  bool lyrics = true,
  bool playing = false,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  final path = track.artworkPath;
  if (path != null) {
    await tester.runAsync(
      () => SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      ),
    );
  }
  final engine = _Engine(track, playing: playing);
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  final lyricsController = LyricsController(
    playbackCoordinator: coordinator,
    repository: _Lyrics(available: lyrics),
  );
  addTearDown(lyricsController.dispose);
  addTearDown(engine.dispose);
  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();

  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
        ChangeNotifierProvider<LyricsController?>.value(
          value: lyricsController,
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: labExpressionTheme(spec),
        themeAnimationDuration: Duration.zero,
        navigatorKey: navigatorKey,
        navigatorObservers: [routes],
        builder: (context, navigator) => RepaintBoundary(
          key: _captureKey,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: PlaybackHost(
              navigatorKey: navigatorKey,
              routes: routes,
              child: navigator!,
            ),
          ),
        ),
        home: AppShellPage(
          pageBuilder: (destination) =>
              Center(child: Text('${destination.label} page')),
        ),
      ),
    ),
  );
  await settleArtwork(tester);
  await tester.tap(byKey('mini-player-open'));
  await settleArtwork(tester);
  expect(byKey('now-playing-page'), findsOneWidget);
}

/// An evidence case with real soft shadows, as on a device (flutter_test
/// draws them unblurred by default). The protected scenarios keep the test
/// default, as their golden test does.
void _evidence(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    debugDisableShadows = false;
    try {
      await body(tester);
    } finally {
      debugDisableShadows = true;
    }
  });
}

void main() {
  setUpAll(loadBaselineFonts);

  final art = LabArtworkFiles.ensure();
  final shaped = LabShapedArtwork.ensure();
  final covers = <String, String>{
    'bright': shaped.white,
    'dark': shaped.typographic,
    'neutral': art.cover('neutral'),
    'portrait': shaped.tall,
    'landscape': shaped.wide,
    'cool': art.cover('cool'),
  };

  group('Now Playing V2 evidence', () {
    for (final device in const [_s26, _small]) {
      for (final MapEntry(key: kind, value: path) in covers.entries) {
        _evidence('${device.name} $kind', (tester) async {
          await _openPlayer(tester, track: _track(path), device: device);
          await _shot(tester, '${device.name}_${kind}_text1_lyrics_paused');
        });
      }
      for (final kind in const ['bright', 'dark', 'neutral']) {
        _evidence('${device.name} $kind 2x text', (tester) async {
          await _openPlayer(
            tester,
            track: _track(covers[kind]),
            device: device,
            textScale: 2,
          );
          await _shot(tester, '${device.name}_${kind}_text2_lyrics_paused');
        });
      }
      _evidence('${device.name} playing without lyrics', (tester) async {
        await _openPlayer(
          tester,
          track: _track(covers['cool']),
          device: device,
          lyrics: false,
          playing: true,
        );
        await _shot(tester, '${device.name}_cool_text1_nolyrics_playing');
      });
    }

    for (final kind in const ['bright', 'dark', 'neutral']) {
      _evidence('s26 $kind High contrast', (tester) async {
        await _openPlayer(
          tester,
          track: _track(covers[kind]),
          spec: const SonusAppearanceSpec(highContrast: true),
        );
        await _shot(tester, 's26_${kind}_high_contrast');
      });
      _evidence('s26 $kind Low effects', (tester) async {
        await _openPlayer(
          tester,
          track: _track(covers[kind]),
          spec: const SonusAppearanceSpec(lowEffects: true),
        );
        await _shot(tester, 's26_${kind}_low_effects');
      });
    }

    _evidence('s26 Decoration Off', (tester) async {
      await _openPlayer(
        tester,
        track: _track(covers['bright']),
        spec: const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.off,
        ),
      );
      await _shot(tester, 's26_bright_decoration_off');
    });

    for (final kind in const ['cool', 'bright']) {
      _evidence('S26 landscape $kind', (tester) async {
        await _openPlayer(
          tester,
          track: _track(covers[kind]),
          device: _landscape,
        );
        await _shot(tester, 's26_landscape_${kind}_text1_lyrics_paused');
      });
    }

    _evidence('s26 Daylight (light theme)', (tester) async {
      await _openPlayer(
        tester,
        track: _track(covers['cool']),
        spec: const SonusAppearanceSpec(themeId: SonusThemeId.daylight),
      );
      await _shot(tester, 's26_cool_daylight');
    });

    _evidence('s26 no artwork', (tester) async {
      await _openPlayer(tester, track: _track(null));
      await _shot(tester, 's26_no_artwork');
    });

    _evidence('360x780 long credits 2x text, scrolled to the end', (
      tester,
    ) async {
      await _openPlayer(
        tester,
        track: _track(
          covers['dark'],
          title: 'An Unusually Long Song Title (Extended Night Version)',
          artist: 'Ayo Nova feat. Kemi Ade, The Long Fixture Ensemble & Sol',
        ),
        device: _small,
        textScale: 2,
      );
      await _shot(tester, '360x780_long_credits_text2_top');
      await tester.ensureVisible(byKey('now-playing-queue'));
      await settleArtwork(tester);
      await _shot(tester, '360x780_long_credits_text2_end');
    });
  });

  // EXPR-1.5-ACCEPTANCE-CLOSURE: the artwork as the screen itself. A
  // phone-like 412x915 surface (40dp status bar, 48dp navigation bar) and
  // the S26 Ultra; photo-like, dark, near-monochrome and near-white covers
  // in square, portrait (2:3), poster (9:16) and landscape (16:9) shapes;
  // 1x and 2x text; High contrast and Low effects.
  group('closure', () {
    final photo = NowPlayingPhotoArt.ensure();
    final closure = <String, String>{
      'photo': photo.photoSquare,
      'photo_portrait': photo.photoPortrait,
      'photo_landscape': photo.photoLandscape,
      'poster': photo.poster,
      'marked_poster': photo.markedPoster,
      'marked_square': photo.markedSquare,
      'dark': shaped.typographic,
      'mono': art.cover('neutral'),
      'white': shaped.white,
      'dusk_portrait': shaped.tall,
    };

    test('closure fixtures', () {
      if (_out.isEmpty) return;
      for (final MapEntry(key: name, value: path) in closure.entries) {
        final target = File('$_out/closure/art/$name.png');
        target.parent.createSync(recursive: true);
        File(path).copySync(target.path);
      }
    });

    for (final device in const [_phone, _s26]) {
      for (final MapEntry(key: kind, value: path) in closure.entries) {
        _evidence('closure ${device.name} $kind', (tester) async {
          await _openPlayer(tester, track: _track(path), device: device);
          await _shot(tester, 'closure/${device.name}_${kind}_text1');
        });
      }
    }
    for (final kind in const ['photo', 'dark', 'photo_portrait']) {
      for (final device in const [_phone, _small]) {
        _evidence('closure ${device.name} $kind 2x text', (tester) async {
          await _openPlayer(
            tester,
            track: _track(closure[kind]),
            device: device,
            textScale: 2,
          );
          await _shot(tester, 'closure/${device.name}_${kind}_text2');
        });
      }
    }
    for (final kind in const ['photo', 'dark', 'white']) {
      _evidence('closure 412x915 $kind High contrast', (tester) async {
        await _openPlayer(
          tester,
          track: _track(closure[kind]),
          device: _phone,
          spec: const SonusAppearanceSpec(highContrast: true),
        );
        await _shot(tester, 'closure/412x915_${kind}_high_contrast');
      });
      _evidence('closure 412x915 $kind Low effects', (tester) async {
        await _openPlayer(
          tester,
          track: _track(closure[kind]),
          device: _phone,
          spec: const SonusAppearanceSpec(lowEffects: true),
        );
        await _shot(tester, 'closure/412x915_${kind}_low_effects');
      });
    }
    _evidence('closure 412x915 photo playing, shuffle', (tester) async {
      await _openPlayer(
        tester,
        track: _track(closure['photo']),
        device: _phone,
        playing: true,
        lyrics: false,
      );
      await _shot(tester, 'closure/412x915_photo_playing_nolyrics');
    });
    _evidence('closure 412x915 photo Daylight', (tester) async {
      await _openPlayer(
        tester,
        track: _track(closure['photo']),
        device: _phone,
        spec: const SonusAppearanceSpec(themeId: SonusThemeId.daylight),
      );
      await _shot(tester, 'closure/412x915_photo_daylight');
    });
  });

  // The protected geometry scenarios at each phone's real density, written
  // as `protected/geometry.json` in the golden's own format, for review
  // beside the approved `goldens/now_playing/geometry.json`.
  group('protected Now Playing geometry (as its baseline test)', () {
    final measured = <String, Object?>{};
    tearDownAll(() {
      if (_out.isEmpty) return;
      File('$_out/protected/geometry.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(measured)}\n',
        );
    });
    for (final scenario in geometryScenarios(withoutTrack: false)) {
      testWidgets(scenario.name, (tester) async {
        await baseline.openNowPlaying(tester, scenario);
        expect(tester.takeException(), isNull);
        double round(double v) => (v * 100).roundToDouble() / 100;
        measured[scenario.name] = {
          for (final MapEntry(key: name, value: finder)
              in baseline.nowPlayingParts().entries)
            name: finder.evaluate().isEmpty
                ? null
                : () {
                    final r = tester.getRect(finder);
                    return [
                      round(r.left),
                      round(r.top),
                      round(r.width),
                      round(r.height),
                    ];
                  }(),
        };
      });
    }
  });

  group('protected Now Playing scenarios (as their golden test)', () {
    for (final scenario in baseline.nowPlayingScenarios) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(
          tester,
          scenario,
          destination: AppDestination.insights,
        );
        await tester.tap(byKey('mini-player-open'));
        await settleArtwork(tester);
        await _shotApp(tester, scenario.name);
      });
    }
  });

  // Closure r5b: when a cover's tones arrive while it is shown, the
  // picture moves into its placement (eased), or crossfades with reduced
  // motion; frames at 0, 70, 140, 210 ms and settled. A plain-top square
  // not yet read starts in the safe placement (below Close and More).
  group('placement motion', () {
    for (final (name, spec) in const [
      ('slide', SonusAppearanceSpec()),
      ('crossfade', SonusAppearanceSpec(reduceMotion: true)),
    ]) {
      _evidence('placement motion 412x915 $name', (tester) async {
        final sampler = NowPlayingArtworkToneSampler.shared..clear();
        final copy = File(
          '${Directory.systemTemp.createTempSync('np_motion').path}/c.png',
        );
        File(NowPlayingPhotoArt.ensure().photoSquare).copySync(copy.path);
        final path = copy.path;
        const device = _phone;
        setDevice(tester, size: device.size, ratio: device.ratio);
        final engine = _Engine(_track(path), playing: false);
        addTearDown(engine.dispose);
        final coordinator = PlaybackCoordinator(engine: engine);
        await tester.pumpWidget(const SizedBox.shrink());
        // The picture itself already decoded (as it would be in moments):
        // only its tones are late.
        final width = device.size.width * device.ratio;
        final decode = ((width / 64).ceil() * 64).clamp(64, 2048);
        await tester.runAsync(() async {
          final context = tester.element(find.byType(SizedBox));
          await precacheImage(
            ResizeImage(FileImage(copy), width: decode),
            context,
          );
          await SonusArtworkPalette.shared.colorsFor(
            path,
            brightness: Brightness.dark,
          );
        });
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<PlaybackCoordinator>.value(value: coordinator),
              ChangeNotifierProvider<PlaybackStateController>.value(
                value: PlaybackStateController(coordinator: coordinator),
              ),
              ChangeNotifierProvider<LyricsController?>.value(value: null),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: labExpressionTheme(spec),
              builder: (context, child) =>
                  RepaintBoundary(key: _captureKey, child: child),
              home: const NowPlayingPage(),
            ),
          ),
        );
        await tester.pump();
        await _shot(tester, 'motion/${name}_0_unread');
        await tester.runAsync(() => sampler.tonesFor(path));
        await tester.pump();
        await tester.pump();
        for (final ms in const [70, 140, 210]) {
          await tester.pump(const Duration(milliseconds: 70));
          await _shot(tester, 'motion/${name}_${ms}ms');
        }
        await settleArtwork(tester);
        await _shot(tester, 'motion/${name}_settled');
      });
    }
  });
}

// App Update 1.4 Homecoming, Phase 3: the whole Living Magazine page,
// screen by screen, at phone sizes, with the real fonts and the real theme.
//
// Lab only, never a protected baseline. Each render checks there is no
// overflow; boards are written only with --dart-define=SONUS_LAB_OUT=<dir>.
// Artwork is painted stand-in art; every name and number is the fixture's
// own.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';

import '../../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../../features/homecoming/support/homecoming_page_fixtures.dart';
import '../../features/homecoming/support/homecoming_page_harness.dart'
    show homecomingTheme;
import '../../features/homecoming/support/homecoming_section_fixtures.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../homecoming_covers/support/cover_artwork.dart';
import '../support/lab_board.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const _captureKey = ValueKey<String>('homecoming-page-capture');

class _Setup {
  const _Setup(
    this.file,
    this.label,
    this.size,
    this.ratio, {
    this.textScale = 1,
    this.theme = SonusThemeId.defaultTheme,
  });

  final String file;
  final String label;
  final Size size;
  final double ratio;
  final double textScale;
  final SonusThemeId theme;
}

const _setups = [
  _Setup('page_393', '393×852 · default theme', Size(393, 852), 2.75),
  _Setup('page_320', '320×693', Size(320, 693), 2.0),
  _Setup(
    'page_393_text2',
    '393×852 · text 2.0',
    Size(393, 852),
    2.75,
    textScale: 2,
  ),
  _Setup(
    'page_393_daylight',
    '393×852 · Daylight theme',
    Size(393, 852),
    2.75,
    theme: SonusThemeId.daylight,
  ),
];

Future<Map<CoverArt, String>> _paint(WidgetTester tester) async {
  final dir = Directory.systemTemp.createTempSync('homecoming_page_art_');
  final paths = <CoverArt, String>{};
  await tester.runAsync(() async {
    for (final kind in CoverArt.values) {
      if (kind == CoverArt.none) continue;
      final recorder = ui.PictureRecorder();
      CoverArtPainter(kind).paint(Canvas(recorder), const Size(800, 800));
      final image = await recorder.endRecording().toImage(800, 800);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${dir.path}/${kind.name}.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());
      paths[kind] = file.path;
    }
  });
  return paths;
}

HomePageSources _sources(Map<CoverArt, String> art) {
  final kinds = [
    CoverArt.songNeon,
    CoverArt.albumCharcoal,
    CoverArt.artistNight,
    CoverArt.busy,
    CoverArt.bright,
  ];
  String artFor(int i) => art[kinds[i % kinds.length]]!;
  final continueItems = [
    for (final (i, item) in continueSnapshot().items.indexed)
      ContinueListeningItem(
        track: homeTrack(
          item.track.songId,
          item.track.title,
          artist: item.track.artistName,
          artworkPath: artFor(i),
        ),
        kind: item.kind,
        sessionId: item.sessionId,
        lastPlayedAt: item.lastPlayedAt,
        trackDuration: item.trackDuration,
        resumePosition: item.resumePosition,
        endReason: item.endReason,
      ),
  ];
  final rotation = rotationSnapshot();
  return HomePageSources()
    ..issue = issueOf([
      artistCover(artworkPath: art[CoverArt.artistNight]),
      songCover(artworkPath: art[CoverArt.songNeon]),
      albumCover(artworkPath: art[CoverArt.albumCharcoal]),
    ])
    ..continueListening = ContinueListeningSnapshot(
      items: continueItems,
      windowStartUtc: continueSnapshot().windowStartUtc,
    )
    ..heavy = HeavyRotationSnapshot(
      month: rotation.month,
      status: rotation.status,
      basis: rotation.basis,
      entries: [
        for (final (i, e) in rotation.entries.indexed)
          HeavyRotationEntry(
            track: homeTrack(
              e.track.songId,
              e.track.title,
              artist: e.track.artistName,
              artworkPath: artFor(i + 2),
            ),
            rank: e.rank,
            monthStreams: e.monthStreams,
            recentStreams: e.recentStreams,
            lastQualifiedAt: e.lastQualifiedAt,
            isPlayable: e.isPlayable,
          ),
      ],
      recentWindowStartUtc: rotation.recentWindowStartUtc,
      recentWindowEndUtc: rotation.recentWindowEndUtc,
    );
}

Future<void> _decode(ImageProvider provider) {
  final done = Completer<void>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (_, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete();
    },
    onError: (error, stack) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return done.future;
}

/// Lets file images decode in real time, then delivers them.
Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
  }
}

void main() {
  late Map<CoverArt, String> art;
  final insights = CoverArtworkInsights();

  setUpAll(loadHomecomingTestFonts);

  for (final setup in _setups) {
    testWidgets('the page, screen by screen: ${setup.label}', (tester) async {
      art = await _paint(tester);
      await tester.runAsync(() async {
        for (final path in art.values) {
          for (final visible in const [0.45, 1.0]) {
            await insights.analyse(path, visibleWidth: visible);
          }
          await _decode(
            MagazineCoverView.artworkProviderFor(path, setup.size, setup.ratio),
          );
        }
      });
      final controller = _sources(art).controller();
      addTearDown(controller.dispose);
      await controller.load();

      await pumpHomecomingPage(
        tester,
        controller: controller,
        size: setup.size,
        ratio: setup.ratio,
        textScale: setup.textScale,
        theme: homecomingTheme(themeId: setup.theme),
        insights: insights,
        captureKey: _captureKey,
        // As in the app: a shell that can show the Hot 100 tab, so View
        // Full Hot 100 is drawn.
        shell: AppShellController()..attachNavigator((_) {}),
      );
      await _settleImages(tester);

      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      final screens = <ui.Image>[];
      final step = setup.size.height - 120;
      for (var i = 0; i < 12; i++) {
        expect(tester.takeException(), isNull, reason: '${setup.label} $i');
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_captureKey),
        );
        screens.add(
          (await tester.runAsync(
            () => boundary.toImage(pixelRatio: setup.ratio),
          ))!,
        );
        if (position.pixels >= position.maxScrollExtent) break;
        position.jumpTo(
          (position.pixels + step).clamp(0, position.maxScrollExtent),
        );
        await tester.pump();
        await _settleImages(tester);
      }
      expect(screens.length, greaterThan(2));
      await tester.pumpWidget(const SizedBox());

      if (_out.isEmpty) return;
      await tester.runAsync(() async {
        for (final (i, image) in screens.indexed) {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$_out/screens/${setup.file}_${i + 1}.png')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        }
      });
      await writeBoard(
        tester,
        '$_out/${setup.file}.png',
        'Sonus · The Living Magazine · ${setup.label}',
        [
          for (final (i, image) in screens.indexed)
            if (i.isEven)
              [
                BoardCell('screen ${i + 1}', image),
                if (i + 1 < screens.length)
                  BoardCell('screen ${i + 2}', screens[i + 1]),
              ],
        ].fold<List<List<BoardCell>>>([], (rows, pair) {
          // Up to four screens a row.
          if (rows.isNotEmpty && rows.last.length < 4) {
            rows.last.addAll(pair);
          } else {
            rows.add([...pair]);
          }
          return rows;
        }),
      );
    });
  }
}

// App Update 1.4 Homecoming, refinement 3: Heavy Rotation on its own, the
// featured #1 and the first supporting ranks, at 393 and 320 dp, text 1.0
// and 2.0, in Neon Mixtape, Concrete & Spray (the default) and Daylight
// (warm ivory on warm black; every Sonus theme is dark),
// for this month and for last month's labelled list.
//
// Lab only, never a protected baseline: runs only with
// --dart-define=SONUS_LAB_OUT=<dir> (and optionally SONUS_LAB_STAGE=<name>)
// and does nothing otherwise. Artwork is painted stand-in art; every name
// and number is the fixture's own, with a long live-recording title at #1.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';

import '../../features/homecoming/support/homecoming_page_harness.dart';
import '../../features/homecoming/support/homecoming_playback_fakes.dart';
import '../../features/homecoming/support/homecoming_section_fixtures.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../homecoming_covers/support/cover_artwork.dart';
import '../support/lab_board.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const String _stage = String.fromEnvironment(
  'SONUS_LAB_STAGE',
  defaultValue: 'lab',
);
const _capture = ValueKey<String>('heavy-rotation-capture');
const double _ratio = 2.5;

/// A 46-character live-recording title, as seen on the phone.
const _longTitle = 'Bad Enough [Live from Henson Recording Studios]';

const _art = [
  CoverArt.songNeon,
  CoverArt.albumCharcoal,
  CoverArt.artistNight,
  CoverArt.busy,
  CoverArt.bright,
];

Future<Map<CoverArt, String>> _paint(WidgetTester tester) async {
  final dir = Directory.systemTemp.createTempSync('heavy_rotation_art_');
  final paths = <CoverArt, String>{};
  await tester.runAsync(() async {
    for (final kind in _art) {
      final recorder = ui.PictureRecorder();
      CoverArtPainter(kind).paint(Canvas(recorder), const Size(600, 600));
      final image = await recorder.endRecording().toImage(600, 600);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${dir.path}/${kind.name}.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());
      paths[kind] = file.path;
    }
  });
  return paths;
}

/// The fixture's first five songs, #1 renamed to the long title, each with
/// painted artwork.
HeavyRotationSnapshot _snapshot(
  HeavyRotationBasis basis,
  Map<CoverArt, String> art,
) {
  final source = rotationSnapshot(count: 5, basis: basis);
  return HeavyRotationSnapshot(
    month: source.month,
    status: source.status,
    basis: source.basis,
    entries: [
      for (final (i, e) in source.entries.indexed)
        HeavyRotationEntry(
          track: homeTrack(
            e.track.songId,
            e.rank == 1 ? _longTitle : e.track.title,
            artist: e.track.artistName,
            artworkPath: art[_art[i % _art.length]],
          ),
          rank: e.rank,
          monthStreams: e.monthStreams,
          recentStreams: e.recentStreams,
          lastQualifiedAt: e.lastQualifiedAt,
          isPlayable: e.isPlayable,
        ),
    ],
    recentWindowStartUtc: source.recentWindowStartUtc,
    recentWindowEndUtc: source.recentWindowEndUtc,
  );
}

/// Lets file images decode in real time, then delivers them.
Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
  }
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  for (final theme in const [
    SonusThemeId.neonMixtape,
    SonusThemeId.concreteSpray,
    SonusThemeId.daylight,
  ]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('Heavy Rotation: ${theme.name}, text ${scale}x', (
        tester,
      ) async {
        if (_out.isEmpty) return;
        final art = await _paint(tester);
        final cells = <BoardCell>[];
        for (final basis in HeavyRotationBasis.values) {
          for (final width in const [393.0, 320.0]) {
            setPhone(tester, size: Size(width, 3200), ratio: _ratio);
            final themeData = homecomingTheme(themeId: theme);
            await tester.pumpWidget(
              MaterialApp(
                theme: themeData,
                home: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(scale)),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        child: RepaintBoundary(
                          key: _capture,
                          child: ColoredBox(
                            color: themeData.scaffoldBackgroundColor,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 24),
                              child: HeavyRotationSection(
                                number: 3,
                                issue: 'December 2026 issue',
                                state: HomeSectionState.ready(
                                  _snapshot(basis, art),
                                ),
                                actions: RecordingActions(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await _settleImages(tester);
            expect(tester.takeException(), isNull);
            final image = (await tester.runAsync(
              () => tester
                  .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
                  .toImage(pixelRatio: _ratio),
            ))!;
            final label =
                '${width.round()} dp · ${switch (basis) {
                  HeavyRotationBasis.currentMonth => 'this month',
                  HeavyRotationBasis.previousMonthFallback => 'past month',
                }}';
            final file =
                'H01_heavy_rotation_${_stage}_${theme.name}_text'
                '${scale.round()}_${width.round()}_${basis.name}';
            await tester.runAsync(() async {
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              File('$_out/screens/$file.png')
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(png!.buffer.asUint8List());
            });
            cells.add(BoardCell(label, image));
            await tester.pumpWidget(const SizedBox());
          }
        }
        await writeBoard(
          tester,
          '$_out/H01_heavy_rotation_${_stage}_${theme.name}_text'
              '${scale.round()}.png',
          'Heavy Rotation · featured #1 · ${theme.name} · text ${scale}x · '
              '$_stage',
          [cells],
          cellHeight: scale > 1 ? 1700 : 1200,
        );
      });
    }
  }
}

// App Update 1.4 Homecoming, refinement 3: the Hot 100 Bulletin on its own,
// collapsed (Top 5) and expanded (Top 10), at 393 and 320 dp, text 1.0 and
// 2.0, in a dark theme (the default) and the light one (Daylight).
//
// Lab only, never a protected baseline: runs only with
// --dart-define=SONUS_LAB_OUT=<dir> (and optionally SONUS_LAB_STAGE=<name>)
// and does nothing otherwise. Artwork is painted stand-in art; every name
// and number is the fixture's own, with long titles and the longest
// movement labels.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/models/hot100_bulletin.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/hot100_bulletin_section.dart';

import '../../features/homecoming/support/homecoming_page_harness.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../homecoming_covers/support/cover_artwork.dart';
import '../support/lab_board.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const String _stage = String.fromEnvironment(
  'SONUS_LAB_STAGE',
  defaultValue: 'lab',
);
const _capture = ValueKey<String>('hot100-bulletin-capture');
const double _ratio = 2.5;
const double _canvas = 1250;
const double _tallCanvas = 2500;

const _art = [
  CoverArt.songNeon,
  CoverArt.albumCharcoal,
  CoverArt.artistNight,
  CoverArt.busy,
  CoverArt.bright,
];

/// One fixture row: title, artist, movement, previous rank, streams, and
/// the painted art (null: the song has none, or is not in the library).
typedef _Row = (String, String, ChartMovement, int?, int, CoverArt?);

const List<_Row> _rows = [
  ('Glass Hour', 'Mira Solenne', ChartMovement.same, 1, 142, CoverArt.songNeon),
  (
    'Bad Enough [Live from Henson Recording Studios]',
    'The Velvet Cartographers',
    ChartMovement.up,
    14,
    131,
    CoverArt.albumCharcoal,
  ),
  (
    'Paper Satellites',
    'Okoye',
    ChartMovement.newEntry,
    null,
    118,
    CoverArt.artistNight,
  ),
  // No artwork: the standard placeholder.
  ('Overpass', 'Lune Harbour', ChartMovement.down, 2, 104, null),
  (
    'Saltwater Static (Extended Version)',
    'Ines Vale featuring Teo Marlowe',
    ChartMovement.reentry,
    null,
    97,
    CoverArt.busy,
  ),
  ('Night Bus Home', 'Mira Solenne', ChartMovement.up, 9, 88, CoverArt.bright),
  // Not in the library any more: the standard placeholder.
  ('Velvet Hours', 'Teo Marlowe', ChartMovement.reentry, null, 80, null),
  ('Quiet Parade', 'Okoye', ChartMovement.down, 5, 74, CoverArt.songNeon),
  (
    'Northbound',
    'Juniper Atlas',
    ChartMovement.newEntry,
    null,
    69,
    CoverArt.albumCharcoal,
  ),
  (
    'Lantern Season',
    'Ines Vale',
    ChartMovement.up,
    23,
    61,
    CoverArt.artistNight,
  ),
];

Future<Map<CoverArt, String>> _paint(WidgetTester tester) async {
  final dir = Directory.systemTemp.createTempSync('hot100_bulletin_art_');
  final paths = <CoverArt, String>{};
  await tester.runAsync(() async {
    for (final kind in _art) {
      final recorder = ui.PictureRecorder();
      CoverArtPainter(kind).paint(Canvas(recorder), const Size(400, 400));
      final image = await recorder.endRecording().toImage(400, 400);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${dir.path}/${kind.name}.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());
      paths[kind] = file.path;
    }
  });
  return paths;
}

Hot100Bulletin _bulletin(Map<CoverArt, String> art) => Hot100Bulletin(
  snapshotId: 'songs-2026-11-22',
  weekStartUtc: DateTime.utc(2026, 11, 22),
  weekEndUtc: DateTime.utc(2026, 11, 29),
  finalizedAt: DateTime.utc(2026, 11, 29),
  provenance: ChartSnapshotProvenance.original,
  rows: [
    for (final (i, (title, artist, movement, previous, streams, kind))
        in _rows.indexed)
      Hot100BulletinRow(
        rank: i + 1,
        songId: 'song-${i + 1}',
        title: title,
        artistName: artist,
        qualifiedStreams: streams,
        movement: movement,
        previousRank: previous,
        peakRank: i + 1,
        weeksOnChart: 1 + i % 5,
        artworkPath: kind == null ? null : art[kind],
      ),
  ],
);

/// Shows View Full Hot 100, as Home does inside the app shell.
/// (Nothing is tapped in a render but the expand control.)
class _FullChartActions extends HomecomingActions {
  @override
  bool canOpenFullHot100(BuildContext context) => true;
}

/// Lets file images decode in real time, then delivers them.
Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
  }
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  for (final theme in const [
    SonusThemeId.defaultTheme,
    SonusThemeId.daylight,
  ]) {
    for (final scale in const [1.0, 2.0]) {
      if (theme == SonusThemeId.daylight && scale > 1) continue;
      testWidgets('Hot 100 Bulletin: ${theme.name}, text ${scale}x', (
        tester,
      ) async {
        if (_out.isEmpty) return;
        final art = await _paint(tester);
        final cells = <BoardCell>[];
        for (final width in const [393.0, 320.0]) {
          for (final expanded in const [false, true]) {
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
                          // One canvas height per text size, so every
                          // cell on a board is drawn at the same scale.
                          child: SizedBox(
                            height: scale > 1 ? _tallCanvas : _canvas,
                            child: ColoredBox(
                              color: themeData.scaffoldBackgroundColor,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                  ),
                                  child: Hot100BulletinSection(
                                    number: 2,
                                    issue: 'December 2026 issue',
                                    state: HomeSectionState.ready(
                                      _bulletin(art),
                                    ),
                                    actions: _FullChartActions(),
                                    toLocal: (instant) => instant.toUtc(),
                                  ),
                                ),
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
            if (expanded) {
              await tester.tap(
                find.byKey(const ValueKey('homecoming-bulletin-expand')),
              );
              await tester.pumpAndSettle();
            }
            await _settleImages(tester);
            expect(tester.takeException(), isNull);
            final image = (await tester.runAsync(
              () => tester
                  .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
                  .toImage(pixelRatio: _ratio),
            ))!;
            final view = expanded ? 'top10' : 'top5';
            final file =
                'B01_bulletin_${_stage}_${theme.name}_text'
                '${scale.round()}_${width.round()}_$view';
            await tester.runAsync(() async {
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              File('$_out/screens/$file.png')
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(png!.buffer.asUint8List());
            });
            cells.add(
              BoardCell(
                '${width.round()} dp · ${expanded ? 'Top 10' : 'Top 5'}',
                image,
              ),
            );
            await tester.pumpWidget(const SizedBox());
          }
        }
        await writeBoard(
          tester,
          '$_out/B01_bulletin_${_stage}_${theme.name}_text${scale.round()}.png',
          'Hot 100 Bulletin · ${theme.name} · text ${scale}x · $_stage',
          [cells],
          cellHeight: scale > 1 ? 2600 : 1600,
        );
      });
    }
  }
}

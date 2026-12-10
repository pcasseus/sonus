// Render evidence for EXPR-1.5-FINAL-POLISH items 6, 8 and 9: Chart
// Administration with cover artwork, the Song cover's "SONUS 100 NOW",
// and Settings' accurate "Where it is kept". Real pages, generated artwork,
// an in-memory database. Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_administration_page.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/listening_settings_page.dart';

import '../features/charts/support/qualified_play_fixtures.dart';
import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/homecoming/support/homecoming_playback_fakes.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

/// Chart Administration loads from SQLite and decodes file artwork, both
/// outside the fake clock; it is pumped in fixed rounds, as its own tests do.
Future<void> _settleRounds(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

Widget _app(Widget home, {double textScale = 1}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: baselineTheme(const SonusAppearanceSpec()),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: home,
);

void main() {
  sqfliteFfiInit();

  for (final scale in const [1.0, 2.0]) {
    testWidgets('Chart Administration with artwork, text $scale', (
      tester,
    ) async {
      setDevice(tester, ratio: 1.5);
      final art = BaselineArtworkFiles.ensure();
      final database = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      var number = 0;
      await tester.runAsync(() async {
        final db = await database.database;
        for (final (song, title, artist, count) in const [
          ('song-a', 'Small Doses', 'FLO', 32),
          ('song-b', 'Glass Horizon', 'Ada Lune', 30),
          ('song-c', 'Low Tide Letters', 'Mira Solenne', 27),
          ('song-d', 'Overpass', 'Juno Park', 27),
          ('song-e', 'Untitled Demo', 'Unknown', 12),
        ]) {
          for (var i = 0; i < count; i++) {
            await insertQualifiedPlay(
              db,
              songId: song,
              at: DateTime.utc(2026, 11, 1).add(Duration(hours: i * 7)),
              number: ++number,
              songTitle: title,
              artistName: artist,
            );
          }
        }
      });
      final service = ChartCorrectionService(
        store: SqliteChartCorrectionStore(database),
        changes: LibraryChangeSignal(),
        positions: () async => {
          'song-a': 3,
          'song-b': 4,
          'song-c': 5,
          'song-d': 6,
          'song-e': 40,
        },
        artwork: () async => {
          'song-a': art.path(BaselineArtwork.warmCover),
          'song-b': art.path(BaselineArtwork.coolCover),
          'song-c': art.path(BaselineArtwork.neutralCover),
          'song-d': art.path(BaselineArtwork.coolPortrait),
          // song-e: no artwork, the placeholder shows.
        },
      );
      await tester.pumpWidget(
        _app(ChartAdministrationPage(service: service), textScale: scale),
      );
      await _settleRounds(tester);
      final tag = scale == 1 ? '' : '_text2';
      await _shot(tester, '6a_chart_admin_list$tag');
      await tester.tap(find.byKey(const ValueKey('chart-admin-song-song-a')));
      await _settleRounds(tester);
      await _shot(tester, '6b_chart_admin_song$tag');
    });
  }

  testWidgets('Song cover: SONUS 100 NOW', (tester) async {
    setDevice(tester, ratio: 1.5);
    final art = BaselineArtworkFiles.ensure();
    final sources = HomePageSources()
      ..issue = issueOf([
        songCover(now: 3, artworkPath: art.path(BaselineArtwork.coolCover)),
      ]);
    final home = sources.controller();
    addTearDown(home.dispose);
    await tester.runAsync(home.load);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ChangeNotifierProvider<HomecomingController?>.value(
            value: home,
            child: HomecomingPage(
              actions: RecordingActions(),
              now: () => DateTime.utc(2026, 12, 4, 21),
              toLocal: (instant) => instant.toUtc(),
            ),
          ),
        ),
      ),
    );
    await settleArtwork(tester);
    expect(find.textContaining('SONUS 100 NOW'), findsWidgets);
    await _shot(tester, '9_song_cover');
  });

  testWidgets('Settings: Listening & Charts, where it is kept', (tester) async {
    setDevice(tester, ratio: 1.5);
    await tester.pumpWidget(_app(const ListeningSettingsPage()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('every device counts'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await _shot(tester, '8_settings_where_kept');
  });
}

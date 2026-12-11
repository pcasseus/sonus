// Sonus App Update 1.6: Chart Forecasting is its own page, opened from the
// Sonus 100, labelled as a projection, and usable at 320 dp and with
// large text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_forecast_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_forecast_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_forecast_page.dart';
import 'package:sonus_next/features/playlists/domain/presentation/playlist_sleeve_style.dart';
import 'package:sonus_next/features/playlists/presentation/widgets/playlist_sleeve.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

LifetimeChartInputs _inputs({int songs = 30}) => LifetimeChartInputs(
  events: [
    for (var s = 0; s < songs; s++)
      for (var i = 0; i < 2 + s; i++)
        ChartRankingEvent(
          entityId: 's$s',
          qualifiedAt: DateTime.utc(2026, 12, 7, 12, i),
        ),
  ],
  entities: {
    for (var s = 0; s < songs; s++)
      's$s': ChartEntitySnapshot(
        entityId: 's$s',
        title: 'A rather long song title number $s',
        artistName: 'Artist with a long name $s',
      ),
  },
  playCount: 0,
);

void main() {
  sqfliteFfiInit();
  late AppDatabase app;

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    await app.database;
  });
  tearDown(() => app.close());

  Future<ChartForecastService> pump(
    WidgetTester tester, {
    required DateTime now,
    int songs = 30,
    Size size = const Size(411, 900),
    double textScale = 1,
  }) async {
    final service = ChartForecastService(
      store: SqliteChartForecastStore(app),
      now: () => now,
      inputs: (_) async => _inputs(songs: songs),
    );
    addTearDown(service.dispose);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<ChartForecastService?>.value(
        value: service,
        child: MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const ChartForecastPage(),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    return service;
  }

  testWidgets('the Midweek edition is published and shown as a projection', (
    tester,
  ) async {
    await pump(tester, now: DateTime(2026, 12, 9, 12));
    expect(find.text('PROJECTED · NOT OFFICIAL'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('forecast-edition-early')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('forecast-edition-midweek')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('forecast-edition-final')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chart-forecast-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-row-1')), findsOneWidget);
    expect(find.text('A rather long song title number 29'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('jump to a position reaches rows not yet built', (tester) async {
    await pump(tester, now: DateTime(2026, 12, 9, 12));
    expect(find.byKey(const ValueKey('forecast-row-25')), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('forecast-jump-25')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('forecast-jump-25')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('forecast-row-25')), findsOneWidget);
  });

  testWidgets('too little listening publishes no positions', (tester) async {
    await pump(tester, now: DateTime(2026, 12, 9, 12), songs: 3);
    expect(
      find.byKey(const ValueKey('chart-forecast-insufficient')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('forecast-row-1')), findsNothing);
  });

  testWidgets('before Monday nothing is published yet', (tester) async {
    await pump(tester, now: DateTime(2026, 12, 6, 12));
    expect(find.byKey(const ValueKey('chart-forecast-none')), findsOneWidget);
  });

  testWidgets('fits 320 dp with large text', (tester) async {
    await pump(
      tester,
      now: DateTime(2026, 12, 9, 12),
      size: const Size(320, 640),
      textScale: 1.6,
    );
    expect(tester.takeException(), isNull);
    // The rows sit below the header at this size; they lay out cleanly too.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('forecast-row-1')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('forecast-row-1')), findsOneWidget);
  });

  testWidgets('a sleeve renders with no, one, three and four covers', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final collage in SleeveCollage.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          home: Scaffold(
            body: Wrap(
              children: [
                for (final n in [0, 1, 3, 4])
                  PlaylistSleeve(
                    artworkPaths: [for (var i = 0; i < n; i++) 'missing$i.jpg'],
                    size: 64,
                    style: PlaylistSleeveStyle(
                      collage: collage,
                      showTypeLabel: true,
                    ),
                    typeLabel: 'LIVING',
                    living: true,
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(PlaylistSleeve), findsNWidgets(4));
    }
  });
}

// App Update 1.5 Expression (B7): Settings → Advanced → Chart
// Administration. Every correction is previewed and confirmed (a reset by
// typing the title), shown with its before and after, kept in a history
// and undoable. B7 release hardening: a signed-in device makes changes only
// when its cloud carries them to every device; otherwise they are paused.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/features/sync/application/services/cloud_correction_readiness.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/account/application/controllers/account_controller.dart';
import 'package:sonus_next/features/account/domain/entities/account_user.dart';
import 'package:sonus_next/features/account/domain/repositories/account_repository.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_administration_page.dart';

import '../../support/qualified_play_fixtures.dart';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

String _text(String key) =>
    (find.byKey(ValueKey<String>(key)).evaluate().single.widget as Text).data!;

class _Account implements AccountRepository {
  _Account(this.currentUser);

  @override
  AccountUser? currentUser;

  @override
  Stream<AccountUser?> watchAuthState() => const Stream.empty();

  @override
  Future<AccountUser?> signInWithGoogle() async => currentUser;

  @override
  Future<void> signOut() async => currentUser = null;
}

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late ChartCorrectionService service;
  var plays = 0;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    plays = 0;
    service = ChartCorrectionService(
      store: SqliteChartCorrectionStore(database),
      changes: LibraryChangeSignal(),
      positions: () async => {'song-a': 1, 'song-b': 2},
    );
  });

  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    final db = await database.database;
    for (final (song, title, count) in [
      ('song-a', 'Alpha', 10),
      ('song-b', 'Bravo', 3),
    ]) {
      for (var i = 0; i < count; i++) {
        await insertQualifiedPlay(
          db,
          songId: song,
          at: DateTime.utc(2026, 11, 2 + i, 12),
          number: ++plays,
          songTitle: title,
          artistName: 'Artist $title',
        );
      }
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pump(
    WidgetTester tester, {
    bool signedIn = false,
    CloudCorrectionReadiness? readiness,
    double textScale = 1,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  }) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final account = AccountController(
      repository: _Account(
        signedIn ? const AccountUser(id: 'user-1', email: 'a@b.c') : null,
      ),
    )..initialize();
    addTearDown(account.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AccountController?>.value(value: account),
          Provider<CloudCorrectionReadiness?>.value(value: readiness),
        ],
        child: MaterialApp(
          theme: SonusThemeFactory.build(spec),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: child!,
          ),
          home: ChartAdministrationPage(service: service),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(_key(key));
    await tester.tap(_key(key));
    await settle(tester);
  }

  tearDown(() => database.close());

  testWidgets('lists songs by lifetime streams with their position; search '
      'finds any', (tester) async {
    await seed(tester);
    await pump(tester);

    expect(_key('chart-admin-intro'), findsOneWidget);
    expect(_key('chart-admin-device-notice'), findsNothing);
    expect(
      find.descendant(
        of: _key('chart-admin-song-song-a'),
        matching: find.text('Artist Alpha · 10 streams · #1 on the Sonus 100'),
      ),
      findsOneWidget,
    );
    await tester.enterText(_key('chart-admin-search'), 'brav');
    await settle(tester);
    expect(_key('chart-admin-song-song-a'), findsNothing);
    expect(_key('chart-admin-song-song-b'), findsOneWidget);
  });

  testWidgets('remove streams: validated, previewed, confirmed, then shown '
      'with history and Undo', (tester) async {
    await seed(tester);
    await pump(tester);
    await tap(tester, 'chart-admin-song-song-a');
    expect(
      find.descendant(of: _key('chart-admin-total'), matching: find.text('10')),
      findsOneWidget,
    );

    // Too many streams: said, and nothing can be reviewed.
    await tester.enterText(_key('chart-admin-amount'), '11');
    await settle(tester);
    expect(find.text('This song has 10 streams.'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_key('chart-admin-review')).onPressed,
      isNull,
    );

    await tester.enterText(_key('chart-admin-amount'), '3');
    await tester.enterText(_key('chart-admin-reason'), 'Left on repeat');
    await settle(tester);
    await tap(tester, 'chart-admin-review');
    expect(_text('chart-admin-preview'), 'Lifetime streams: 10 → 7');
    await tap(tester, 'chart-admin-confirm');

    expect(await tester.runAsync(() => service.effectiveTotal('song-a')), 7);
    expect(find.textContaining('Alpha: 7 streams, #1'), findsOneWidget);
    expect(_key('chart-admin-sync-line'), findsNothing);
    expect(
      find.textContaining('10 → 7 streams'),
      findsOneWidget,
      reason: 'the history shows before and after',
    );

    final history = await tester.runAsync(() => service.history());
    await tap(tester, 'chart-admin-undo-${history!.single.id}');
    expect(_text('chart-admin-preview'), 'Lifetime streams: 7 → 10');
    await tap(tester, 'chart-admin-confirm');
    expect(await tester.runAsync(() => service.effectiveTotal('song-a')), 10);
    expect(find.textContaining('Undone'), findsOneWidget);
  });

  testWidgets('a reset needs the song title typed', (tester) async {
    await seed(tester);
    await pump(tester);
    await tap(tester, 'chart-admin-song-song-b');
    await tester.tap(find.text('Reset'));
    await settle(tester);
    await tap(tester, 'chart-admin-review');

    expect(_text('chart-admin-preview'), 'Lifetime streams: 3 → 0');
    FilledButton confirm() =>
        tester.widget<FilledButton>(_key('chart-admin-confirm'));
    expect(confirm().onPressed, isNull);
    await tester.enterText(_key('chart-admin-type-title'), 'Brav');
    await settle(tester);
    expect(confirm().onPressed, isNull);
    await tester.enterText(_key('chart-admin-type-title'), 'Bravo');
    await settle(tester);
    await tap(tester, 'chart-admin-confirm');
    expect(await tester.runAsync(() => service.effectiveTotal('song-b')), 0);
  });

  testWidgets('remove sessions: the chosen ones stop counting', (tester) async {
    await seed(tester);
    await pump(tester);
    await tap(tester, 'chart-admin-song-song-b');
    await tester.tap(find.text('Remove sessions'));
    await settle(tester);
    expect(
      tester.widget<FilledButton>(_key('chart-admin-review')).onPressed,
      isNull,
    );
    await tap(tester, 'chart-admin-play-play-11');
    await tap(tester, 'chart-admin-play-play-12');
    await tap(tester, 'chart-admin-review');
    expect(_text('chart-admin-preview'), 'Lifetime streams: 3 → 1');
    expect(find.text('Remove 2 sessions?'), findsOneWidget);
    await tap(tester, 'chart-admin-confirm');
    expect(await tester.runAsync(() => service.effectiveTotal('song-b')), 1);
    expect(find.text('Removed'), findsNWidgets(2));
  });

  group('B7 hardening: signed in', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('with a cloud that carries corrections: changes are made and '
        'said to reach the other devices', (tester) async {
      await seed(tester);
      await pump(
        tester,
        signedIn: true,
        readiness: CloudCorrectionReadiness(() async => true),
      );
      expect(_key('chart-admin-device-notice'), findsOneWidget);
      expect(_key('chart-admin-sync-unavailable'), findsNothing);
      await tap(tester, 'chart-admin-song-song-a');
      await tester.enterText(_key('chart-admin-amount'), '1');
      await settle(tester);
      await tap(tester, 'chart-admin-review');
      expect(_key('chart-admin-sync-line'), findsOneWidget);
      await tap(tester, 'chart-admin-confirm');
      expect(await tester.runAsync(() => service.effectiveTotal('song-a')), 9);
    });

    for (final (name, readiness) in <(String, CloudCorrectionReadiness?)>[
      (
        'a cloud without the update',
        CloudCorrectionReadiness(() async => false),
      ),
      (
        'offline, never confirmed',
        CloudCorrectionReadiness(() async => throw StateError('offline')),
      ),
      ('no sync composed yet', null),
    ]) {
      testWidgets('$name: changes are paused, viewing still works', (
        tester,
      ) async {
        await seed(tester);
        // An earlier correction, made while signed out.
        await tester.runAsync(
          () => service.apply(
            AdjustStreamsRequest(
              id: 'earlier',
              song: const ChartCorrectionSong(
                songId: 'song-a',
                title: 'Alpha',
                artistName: 'Artist Alpha',
              ),
              amount: 1,
            ),
          ),
        );
        await pump(tester, signedIn: true, readiness: readiness);
        expect(_key('chart-admin-sync-unavailable'), findsOneWidget);
        await tap(tester, 'chart-admin-song-song-a');
        expect(
          find.descendant(
            of: _key('chart-admin-total'),
            matching: find.text('9'),
          ),
          findsOneWidget,
        );
        await tester.enterText(_key('chart-admin-amount'), '1');
        await settle(tester);
        expect(
          tester.widget<FilledButton>(_key('chart-admin-review')).onPressed,
          isNull,
        );
        expect(_key('chart-admin-undo-earlier'), findsNothing);
        expect(_key('chart-admin-sync-unavailable'), findsOneWidget);
        expect(
          await tester.runAsync(() => service.effectiveTotal('song-a')),
          9,
        );
      });
    }

    testWidgets('a confirmed cloud is remembered offline', (tester) async {
      SharedPreferences.setMockInitialValues({
        CloudCorrectionReadiness.preferenceKey: true,
      });
      await seed(tester);
      await pump(
        tester,
        signedIn: true,
        readiness: CloudCorrectionReadiness(
          () async => throw StateError('offline'),
        ),
      );
      expect(_key('chart-admin-device-notice'), findsOneWidget);
    });
  });

  for (final (name, spec, scale) in const [
    ('2x text', SonusAppearanceSpec(), 2.0),
    ('High contrast', SonusAppearanceSpec(highContrast: true), 1.0),
  ]) {
    testWidgets('$name: renders without overflow', (tester) async {
      await seed(tester);
      await pump(tester, textScale: scale, spec: spec);
      expect(tester.takeException(), isNull);
      await tap(tester, 'chart-admin-song-song-a');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('screen readers hear the figures and the method choices', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await seed(tester);
    await pump(tester);
    await tap(tester, 'chart-admin-song-song-a');
    expect(find.bySemanticsLabel('Lifetime streams: 10'), findsOneWidget);
    expect(find.bySemanticsLabel('Sonus 100: #1'), findsOneWidget);
    expect(find.text('Remove streams'), findsOneWidget);
    await tester.enterText(_key('chart-admin-amount'), '2');
    await settle(tester);
    await tap(tester, 'chart-admin-review');
    expect(
      find.bySemanticsLabel('Lifetime streams: from 10 to 8'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('large text: the methods are chips that wrap whole', (
    tester,
  ) async {
    await seed(tester);
    await pump(tester, textScale: 2);
    await tap(tester, 'chart-admin-song-song-b');
    expect(find.byType(SegmentedButton<Object>), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    await tester.tap(find.text('Reset'));
    await settle(tester);
    await tap(tester, 'chart-admin-review');
    expect(_text('chart-admin-preview'), 'Lifetime streams: 3 → 0');
    expect(tester.takeException(), isNull);
  });
}

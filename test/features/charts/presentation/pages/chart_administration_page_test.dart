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
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/charts/data/services/removed_stream_purge.dart';
import 'package:sonus_next/features/sync/application/services/cloud_correction_readiness.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/widgets/sonus_artwork_image.dart';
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
    // EXPR-1.5-FINAL (owner-approved integration 2026-12-10): the method
    // and the review say Adjust is lifetime-only.
    expect(
      _text('chart-admin-method-help'),
      contains('from the lifetime total only'),
    );
    await tap(tester, 'chart-admin-review');
    expect(_text('chart-admin-preview'), 'Lifetime streams: 10 → 7');
    expect(
      _text('chart-admin-lifetime-only'),
      'This changes lifetime totals only. Weekly and monthly charts, week '
      'and month Insights and listening history are not corrected.',
    );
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
    expect(_text('chart-admin-method-help'), contains('Lifetime totals only'));
    await tap(tester, 'chart-admin-review');

    expect(_text('chart-admin-preview'), 'Lifetime streams: 3 → 0');
    expect(_key('chart-admin-lifetime-only'), findsOneWidget);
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
    // Session removals correct the weeks they were heard in: no
    // lifetime-only line.
    expect(_key('chart-admin-lifetime-only'), findsNothing);
    // 1.6 production polish: the review says the removal is permanent.
    expect(
      _text('chart-admin-consequence'),
      'These sessions are permanently deleted from your listening history, '
      'with their listening time. This cannot be undone.',
    );
    expect(
      find.descendant(
        of: _key('chart-admin-confirm'),
        matching: find.text('Delete permanently'),
      ),
      findsOneWidget,
    );
    await tap(tester, 'chart-admin-confirm');
    expect(await tester.runAsync(() => service.effectiveTotal('song-b')), 1);
    expect(find.text('Removed'), findsNWidgets(2));
    // A removal offers no Undo.
    final removal = (await tester.runAsync(service.history))!.single;
    expect(_key('chart-admin-undo-${removal.id}'), findsNothing);
  });

  testWidgets('earlier removals: listed, and deleted only once confirmed', (
    tester,
  ) async {
    await seed(tester);
    final now = DateTime.utc(2026, 12, 12, 9);
    service = ChartCorrectionService(
      store: SqliteChartCorrectionStore(database),
      changes: LibraryChangeSignal(),
      purge: RemovedStreamPurge(database, nowUtc: () => now),
    );
    await tester.runAsync(() async {
      await SqliteChartCorrectionStore(
        database,
        nowUtc: () => DateTime.utc(2026, 12, 10, 20, 4),
      ).apply(
        RemoveSessionsRequest(
          id: 'r1',
          song: const ChartCorrectionSong(
            songId: 'song-b',
            title: 'Bravo',
            artistName: 'Artist Bravo',
          ),
          playIds: const ['play-11', 'play-12'],
        ),
      );
      await (await database.database).insert(
        DatabaseTables.chartCorrectionEffectMarks,
        {'entry_id': 'r1', 'processed_at_utc': now.toIso8601String()},
      );
    });
    await pump(tester);

    expect(_key('chart-admin-earlier'), findsOneWidget);
    expect(
      find.textContaining('2 sessions of 1 song you removed'),
      findsOneWidget,
    );
    await tap(tester, 'chart-admin-earlier-delete');
    expect(_key('chart-admin-earlier-dialog'), findsOneWidget);
    expect(find.text('Delete 2 sessions permanently?'), findsOneWidget);
    expect(find.text('Bravo · Artist Bravo: 2 sessions'), findsOneWidget);
    // Cancel deletes nothing.
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    Future<int> sessions() async => (await tester.runAsync(
      () async =>
          (await database.database).query(DatabaseTables.playbackSessions),
    ))!.length;
    expect(await sessions(), 13);

    await tap(tester, 'chart-admin-earlier-delete');
    await tap(tester, 'chart-admin-earlier-confirm');
    expect(await sessions(), 11);
    expect(find.text('2 sessions permanently deleted.'), findsOneWidget);
    expect(_key('chart-admin-earlier'), findsNothing);
    expect(await tester.runAsync(() => service.effectiveTotal('song-b')), 1);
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
      testWidgets('$name: changes are paused, viewing and the review still '
          'work, confirming does not', (tester) async {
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
        // CHART-ADMIN PHASE 1: the review opens (it changes nothing), and
        // Confirm stays disabled without a cloud that carries corrections.
        await tap(tester, 'chart-admin-review');
        expect(_text('chart-admin-preview'), 'Lifetime streams: 9 → 8');
        expect(_key('chart-admin-confirm-paused'), findsOneWidget);
        expect(
          tester.widget<FilledButton>(_key('chart-admin-confirm')).onPressed,
          isNull,
        );
        await tester.tap(find.text('Cancel'));
        await settle(tester);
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

  group('EXPR-1.5-FINAL-POLISH', () {
    Future<void> seedPlays(
      WidgetTester tester,
      List<(String, String, DateTime)> rows,
    ) => tester.runAsync(() async {
      final db = await database.database;
      for (final (song, title, at) in rows) {
        await insertQualifiedPlay(
          db,
          songId: song,
          at: at,
          number: ++plays,
          songTitle: title,
          artistName: 'Artist $title',
        );
      }
    });

    testWidgets('songs follow the Sonus 100: its positions first, and equal '
        'totals by who reached the count first, not by title', (tester) async {
      // Equal totals (AllTimeChartRankingEngine): Mike reached one stream
      // first, then Alpha, then Zulu.
      await seedPlays(tester, [
        ('song-a', 'Alpha', DateTime.utc(2026, 11, 2)),
        ('song-z', 'Zulu', DateTime.utc(2026, 11, 3)),
        ('song-m', 'Mike', DateTime.utc(2026, 11, 1)),
      ]);
      service = ChartCorrectionService(
        store: SqliteChartCorrectionStore(database),
        changes: LibraryChangeSignal(),
      );
      final stored = await tester.runAsync(() => service.songs());
      expect(
        [for (final s in stored!) s.songId],
        ['song-m', 'song-a', 'song-z'],
      );

      // The chart's own positions win where it gives them.
      service = ChartCorrectionService(
        store: SqliteChartCorrectionStore(database),
        changes: LibraryChangeSignal(),
        positions: () async => {'song-z': 1, 'song-a': 2},
      );
      await pump(tester);
      double top(String id) => tester.getTopLeft(_key(id)).dy;
      expect(
        top('chart-admin-song-song-z'),
        lessThan(top('chart-admin-song-song-a')),
      );
      expect(
        top('chart-admin-song-song-a'),
        lessThan(top('chart-admin-song-song-m')),
      );
    });

    testWidgets('cover artwork in the list and on the song page; a missing '
        'cover shows the placeholder', (tester) async {
      await seed(tester);
      service = ChartCorrectionService(
        store: SqliteChartCorrectionStore(database),
        changes: LibraryChangeSignal(),
        positions: () async => {'song-a': 1, 'song-b': 2},
        artwork: () async => {'song-a': '/art/alpha.jpg', 'song-b': null},
      );
      await pump(tester);
      SonusArtworkImage art(String key) =>
          tester.widget<SonusArtworkImage>(_key(key));
      expect(art('chart-admin-artwork-song-a').path, '/art/alpha.jpg');
      expect(art('chart-admin-artwork-song-b').path, isNull);
      expect(tester.takeException(), isNull);

      await tap(tester, 'chart-admin-song-song-a');
      expect(art('chart-admin-song-artwork').path, '/art/alpha.jpg');
    });

    testWidgets('large text: artwork rows stay readable without overflow', (
      tester,
    ) async {
      await seed(tester);
      service = ChartCorrectionService(
        store: SqliteChartCorrectionStore(database),
        changes: LibraryChangeSignal(),
        positions: () async => {'song-a': 1, 'song-b': 2},
        artwork: () async => {'song-a': null, 'song-b': null},
      );
      await pump(tester, textScale: 2);
      expect(tester.takeException(), isNull);
      await tap(tester, 'chart-admin-song-song-a');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'remove sessions: choose by date and time picks the sessions of that day '
      'sessions after the time',
      (tester) async {
        // Local wall-clock times; the last day is the picker's first choice.
        await seedPlays(tester, [
          ('song-a', 'Alpha', DateTime(2026, 11, 14, 9).toUtc()),
          ('song-a', 'Alpha', DateTime(2026, 11, 15, 7, 30).toUtc()),
          ('song-a', 'Alpha', DateTime(2026, 11, 15, 8, 0).toUtc()),
          ('song-a', 'Alpha', DateTime(2026, 11, 15, 22, 15).toUtc()),
        ]);
        await pump(tester);
        await tap(tester, 'chart-admin-song-song-a');
        await tester.tap(find.text('Remove sessions'));
        await settle(tester);

        await tap(tester, 'chart-admin-choose-by-time');
        // The date picker opens on the most recent day: Nov 15.
        await tester.tap(find.text('OK'));
        await settle(tester);
        // The time picker: switch to typing, then 07:45.
        await tester.tap(find.byIcon(Icons.keyboard_outlined));
        await settle(tester);
        final fields = find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(fields.at(0), '7');
        await tester.enterText(fields.at(1), '45');
        await settle(tester);
        await tester.tap(find.text('OK'));
        await settle(tester);

        expect(
          find.textContaining('Chose 2 sessions heard on Nov 15, 2026 after'),
          findsOneWidget,
        );
        final boxes = tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .map((box) => box.value)
            .toList();
        expect(boxes.where((value) => value == true), hasLength(2));
        expect(
          tester.widget<FilledButton>(_key('chart-admin-review')).onPressed,
          isNotNull,
        );
      },
    );
  });
}

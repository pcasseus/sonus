// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): Chart Administration's
// review shows the full impact of a correction before it is confirmed,
// computed on a copy (the live totals stay as they are until Confirm), and
// on a signed-in device whose cloud cannot carry corrections the review
// still renders while Confirm stays disabled. Synthetic data only.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/account/application/controllers/account_controller.dart';
import 'package:sonus_next/features/account/domain/entities/account_user.dart';
import 'package:sonus_next/features/account/domain/repositories/account_repository.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/domain/corrections/chart_audit.dart';
import 'package:sonus_next/features/charts/application/services/chart_audit_service.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_effect_store.dart';
import 'package:sonus_next/features/charts/application/services/correction_impact/chart_correction_impact_previewer.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/services/sqlite_correction_preview_copies.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_administration_page.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';
import 'package:sonus_next/features/sync/application/services/cloud_correction_readiness.dart';

import '../../support/synthetic_listening_fixtures.dart';

final _now = DateTime(2026, 11, 10, 12);

Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// The text of the keyed widget (a Text, or the one Text inside it).
String _text(String key) =>
    (find
                .descendant(
                  of: find.byKey(ValueKey<String>(key)),
                  matching: find.byType(Text),
                  matchRoot: true,
                )
                .evaluate()
                .first
                .widget
            as Text)
        .data!;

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

  late Directory dir;
  late AppDatabase database;
  late SqliteChartCorrectionStore store;
  late ChartCorrectionService service;
  late InMemoryChartAuditStandingStore standings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('sonus_impact_review_');
    await databaseFactoryFfi.setDatabasesPath(dir.path);
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    store = SqliteChartCorrectionStore(database, nowUtc: () => _now.toUtc());
    standings = InMemoryChartAuditStandingStore();
    service = ChartCorrectionService(
      store: store,
      changes: LibraryChangeSignal(),
      standings: standings,
      impact: ChartCorrectionImpactPreviewer(
        copies: SqliteCorrectionPreviewCopies(
          database,
          databaseFactory: databaseFactoryFfi,
        ),
        nowLocal: () => _now,
        momentsActivationUtc: DateTime.utc(2026, 10, 1),
      ),
    );
  });

  tearDown(() async {
    await database.close();
    await dir.delete(recursive: true);
  });

  /// B 10 plays Monday 2 Nov; A 12 plays Tuesday from 09:00 (#1 from its
  /// 11th, play-21); C 9 plays Tuesday from 10:00; the Moments told then.
  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    final db = await database.database;
    final listening = SyntheticListening(db);
    await listening.listen(
      song: 'b',
      artist: 'y',
      album: 'q',
      fromLocal: DateTime(2026, 11, 2, 9),
      count: 10,
    );
    await listening.listen(
      song: 'a',
      artist: 'x',
      album: 'p',
      fromLocal: DateTime(2026, 11, 3, 9),
      count: 12,
    );
    await listening.listen(
      song: 'c',
      artist: 'z',
      album: 'r',
      fromLocal: DateTime(2026, 11, 3, 10),
      count: 9,
    );
    final told = DateTime(2026, 11, 3, 11);
    await AllTimeMomentService(
      qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
      library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
      moments: SqliteChartMomentRepository(database),
      playbackSessions: SqlitePlaybackSessionRepository(PlaybackSessionDao(db)),
      activationUtc: DateTime.utc(2026, 10, 1),
      now: () => told,
      corrections: store,
    ).record(referenceLocal: told);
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

  /// Until the impact is worked out (real database work on the copy).
  Future<void> awaitImpact(WidgetTester tester) async {
    for (var i = 0; i < 200; i++) {
      if (_key('chart-admin-impact').evaluate().isNotEmpty ||
          _key('chart-admin-impact-failed').evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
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
    ChartAuditService? audit,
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
          Provider<ChartAuditService?>.value(value: audit),
        ],
        child: MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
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

  /// A's last four sessions (play-19 to play-22).
  Future<void> reviewRemovingLastFourOfA(WidgetTester tester) async {
    await tap(tester, 'chart-admin-song-song-a');
    await tester.ensureVisible(find.text('Remove sessions'));
    await tester.tap(find.text('Remove sessions'));
    await settle(tester);
    for (final n in [22, 21, 20, 19]) {
      // Large text: the list builds its rows as they scroll in.
      await tester.scrollUntilVisible(
        _key('chart-admin-play-play-$n'),
        120,
        scrollable: find
            .descendant(
              of: _key('chart-admin-song'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap(tester, 'chart-admin-play-play-$n');
    }
    await tester.scrollUntilVisible(
      _key('chart-admin-review'),
      120,
      scrollable: find
          .descendant(
            of: _key('chart-admin-song'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tap(tester, 'chart-admin-review');
    await awaitImpact(tester);
  }

  /// CHART-ADMIN PHASE 2: the review's details are grouped, closed until
  /// asked for; this opens every group.
  Future<void> openGroups(WidgetTester tester) async {
    for (final group in [
      'chart-admin-impact-group-charts',
      'chart-admin-impact-group-history',
      'chart-admin-impact-group-moments',
      'chart-admin-impact-group-not-worked-out',
    ]) {
      if (_key(group).evaluate().isEmpty) continue;
      await tester.ensureVisible(_key(group));
      await tester.pump();
      await tester.tap(
        find.descendant(of: _key(group), matching: find.byType(ListTile)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  testWidgets('the review shows the full impact before Confirm, and the '
      'live totals do not change until then', (tester) async {
    await seed(tester);
    await pump(tester);
    await reviewRemovingLastFourOfA(tester);

    expect(_text('chart-admin-preview'), 'Lifetime streams: 12 → 8');
    // The headline first; the details closed until asked for.
    expect(_text('chart-admin-impact-sonus100'), 'Sonus 100: #1 → #3');
    expect(find.text('Peak: #1 → #2'), findsOneWidget);
    expect(
      _text('chart-admin-impact-summary'),
      '5 Moments superseded · 2 recognised',
    );
    expect(_key('chart-admin-impact-albums'), findsNothing);
    await openGroups(tester);
    expect(find.text('2 other songs move.'), findsOneWidget);
    expect(
      _text('chart-admin-impact-albums'),
      'Albums & EPs · Synthetic Album p: #1 → #3',
    );
    expect(
      _text('chart-admin-impact-artist'),
      'Artist ranking · Synthetic Artist x: #1 → #3',
    );
    expect(
      find.text('Week of Nov 1, 2026: #1 → #3 · 12 → 8 streams'),
      findsOneWidget,
    );
    expect(
      _text('chart-admin-impact-song-stats'),
      'Song Stats: 1 week and 1 month change.',
    );
    expect(
      _text('chart-admin-impact-retracted'),
      'No longer supported by the corrected history (5):',
    );
    expect(
      _text('chart-admin-impact-implied'),
      'Newly implied by the corrected history (2):',
    );
    expect(_key('chart-admin-impact-not-reconstructed'), findsOneWidget);

    // Nothing has changed yet.
    expect(await tester.runAsync(() => store.effectiveTotal('song-a')), 12);
    expect(await tester.runAsync(() => store.history()), isEmpty);

    await tap(tester, 'chart-admin-confirm');
    expect(await tester.runAsync(() => store.effectiveTotal('song-a')), 8);

    // CHART-ADMIN PHASE 2: Chart Audit keeps the standing the review showed.
    final made = (await tester.runAsync(() => store.history()))!.single;
    final standing = (await tester.runAsync(
      () => standings.standing(made.id),
    ))!;
    expect(
      (
        standing.rankBefore,
        standing.rankAfter,
        standing.peakBefore,
        standing.peakAfter,
      ),
      (1, 3, 1, 2),
    );
  });

  testWidgets('CHART-ADMIN PHASE 2: after Confirm, Chart Audit (from Chart '
      'Administration) lists the correction with the standing the review '
      'showed', (tester) async {
    await seed(tester);
    final audit = ChartAuditService(
      history: store.history,
      ledger: store.ledger,
      effects: InMemoryCorrectionEffectStore(),
      standings: standings,
    );
    await pump(tester, audit: audit);
    expect(_key('chart-admin-open-audit'), findsOneWidget);
    await reviewRemovingLastFourOfA(tester);
    await tap(tester, 'chart-admin-confirm');
    await tester.pageBack();
    await settle(tester);
    await tap(tester, 'chart-admin-open-audit');
    expect(find.text('Chart Audit'), findsWidgets);
    expect(
      find.text('−4 streams · Previously #1 → Corrected #3'),
      findsOneWidget,
    );
  });

  testWidgets('without Chart Audit there is no entry point', (tester) async {
    await pump(tester);
    expect(_key('chart-admin-open-audit'), findsNothing);
  });

  testWidgets('signed in, a cloud that cannot carry corrections: the review '
      'and its impact render, Confirm stays disabled', (tester) async {
    await seed(tester);
    await pump(
      tester,
      signedIn: true,
      readiness: CloudCorrectionReadiness(() async => false),
    );
    expect(_key('chart-admin-sync-unavailable'), findsOneWidget);
    await reviewRemovingLastFourOfA(tester);

    expect(_key('chart-admin-impact'), findsOneWidget);
    expect(_key('chart-admin-confirm-paused'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_key('chart-admin-confirm')).onPressed,
      isNull,
    );
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(await tester.runAsync(() => store.effectiveTotal('song-a')), 12);
    expect(await tester.runAsync(() => store.history()), isEmpty);
  });

  testWidgets('2x text: the review with its impact renders without overflow', (
    tester,
  ) async {
    await seed(tester);
    await pump(tester, textScale: 2);
    await reviewRemovingLastFourOfA(tester);
    expect(_key('chart-admin-impact'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('screen readers hear the impact figures as from and to', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await seed(tester);
    await pump(tester);
    await reviewRemovingLastFourOfA(tester);
    expect(find.bySemanticsLabel('Sonus 100: from #1 to #3'), findsOneWidget);
    semantics.dispose();
  });
}

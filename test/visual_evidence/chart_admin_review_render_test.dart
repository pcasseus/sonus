// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): render evidence for
// Chart Administration's review flow on synthetic data (an in-memory
// database; no real listening). Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden; asserts only
// that nothing throws or overflows.
//
// The first two scenes were rendered before Phase 1 (the "before" set);
// with Phase 1 the same scenes show the impact preview, and a third scene
// (Moments told, then corrected history) shows every section.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
import 'package:sonus_next/features/charts/application/services/correction_impact/chart_correction_impact_previewer.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/services/sqlite_correction_preview_copies.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_administration_page.dart';
import 'package:sonus_next/features/sync/application/services/cloud_correction_readiness.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../features/charts/support/qualified_play_fixtures.dart';
import '../features/charts/support/synthetic_listening_fixtures.dart';
import '../support/bundled_fonts.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/baseline_fonts.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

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

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp).first);
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  sqfliteFfiInit();
  setUpAll(() async {
    await loadBaselineFonts();
    // CHART-ADMIN PHASE 2: real Roboto as a fallback, so arrows and the
    // minus sign render as the device draws them (not as test boxes).
    await loadRealRoboto();
    // The SDK's Roboto has no arrow (U+2192); a device's system fallback
    // draws it. Inter (bundled) stands in for that here.
    await loadBundledSonusFonts();
  });

  late Directory dir;
  late AppDatabase database;
  late ChartCorrectionService service;
  final now = DateTime(2026, 11, 20, 12);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('sonus_review_render_');
    await databaseFactoryFfi.setDatabasesPath(dir.path);
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final store = SqliteChartCorrectionStore(
      database,
      nowUtc: () => now.toUtc(),
    );
    service = ChartCorrectionService(
      store: store,
      changes: LibraryChangeSignal(),
      positions: () async => {'song-a': 1, 'song-b': 2},
      impact: ChartCorrectionImpactPreviewer(
        copies: SqliteCorrectionPreviewCopies(
          database,
          databaseFactory: databaseFactoryFfi,
        ),
        nowLocal: () => now,
        momentsActivationUtc: DateTime.utc(2026, 10, 1),
      ),
    );
  });
  tearDown(() async {
    await database.close();
    await dir.delete(recursive: true);
  });

  /// Scene 3: B (10 plays, Mon 16 Nov), A (12, Tue 17 Nov 09:00, #1 from
  /// its 11th) and C (9, Tue 10:00), with the Moments Sonus told then.
  Future<void> seedWithMoments(WidgetTester tester) =>
      tester.runAsync(() async {
        final db = await database.database;
        final listening = SyntheticListening(db);
        for (final (song, artist, album, from, count) in [
          ('b', 'y', 'q', DateTime(2026, 11, 9, 9), 10),
          ('a', 'x', 'p', DateTime(2026, 11, 10, 9), 12),
          ('c', 'z', 'r', DateTime(2026, 11, 10, 10), 9),
        ]) {
          await listening.listen(
            song: song,
            artist: artist,
            album: album,
            fromLocal: from,
            count: count,
            songTitle: 'Synthetic Song ${song.toUpperCase()}',
            artistName: 'Synthetic Artist ${artist.toUpperCase()}',
            albumTitle: 'Synthetic Album ${album.toUpperCase()}',
          );
        }
        final told = DateTime(2026, 11, 10, 11);
        await AllTimeMomentService(
          qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
          library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
          moments: SqliteChartMomentRepository(database),
          playbackSessions: SqlitePlaybackSessionRepository(
            PlaybackSessionDao(db),
          ),
          activationUtc: DateTime.utc(2026, 10, 1),
          now: () => told,
        ).record(referenceLocal: told);
      });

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

  /// The review's content, scrolled to its end.
  Future<void> scrollReview(WidgetTester tester) async {
    final scroll = find.descendant(
      of: _key('chart-admin-confirm-dialog'),
      matching: find.byType(Scrollable),
    );
    if (scroll.evaluate().isEmpty) return;
    await tester.drag(scroll.first, const Offset(0, -3000));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Synthetic listening: "Synthetic Song A" heard 12 times, "Synthetic
  /// Song B" 9 times, one a day from 2 Nov 2026 at noon (local).
  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    final db = await database.database;
    var number = 0;
    for (final (song, title, count) in [
      ('song-a', 'Synthetic Song A', 12),
      ('song-b', 'Synthetic Song B', 9),
    ]) {
      for (var i = 0; i < count; i++) {
        await insertQualifiedPlay(
          db,
          songId: song,
          at: DateTime(2026, 11, 2 + i, 12).toUtc(),
          number: ++number,
          songTitle: title,
          artistName: 'Synthetic Artist',
        );
      }
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pump(
    WidgetTester tester, {
    required bool signedIn,
    CloudCorrectionReadiness? readiness,
    double textScale = 1,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  }) async {
    tester.view.physicalSize = const Size(384, 832) * 2.8125;
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.reset);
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
          debugShowCheckedModeBanner: false,
          theme: _withRealFallback(baselineTheme(spec)),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: ChartAdministrationPage(service: service),
        ),
      ),
    );
    await settle(tester);
  }

  /// Opens one of the review's groups (CHART-ADMIN PHASE 2).
  Future<void> openGroup(WidgetTester tester, String key) async {
    await tester.ensureVisible(_key(key));
    await tester.pump();
    await tester.tap(
      find.descendant(of: _key(key), matching: find.byType(ListTile)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(_key(key));
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(_key(key));
    await tester.tap(_key(key));
    await settle(tester);
  }

  Future<void> chooseTwoSessions(WidgetTester tester) async {
    await tap(tester, 'chart-admin-song-song-a');
    await tester.tap(find.text('Remove sessions'));
    await settle(tester);
    await tap(tester, 'chart-admin-play-play-12');
    await tap(tester, 'chart-admin-play-play-11');
    await tester.ensureVisible(_key('chart-admin-review'));
    await settle(tester);
  }

  testWidgets('signed out: the song page and the review', (tester) async {
    await seed(tester);
    await pump(tester, signedIn: false);
    await chooseTwoSessions(tester);
    await _shot(tester, 'review_flow_signed_out_1_song_page');
    await tap(tester, 'chart-admin-review');
    await awaitImpact(tester);
    await _shot(tester, 'review_flow_signed_out_2_review');
    await scrollReview(tester);
    await _shot(tester, 'review_flow_signed_out_3_review_end');
  });

  testWidgets('signed in, the cloud cannot carry corrections yet: the song '
      'page and, where it opens, the review', (tester) async {
    await seed(tester);
    await pump(
      tester,
      signedIn: true,
      readiness: CloudCorrectionReadiness(() async => false),
    );
    await chooseTwoSessions(tester);
    await _shot(tester, 'review_flow_paused_1_song_page');
    final review = tester.widget<FilledButton>(_key('chart-admin-review'));
    if (review.onPressed != null) {
      await tap(tester, 'chart-admin-review');
      await awaitImpact(tester);
      await _shot(tester, 'review_flow_paused_2_review');
      await scrollReview(tester);
      await _shot(tester, 'review_flow_paused_3_review_end');
    }
  });

  testWidgets('Moments told, then a correction: every section of the '
      'impact', (tester) async {
    await seedWithMoments(tester);
    await pump(tester, signedIn: false);
    await tap(tester, 'chart-admin-song-song-a');
    await tester.tap(find.text('Remove sessions'));
    await settle(tester);
    for (final n in [22, 21, 20, 19]) {
      await tap(tester, 'chart-admin-play-play-$n');
    }
    await tester.ensureVisible(_key('chart-admin-review'));
    await settle(tester);
    await _shot(tester, 'review_flow_moments_1_song_page');
    await tap(tester, 'chart-admin-review');
    await awaitImpact(tester);
    await _shot(tester, 'review_flow_moments_2_review');
    // CHART-ADMIN PHASE 2: the details, grouped, opened one by one.
    await openGroup(tester, 'chart-admin-impact-group-moments');
    await _shot(tester, 'review_flow_moments_2b_moments_open');
    await openGroup(tester, 'chart-admin-impact-group-charts');
    await _shot(tester, 'review_flow_moments_2c_charts_open');
    final scroll = find.descendant(
      of: _key('chart-admin-confirm-dialog'),
      matching: find.byType(Scrollable),
    );
    await tester.drag(scroll.first, const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 400));
    await _shot(tester, 'review_flow_moments_3_review_middle');
    await scrollReview(tester);
    await _shot(tester, 'review_flow_moments_4_review_end');
  });

  for (final (name, scale, spec) in [
    ('text_1_3x', 1.3, const SonusAppearanceSpec()),
    ('text_2x', 2.0, const SonusAppearanceSpec()),
    ('high_contrast', 1.0, const SonusAppearanceSpec(highContrast: true)),
  ]) {
    testWidgets('CHART-ADMIN PHASE 2: the revised review, $name', (
      tester,
    ) async {
      await seedWithMoments(tester);
      await pump(tester, signedIn: false, textScale: scale, spec: spec);
      await tap(tester, 'chart-admin-song-song-a');
      await tester.tap(find.text('Remove sessions'));
      await settle(tester);
      for (final n in [22, 21, 20, 19]) {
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
      await settle(tester);
      await tap(tester, 'chart-admin-review');
      await awaitImpact(tester);
      await _shot(tester, 'review_revised_${name}_1_headline');
      await openGroup(tester, 'chart-admin-impact-group-moments');
      await _shot(tester, 'review_revised_${name}_2_moments_open');
    });
  }
}

/// [theme] with real Roboto behind every style, for glyphs the bundled
/// fonts lack (arrows, the minus sign).
ThemeData _withRealFallback(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(fontFamilyFallback: [realRobotoFamily, 'Inter']),
);

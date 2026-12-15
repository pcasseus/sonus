import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/features/player/domain/models/audio_effects.dart';
import 'package:sonus_next/features/player/domain/services/playback_audio_effects.dart';
import 'package:sonus_next/features/player/domain/services/playback_loudness_source.dart';
import 'package:sonus_next/features/player/domain/services/playback_transitions.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_handoff.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';
import 'package:sonus_next/core/build/sonus_build_info.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/account/application/controllers/account_controller.dart';
import 'package:sonus_next/features/account/application/repositories/local_account_binding_repository.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/import/application/services/import_review_service.dart';
import 'package:sonus_next/features/import/application/services/import_workflow_service.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/application/controllers/playback_preferences_controller.dart';
import 'package:sonus_next/features/player/data/services/playback_preferences_store.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/application/controllers/metadata_intelligence_settings_controller.dart';
import 'package:sonus_next/features/settings/data/app_info_service.dart';
import 'package:sonus_next/features/settings/domain/models/settings_data_coverage.dart';
import 'package:sonus_next/features/settings/presentation/pages/about_sonus_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/accessibility_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/account_cloud_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/appearance_summary_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/data_privacy_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/library_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/listening_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/metadata_intelligence_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/playback_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/settings_page.dart';
import 'package:sonus_next/features/settings/presentation/widgets/settings/settings_section.dart';
import 'package:sonus_next/features/sync/application/controllers/sync_controller.dart';
import 'package:sonus_next/features/sync/application/models/sync_failure.dart';
import 'package:sonus_next/features/sync/application/services/sync_run_guard.dart';
import 'package:sonus_next/features/sync/application/services/sync_service.dart';

import '../../../../support/settings_test_fakes.dart';

ValueKey<String> _key(String value) => ValueKey<String>(value);

/// Everything the Settings pages read, wired with test doubles.
class _Harness {
  _Harness._({
    required this.appearance,
    required this.playback,
    required this.metadata,
    required this.library,
    required this.reviews,
  });

  final AppearanceController appearance;
  final PlaybackPreferencesController playback;
  final MetadataIntelligenceSettingsController metadata;
  final FakeLibrary? library;
  final FakeReviews reviews;

  static Future<_Harness> create({
    bool withLibrary = true,
    PlaybackAudioEffects? effects,
    PlaybackTransitions? transitions,
  }) async {
    SharedPreferences.setMockInitialValues({});

    final appearance = await loadedAppearanceController();
    final engine = FakeModeEngine();
    final storage = <String, String>{};
    final playback = PlaybackPreferencesController(
      store: PlaybackPreferencesStore.forTesting(
        getString: (key) async => storage[key],
        setString: (key, value) async => storage[key] = value,
      ),
      coordinator: PlaybackCoordinator(engine: engine),
      effects: effects,
      transitions: transitions,
    );
    await playback.load();
    final metadata = MetadataIntelligenceSettingsController();
    await metadata.load();

    final harness = _Harness._(
      appearance: appearance,
      playback: playback,
      metadata: metadata,
      library: withLibrary
          ? FakeLibrary(
              tracks: [
                settingsTrack('ok'),
                settingsTrack('missing', available: false),
                settingsTrack('blocked', blocked: true),
              ],
              albumCount: 2,
              artistCount: 3,
            )
          : null,
      reviews: FakeReviews(pending: 5),
    );

    addTearDown(appearance.dispose);
    addTearDown(playback.dispose);
    addTearDown(metadata.dispose);
    addTearDown(engine.dispose);
    return harness;
  }

  Widget app(
    Widget home, {
    SonusThemeId theme = SonusThemeId.concreteSpray,
    double textScale = 1,
    AccountController? account,
    SonusAppearanceSpec? spec,
    ChartCorrectionService? corrections,
  }) {
    return MultiProvider(
      providers: [
        Provider<ChartCorrectionService?>.value(value: corrections),
        ChangeNotifierProvider<AppearanceController>.value(value: appearance),
        ChangeNotifierProvider<PlaybackPreferencesController>.value(
          value: playback,
        ),
        ChangeNotifierProvider<MetadataIntelligenceSettingsController>.value(
          value: metadata,
        ),
        Provider<LibraryQueryRepository?>.value(value: library),
        Provider<ImportWorkflowService?>.value(
          value: library == null ? null : FakeImports(sourceCount: 2),
        ),
        Provider<ImportReviewService?>.value(
          value: library == null ? null : reviews,
        ),
        ChangeNotifierProvider<AccountController?>.value(value: account),
      ],
      child: MaterialApp(
        theme: SonusThemeFactory.build(
          spec ?? SonusAppearanceSpec(themeId: theme),
        ),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: child!,
        ),
        home: home,
      ),
    );
  }
}

Future<void> _openFromLanding(WidgetTester tester, String key) async {
  final tile = find.byKey(_key(key));
  await tester.scrollUntilVisible(
    tile,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  group('landing page', () {
    testWidgets('groups every area into sections', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      final harness = await _Harness.create();

      await tester.pumpWidget(
        harness.app(const Scaffold(body: SettingsPage())),
      );
      await tester.pumpAndSettle();

      for (final section in [
        'Account',
        'Experience',
        'Library',
        'Listening',
        'Data',
        'About',
      ]) {
        expect(
          tester.getSemantics(find.text(section)),
          matchesSemantics(label: section, isHeader: true),
          reason: section,
        );
      }
      for (final key in [
        'settings-account-cloud',
        'settings-appearance',
        'settings-accessibility',
        'settings-playback',
        'settings-library',
        'settings-metadata-intelligence',
        'settings-listening',
        'settings-backup-restore',
        'settings-data-privacy',
        'settings-about',
      ]) {
        expect(find.byKey(_key(key)), findsOneWidget, reason: key);
      }
      // App Update 1.5 Expression (B7): only where the Sonus 100 is.
      expect(find.text('Advanced'), findsNothing);
      expect(find.byKey(_key('settings-chart-administration')), findsNothing);
      semantics.dispose();
    });

    testWidgets('Advanced offers Chart Administration where the Sonus 100 '
        'is', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      final harness = await _Harness.create();
      final database = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(database.close);

      await tester.pumpWidget(
        harness.app(
          const Scaffold(body: SettingsPage()),
          corrections: ChartCorrectionService(
            store: SqliteChartCorrectionStore(database),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text('Advanced')),
        matchesSemantics(label: 'Advanced', isHeader: true),
      );
      expect(find.text('Chart Administration'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('summaries reflect the live preferences', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create();

      await tester.pumpWidget(
        harness.app(const Scaffold(body: SettingsPage())),
      );
      await tester.pumpAndSettle();

      String summary(String key) =>
          tester.widget<Text>(find.byKey(_key(key))).data!;

      expect(
        summary('settings-appearance-subtitle'),
        'Concrete & Spray · Street Bold',
      );
      // REF-18: no Cover Art Archive wording, even with the older
      // suggestions choice still saved.
      expect(
        summary('settings-metadata-intelligence-subtitle'),
        'On. Sonus can search MusicBrainz.',
      );
      expect(find.textContaining('cover art'), findsNothing);
      expect(find.textContaining('Cover Art Archive'), findsNothing);
      expect(
        summary('settings-accessibility-subtitle'),
        'Contrast, motion and visual effects.',
      );
      expect(
        summary('settings-playback-subtitle'),
        'Shuffle and repeat, and how playback behaves.',
      );

      await harness.appearance.setHighContrast(true);
      await harness.playback.setRememberShuffleAndRepeat(true);
      await harness.metadata.setOnlineMetadataLookupEnabled(false);
      await tester.pumpAndSettle();

      expect(summary('settings-accessibility-subtitle'), 'High contrast on');
      expect(
        summary('settings-playback-subtitle'),
        'Remembers shuffle and repeat.',
      );
      expect(
        summary('settings-metadata-intelligence-subtitle'),
        'Off. Metadata lookups stay offline.',
      );
    });

    testWidgets('every row opens its destination', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      stubAppInfoChannel(tester, null);
      final harness = await _Harness.create();

      for (final (row, page) in [
        ('settings-account-cloud', 'account-cloud-settings-page'),
        ('settings-appearance', 'appearance-settings-page'),
        ('settings-accessibility', 'accessibility-settings-page'),
        ('settings-playback', 'playback-settings-page'),
        ('settings-library', 'library-settings-page'),
        (
          'settings-metadata-intelligence',
          'metadata-intelligence-settings-page',
        ),
        ('settings-listening', 'listening-settings-page'),
        ('settings-backup-restore', 'recovery-unavailable'),
        ('settings-data-privacy', 'data-privacy-page'),
        ('settings-about', 'about-sonus-page'),
      ]) {
        await tester.pumpWidget(
          harness.app(const Scaffold(body: SettingsPage())),
        );
        await tester.pumpAndSettle();

        await _openFromLanding(tester, row);

        expect(find.byKey(_key(page)), findsOneWidget, reason: row);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });

    for (final themeId in SonusThemeId.values) {
      testWidgets('lays out in ${themeId.label} at 320dp with 2x text', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(320, 3000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final harness = await _Harness.create();

        await tester.pumpWidget(
          harness.app(
            const Scaffold(body: SettingsPage()),
            theme: themeId,
            textScale: 2,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('account summary', () {
    AccountController account({bool signedIn = true}) => AccountController(
      repository: FakeSettingsAccountRepository(
        currentUser: signedIn ? settingsTestUser : null,
      ),
    );

    SyncRunResult success() => SyncRunResult(
      userId: 'user-1',
      startedAt: DateTime.utc(2026, 10, 6, 18),
      completedAt: DateTime.utc(2026, 10, 6, 18, 1),
      claimedUnownedCount: 0,
      pendingBeforePush: 0,
      pulledRecordCount: 0,
      pendingAfterSync: 0,
    );

    test('explains unconfigured and signed-out states', () {
      expect(accountCloudSummary(null, null), (
        'Sign-in is not configured for this build.',
        false,
      ));
      expect(accountCloudSummary(account(signedIn: false), null), (
        'Not signed in. Sonus works fully offline.',
        false,
      ));
    });

    test('shows the signed-in name and sync state', () async {
      final sync = SyncController.forTesting(
        synchronize: (_) async => success(),
      );

      expect(accountCloudSummary(account(), sync), (
        'Person Example · Not synced yet',
        false,
      ));

      await sync.synchronize('user-1');
      expect(accountCloudSummary(account(), sync), (
        'Person Example · Up to date',
        false,
      ));
    });

    test('flags conflicts, recovery holds and failures', () async {
      final conflict = SyncController.forTesting(
        synchronize: (_) async => throw const LocalAccountBindingConflict(
          boundUserId: 'user-old',
          requestedUserId: 'user-1',
        ),
      );
      await conflict.synchronize('user-1');
      expect(accountCloudSummary(account(), conflict), (
        'This library is linked to a different account.',
        true,
      ));

      final held = SyncController.forTesting(
        synchronize: (_) async =>
            throw const SyncHeldForRecovery(SyncHoldReason.assessmentRequired),
      );
      await held.synchronize('user-1');
      expect(accountCloudSummary(account(), held), (
        'Cloud sync is paused for recovery review.',
        true,
      ));

      final failing = SyncController.forTesting(
        synchronize: (_) async => throw StateError('network'),
      );
      await failing.synchronize('user-1');
      expect(accountCloudSummary(account(), failing), (
        'Sync could not finish. Sonus will try again.',
        true,
      ));
    });

    test('DQA-01: a cloud-not-ready pause says a cloud update is required, '
        'not "Not synced yet"', () async {
      final paused = SyncController.forTesting(
        synchronize: (_) async =>
            throw CloudContractMismatch('no server revision'),
      );
      addTearDown(paused.dispose);

      await paused.synchronize('user-1');

      expect(paused.isPaused, isTrue);
      expect(paused.lastSuccessfulSync, isNull);
      expect(accountCloudSummary(account(), paused), (
        'Sync paused — cloud update required',
        true,
      ));
    });
  });

  group('Playback', () {
    testWidgets('the tile and its page are named "Audio & Playback" (App '
        'Update 1.7, D1, F4-1)', (tester) async {
      final harness = await _Harness.create();
      await tester.pumpWidget(
        harness.app(const Scaffold(body: SettingsPage())),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(_key('settings-playback'));
      await tester.scrollUntilVisible(
        tile,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(of: tile, matching: find.text('Audio & Playback')),
        findsOneWidget,
      );

      await _openFromLanding(tester, 'settings-playback');
      expect(find.byKey(_key('playback-settings-page')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Audio & Playback'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('remembering shuffle and repeat is a real, saved choice', (
      tester,
    ) async {
      final harness = await _Harness.create();
      await tester.pumpWidget(harness.app(const PlaybackSettingsPage()));
      await tester.pumpAndSettle();

      expect(
        find.text('Off: every launch starts with shuffle and repeat off.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(_key('playback-remember-shuffle-repeat')));
      await tester.pumpAndSettle();

      expect(harness.playback.preferences.rememberShuffleAndRepeat, isTrue);
      expect(find.text('Saved: shuffle off, repeat off.'), findsOneWidget);
    });

    testWidgets('offers no controls the player cannot honour', (tester) async {
      final harness = await _Harness.create();
      await tester.pumpWidget(harness.app(const PlaybackSettingsPage()));
      await tester.pumpAndSettle();

      expect(find.byType(Switch), findsOneWidget);
      for (final missing in [
        'Equalizer',
        'Equaliser',
        'Crossfade',
        'Gapless',
        'Fusion',
        'silence',
        'ReplayGain',
        'Normalization',
        'levelling',
        'Sound',
      ]) {
        expect(find.textContaining(missing), findsNothing, reason: missing);
      }
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('with the native engine, volume levelling and the '
        'equaliser are real, saved choices (F4)', (tester) async {
      final effects = _RecordingEffects();
      final harness = await _Harness.create(effects: effects);
      await tester.pumpWidget(harness.app(const PlaybackSettingsPage()));
      await tester.pumpAndSettle();

      expect(find.byKey(_key('playback-sound-section')), findsOneWidget);
      // Transitions are offered only by an engine that plays them.
      expect(find.textContaining('Crossfade'), findsNothing);
      expect(find.textContaining('Fusion'), findsNothing);
      expect(find.textContaining('silence'), findsNothing);
      expect(find.textContaining('Gapless'), findsNothing);

      await tester.scrollUntilVisible(
        find.byKey(_key('playback-loudness-album')),
        100,
      );
      await tester.tap(find.byKey(_key('playback-loudness-album')));
      await tester.pumpAndSettle();
      expect(harness.playback.preferences.loudnessMode, LoudnessMode.album);
      expect(effects.calls, contains('loudness album'));
      expect(find.textContaining('keep their difference'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(_key('playback-eq-vocal')),
        100,
      );
      await tester.tap(find.byKey(_key('playback-eq-vocal')));
      await tester.pumpAndSettle();
      expect(harness.playback.preferences.eqPreset, EqPreset.vocal);
      expect(effects.calls.last, 'eq vocal');
      final chip = tester.widget<ChoiceChip>(
        find.byKey(_key('playback-eq-vocal')),
      );
      expect(chip.selected, isTrue);
      expect(chip.showCheckmark, isTrue);
    });

    testWidgets('with an engine that plays transitions, crossfade, Fusion '
        'and skip silence are real, saved choices, off by default (F4-2, '
        'F5, F4-3)', (tester) async {
      final transitions = _RecordingTransitions();
      final harness = await _Harness.create(
        effects: _RecordingEffects(),
        transitions: transitions,
      );
      await tester.pumpWidget(harness.app(const PlaybackSettingsPage()));
      await tester.pumpAndSettle();

      expect(transitions.applied.single, PlaybackTransitionSettings.off);
      expect(find.textContaining('Gapless'), findsNothing);

      final silence = find.byKey(_key('playback-skip-silence'));
      await tester.scrollUntilVisible(silence, 100);
      expect(
        find.text('Skip silence at the start and end of songs'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Only where Sonus has fully checked the song. Albums that play '
          'continuously are never changed. Your files aren\'t modified.',
        ),
        findsOneWidget,
      );
      expect(tester.widget<SwitchListTile>(silence).value, isFalse);
      await tester.ensureVisible(silence);
      await tester.pumpAndSettle();
      await tester.tap(silence);
      await tester.pumpAndSettle();
      expect(harness.playback.preferences.transitions.skipSilence, isTrue);
      expect(transitions.applied.last.skipSilence, isTrue);

      final crossfade = find.byKey(_key('playback-crossfade'));
      await tester.scrollUntilVisible(crossfade, -100);
      expect(tester.widget<SwitchListTile>(crossfade).value, isFalse);
      expect(find.byKey(_key('playback-crossfade-length-nine')), findsNothing);
      await tester.ensureVisible(crossfade);
      await tester.pumpAndSettle();
      await tester.tap(crossfade);
      await tester.pumpAndSettle();
      final nine = find.byKey(_key('playback-crossfade-length-nine'));
      await tester.scrollUntilVisible(nine, 100);
      await tester.ensureVisible(nine);
      await tester.pumpAndSettle();
      await tester.tap(nine);
      await tester.pumpAndSettle();
      expect(
        harness.playback.preferences.transitions.crossfadeDuration,
        const Duration(seconds: 9),
      );

      final fusion = find.byKey(_key('playback-fusion'));
      await tester.scrollUntilVisible(fusion, 100);
      await tester.ensureVisible(fusion);
      await tester.pumpAndSettle();
      await tester.tap(fusion);
      await tester.pumpAndSettle();
      final bold = find.byKey(_key('playback-fusion-personality-bold'));
      await tester.scrollUntilVisible(bold, 100);
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(_key('playback-fusion-personality-balanced')),
            )
            .selected,
        isTrue,
        reason: 'Balanced is the default style',
      );
      await tester.ensureVisible(bold);
      await tester.pumpAndSettle();
      await tester.tap(bold);
      await tester.pumpAndSettle();
      expect(
        transitions.applied.last,
        const PlaybackTransitionSettings(
          crossfadeEnabled: true,
          crossfadeDuration: Duration(seconds: 9),
          fusionEnabled: true,
          fusionPersonality: FusionPersonality.bold,
          skipSilence: true,
        ),
      );
      expect(
        harness.playback.preferences.transitions,
        transitions.applied.last,
      );
    });

    testWidgets('explains when playback settings are unavailable', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: PlaybackSettingsPage()));

      expect(find.byKey(_key('playback-settings-unavailable')), findsOneWidget);
    });
  });

  group('Library & Imports', () {
    testWidgets('summarises the library and links to every tool', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const LibrarySettingsPage()));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(_key('library-settings-counts'))).data,
        '3 songs · 2 albums · 3 artists',
      );
      expect(find.text('2 music folders'), findsOneWidget);
      expect(find.text('5 songs need review.'), findsOneWidget);
      expect(find.text('1 song cannot be played.'), findsOneWidget);
      expect(find.text('1 song excluded from playback.'), findsOneWidget);
    });

    testWidgets('lists unavailable songs read-only', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const LibrarySettingsPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_key('library-settings-unavailable-songs')));
      await tester.pumpAndSettle();

      expect(find.byKey(_key('unavailable-songs-page')), findsOneWidget);
      expect(find.byKey(_key('unavailable-song-missing')), findsOneWidget);
      expect(find.byKey(_key('unavailable-song-ok')), findsNothing);
      expect(find.text('1 unavailable song'), findsOneWidget);
    });

    testWidgets('keeps its links while the library is still opening', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create(withLibrary: false);

      await tester.pumpWidget(harness.app(const LibrarySettingsPage()));
      await tester.pumpAndSettle();

      expect(find.byKey(_key('library-settings-unavailable')), findsOneWidget);
      expect(find.byKey(_key('settings-blacklisted-songs')), findsOneWidget);
      expect(find.byKey(_key('library-settings-imports')), findsOneWidget);
      expect(
        tester
            .widget<SettingsNavTile>(
              find.byKey(_key('library-settings-review')),
            )
            .onTap,
        isNull,
      );
    });

    testWidgets('a failed summary can be retried', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create();
      harness.library!.fail = true;

      await tester.pumpWidget(harness.app(const LibrarySettingsPage()));
      await tester.pumpAndSettle();

      expect(
        find.byKey(_key('library-settings-summary-error')),
        findsOneWidget,
      );

      harness.library!.fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byKey(_key('library-settings-counts')), findsOneWidget);
    });
  });

  group('Listening & Charts', () {
    testWidgets('links to history, insights and charts', (tester) async {
      final harness = await _Harness.create();
      await tester.pumpWidget(harness.app(const ListeningSettingsPage()));
      await tester.pumpAndSettle();

      for (final key in [
        'settings-listening-history',
        'settings-monthly-insights',
        'settings-year-in-sonus',
        'settings-personal-charts',
        'settings-moments-archive',
      ]) {
        expect(find.byKey(_key(key)), findsOneWidget, reason: key);
      }
      // App Update 1.5 (B7): the Moments archive opens from here.
      await tester.ensureVisible(find.byKey(_key('settings-moments-archive')));
      await tester.tap(find.byKey(_key('settings-moments-archive')));
      await tester.pumpAndSettle();
      expect(find.byKey(_key('moments-archive-page')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      // B7: never backfilled; corrections can only remove streams.
      expect(find.textContaining('never backfilled'), findsOneWidget);
      expect(
        find.textContaining('can only remove accidental streams'),
        findsOneWidget,
      );
      // EXPR-1.5-FINAL-POLISH: history syncs; only the weekly records,
      // recorded weeks and covers stay on the device.
      expect(find.textContaining('not synced to the cloud'), findsNothing);
      expect(
        find.textContaining('sync to your account, so every device counts'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Chart corrections sync once your cloud supports'),
        findsOneWidget,
      );
    });
  });

  group('Your data & privacy', () {
    testWidgets('lists exactly what backups include and leave out', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const DataPrivacyPage()));
      await tester.pumpAndSettle();

      final included = tester
          .widget<Text>(
            find
                .descendant(
                  of: find.byKey(_key('data-privacy-in-backups')),
                  matching: find.byType(Text),
                )
                .last,
          )
          .data!;
      for (final item in SettingsDataCoverage.inBackups) {
        expect(included, contains(item));
      }
      expect(
        find.descendant(
          of: find.byKey(_key('data-privacy-not-in-backups')),
          matching: find.textContaining('Audio files'),
        ),
        findsOneWidget,
      );
    });
  });

  group('About Sonus', () {
    testWidgets('shows the installed version and schema', (tester) async {
      stubAppInfoChannel(tester, {'versionName': '1.0.0', 'buildNumber': '1'});
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const AboutSonusPage()));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(_key('about-version'))).data,
        '1.0.0 (build 1)',
      );
      expect(
        tester.widget<Text>(find.byKey(_key('about-database-version'))).data,
        'Schema version ${AppDatabase.databaseVersion}',
      );
      expect(find.byKey(_key('about-sonus-mark')), findsOneWidget);
    });

    testWidgets('says the version is unavailable rather than guessing', (
      tester,
    ) async {
      stubAppInfoChannel(tester, null);
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const AboutSonusPage()));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(_key('about-version'))).data,
        'Unavailable',
      );
    });

    testWidgets('shows the build commit, time and type', (tester) async {
      stubAppInfoChannel(tester, null);
      final harness = await _Harness.create();

      await tester.pumpWidget(
        harness.app(
          const AboutSonusPage(
            buildInfo: SonusBuildInfo(
              commit: '4d640c4',
              time: '2026-11-06T10:00:00Z',
              mode: SonusBuildMode.release,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(_key('about-build-details'))).data,
        'Commit: 4d640c4\nBuilt: 2026-11-06T10:00:00Z\nType: Release',
      );
    });

    testWidgets('says the build commit was not recorded', (tester) async {
      stubAppInfoChannel(tester, null);
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const AboutSonusPage()));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(_key('about-build-details'))).data,
        'Commit: ${SonusBuildInfo.commitNotRecorded}\n'
        'Built: Not recorded\n'
        'Type: Debug',
      );
    });

    testWidgets('opens the open-source licenses', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      stubAppInfoChannel(tester, null);
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const AboutSonusPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_key('about-licenses')));
      await tester.pumpAndSettle();

      expect(find.byType(LicensePage), findsOneWidget);
    });
  });

  group('Accessibility', () {
    testWidgets('uses the same appearance preferences', (tester) async {
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const AccessibilitySettingsPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_key('appearance-reduce-motion')));
      await tester.pumpAndSettle();

      expect(harness.appearance.preferences.reduceMotion, isTrue);
      expect(harness.appearance.spec.reduceMotion, isTrue);
    });

    testWidgets('bold text is its own switch and keeps artwork effects', (
      tester,
    ) async {
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const AccessibilitySettingsPage()));
      await tester.pumpAndSettle();
      final toggle = find.byKey(_key('appearance-bold-text'));
      expect(
        find.descendant(of: toggle, matching: find.text('Bold text')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: toggle,
          matching: find.text(
            'Heavier text in every theme, without changing colours or '
            'effects.',
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(harness.appearance.preferences.boldText, isTrue);
      expect(harness.appearance.spec.boldText, isTrue);
      expect(harness.appearance.spec.highContrast, isFalse);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(
        harness.appearance.theme
            .extension<SonusDecorationTokens>()!
            .allowGradients,
        isTrue,
      );
    });

    testWidgets('opens the read-only appearance summary', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create();
      await harness.appearance.setLowEffects(true);

      await tester.pumpWidget(harness.app(const AccessibilitySettingsPage()));
      await tester.pumpAndSettle();
      final open = find.byKey(_key('accessibility-open-summary'));
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();

      expect(find.byKey(_key('appearance-summary-page')), findsOneWidget);
      expect(
        find.byKey(_key('appearance-summary-cause-lowEffects')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Low effects is on: artwork backgrounds, glows and glass are off '
          'on this device.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the summary says when nothing limits atmospheres', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = await _Harness.create();

      await tester.pumpWidget(harness.app(const AppearanceSummaryPage()));
      await tester.pumpAndSettle();

      expect(find.byKey(_key('appearance-summary-cause-none')), findsOneWidget);
    });

    testWidgets('explains when accessibility settings are unavailable', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: AccessibilitySettingsPage()),
      );

      expect(find.byKey(_key('accessibility-unavailable')), findsOneWidget);
    });
  });

  testWidgets('every detail page lays out at 320dp with 2x text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    stubAppInfoChannel(tester, {'versionName': '1.0.0', 'buildNumber': '1'});
    final harness = await _Harness.create();

    for (final page in const <Widget>[
      AccountCloudSettingsPage(),
      AccessibilitySettingsPage(),
      AppearanceSummaryPage(),
      PlaybackSettingsPage(),
      LibrarySettingsPage(),
      ListeningSettingsPage(),
      DataPrivacyPage(),
      AboutSonusPage(),
    ]) {
      await tester.pumpWidget(harness.app(page, textScale: 2));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
    }
  });

  testWidgets('accessibility pages lay out at 320dp with 2x bold text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final harness = await _Harness.create();
    await harness.appearance.setBoldText(true);
    await harness.appearance.setLowEffects(true);
    await harness.appearance.setHighContrast(true);

    for (final page in const <Widget>[
      AccessibilitySettingsPage(),
      AppearanceSummaryPage(),
    ]) {
      await tester.pumpWidget(
        harness.app(page, textScale: 2, spec: harness.appearance.spec),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
    }
  });

  testWidgets('the app-info service reports a malformed reply as unknown', (
    tester,
  ) async {
    stubAppInfoChannel(tester, {'versionName': 1});

    expect(await const AppInfoService().load(), isNull);
  });

  // SN-48K2: the landing page and Metadata Intelligence in every theme.
  group('design', () {
    for (final id in SonusThemeId.values) {
      testWidgets('${id.label} fits 320dp at 2x text', (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final harness = await _Harness.create();

        await tester.pumpWidget(
          harness.app(const SettingsPage(), theme: id, textScale: 2),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          harness.app(
            const MetadataIntelligenceSettingsPage(),
            theme: id,
            textScale: 2,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(_key('metadata-intelligence-online-lookup')),
          findsOneWidget,
        );
      });
    }
  });
}

class _RecordingEffects implements PlaybackAudioEffects {
  final calls = <String>[];

  @override
  Future<void> setLoudnessMode(LoudnessMode mode) async =>
      calls.add('loudness ${mode.name}');

  @override
  Future<void> setEqPreset(EqPreset preset) async =>
      calls.add('eq ${preset.name}');

  @override
  void attachLoudnessSource(PlaybackLoudnessSource source) {}
}

class _RecordingTransitions implements PlaybackTransitions {
  final applied = <PlaybackTransitionSettings>[];

  @override
  void attachTransitionPlanner(PlaybackTransitionPlanner planner) {}

  @override
  void attachQueueDurations(Duration? Function(int index) durationAt) {}

  @override
  Future<void> setTransitionSettings(
    PlaybackTransitionSettings settings,
  ) async => applied.add(settings);

  @override
  bool get transitionAccounting => applied.lastOrNull?.anyEnabled ?? false;

  @override
  PlaybackWindow? windowAt(int index) => null;

  @override
  PlaybackHandoff? takeHandoff(int index) => null;
}

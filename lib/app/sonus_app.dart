import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/database/app_database.dart';
import '../features/account/domain/repositories/account_repository.dart';
import '../features/account/presentation/scopes/account_scope.dart';
import '../features/analytics/presentation/scopes/monthly_listening_insights_scope.dart';
import '../features/analytics/presentation/scopes/pulse_insights_scope.dart';
import '../features/analytics/presentation/scopes/year_in_sonus_scope.dart';
import '../features/charts/presentation/scopes/charts_scope.dart';
import '../features/intelligence/presentation/scopes/intelligence_scope.dart';
import '../features/homecoming/presentation/home_experience/home_experience.dart';
import '../features/homecoming/presentation/scopes/homecoming_scope.dart';
import '../features/import/presentation/scopes/import_scope.dart';
import '../features/library/presentation/scopes/library_query_scope.dart';
import '../features/player/application/services/media_session/sonus_audio_handler.dart';
import '../features/player/application/services/track_analysis/device_track_analysis.dart';
import '../features/player/presentation/scopes/playback_scope.dart';
import '../features/playlists/presentation/scopes/playlists_scope.dart';
import '../features/recovery/application/services/recovery_service.dart';
import '../features/recovery/application/services/recovery_sync_gate.dart';
import '../features/recovery/presentation/scopes/recovery_scope.dart';
import '../features/settings/application/controllers/appearance_controller.dart';
import '../features/settings/presentation/scopes/appearance_scope.dart';
import '../features/shell/presentation/pages/app_shell_page.dart';
import '../features/shell/presentation/widgets/keyboard_inset_guard.dart';
import '../features/shell/presentation/widgets/playback_host.dart';
import '../features/shell/presentation/widgets/sonus_system_bars.dart';
import '../features/sync/application/services/sync_run_guard.dart';
import '../features/sync/presentation/scopes/sync_scope.dart';
import 'account_analytics_bridge.dart';
import 'account_sync_ownership_bridge.dart';
import 'app_restart_scope.dart';

class SonusApp extends StatefulWidget {
  const SonusApp({
    super.key,
    this.playbackEngineFactory,
    this.libraryDatabase,
    this.accountRepository,
    this.recoverySyncGate,
    this.recoveryService,
    this.appearanceController,
    this.mediaSession,
  });

  final PlaybackEngineFactory? playbackEngineFactory;
  final AppDatabase? libraryDatabase;
  final AccountRepository? accountRepository;

  /// Shared by sync and backup recovery; defaults to the app-wide gate.
  final RecoverySyncGate? recoverySyncGate;

  /// Overrides the platform recovery service (tests).
  final RecoveryService? recoveryService;

  /// Overrides the appearance controller (tests). When null the app loads
  /// the device's stored appearance preferences.
  final AppearanceController? appearanceController;

  /// Android's media session (notification, lock screen, Bluetooth).
  /// Null where the platform has none; playback works either way.
  final SonusAudioHandler? mediaSession;

  @override
  State<SonusApp> createState() => _SonusAppState();
}

class _SonusAppState extends State<SonusApp> {
  // One database for the whole app. Scopes below receive it rather than
  // opening and closing their own handles, so a reload after a restore
  // rebuilds them without closing the database underneath them.
  late final AppDatabase _database = widget.libraryDatabase ?? AppDatabase();
  late final bool _ownsDatabase = widget.libraryDatabase == null;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final PlaybackHostRouteObserver _playbackRoutes = PlaybackHostRouteObserver();

  @override
  void dispose() {
    if (_ownsDatabase) {
      unawaited(_database.close());
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gate = widget.recoverySyncGate ?? RecoverySyncGate.application;

    return MultiProvider(
      providers: [
        Provider<RecoverySyncGate?>.value(value: gate),
        Provider<SyncRunGuard?>.value(value: gate),
      ],
      // Above the restart scope, so the theme survives a reload after a
      // restore.
      child: AppearanceScope(
        controller: widget.appearanceController,
        child: AppRestartScope(
          child: LibraryQueryScope(
            database: _database,
            child: PlaylistsScope(
              child: PlaybackScope(
                engineFactory: widget.playbackEngineFactory,
                mediaSession: widget.mediaSession,
                // F1-2: only Android has the native decoder.
                trackAnalysis: Platform.isAndroid
                    ? deviceTrackAnalysisService
                    : null,
                playbackLoudness: Platform.isAndroid
                    ? devicePlaybackLoudnessSource
                    : null,
                child: AccountScope(
                  repository: widget.accountRepository,
                  child: SyncScope(
                    database: _database,
                    // Unchanged: only an injected database activates it.
                    child: AccountSyncOwnershipBridge(
                      database: widget.libraryDatabase,
                      child: AccountAnalyticsBridge(
                        child: MonthlyListeningInsightsScope(
                          child: PulseInsightsScope(
                            child: YearInSonusScope(
                              // App Update 1.4: the Home experience, then
                              // Legacy Home's data (read only once Legacy
                              // Home is chosen) and the Living Magazine's
                              // (read only once it is shown).
                              child: HomeExperienceScope(
                                child: LegacyHomeScope(
                                  child: ChartsScope(
                                    // App Update 1.6: Sonus Base, forecasts
                                    // and Living Playlists, under the charts.
                                    child: IntelligenceScope(
                                      child: HomecomingScope(
                                        autoLoad: false,
                                        child: ImportScope(
                                          child: RecoveryScope(
                                            service: widget.recoveryService,
                                            child: SonusThemedAppBuilder(
                                              builder: (context, theme, duration) {
                                                return MaterialApp(
                                                  debugShowCheckedModeBanner:
                                                      false,
                                                  title: 'Sonus',
                                                  theme: theme,
                                                  themeAnimationDuration:
                                                      duration,
                                                  navigatorKey: _navigatorKey,
                                                  navigatorObservers: [
                                                    _playbackRoutes,
                                                  ],
                                                  // One mini-player for every route.
                                                  builder:
                                                      (
                                                        context,
                                                        navigator,
                                                      ) => SonusSystemBars(
                                                        child: KeyboardInsetGuard(
                                                          child: PlaybackHost(
                                                            navigatorKey:
                                                                _navigatorKey,
                                                            routes:
                                                                _playbackRoutes,
                                                            child: navigator!,
                                                          ),
                                                        ),
                                                      ),
                                                  home: const AppShellPage(),
                                                );
                                              },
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
  }
}

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../../analytics/domain/repositories/playback_listening_segment_repository.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../analytics/presentation/scopes/listening_artist_attribution_lookup.dart';
import '../../../charts/data/repositories/sqlite_chart_correction_store.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/application/services/sonus100_history_service.dart';
import '../../../charts/data/repositories/sqlite_sonus100_history_store.dart';
import '../../../charts/domain/models/sonus100_week.dart';
import '../../../charts/application/services/all_time_chart_service.dart';
import '../../../charts/application/services/library_release_chart_eligibility.dart';
import '../../../charts/data/repositories/sqlite_chart_repository.dart';
import '../../../charts/presentation/controllers/charts_controller.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../library/application/services/library_organization_service.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../application/services/continue_listening_dismissal_store.dart';
import '../../application/services/cover_archive_service.dart';
import '../../application/services/continue_listening_service.dart';
import '../../application/services/heavy_rotation_service.dart';
import '../../application/services/home_layout_preferences_store.dart';
import '../../application/services/magazine_cover_service.dart';
import '../../application/sources/charts_load_signal.dart';
import '../../application/sources/finalized_chart_weeks.dart';
import '../../application/sources/live_chart_standings.dart';
import '../../application/sources/published_moments.dart';
import '../../data/sqlite_cover_archive_repository.dart';
import '../controllers/homecoming_controller.dart';

/// Provides the new Home's [HomecomingController].
///
/// It must sit below the app's `ChartsScope` to read the shared Moments
/// stories; without one, Music Headlines is simply unavailable. The app
/// mounts it at the root with [autoLoad] false (Phase 4): nothing is read
/// until the Living Magazine is first shown and asks for its data.
///
/// Reads only: library, qualified plays, playback sessions and listening
/// segments through their existing repositories; finalized weeks from the
/// chart store; release formats and Album/EP eligibility from the library
/// organization service; Moments from the shared Charts controller.
class HomecomingScope extends StatefulWidget {
  const HomecomingScope({
    super.key,
    required this.child,
    this.now,
    this.changes,
    this.layoutStore,
    this.dismissalStore,
    this.autoLoad = true,
  });

  final Widget child;

  /// Load as soon as the controller is created. When false, the first
  /// load waits for [HomecomingController.ensureLoaded] (the page calls it)
  /// and refresh signals are ignored until then.
  final bool autoLoad;
  final HomecomingNow? now;

  /// Reloads after library edits, imports and recorded listening; the
  /// shared signal if null.
  final LibraryChangeSignal? changes;

  /// Device preferences if null.
  final HomeLayoutPreferencesStore? layoutStore;

  /// What was taken out of Continue Listening; device preferences if null.
  final ContinueListeningDismissalStore? dismissalStore;

  @override
  State<HomecomingScope> createState() => _HomecomingScopeState();
}

class _HomecomingScopeState extends State<HomecomingScope> {
  AppDatabase? _database;
  LibraryQueryRepository? _library;
  QualifiedPlayRepository? _qualifiedPlays;
  PlaybackSessionRepository? _playbackSessions;
  PlaybackListeningSegmentRepository? _listeningSegments;
  ChartsController? _charts;
  PlaybackCoordinator? _playback;

  HomecomingController? _controller;
  CoverArchiveService? _archive;
  ChartsControllerMomentsReader? _moments;
  ChartsLoadCompletedSignal? _chartsLoaded;
  LibraryChangeRefresher? _refresher;
  StreamSubscription<Object?>? _songChanges;

  static T? _maybeWatch<T>(BuildContext context) {
    try {
      return context.watch<T?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final database = _maybeWatch<AppDatabase>(context);
    final library = _maybeWatch<LibraryQueryRepository>(context);
    final qualifiedPlays = _maybeWatch<QualifiedPlayRepository>(context);
    final playbackSessions = _maybeWatch<PlaybackSessionRepository>(context);
    final listeningSegments = _maybeWatch<PlaybackListeningSegmentRepository>(
      context,
    );
    final charts = _maybeWatch<ChartsController>(context);
    final playback = _maybeWatch<PlaybackCoordinator>(context);

    if (identical(database, _database) &&
        identical(library, _library) &&
        identical(qualifiedPlays, _qualifiedPlays) &&
        identical(playbackSessions, _playbackSessions) &&
        identical(listeningSegments, _listeningSegments) &&
        identical(charts, _charts) &&
        identical(playback, _playback)) {
      return;
    }
    _database = database;
    _library = library;
    _qualifiedPlays = qualifiedPlays;
    _playbackSessions = playbackSessions;
    _listeningSegments = listeningSegments;
    _charts = charts;
    _playback = playback;
    _recreate();
  }

  @override
  void didUpdateWidget(HomecomingScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.now, widget.now)) _recreate();
  }

  static LibraryOrganizationService? _organizationOf(BuildContext context) {
    try {
      return context.read<LibraryOrganizationService?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _release() {
    unawaited(_songChanges?.cancel());
    _songChanges = null;
    _refresher?.dispose();
    _refresher = null;
    _chartsLoaded?.dispose();
    _chartsLoaded = null;
    _controller?.dispose();
    _controller = null;
    _archive = null;
    _moments?.dispose();
    _moments = null;
  }

  void _recreate() {
    _release();
    final database = _database;
    final library = _library;
    final qualifiedPlays = _qualifiedPlays;
    final playbackSessions = _playbackSessions;
    final listeningSegments = _listeningSegments;
    final organization = _organizationOf(context);
    if (database == null ||
        library == null ||
        qualifiedPlays == null ||
        playbackSessions == null ||
        listeningSegments == null ||
        organization == null) {
      return;
    }
    final attribution = listeningArtistAttributionOf(context);
    final playback = _playback;
    final moments = ChartsControllerMomentsReader(_charts);

    final controller = HomecomingController.fromServices(
      covers: MagazineCoverService(
        library: library,
        qualifiedPlays: qualifiedPlays,
        playbackSessions: playbackSessions,
        listeningSegments: listeningSegments,
        // D2: Albums and EPs only, as the Albums & EPs chart decides.
        releaseEligibility: LibraryReleaseChartEligibility(organization),
        artistAttribution: attribution,
        // The approved read-only Album / EP projection.
        releaseFormats: organization.releaseFormatsForDisplay,
        // App Update 1.4 final release: positions from the current charts
        // (the career standings the Charts page opens on), ranked by the
        // same service with the same inputs as ChartsScope.
        standings: CareerChartStandingsReader(
          AllTimeChartService(
            qualifiedPlays: qualifiedPlays,
            library: library,
            playbackSessions: playbackSessions,
            releaseEligibility: LibraryReleaseChartEligibility(organization),
            corrections: SqliteChartCorrectionStore(database),
          ),
        ),
      ),
      continueListening: ContinueListeningService(
        playbackSessions: playbackSessions,
        library: library,
      ),
      heavyRotation: HeavyRotationService(
        library: library,
        qualifiedPlays: qualifiedPlays,
      ),
      chartWeeks: RepositoryFinalizedChartWeeksReader(
        SqliteChartRepository(database),
        // The Bulletin's song artwork, read-only.
        library: library,
        // App Update 1.5 Expression (B7): the lifetime Sonus 100 at its
        // latest week close, read-only (weeks are recorded by the Charts
        // page's load).
        lifetimeBulletin: () async => (await Sonus100HistoryService(
          inputs: AllTimeChartService(
            qualifiedPlays: qualifiedPlays,
            library: library,
            playbackSessions: playbackSessions,
            releaseEligibility: LibraryReleaseChartEligibility(organization),
            corrections: SqliteChartCorrectionStore(database),
          ).inputs,
          store: SqliteSonus100HistoryStore(database),
          nowLocal: widget.now,
        ).latestWeek(ChartType.songs))?.toChartSnapshot(),
      ),
      moments: moments,
      layoutStore: widget.layoutStore ?? HomeLayoutPreferencesStore(),
      dismissalStore:
          widget.dismissalStore ?? ContinueListeningDismissalStore(),
      now: widget.now,
      currentSongId: () => playback?.currentState.queue.currentTrack?.songId,
    );

    // App Update 1.4: the Sonus Cover Archive decides the weeks that have
    // ended once the charts have loaded (their finalized weeks give its
    // chart context), and when its page opens.
    final archive = CoverArchiveService(
      store: SqliteCoverArchiveRepository(database),
      library: library,
      qualifiedPlays: qualifiedPlays,
      playbackSessions: playbackSessions,
      listeningSegments: listeningSegments,
      chartWeeks: RepositoryFinalizedChartWeeksReader(
        SqliteChartRepository(database),
      ),
      artistAttribution: attribution,
      now: widget.now,
    );

    _moments = moments;
    _controller = controller;
    _archive = archive;
    _chartsLoaded = ChartsLoadCompletedSignal(_charts)
      ..addListener(() {
        unawaited(controller.chartsMayHaveChanged());
        unawaited(archive.finalizeDue());
      });
    _refresher = LibraryChangeRefresher(
      signal: widget.changes ?? LibraryChangeSignal.shared,
      kinds: {
        LibraryChangeKind.libraryEdited,
        LibraryChangeKind.importCompleted,
        LibraryChangeKind.listeningRecorded,
      },
      onChange: () => unawaited(controller.refresh()),
    );
    // The song in the player is never offered to continue; when it
    // changes, its last session may now be resumable.
    if (playback != null) {
      String? last = playback.currentState.queue.currentTrack?.songId;
      _songChanges = playback.states.listen((state) {
        final songId = state.queue.currentTrack?.songId;
        if (songId == last) return;
        last = songId;
        unawaited(controller.refreshContinueListening());
      });
    }
    if (widget.autoLoad) unawaited(controller.load());
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<HomecomingController?>.value(
      value: _controller,
      child: Provider<CoverArchiveService?>.value(
        value: _archive,
        child: widget.child,
      ),
    );
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }
}

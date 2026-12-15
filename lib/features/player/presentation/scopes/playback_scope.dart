import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../../../core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../library/application/services/library_organization_service.dart';
import '../../../playlists/application/services/playlist_service.dart';
import '../../application/controllers/playback_coordinator.dart';
import '../../application/controllers/playback_display_refresher.dart';
import '../../application/controllers/playback_preferences_controller.dart';
import '../../application/controllers/playback_restoration_controller.dart';
import '../../application/services/auto_lyrics/device_auto_lyrics.dart';
import '../../application/services/media_session/media_browse_catalog.dart';
import '../../application/services/media_session/media_browse_library.dart';
import '../../application/services/media_session/sonus_audio_handler.dart';
import '../../application/services/track_analysis/device_track_analysis.dart';
import '../../application/services/track_analysis/playback_analysis_scheduler.dart';
import '../../data/daos/track_lyrics_dao.dart';
import '../../data/engines/just_audio_playback_engine.dart';
import '../../data/engines/playback_engine_selection.dart';
import '../../domain/services/playback_audio_effects.dart';
import '../../domain/services/playback_transitions.dart';
import '../../domain/transitions/playback_transition_planner.dart';
import '../../domain/services/playback_loudness_source.dart';
import '../../data/repositories/sqlite_track_lyrics_repository.dart';
import '../../data/services/playback_preferences_store.dart';
import '../../data/services/playback_session_store.dart';
import '../../data/services/recently_played_song_query.dart';
import '../../domain/repositories/track_lyrics_repository.dart';
import '../../domain/services/playback_engine.dart';
import '../../domain/services/shuffle_order_playback.dart';
import '../controllers/lyrics_controller.dart';
import '../controllers/playback_state_controller.dart';
import '../widgets/now_playing_artwork_tones.dart';

typedef PlaybackEngineFactory = PlaybackEngine Function();

class PlaybackScope extends StatefulWidget {
  const PlaybackScope({
    super.key,
    required this.child,
    this.engineFactory,
    this.preferencesStore,
    this.mediaSession,
    this.sessionStore,
    this.changes,
    this.trackAnalysis,
    this.playbackLoudness,
    this.autoLyrics,
    this.transitionPlanner,
  });

  final Widget child;
  final PlaybackEngineFactory? engineFactory;

  /// Overrides the device preference store (tests).
  final PlaybackPreferencesStore? preferencesStore;

  /// Android's media session, when available. It is bound to this
  /// scope's coordinator so notification, lock-screen and Bluetooth
  /// commands use the same playback authority as the app.
  final SonusAudioHandler? mediaSession;

  /// Overrides the device store for the restorable session (tests).
  final PlaybackSessionStore? sessionStore;

  /// Library edits the queue's shown details follow;
  /// [LibraryChangeSignal.shared] if null.
  final LibraryChangeSignal? changes;

  /// App Update 1.7 Audio Lab (F1-2): analyses the playing queue's current
  /// and next recordings while it plays. Null (the default, and every
  /// platform without the native decoder) analyses nothing.
  final TrackAnalysisServiceFactory? trackAnalysis;

  /// F4-4: songs' measured loudness, for an engine that levels loudness.
  final PlaybackLoudnessSource Function(AppDatabase database)? playbackLoudness;

  /// Sonus 1.7 AL5: AutoLyrics on the library database (off until the
  /// listener turns it on). Null takes the platform's: the device's on
  /// Android, which has the native recogniser, and none elsewhere (tests).
  ///
  /// Chosen here rather than passed in by `SonusApp`, whose file is a
  /// shared dependency of the protected screens (visual baselines).
  final AutoLyricsServiceFactory? autoLyrics;

  /// Sonus 1.7: silence windows, crossfade and Fusion plans for an engine
  /// that executes them (the native engine). Null takes the platform's:
  /// the device's analysis-backed planner on Android, none elsewhere. With
  /// every setting off the engine never asks it (D3 R-12).
  ///
  /// Chosen here rather than passed in by `SonusApp`, whose file is a
  /// shared dependency of the protected screens (visual baselines).
  final PlaybackTransitionPlanner Function(AppDatabase database)?
  transitionPlanner;

  @override
  State<PlaybackScope> createState() => _PlaybackScopeState();
}

class _PlaybackScopeState extends State<PlaybackScope>
    with WidgetsBindingObserver {
  late final PlaybackEngine _engine;
  late final PlaybackCoordinator _coordinator;
  late final PlaybackStateController _stateController;
  late final NowPlayingArtworkPrefetcher _artworkPrefetcher;
  late final PlaybackPreferencesController _preferencesController;
  late final PlaybackRestorationController _restoration;
  late final Future<void> _preferencesLoaded;
  final Completer<void> _restored = Completer<void>();
  bool _restoreRequested = false;

  AppDatabase? _database;
  MediaBrowseCatalog? _catalog;
  LibraryQueryRepository? _catalogLibrary;
  LibraryQueryRepository? _displayLibrary;
  PlaybackDisplayRefresher? _displayRefresher;
  PlaylistService? _catalogPlaylists;
  TrackLyricsRepository? _lyricsRepository;
  LyricsController? _lyricsController;
  PlaybackAnalysisScheduler? _analysisScheduler;
  AutoLyricsService? _autoLyrics;
  AutoLyricsConditionsBinding? _autoLyricsConditions;
  int _initializationVersion = 0;

  @override
  void initState() {
    super.initState();

    _engine = widget.engineFactory?.call() ?? createPlaybackEngine();
    _coordinator = PlaybackCoordinator(engine: _engine);
    _stateController = PlaybackStateController(coordinator: _coordinator);
    // Now Playing's cover placement, read ahead for the current and next
    // songs so the page opens with it known.
    _artworkPrefetcher = NowPlayingArtworkPrefetcher(state: _stateController);
    _preferencesController = PlaybackPreferencesController(
      store: widget.preferencesStore ?? PlaybackPreferencesStore(),
      coordinator: _coordinator,
      effects: _audioEffects,
      transitions: _transitions,
    );
    _preferencesLoaded = _preferencesController.load();
    _restoration = PlaybackRestorationController(
      store: widget.sessionStore ?? PlaybackSessionStore(),
      coordinator: _coordinator,
    );
    WidgetsBinding.instance.addObserver(this);
    widget.mediaSession?.attach(_coordinator, restored: _restored.future);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The process may be killed without warning once Sonus is in the
    // background, so the position is saved as it leaves the screen.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_restoration.saveNow());
    }
  }

  /// Restores the last queue, paused, once the library can be read and
  /// the saved shuffle and repeat modes have been applied.
  Future<void> _restoreSession(LibraryQueryRepository library) async {
    try {
      await _preferencesLoaded;
      if (!mounted) return;
      await _restoration.restore(library.getTracks);
    } finally {
      // Lets a system Play that started Sonus resume the restored queue.
      _restored.complete();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final library = context.watch<LibraryQueryRepository?>();
    if (library != null && !_restoreRequested) {
      _restoreRequested = true;
      unawaited(_restoreSession(library));
    }

    _updateDisplayRefresher(library);

    final database = context.watch<AppDatabase>();

    _updateCatalog(
      library: library,
      playlists: context.watch<PlaylistService?>(),
      database: database,
    );

    if (identical(database, _database)) {
      return;
    }

    _database = database;
    _startTrackAnalysis(database);
    _startAutoLyrics(database);

    final version = ++_initializationVersion;

    unawaited(_initializeLyrics(appDatabase: database, version: version));
  }

  /// The engine's loudness and EQ, if it has them (the native engine).
  PlaybackAudioEffects? get _audioEffects {
    final engine = _engine;
    return engine is JustAudioPlaybackEngine ? engine.audioEffects : null;
  }

  /// The engine's crossfade, Fusion and skip silence, if it has them (the
  /// native engine).
  PlaybackTransitions? get _transitions {
    final engine = _engine;
    return engine is JustAudioPlaybackEngine ? engine.transitions : null;
  }

  /// Analysis follows the playing queue, on the current database.
  void _startTrackAnalysis(AppDatabase database) {
    final loudness = widget.playbackLoudness;
    if (loudness != null) {
      _audioEffects?.attachLoudnessSource(loudness(database));
    }
    final transitions = _transitions;
    final planner =
        widget.transitionPlanner ??
        (Platform.isAndroid ? deviceTransitionPlanner : null);
    if (transitions != null && planner != null) {
      transitions.attachTransitionPlanner(planner(database));
    }

    final previous = _analysisScheduler;
    _analysisScheduler = null;
    if (previous != null) unawaited(previous.dispose());

    final factory = widget.trackAnalysis;
    if (factory == null) return;
    final engine = _engine;
    _analysisScheduler = PlaybackAnalysisScheduler(
      states: engine.states,
      initialState: engine.currentState,
      service: factory(database),
      shuffleOrder: engine is ShuffleOrderPlayback
          ? () => (engine as ShuffleOrderPlayback).shuffleOrder
          : null,
    );
  }

  /// AutoLyrics follows the current database; the previous one, if any,
  /// stops (its running song stays waiting).
  void _startAutoLyrics(AppDatabase database) {
    _stopAutoLyrics();
    final factory =
        widget.autoLyrics ??
        (Platform.isAndroid ? deviceAutoLyricsService : null);
    if (factory == null) return;
    final service = factory(database);
    _autoLyrics = service;
    _autoLyricsConditions = AutoLyricsConditionsBinding(
      signals: service.signals,
      playback: _coordinator.states,
      currentPlayback: _coordinator.currentState,
    );
    unawaited(service.start());
  }

  void _stopAutoLyrics() {
    _autoLyricsConditions?.dispose();
    _autoLyricsConditions = null;
    final previous = _autoLyrics;
    _autoLyrics = null;
    if (previous != null) {
      // After this frame: widgets still listening let go of it first.
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  /// Queued songs follow edits made to them while they are queued.
  void _updateDisplayRefresher(LibraryQueryRepository? library) {
    if (identical(library, _displayLibrary)) {
      return;
    }

    _displayLibrary = library;
    _displayRefresher?.dispose();
    _displayRefresher = library == null
        ? null
        : PlaybackDisplayRefresher(
            coordinator: _coordinator,
            loadTracks: library.getTracks,
            changes: widget.changes,
          );
  }

  static LibraryOrganizationService? _organizationOf(BuildContext context) {
    try {
      return context.read<LibraryOrganizationService?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// Gives Android Auto the same library and playlists the app shows.
  void _updateCatalog({
    required LibraryQueryRepository? library,
    required PlaylistService? playlists,
    required AppDatabase database,
  }) {
    final session = widget.mediaSession;

    if (session == null ||
        library == null ||
        (identical(library, _catalogLibrary) &&
            identical(playlists, _catalogPlaylists))) {
      return;
    }

    final previous = _catalog;
    final catalog = MediaBrowseCatalog(
      library: RepositoryMediaBrowseLibrary(
        library: library,
        playlists: playlists,
        organization: _organizationOf(context),
        recentlyPlayedSongIds: (limit) async =>
            RecentlyPlayedSongQuery(await database.database).songIds(limit),
      ),
      artworkUri: session.carArtworkUri,
    );

    _catalog = catalog;
    _catalogLibrary = library;
    _catalogPlaylists = playlists;
    session.attachCatalog(catalog);

    if (previous != null) {
      session.detachCatalog(previous);
    }
  }

  Future<void> _initializeLyrics({
    required AppDatabase appDatabase,
    required int version,
  }) async {
    final database = await appDatabase.database;

    if (!mounted || version != _initializationVersion) {
      return;
    }

    final repository = SqliteTrackLyricsRepository(TrackLyricsDao(database));

    final controller = LyricsController(
      playbackCoordinator: _coordinator,
      repository: repository,
    );

    if (!mounted || version != _initializationVersion) {
      controller.dispose();
      return;
    }

    final previousController = _lyricsController;

    setState(() {
      _lyricsRepository = repository;
      _lyricsController = controller;
    });

    previousController?.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: _coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(
          value: _stateController,
        ),
        ChangeNotifierProvider<PlaybackPreferencesController>.value(
          value: _preferencesController,
        ),
        Provider<TrackLyricsRepository?>.value(value: _lyricsRepository),
        ChangeNotifierProvider<LyricsController?>.value(
          value: _lyricsController,
        ),
        ChangeNotifierProvider<AutoLyricsService?>.value(value: _autoLyrics),
      ],
      child: widget.child,
    );
  }

  @override
  void dispose() {
    _initializationVersion++;
    final analysis = _analysisScheduler;
    _analysisScheduler = null;
    if (analysis != null) unawaited(analysis.dispose());
    _autoLyricsConditions?.dispose();
    _autoLyrics?.dispose();
    _displayRefresher?.dispose();
    _lyricsController?.dispose();
    // Only unbinds if no newer scope has attached (restore reloads mount
    // the new scope first).
    widget.mediaSession?.detach(_coordinator);
    final catalog = _catalog;
    if (catalog != null) {
      widget.mediaSession?.detachCatalog(catalog);
    }
    WidgetsBinding.instance.removeObserver(this);
    _restoration.dispose();
    _preferencesController.dispose();
    _artworkPrefetcher.dispose();
    _stateController.dispose();
    unawaited(_engine.dispose());
    super.dispose();
  }
}

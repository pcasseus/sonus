import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../charts/application/services/sonus100_history_service.dart';
import '../../../charts/data/repositories/sqlite_sonus100_history_store.dart';
import '../../../library/data/repositories/merge_history_remap.dart';
import '../../data/sonus100_chart_weeks.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../analytics/presentation/scopes/listening_artist_attribution_lookup.dart';
import '../../../charts/application/services/all_time_chart_service.dart';
import '../../../charts/application/services/chart_correction_service.dart';
import '../../../charts/application/services/chart_forecast_service.dart';
import '../../../charts/application/services/library_release_chart_eligibility.dart';
import '../../../charts/data/repositories/sqlite_chart_correction_store.dart';
import '../../../charts/data/repositories/sqlite_chart_forecast_store.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/presentation/controllers/charts_controller.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../library/application/services/library_organization_service.dart';
import '../../../playlists/application/services/living_playlist_service.dart';
import '../../../playlists/data/living/sqlite_playlist_intelligence_store.dart';
import '../../application/library_intelligence_service.dart';
import '../../application/sonus_base_service.dart';
import '../../data/sqlite_listening_facts_reader.dart';
import '../../domain/listening_facts.dart';
import '../sonus_base_feed.dart';

/// Sonus App Update 1.6: listening intelligence, Living Playlists, chart
/// forecasts and Sonus Base, for everything below it.
///
/// Placed under [ChartsScope] so Sonus Base's stories join the Moments feed
/// its [ChartsController] tells, and Chart Administration's corrections
/// apply to every number here as they do to the charts.
class IntelligenceScope extends StatefulWidget {
  const IntelligenceScope({
    super.key,
    required this.child,
    this.changes,
    this.autoRefresh = true,
    this.startDelay = const Duration(seconds: 4),
  });

  final Widget child;

  /// Refreshes after recorded listening, imports and library edits; the
  /// shared signal if null.
  final LibraryChangeSignal? changes;

  /// Publishes due forecast editions and Sonus Base stories on start and
  /// after changes. Off in tests that drive the services themselves.
  final bool autoRefresh;

  /// How long after start the first publish waits, so it never competes
  /// with the app's first frames.
  final Duration startDelay;

  @override
  State<IntelligenceScope> createState() => _IntelligenceScopeState();
}

class _IntelligenceScopeState extends State<IntelligenceScope> {
  AppDatabase? _database;
  LibraryQueryRepository? _library;
  QualifiedPlayRepository? _qualifiedPlays;
  PlaybackSessionRepository? _playbackSessions;
  ChartCorrectionService? _corrections;
  ChartsController? _charts;

  LibraryIntelligenceService? _intelligence;
  LivingPlaylistService? _living;
  ChartForecastService? _forecasts;
  SonusBaseService? _sonusBase;
  SonusBaseFeed? _feed;
  LibraryChangeRefresher? _refresher;
  Timer? _startTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final database = context.watch<AppDatabase>();
    final library = context.watch<LibraryQueryRepository?>();
    final qualifiedPlays = context.watch<QualifiedPlayRepository?>();
    final playbackSessions = context.watch<PlaybackSessionRepository?>();
    final corrections = context.watch<ChartCorrectionService?>();
    final charts = context.watch<ChartsController?>();

    if (!identical(database, _database) ||
        !identical(library, _library) ||
        !identical(qualifiedPlays, _qualifiedPlays) ||
        !identical(playbackSessions, _playbackSessions) ||
        !identical(corrections, _corrections)) {
      _database = database;
      _library = library;
      _qualifiedPlays = qualifiedPlays;
      _playbackSessions = playbackSessions;
      _corrections = corrections;
      _recreate();
    }
    if (!identical(charts, _charts)) {
      _charts?.attachStorySupplement(null);
      _charts = charts;
      charts?.attachStorySupplement(_feed);
    }
  }

  static LibraryOrganizationService? _organizationOf(BuildContext context) {
    try {
      return context.read<LibraryOrganizationService?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _recreate() {
    _disposeServices();
    final database = _database;
    final library = _library;
    final qualifiedPlays = _qualifiedPlays;
    final playbackSessions = _playbackSessions;
    if (database == null ||
        library == null ||
        qualifiedPlays == null ||
        playbackSessions == null) {
      return;
    }
    final corrections = _corrections;
    final attribution = listeningArtistAttributionOf(context);
    final organization = _organizationOf(context);

    // The same inputs the visible Sonus 100 ranks, with Chart
    // Administration's corrections applied.
    final charts = AllTimeChartService(
      qualifiedPlays: qualifiedPlays,
      library: library,
      playbackSessions: playbackSessions,
      releaseEligibility: organization == null
          ? null
          : LibraryReleaseChartEligibility(organization),
      corrections: SqliteChartCorrectionStore(database),
    );
    // The Sonus 100's week history, read only here (the charts record it):
    // every chart fact in 1.6 is the lifetime Sonus 100 at a week's close.
    final history = Sonus100HistoryService(
      inputs: charts.inputs,
      store: SqliteSonus100HistoryStore(database),
    );
    final intelligence = LibraryIntelligenceService(
      reader: _LazyFactsReader(database),
      library: library,
      chartWeeks: (type) async => Sonus100ChartWeeks.read(
        history,
        type,
        remap: await MergeHistoryRemap.load(await database.database),
      ),
      lifetimeAdjustments: corrections?.lifetimeAdjustments,
      attribution: attribution,
    );
    final forecasts = ChartForecastService(
      store: SqliteChartForecastStore(database),
      inputs: charts.inputs,
    );
    final sonusBase = SonusBaseService(
      intelligence: intelligence,
      posts: SqliteEditorialPostStore(database),
      start: SharedPreferencesSonusBaseStartStore(),
      latestSongForecast: () => forecasts.latest(ChartType.songs),
    );
    final living = LivingPlaylistService(
      store: SqlitePlaylistIntelligenceStore(database),
      intelligence: intelligence,
    );
    final feed = SonusBaseFeed(service: sonusBase, intelligence: intelligence);

    _intelligence = intelligence;
    _forecasts = forecasts;
    _sonusBase = sonusBase;
    _living = living;
    _feed = feed;
    _charts?.attachStorySupplement(feed);

    unawaited(_guard('reading Living Playlists', living.load));
    unawaited(_guard('reading Sonus Base', sonusBase.loadPublished));
    if (widget.autoRefresh) {
      _startTimer?.cancel();
      _startTimer = Timer(widget.startDelay, () => unawaited(_publish()));
      _refresher = LibraryChangeRefresher(
        signal: widget.changes ?? LibraryChangeSignal.shared,
        kinds: LibraryChangeKind.values.toSet(),
        // Listening settles for a few seconds before the work runs again.
        settle: const Duration(seconds: 3),
        onChange: () {
          intelligence.invalidate();
          // A sync or restore may have brought rules, sleeves or posts.
          unawaited(_guard('reading Living Playlists', living.load));
          unawaited(_publish());
        },
      );
    }
  }

  /// Publishes what is due: this week's forecast edition, then Sonus
  /// Base's stories (which read that forecast). A failure is reported and
  /// leaves everything already published as it was.
  Future<void> _publish() async {
    final forecasts = _forecasts;
    final sonusBase = _sonusBase;
    if (forecasts == null || sonusBase == null) return;
    await _guard('publishing a forecast edition', forecasts.captureDue);
    if (!identical(sonusBase, _sonusBase)) return;
    await _guard('publishing Sonus Base stories', sonusBase.refresh);
  }

  static Future<void> _guard(String what, Future<void> Function() run) async {
    try {
      await run();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'sonus.intelligence',
          context: ErrorDescription('while $what'),
        ),
      );
    }
  }

  void _disposeServices() {
    _startTimer?.cancel();
    _startTimer = null;
    _refresher?.dispose();
    _refresher = null;
    _charts?.attachStorySupplement(null);
    _feed?.dispose();
    _living?.dispose();
    _sonusBase?.dispose();
    _forecasts?.dispose();
    _intelligence?.dispose();
    _feed = null;
    _living = null;
    _sonusBase = null;
    _forecasts = null;
    _intelligence = null;
  }

  @override
  void dispose() {
    _disposeServices();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<LibraryIntelligenceService?>.value(
      value: _intelligence,
      child: ChangeNotifierProvider<LivingPlaylistService?>.value(
        value: _living,
        child: ChangeNotifierProvider<ChartForecastService?>.value(
          value: _forecasts,
          child: ChangeNotifierProvider<SonusBaseService?>.value(
            value: _sonusBase,
            child: ChangeNotifierProvider<SonusBaseFeed?>.value(
              value: _feed,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the database only when facts are first read.
class _LazyFactsReader implements ListeningFactsReader {
  _LazyFactsReader(this._database);

  final AppDatabase _database;

  Future<ListeningFactsReader> get _reader async =>
      SqliteListeningFactsReader(await _database.database);

  @override
  Future<Map<String, SongListeningFacts>> songFacts({
    required DateTime nowUtc,
  }) async => (await _reader).songFacts(nowUtc: nowUtc);

  @override
  Future<Map<String, Set<String>>> mainArtistCredits() async =>
      (await _reader).mainArtistCredits();
}

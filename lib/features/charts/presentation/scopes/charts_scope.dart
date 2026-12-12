import '../../application/services/chart_correction_service.dart';
import '../../application/services/correction_impact/chart_correction_impact_previewer.dart';
import '../../data/services/sqlite_correction_preview_copies.dart';
import '../../data/repositories/sqlite_removed_play_archive.dart';
import '../../data/services/removed_stream_purge.dart';
import '../../data/repositories/sqlite_correction_effect_store.dart';
import '../../data/repositories/sqlite_chart_correction_store.dart';
import '../../../library/data/repositories/sqlite_deletion_journal_reader.dart';
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../library/data/repositories/sqlite_song_single_presentation_repository.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../application/services/sonus100_history_service.dart';
import '../../data/repositories/sqlite_sonus100_history_store.dart';
import '../../application/services/all_time_chart_service.dart';
import '../../application/services/all_time_moment_service.dart';
import '../../application/services/chart_finalization_service.dart';
import '../../application/services/chart_snapshot_builder_service.dart';
import '../../application/services/moment_chart_journey_service.dart';
import '../../application/services/moment_rules_activation.dart';
import '../../application/services/this_week_chart_service.dart';
import '../../application/services/moments_last_seen_store.dart';
import '../../data/repositories/sqlite_chart_moment_repository.dart';
import '../../data/repositories/official_chart_moment_repository.dart';
import '../../domain/corrections/correction_effect_store.dart';
import '../../domain/corrections/chart_audit.dart';
import '../../application/services/chart_audit_service.dart';
import '../../data/repositories/sqlite_chart_repository.dart';
import '../../data/repositories/sqlite_new_release_publication_repository.dart';
import '../../data/repositories/sqlite_moment_rule_start_mirror.dart';
import '../../data/repositories/sqlite_moment_wording_repository.dart';
import '../../application/services/moment_records_hold.dart';
import '../../data/services/shared_preferences_moment_rules_activation_store.dart';
import '../../data/services/sqlite_chart_song_credit_reader.dart';
import '../../data/services/sqlite_new_release_evidence_reader.dart';
import '../../data/services/shared_preferences_moments_last_seen_store.dart';
import '../controllers/charts_controller.dart';
import '../editorial/moment_family.dart';
import '../editorial/moment_headlines.dart';
import '../../../library/application/services/library_organization_service.dart';
import '../../application/services/library_release_chart_eligibility.dart';
import '../../../analytics/presentation/scopes/listening_artist_attribution_lookup.dart';
import '../../../analytics/application/services/listening_artist_attribution.dart';
import '../../../song_stats/application/song_listening_records.dart';
import '../../../song_stats/application/song_stats_service.dart';
import '../../../song_stats/data/sqlite_song_listening_records.dart';
import '../../application/models/new_release_library_facts.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/chart_view_size.dart';
import '../../domain/moments/new_release_eligibility.dart';
import '../editorial/new_release_debut_headlines.dart';

class ChartsScope extends StatefulWidget {
  /// The first chart week with no weekly-chart Moments
  /// (EXPR-1.5-FINAL-POLISH): Expression's release week, by this device's
  /// calendar.
  static final DateTime weeklyMomentsRetiredFromLocal = DateTime(2026, 12, 6);

  const ChartsScope({
    super.key,
    required this.child,
    this.now,
    this.changes,
    this.momentsLastSeen,
    this.momentRulesActivation,
  });

  final Widget child;

  /// Reloads after recorded listening, imports and library edits; the
  /// shared signal if null.
  final LibraryChangeSignal? changes;
  final ChartsControllerNow? now;

  /// Remembers when Moments was last open; device preferences if null.
  final MomentsLastSeenStore? momentsLastSeen;

  /// Which Moments rules apply; device preferences and the build's
  /// approval if null.
  final MomentRulesActivation? momentRulesActivation;

  @override
  State<ChartsScope> createState() => _ChartsScopeState();
}

/// The device's Moments activation. Artist-dominance Moments get a start
/// (and so are recorded) only once their lines are approved (REF-19), and
/// new-release debuts only once their generation and wording are both
/// approved (App Update 1.3).
@visibleForTesting
MomentRulesActivation deviceMomentRulesActivation(
  SharedPreferencesMomentRulesActivationStore store, {
  Set<MomentFamily> approved = MomentHeadlines.approvedFamilies,
  bool newReleaseDebutsApproved =
      NewReleaseDebutActivation.generationApproved &&
      NewReleaseDebutHeadlines.approved,
}) {
  return MomentRulesActivation(
    store: store,
    devicePolish: store,
    chronicle: store,
    dominance: MomentHeadlines.artistDominanceApproved(approved) ? store : null,
    jointControl: MomentHeadlines.artistJointControlApproved(approved)
        ? store
        : null,
    newReleaseDebuts: newReleaseDebutsApproved ? store : null,
    // App Update 1.5: song milestones 25, 50, then every 50, told with the
    // approved song milestone lines; their own start, so no earlier total
    // is told late.
    milestoneCadence: store,
    // App Update 1.5 (owner approval 2026-12-09): album-edition milestones,
    // Deluxe extras and artist speed records, from their own start,
    // recorded on the first run of a build whose lines are approved.
    milestoneRecords: MomentHeadlines.milestoneRecordsApproved(approved)
        ? store
        : null,
    // Stage 2: every story shown from this start keeps its first words.
    wordingSnapshots: store,
  );
}

class _ChartsScopeState extends State<ChartsScope> {
  AppDatabase? _database;
  AppDatabase? _correctionEffectsDatabase;
  CorrectionEffectStore? _correctionEffects;
  ChartAuditStandingStore? _auditStandings;
  ChartAuditService? _audit;
  LibraryQueryRepository? _library;
  QualifiedPlayRepository? _qualifiedPlays;
  PlaybackSessionRepository? _playbackSessions;

  ChartsController? _controller;
  SongStatsLoader? _songStats;
  MomentJourneyLoader? _journeys;
  ChartCorrectionService? _corrections;
  LibraryChangeRefresher? _refresher;

  /// One per process, so its instant is recorded once however often
  /// scopes and controllers are recreated.
  static final MomentRulesActivation _deviceRulesActivation =
      deviceMomentRulesActivation(
        SharedPreferencesMomentRulesActivationStore(),
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final database = context.watch<AppDatabase>();
    final library = context.watch<LibraryQueryRepository?>();
    final qualifiedPlays = context.watch<QualifiedPlayRepository?>();
    final playbackSessions = context.watch<PlaybackSessionRepository?>();

    if (identical(database, _database) &&
        identical(library, _library) &&
        identical(qualifiedPlays, _qualifiedPlays) &&
        identical(playbackSessions, _playbackSessions)) {
      return;
    }

    _database = database;
    _library = library;
    _qualifiedPlays = qualifiedPlays;
    _playbackSessions = playbackSessions;

    _recreateController();
  }

  @override
  void didUpdateWidget(ChartsScope oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.now, widget.now)) {
      _recreateController();
    }
  }

  /// Every song and release by id, with the artist it counts for.
  static Future<Map<String, String>> _entityArtists(
    LibraryQueryRepository library,
    ListeningArtistAttribution? attribution,
  ) async {
    final attributor = await ArtistAttributor.of(attribution);
    return {
      for (final track in await library.getTracks())
        track.songId: attributor.artistFor(
          artistId: track.artistId,
          albumId: track.albumId,
        ),
      for (final album in await library.getAlbums())
        album.albumId: album.artistId,
    };
  }

  /// Stated release kinds and live flags, for new-release debuts.
  static Future<NewReleaseClassifications> _newReleaseClassifications(
    LibraryOrganizationService organization,
  ) async => NewReleaseClassifications(
    kinds: {
      for (final c in await organization.organization.getClassifications())
        c.albumId: c.kind,
    },
    live: {
      for (final l in await organization.organization.getLiveClassifications())
        l.albumId: l.isLive,
    },
  );

  static LibraryOrganizationService? _organizationOf(BuildContext context) {
    try {
      return context.read<LibraryOrganizationService?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _recreateController() {
    final previousController = _controller;
    _controller = null;
    _songStats = null;
    _journeys = null;

    _refresher?.dispose();
    _refresher = null;
    previousController?.dispose();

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

    final charts = SqliteChartRepository(database);

    final storedMoments = SqliteChartMomentRepository(database);
    // CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): corrected history
    // is authoritative. Effects are held for the app session until local
    // schema v53 (pending approval) makes them durable; they are derived
    // again, the same, from the ledger and the published Moments.
    if (!identical(_correctionEffectsDatabase, database)) {
      _correctionEffectsDatabase = database;
      // Local schema v53: durable effects and standings.
      _correctionEffects = SqliteCorrectionEffectStore(database);
      _auditStandings = SqliteChartAuditStandingStore(database);
    }
    final correctionEffects = _correctionEffects!;
    final officialState = OfficialMomentStateCache(correctionEffects);
    final moments = OfficialChartMomentRepository(
      storedMoments,
      state: officialState.read,
    );
    // Stage 2: the starts' backed-up, synced copy (a restored backup or
    // another device's start is considered on the next load).
    final activation = widget.momentRulesActivation ?? _deviceRulesActivation;
    activation.attachStartMirror(SqliteMomentRuleStartMirror(database));
    final organization = _organizationOf(context);
    final attribution = listeningArtistAttributionOf(context);
    final releaseEligibility = organization == null
        ? null
        : LibraryReleaseChartEligibility(organization);
    final builder = ChartSnapshotBuilderService(
      qualifiedPlays: qualifiedPlays,
      library: library,
      charts: charts,
      playbackSessions: playbackSessions,
    );

    // App Update 1.5 Expression (B7): Chart Administration's ledger,
    // applied wherever lifetime totals are read.
    final corrections = SqliteChartCorrectionStore(database);
    final allTimeCharts = AllTimeChartService(
      qualifiedPlays: qualifiedPlays,
      library: library,
      playbackSessions: playbackSessions,
      releaseEligibility: releaseEligibility,
      corrections: corrections,
    );
    _corrections = ChartCorrectionService(
      store: corrections,
      changes: widget.changes,
      purge: RemovedStreamPurge(database),
      // CHART-ADMIN PHASE 2: the review's standing before and after, kept
      // for Chart Audit when a correction is confirmed.
      standings: _auditStandings,
      positions: () async => {
        for (final entry in (await allTimeCharts.load(
          chartType: ChartType.songs,
          referenceLocal: (widget.now ?? DateTime.now)(),
          viewSize: ChartViewSize.top200,
        )).entries)
          entry.entity.entityId: entry.rank,
      },
      artwork: () async => {
        for (final track in await library.getTracks())
          track.songId: track.artworkPath,
      },
      // CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): the review's full
      // impact, on a disposable copy (VACUUM INTO); never this database.
      impact: ChartCorrectionImpactPreviewer(
        copies: SqliteCorrectionPreviewCopies(database),
        rules: (widget.momentRulesActivation ?? _deviceRulesActivation).rules,
        nowLocal: widget.now,
      ),
    );
    final deletionJournal = SqliteDeletionJournalReader(
      () async => database.database,
    );
    final finalization = ChartFinalizationService(
      builder: builder,
      charts: charts,
      qualifiedPlays: qualifiedPlays,
      moments: moments,
      momentsActivationWeekStartUtc: DateTime(2026, 9, 27).toUtc(),
      // EXPR-1.5-FINAL-POLISH: no weekly-chart Moments from the week of
      // Expression's release (Sunday 6 Dec 2026, local) onwards.
      weeklyMomentsRetiredFromWeekStartUtc: ChartsScope
          .weeklyMomentsRetiredFromLocal
          .toUtc(),
      // A pass that spans a restore must not write what it read before it.
      restoreGeneration: () => database.mutationCoordinator.restoreGeneration,
      releaseEligibility: releaseEligibility,
      artistAttribution: () => _entityArtists(library, attribution),
      // Snapshot and Moments in one transaction (SN-50 F6).
      weekFinalizer: charts,
      isRecalculatedWeek: deletionJournal.isRecalculatedWeek,
      chartHistoryOriginUtc: charts.chartHistoryOriginUtc,
      verifiedWindowClaims: MomentHeadlines.verifiedHistoryWindowApproved,
      dominanceFromUtc: (widget.momentRulesActivation ?? _deviceRulesActivation)
          .dominanceFrom,
      jointControlFromUtc:
          (widget.momentRulesActivation ?? _deviceRulesActivation)
              .jointControlFrom,
      songCredits: SqliteChartSongCreditReader(database).creditsFor,
    );

    final allTimeMoments = AllTimeMomentService(
      qualifiedPlays: qualifiedPlays,
      library: library,
      moments: storedMoments,
      playbackSessions: playbackSessions,
      // SN-45 release week: earlier achievements are never told as news.
      activationUtc: DateTime(2026, 10, 25).toUtc(),
      restoreGeneration: () => database.mutationCoordinator.restoreGeneration,
      releaseEligibility: releaseEligibility,
      artistAttribution: attribution,
      momentsCutoff: deletionJournal.momentsCutoff,
      corrections: corrections,
      // CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): a story is told
      // only if this device could have observed it live, on the ledger it
      // had received by then; what a correction newly implies about the
      // past is recognised in corrected history, never a back-dated story
      // or cloud Moment. Replaces Phase 1's global cutoff.
      correctionLedger: corrections,
      correctionEffects: correctionEffects,
      publishedMoments: SqlitePublishedAllTimeMoments(database),
      // Stage 2: none recorded during the first sync with stored Moments.
      milestoneRecordsHeld: () => MomentRecordsHold.shared.held,
      // 1.6 production polish (owner-approved 2026-12-12): a stream removed
      // since permanent removal began is deleted once its effects are
      // recorded. Earlier removals wait for the owner's confirmation.
      // ... and history before each removal is still replayed with its
      // deleted plays, rebuilt from the audit.
      removedPlays: SqliteRemovedPlayArchive(database),
      afterCorrectionEffects: () async {
        final purged = await RemovedStreamPurge(database).purgeAutomatic();
        if (purged.sessions > 0) {
          (widget.changes ?? LibraryChangeSignal.shared).notify(
            LibraryChangeKind.listeningRecorded,
          );
        }
      },
    );
    _audit = ChartAuditService(
      history: corrections.history,
      ledger: corrections.ledger,
      effects: correctionEffects,
      standings: _auditStandings,
      storedMoment: storedMoments.getById,
      entityTitle: (id) async {
        for (final track in await library.getTracks()) {
          if (track.songId == id) return track.title;
          if (track.albumId == id) return track.albumTitle;
          if (track.artistId == id) return track.artistName;
        }
        return null;
      },
    );

    // App Update 1.5 Expression (B7): each closed week's lifetime Sonus 100
    // is recorded once, from the week the history began on this device;
    // earlier weeks are the lifetime chart at their close. The weekly-reset
    // views are no longer navigated to (no This Week service here).
    final history = Sonus100HistoryService(
      inputs: allTimeCharts.inputs,
      store: SqliteSonus100HistoryStore(database),
      nowLocal: widget.now,
      correctedSince: corrections.correctedSince,
    );

    final controller = ChartsController(
      lifetimeHistory: history,
      recalculatedWeeks: deletionJournal.recalculatedWeeks,
      allTimeCharts: allTimeCharts,
      finalization: finalization,
      charts: charts,
      library: library,
      moments: moments,
      allTimeMoments: allTimeMoments,
      now: widget.now,
      releaseFormats: organization?.releaseFormatsForDisplay,
      releaseEditions: switch (library) {
        final ReleaseEditionQueryRepository editions =>
          editions.getReleaseEditions,
        _ => null,
      },
      momentsLastSeen:
          widget.momentsLastSeen ?? SharedPreferencesMomentsLastSeenStore(),
      playEdition: (playId) async =>
          (await qualifiedPlays.getById(playId))?.albumEditionId,
      momentRules:
          (widget.momentRulesActivation ?? _deviceRulesActivation).rules,
      // App Update 1.3 (REF-1.3-04): Singles' own covers, read-only here.
      singlePresentations: () async => SqliteSongSinglePresentationRepository(
        await database.database,
      ).getAll(),
      // App Update 1.3 new-release debuts: read only once approved and
      // started (ChartsController._readNewReleaseInputs).
      newReleaseClassifications: organization == null
          ? null
          : () => _newReleaseClassifications(organization),
      newReleaseDebutHistory: storedMoments.getSongDebutHistorySince,
      // Published once, then told from the record (user decision
      // 2026-11-16).
      newReleasePublications: SqliteNewReleasePublicationRepository(database),
      // Stage 2: each published story keeps its first words.
      momentWordings: SqliteMomentWordingRepository(database),
      // Proof for a new one (user rules 2026-11-16): read-only.
      newReleaseEvidence: SqliteNewReleaseEvidenceReader(
        database,
        historyOriginUtc: charts.chartHistoryOriginUtc,
        momentsCutoffUtc: deletionJournal.momentsCutoff,
      ).read,
    );

    _controller = controller;

    // App Update 1.1: a Moment's chart journey, replayed read-only from the
    // same qualified plays as the all-time chart.
    final journeys = MomentChartJourneyService(
      qualifiedPlays: qualifiedPlays,
      // CHART-ADMIN PHASE 2: count corrections apply to the journey too.
      corrections: corrections,
      releaseEligibility: releaseEligibility,
      // App Update 1.3 (REF-1.3-02): the live rank follows the all-time
      // chart's eligibility (blocked songs take no place).
      blockedSongIds: () async => {
        for (final track in await library.getTracks())
          if (track.isBlocked) track.songId,
      },
      now: widget.now,
    );
    _journeys = (chartType, entityId) =>
        journeys.load(chartType: chartType, entityId: entityId);

    // Song Stats (Charts 2.0 C4): read-only, from the same chart history,
    // the same provisional week rules and Pulse's listening definitions.
    final thisWeekSongs = ThisWeekChartService(
      builder: builder,
      releaseEligibility: releaseEligibility,
    );
    final now = widget.now ?? DateTime.now;
    Future<SongListeningRecords>? songRecords;
    _songStats = SongStatsService(
      charts: charts,
      library: library,
      records: () => songRecords ??= database.database.then(
        (db) => SqliteSongListeningRecords(db),
      ),
      // The week the chart already built when it is current; otherwise
      // the same provisional week, built the same way.
      liveSongs: () async =>
          controller.loadedLiveSongWeek(now()) ??
          await thisWeekSongs.load(
            chartType: ChartType.songs,
            referenceLocal: now(),
          ),
      // The career standings the Charts page opens on, ranked the same way
      // (#1–200), so a row's rank there matches Song Stats.
      careerSongs: () => allTimeCharts.load(
        chartType: ChartType.songs,
        referenceLocal: now(),
        viewSize: ChartViewSize.top200,
      ),
      nowLocal: now,
      corrections: corrections,
    );

    // New qualified plays move the all-time chart; imports and edits change
    // titles, artwork and membership. Never sent for playback progress.
    _refresher = LibraryChangeRefresher(
      signal: widget.changes ?? LibraryChangeSignal.shared,
      kinds: LibraryChangeKind.values.toSet(),
      onChange: () => unawaited(controller.refresh()),
    );

    unawaited(controller.load());
  }

  @override
  Widget build(BuildContext context) {
    // App Update 1.5 Expression (B7): Settings → Advanced → Chart
    // Administration reads it.
    return Provider<ChartCorrectionService?>.value(
      value: _corrections,
      // CHART-ADMIN PHASE 2: Chart Audit, reached from Chart Administration.
      child: Provider<ChartAuditService?>.value(
        value: _audit,
        child: _providers(),
      ),
    );
  }

  Widget _providers() => _journeyProviders();

  Widget _journeyProviders() {
    return Provider<MomentJourneyLoader?>.value(
      value: _journeys,
      child: Provider<SongStatsLoader?>.value(
        value: _songStats,
        child: ChangeNotifierProvider<ChartsController?>.value(
          value: _controller,
          child: widget.child,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _refresher?.dispose();
    _controller?.dispose();
    super.dispose();
  }
}

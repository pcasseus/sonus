// ignore_for_file: prefer_initializing_formals

import '../../domain/corrections/release_count_corrections.dart';
import '../../domain/models/chart_correction.dart';
import 'dart:developer' as developer;

import '../../../../core/database/library_mutation_coordinator.dart';
import '../../../analytics/application/services/listening_artist_attribution.dart';
import '../../../analytics/domain/entities/qualified_play.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../library/application/models/library_album_edition.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../domain/models/chart_entity_snapshot.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/chart_moment_event_type.dart';
import '../../domain/moments/chart_moment_rules.dart';
import '../../domain/moments/artist_fastest_record_detector.dart';
import '../../domain/moments/chart_moment_scope.dart';
import '../../domain/corrections/correction_effect_store.dart';
import '../../domain/corrections/correction_ledger.dart';
import '../../domain/corrections/removed_play_archive.dart';
import '../../domain/moments/correction_effects.dart';
import '../../domain/moments/correction_moment_guard.dart';
import '../../domain/moments/edition_milestone_detector.dart';
import '../../domain/moments/stream_threshold_reaches.dart';
import '../../domain/repositories/chart_moment_repository.dart';
import '../../domain/services/all_time_history_replay.dart';
import '../../domain/services/chart_ranking_engine.dart';
import '../../domain/services/chart_week_resolver.dart';
import '../../domain/services/release_chart_eligibility.dart';
import '../../domain/services/stream_milestone_cadence.dart';
import 'chart_finalization_service.dart' show ChartRestoreGeneration;
import 'edition_milestone_names.dart';
import 'play_time_identity.dart';

typedef AllTimeMomentNow = DateTime Function();

/// Turns all-time chart achievements into Moments as soon as the play that
/// caused them is recorded, without waiting for a week to finish.
///
/// Every pass replays the full history, so the same achievement always has
/// the same key and saving it again changes nothing. Only plays from the
/// start of last chart week, and never before [activationUtc], are told as
/// stories: a first run or a restored backup does not flood the feed with
/// the past.
///
/// Facts recorded (SN-45), each only when it really happened:
/// - song and release achievements on the permanent Top 200, including
///   Bubbling Under debuts at their real position (#101–200), and for a #1
///   the entity it displaced;
/// - stream milestones of songs, releases and artists;
/// - an artist's first and later #1s, Top 10 and Top 100 entries, counted
///   for the artist each song belongs to (a soundtrack contributor's songs
///   count for the soundtrack's owner);
/// - an artist passing the previous most-streamed artist;
/// - from their own recorded start (App Update 1.5, owner approval
///   2026-12-09): album-edition track milestones and completions,
///   Deluxe-exclusive tracks, and artist speed records
///   ([_MilestoneRecords]).
///
/// Under the SN-50 rules a song or release no longer in the library still
/// gets its stories, as it was heard (R1); blocked songs never do.
class AllTimeMomentService {
  AllTimeMomentService({
    required QualifiedPlayRepository qualifiedPlays,
    required LibraryQueryRepository library,
    required ChartMomentRepository moments,
    required DateTime activationUtc,
    PlaybackSessionRepository? playbackSessions,
    AllTimeHistoryReplay replay = const AllTimeHistoryReplay(),
    ChartWeekResolver weekResolver = const ChartWeekResolver(),
    AllTimeMomentNow? now,
    ChartRestoreGeneration? restoreGeneration,
    ReleaseChartEligibility? releaseEligibility,
    ListeningArtistAttribution? artistAttribution,
    Future<DateTime?> Function()? momentsCutoff,
    ChartCorrectionReader? corrections,
    Future<List<ChartCorrectionStamp>> Function()? correctionStamps,
    void Function(CorrectionGuardReport report)? onCorrectionGuard,
    CorrectionLedgerSource? correctionLedger,
    CorrectionEffectStore? correctionEffects,
    PublishedAllTimeMoments? publishedMoments,
    void Function(ProvenanceReport report)? onProvenance,
    bool Function()? milestoneRecordsHeld,
    Future<void> Function()? afterCorrectionEffects,
    RemovedPlayArchive? removedPlays,
  }) : _corrections = corrections,
       _removedPlays = removedPlays,
       _afterCorrectionEffects = afterCorrectionEffects,
       _milestoneRecordsHeld = milestoneRecordsHeld,
       _correctionLedger = correctionLedger,
       _correctionEffects = correctionEffects,
       _publishedMoments = publishedMoments,
       _onProvenance = onProvenance,
       _correctionStamps = correctionStamps,
       _onCorrectionGuard = onCorrectionGuard,
       _qualifiedPlays = qualifiedPlays,
       _library = library,
       _moments = moments,
       _playbackSessions = playbackSessions,
       _activationUtc = activationUtc.toUtc(),
       _replay = replay,
       _weeks = weekResolver,
       _now = now ?? DateTime.now,
       _restoreGeneration = restoreGeneration,
       _releaseEligibility = releaseEligibility,
       _artistAttribution = artistAttribution,
       _momentsCutoff = momentsCutoff;

  /// App Update 1.2 (D5): no play before the latest permanent deletion (or
  /// a merge that moved plays) may create a story.
  final Future<DateTime?> Function()? _momentsCutoff;

  /// Chart Administration's adjustments and resets (B7): the song
  /// standings stories are told from are the Sonus 100's. A correction
  /// itself tells no story.
  final ChartCorrectionReader? _corrections;

  /// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): every correction
  /// ledger entry, undos included. No story is told from before the latest
  /// ([CorrectionMomentGuard]): what a correction newly implies about the
  /// past is corrected history (class 3), never a back-dated story, and so
  /// never saved here or uploaded as an all-time Moment.
  final Future<List<ChartCorrectionStamp>> Function()? _correctionStamps;

  /// Told what the guard held back on a pass (classified, class 1 or 3, or
  /// a revised class 2). Phase 2 records class 3 with its provenance.
  final void Function(CorrectionGuardReport report)? _onCorrectionGuard;

  /// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): the ledger with
  /// arrival instants. When set it replaces Phase 1's global cutoff with
  /// the provenance guard ([ProvenanceMomentGuard]): a story is told only
  /// if this device could have observed it live, on the ledger it had
  /// received by then.
  final CorrectionLedgerSource? _correctionLedger;

  /// Where each correction's effects on Moments are recorded, once.
  final CorrectionEffectStore? _correctionEffects;

  /// Run once the corrections' effects are recorded on a pass: removed
  /// streams are deleted then, never before (1.6 production polish; the
  /// effects replay history as it was before each removal). A failure is
  /// logged and never stops Moments being recorded.
  final Future<void> Function()? _afterCorrectionEffects;

  /// 1.6 production polish (owner-approved 2026-12-12): the removed plays
  /// whose streams were permanently deleted, rebuilt from the audit, so
  /// history before a removal is still replayed as it was. Without it a
  /// deleted play would vanish from that history, and stories the
  /// removal's recalculation implies would pass as observed live (the
  /// 18 back-dated Moments of the Dec 12 cleanup).
  final RemovedPlayArchive? _removedPlays;

  /// On the current [record] pass: the latest removal some of whose
  /// deleted plays could not be rebuilt. No story from before it is told.
  DateTime? _unresolvedBefore;

  /// The all-time Moments already published.
  final PublishedAllTimeMoments? _publishedMoments;

  final void Function(ProvenanceReport report)? _onProvenance;

  /// Stage 2: true while the first sync with stored Moments in the cloud
  /// has not finished (MomentRecordsHold); milestone records then wait.
  final bool Function()? _milestoneRecordsHeld;

  final QualifiedPlayRepository _qualifiedPlays;
  final LibraryQueryRepository _library;
  final ChartMomentRepository _moments;

  /// Play-time identities of songs and releases missing from the library.
  final PlaybackSessionRepository? _playbackSessions;
  final DateTime _activationUtc;
  final AllTimeHistoryReplay _replay;
  final ChartWeekResolver _weeks;
  final AllTimeMomentNow _now;
  final ChartRestoreGeneration? _restoreGeneration;

  /// Singles never chart as releases, so they earn no release Moments.
  final ReleaseChartEligibility? _releaseEligibility;

  /// Which artist each play counts for; its stored artist without one.
  final ListeningArtistAttribution? _artistAttribution;

  /// Song stream totals worth a story before the App Update 1.5 cadence
  /// starts on this install (and for every play before its start): sized
  /// for a personal library. From the start, [songStreamMilestoneCadence]
  /// adds 150, 200 and every 50 after, without end.
  static const List<int> songStreamMilestones = [
    25,
    50,
    100,
    250,
    500,
    1000,
    2500,
    5000,
    10000,
  ];

  /// Song milestones by the instant of the play that reached them: the
  /// earlier [songStreamMilestones] before [fromUtc] (or with no start),
  /// 25, 50 and then every 50 from it (App Update 1.5).
  static StreamMilestoneCadence songStreamMilestoneCadence(DateTime? fromUtc) =>
      StreamMilestoneCadence.songs(
        earlier: songStreamMilestones,
        openEndedFromUtc: fromUtc,
      );

  /// Release and artist milestones keep their published lists (App Update
  /// 1.5 changes song milestones only).
  static const List<int> releaseStreamMilestones = [
    50,
    100,
    250,
    500,
    1000,
    2500,
    5000,
    10000,
    25000,
  ];
  static const List<int> artistStreamMilestones = [
    100,
    250,
    500,
    1000,
    2500,
    5000,
    10000,
    25000,
  ];

  /// Saves new achievements on both all-time charts and the artist
  /// ranking, and returns them. [rules] decide which plays also record
  /// first zone entries and which stories include missing music.
  Future<List<ChartMomentEvent>> record({
    required DateTime referenceLocal,
    ChartMomentRules rules = ChartMomentRules.legacy,
  }) async {
    final generation = _restoreGeneration?.call();
    _unresolvedBefore = null;
    final ledger = await _correctionLedger?.ledger();
    if (ledger != null && !ledger.isEmpty) {
      await _deriveEffects(
        ledger,
        referenceLocal: referenceLocal,
        rules: rules,
      );
      await _retractBackdatedPublications();
      final after = _afterCorrectionEffects;
      if (after != null) {
        try {
          await after();
        } on Object catch (error, stack) {
          developer.log(
            'Removed streams could not be deleted on this pass; they stay '
            'excluded and are retried on the next one',
            name: 'sonus.charts',
            error: error,
            stackTrace: stack,
          );
        }
      }
    }
    final eventsFrom = await _replayer(
      referenceLocal: referenceLocal,
      rules: rules,
    );

    final storiesFrom = _storiesFrom(referenceLocal);
    var events = await eventsFrom(storiesFrom);
    // App Update 1.2 (D5): no play before the latest permanent deletion may
    // create a story. The journal is read only when there is something to
    // tell, and the stories are recomputed only just after a deletion.
    if (events.isNotEmpty && ledger != null) {
      // CHART-ADMIN PHASE 2: the deletion cutoff stays; corrections are
      // judged by provenance, not by a global cutoff.
      var from = storiesFrom;
      final deletionCutoff = await _momentsCutoff?.call();
      if (deletionCutoff != null && deletionCutoff.isAfter(storiesFrom)) {
        from = deletionCutoff;
        events = await eventsFrom(from);
      }
      if (!ledger.isEmpty && events.isNotEmpty) {
        events = await _provenance(
          events,
          ledger: ledger,
          from: from,
          referenceLocal: referenceLocal,
          rules: rules,
        );
      }
    } else if (events.isNotEmpty) {
      // CHART-ADMIN PHASE 1: the same for the latest correction.
      final deletionCutoff = await _momentsCutoff?.call();
      final guard = await _guard();
      final cutoff = _latestOf(deletionCutoff, guard.cutoffUtc);
      if (cutoff != null && cutoff.isAfter(storiesFrom)) {
        final kept = await eventsFrom(cutoff);
        if (guard.isRecalculatedHistory(storiesFrom)) {
          await _reportWithheld(guard, candidates: events, kept: kept);
        }
        events = kept;
      }
      // Never a story from recalculated history, whatever produced it.
      events = guard.publishable(
        events,
        occurredAtUtc: (event) => event.occurredAt.toUtc(),
      );
    }

    // History before a removal whose deleted plays cannot all be rebuilt
    // can no longer be replayed as it was: its stories are held back,
    // never judged on a history missing those plays.
    final unresolvedBefore = _unresolvedBefore;
    if (unresolvedBefore != null && events.isNotEmpty) {
      events = [
        for (final event in events)
          if (!event.occurredAt.toUtc().isBefore(unresolvedBefore)) event,
      ];
    }

    if (events.isEmpty) return const [];

    if (_restoreGeneration?.call() != generation) {
      throw const LibraryMutationUnavailable(
        'The library was restored while chart Moments were being recorded.',
      );
    }
    await _moments.saveAll(events);
    return List.unmodifiable(events);
  }

  /// CHART-ADMIN PHASE 1: what the history implies, from [fromUtc] on, as
  /// [record] would tell it, without the deletion and correction cutoffs
  /// and without saving anything. The correction impact preview compares
  /// it before and after a correction.
  Future<List<ChartMomentEvent>> recalculate({
    required DateTime referenceLocal,
    required DateTime fromUtc,
    ChartMomentRules rules = ChartMomentRules.legacy,
  }) async {
    final eventsFrom = await _replayer(
      referenceLocal: referenceLocal,
      rules: rules,
    );
    return eventsFrom(fromUtc.toUtc());
  }

  /// CHART-ADMIN PHASE 2: the achievements (by key, at their first
  /// occurrence from [fromUtc]) of the history under [prefix] of the
  /// device's [ledger]: which plays it removes and which count corrections
  /// are in force. Saves nothing.
  Future<Map<String, MomentFact>> achievementsUnder({
    required CorrectionLedger prefix,
    required CorrectionLedger ledger,
    required DateTime referenceLocal,
    required DateTime fromUtc,
    ChartMomentRules rules = ChartMomentRules.legacy,
  }) async {
    final eventsFrom = await _replayer(
      referenceLocal: referenceLocal,
      rules: rules,
      under: prefix,
      ledger: ledger,
    );
    final out = <String, MomentFact>{};
    for (final event in await eventsFrom(fromUtc.toUtc())) {
      final fact = _factOf(event);
      final had = out[fact.key];
      if (had == null || fact.occurredAtUtc.isBefore(had.occurredAtUtc)) {
        out[fact.key] = fact;
      }
    }
    return out;
  }

  /// Records the effects of every ledger entry not yet worked out, in the
  /// order they arrived: each against the history just before it.
  Future<void> _deriveEffects(
    CorrectionLedger ledger, {
    required DateTime referenceLocal,
    required ChartMomentRules rules,
  }) async {
    final store = _correctionEffects;
    final publishedReader = _publishedMoments;
    if (store == null || publishedReader == null) return;
    final processed = await store.processedEntryIds();
    final pending = [
      for (final (index, entry) in ledger.entries.indexed)
        if (!processed.contains(entry.id)) index,
    ];
    if (pending.isEmpty) return;
    final histories = <int, Map<String, MomentFact>>{};
    Future<Map<String, MomentFact>> historyUnder(int count) async =>
        histories[count] ??= await achievementsUnder(
          prefix: ledger.prefix(count),
          ledger: ledger,
          referenceLocal: referenceLocal,
          fromUtc: _activationUtc,
          rules: rules,
        );
    final published = await publishedReader.published();
    for (final index in pending) {
      final entry = ledger.entries[index];
      // CHART-ADMIN PHASE 3: the state before the entry is the effects of
      // the corrections before it in ledger order, as every device folds
      // them, never of later ones this device happened to receive first.
      final earlier = [
        for (final e in await store.effects())
          if (e.causedBefore(entry.id, entry.createdAtUtc)) e,
      ];
      final effects = CorrectionEffectEvaluator.evaluate(
        entry: entry,
        published: published,
        state: OfficialMomentState.of(earlier),
        before: await historyUnder(index),
        after: await historyUnder(index + 1),
        recordedAtUtc: _now().toUtc(),
      );
      await store.record(entry.id, effects);
    }
  }

  /// 1.6 production polish (owner-approved 2026-12-13): retracts every
  /// official all-time Moment that is a back-dated publication of
  /// recognised corrected history ([BackdatedPublicationRepair]), such as
  /// the 18 the Dec 12 cleanup published. Idempotent: each retraction has
  /// a stable id, so later passes, a restart, a restored backup or another
  /// device record the same one, and the cloud keeps the first copy.
  Future<void> _retractBackdatedPublications() async {
    final store = _correctionEffects;
    final publishedReader = _publishedMoments;
    if (store == null || publishedReader == null) return;
    final retractions = BackdatedPublicationRepair.retractions(
      published: await publishedReader.published(),
      state: OfficialMomentState.of(await store.effects()),
      recordedAtUtc: _now().toUtc(),
    );
    if (retractions.isEmpty) return;
    await store.add(retractions);
    developer.log(
      'Retracted ${retractions.length} back-dated Moment(s) told from '
      'recognised corrected history',
      name: 'sonus.charts',
    );
  }

  /// [events] that may be told now, by provenance; re-earned ones under
  /// their own identity.
  Future<List<ChartMomentEvent>> _provenance(
    List<ChartMomentEvent> events, {
    required CorrectionLedger ledger,
    required DateTime from,
    required DateTime referenceLocal,
    required ChartMomentRules rules,
  }) async {
    final effects = await _correctionEffects?.effects() ?? const [];
    final guard = ProvenanceMomentGuard(
      ledger: ledger,
      state: OfficialMomentState.of(effects),
      published: await _publishedMoments?.published() ?? const [],
    );
    final verdicts = await guard.decide(
      [for (final event in events) _factOf(event)],
      asKnown: (prefix) => achievementsUnder(
        prefix: prefix,
        ledger: ledger,
        referenceLocal: referenceLocal,
        fromUtc: from,
        rules: rules,
      ),
    );
    final told = <ChartMomentEvent>[];
    final withheld = <ChartMomentEvent>[];
    for (final event in events) {
      final verdict = verdicts[event.deduplicationKey];
      switch (verdict?.decision) {
        case ProvenanceDecision.tell:
          told.add(event);
        case ProvenanceDecision.tellReearned:
          told.add(event.withIdentity(verdict!.momentId!));
        case ProvenanceDecision.correctedHistory:
          withheld.add(event);
        case ProvenanceDecision.alreadyTold || null:
          break;
      }
    }
    _onProvenance?.call(
      ProvenanceReport(told: told, withheld: withheld, verdicts: verdicts),
    );
    if (withheld.isNotEmpty && _onProvenance == null) {
      developer.log(
        'Corrected history: ${withheld.length} achievement(s) implied before '
        'a correction arrived were recognised, not told as stories',
        name: 'sonus.charts',
      );
    }
    return told;
  }

  Future<CorrectionMomentGuard> _guard() async {
    final read = _correctionStamps;
    if (read == null) return CorrectionMomentGuard.none;
    return CorrectionMomentGuard(await read());
  }

  Future<void> _reportWithheld(
    CorrectionMomentGuard guard, {
    required List<ChartMomentEvent> candidates,
    required List<ChartMomentEvent> kept,
  }) async {
    final keptKeys = {for (final event in kept) event.deduplicationKey};
    final withheld = [
      for (final event in candidates)
        if (!keptKeys.contains(event.deduplicationKey)) event,
    ];
    if (withheld.isEmpty) return;
    final report = _onCorrectionGuard;
    if (report == null) {
      developer.log(
        'Corrected history: ${withheld.length} achievement(s) before the '
        'latest correction were not told as stories',
        name: 'sonus.charts',
      );
      return;
    }
    final published = <MomentFact>[];
    for (final event in withheld) {
      final told = await _moments.getById(event.id);
      if (told != null) published.add(_factOf(told));
    }
    report(
      CorrectionGuardReport(
        cutoffUtc: guard.cutoffUtc!,
        latestCorrectionId: guard.latest!.id,
        withheld: guard.classify(
          published: published,
          recalculated: [for (final event in withheld) _factOf(event)],
        ),
      ),
    );
  }

  static MomentFact _factOf(ChartMomentEvent event) =>
      MomentFact.ofEvent(event);

  /// The counted plays had only [under] of the device's [ledger] applied:
  /// plays [ledger] removes that [under] does not are read back, and
  /// plays [under] removes that [ledger] no longer does are left out.
  Future<List<QualifiedPlay>> _playsUnder(
    CorrectionLedger under,
    CorrectionLedger ledger,
  ) async {
    final current = await _qualifiedPlays.getAll();
    final removedNow = ledger.removedPlayIds;
    final removedThen = under.removedPlayIds;
    final readBack = removedNow.difference(removedThen);
    final leaveOut = removedThen.difference(removedNow);
    if (readBack.isEmpty && leaveOut.isEmpty) return current;
    final plays = [
      for (final play in current)
        if (!leaveOut.contains(play.id)) play,
    ];
    final deleted = <String>{};
    for (final id in readBack) {
      final play = await _qualifiedPlays.getById(id);
      if (play != null) {
        plays.add(play);
      } else {
        deleted.add(id);
      }
    }
    // Removed streams permanently deleted since: rebuilt from the audit.
    // Without an archive none can be: every story is held back.
    if (deleted.isNotEmpty) {
      final archive = _removedPlays;
      if (archive == null) {
        _noteUnresolved(null);
      } else {
        final archived = await archive.readBack(deleted);
        plays.addAll(archived.plays);
        final unresolved = archived.unresolvedBeforeUtc;
        if (unresolved != null) _noteUnresolved(unresolved);
      }
    }
    plays.sort((a, b) {
      final at = a.qualifiedAt.compareTo(b.qualifiedAt);
      return at != 0 ? at : a.id.compareTo(b.id);
    });
    return plays;
  }

  /// Holds back stories from before [before] on this pass; with none,
  /// from before now.
  void _noteUnresolved(DateTime? before) {
    final at = before ?? _now().toUtc().add(const Duration(days: 1));
    final had = _unresolvedBefore;
    if (had == null || at.isAfter(had)) _unresolvedBefore = at;
  }

  Future<List<ChartCountCorrection>> _countCorrectionsUnder(
    CorrectionLedger under,
  ) async {
    final every = await _correctionLedger?.everyCountCorrection() ?? const [];
    final inForce = under.inForceIds;
    return [
      for (final correction in every)
        if (inForce.contains(correction.id)) correction,
    ];
  }

  static DateTime? _latestOf(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  /// Everything [record] replays, read once; the returned function tells
  /// the achievements from an instant on.
  Future<Future<List<ChartMomentEvent>> Function(DateTime from)> _replayer({
    required DateTime referenceLocal,
    required ChartMomentRules rules,
    CorrectionLedger? under,
    CorrectionLedger? ledger,
  }) async {
    final plays = under == null
        ? await _qualifiedPlays.getAll()
        : await _playsUnder(under, ledger!);
    final corrections = under == null
        ? await _corrections?.countCorrections() ?? const []
        : await _countCorrectionsUnder(under);
    final attributor = await ArtistAttributor.of(_artistAttribution);
    final (:entities, :blockedSongIds) = await _entities(attributor);
    final singles = await excludedReleaseIds(_releaseEligibility);
    entities[ChartType.albums]!.removeWhere((id, _) => singles.contains(id));
    final createdAt = _now().toUtc();
    final records =
        rules.milestoneRecordsFromUtc == null ||
            (_milestoneRecordsHeld?.call() ?? false)
        ? null
        : await _milestoneRecords(
            plays: plays,
            corrections: corrections,
            songs: entities[ChartType.songs]!,
            releases: entities[ChartType.albums]!,
          );

    Future<List<ChartMomentEvent>> eventsFrom(DateTime from) async => [
      ...await _eventsFor(
        ChartType.songs,
        plays: plays,
        corrections: corrections,
        entities: entities[ChartType.songs]!,
        blockedIds: blockedSongIds,
        rules: rules,
        referenceLocal: referenceLocal,
        from: from,
        createdAt: createdAt,
      ),
      ...await _eventsFor(
        ChartType.albums,
        plays: [
          for (final play in plays)
            if (!singles.contains(play.albumId)) play,
        ],
        // CHART-ADMIN PHASE 3: release Moments use the corrected totals.
        corrections: releaseCountCorrections(
          corrections,
          plays,
          excluded: singles,
        ),
        entities: entities[ChartType.albums]!,
        blockedIds: const {},
        rules: rules,
        referenceLocal: referenceLocal,
        from: from,
        createdAt: createdAt,
      ),
      ..._artistEvents(
        plays: plays,
        // Artist Moments use the corrected totals too.
        corrections: entityCountCorrections(
          corrections,
          plays,
          (play) => attributor.artistFor(
            artistId: play.artistId,
            albumId: play.albumId,
          ),
        ),
        attributor: attributor,
        names: await _artistNames(),
        referenceLocal: referenceLocal,
        from: from,
        createdAt: createdAt,
      ),
      ...?records?.events(
        from: _latest(from, rules.milestoneRecordsFromUtc!),
        createdAt: createdAt,
        event: _recordEvent,
      ),
    ];

    return eventsFrom;
  }

  DateTime _storiesFrom(DateTime referenceLocal) {
    final thisWeek = _weeks.resolve(referenceLocal);
    final lastWeek = _weeks.resolve(
      thisWeek.startUtc.subtract(const Duration(hours: 1)).toLocal(),
    );
    final start = lastWeek.startUtc;
    return start.isAfter(_activationUtc) ? start : _activationUtc;
  }

  Future<List<ChartMomentEvent>> _eventsFor(
    ChartType chartType, {
    required List<QualifiedPlay> plays,
    List<ChartCountCorrection> corrections = const [],
    required Map<String, ChartEntitySnapshot> entities,
    required Set<String> blockedIds,
    required ChartMomentRules rules,
    required DateTime referenceLocal,
    required DateTime from,
    required DateTime createdAt,
  }) async {
    final result = _replay.run(
      events: [
        for (final play in plays)
          ChartRankingEvent(
            entityId: _entityIdOf(play, chartType),
            qualifiedAt: play.qualifiedAt,
            sourceEventId: play.id,
          ),
        for (final correction in corrections)
          ChartRankingEvent.correction(
            entityId: correction.songId,
            at: correction.atUtc,
            countDelta: correction.countDelta,
            correctionId: correction.id,
          ),
      ],
      referenceLocal: referenceLocal,
      achievementsFromUtc: from,
      // SN-50 complete coverage, from the device-polish start: every climb.
      everyClimbFromUtc: rules.devicePolishFromUtc,
      // App Update 1.1: from the chronicle start, first zone entries are
      // recorded on every build (the refined flag may be off), with zone
      // returns, Hot 100 and Top 200 exits, Hot 100 returns and daily #1s.
      thresholdEntriesFromUtc: _earliest(
        rules.activatedAtUtc,
        rules.chronicleFromUtc,
      ),
      chronicleFromUtc: rules.chronicleFromUtc,
      streamMilestones: switch (chartType) {
        ChartType.songs => songStreamMilestones,
        ChartType.albums => releaseStreamMilestones,
      },
      // App Update 1.5: song milestones follow the open-ended cadence from
      // its recorded start, by the instant of the play that reached them.
      streamMilestoneCadence: chartType == ChartType.songs
          ? songStreamMilestoneCadence(rules.milestoneCadenceFromUtc)
          : null,
      groupOf: (entityId) => entities[entityId]?.artistId,
    );

    final refined = {
      for (final achievement in result.achievements)
        if (rules.appliesTo(
          scope: ChartMomentScope.allTime,
          occurredAt: achievement.occurredAt,
          weekStartUtc: _weeks
              .resolve(achievement.occurredAt.toLocal())
              .startUtc,
        ))
          achievement,
    };
    final missingIds = {
      for (final achievement in refined) ...[
        achievement.entityId,
        ?achievement.displacedEntityId,
      ],
    }..removeWhere((id) => entities.containsKey(id) || blockedIds.contains(id));
    final withMissing = {
      ...await _missingIdentities(chartType, plays: plays, ids: missingIds),
      ...entities,
    };

    final events = <ChartMomentEvent>[];
    for (final achievement in result.achievements) {
      final known = refined.contains(achievement) ? withMissing : entities;
      final entity = known[achievement.entityId];
      if (entity == null) continue;
      events.add(
        _eventFor(
          chartType,
          achievement,
          entity,
          createdAt,
          related: known[achievement.displacedEntityId],
        ),
      );
    }
    return events;
  }

  /// How songs or releases missing from the library were heard. Without
  /// playback sessions they can't be named, so they are left out.
  Future<Map<String, ChartEntitySnapshot>> _missingIdentities(
    ChartType chartType, {
    required List<QualifiedPlay> plays,
    required Set<String> ids,
  }) async {
    if (ids.isEmpty) return const {};

    final sessions = _playbackSessions;
    if (sessions == null) {
      developer.log(
        'Left out Moments of ${ids.length} ${chartType.name} entities '
        'missing from the library: no playback sessions to name them',
        name: 'sonus.charts',
        level: 900,
      );
      return const {};
    }

    return loadPlayTimeIdentities(
      sessions: sessions,
      plays: plays.where((play) => ids.contains(_entityIdOf(play, chartType))),
      chartType: chartType,
    );
  }

  static String _entityIdOf(QualifiedPlay play, ChartType chartType) =>
      switch (chartType) {
        ChartType.songs => play.songId,
        ChartType.albums => play.albumId,
      };

  ChartMomentEvent _eventFor(
    ChartType chartType,
    AllTimeAchievement achievement,
    ChartEntitySnapshot entity,
    DateTime createdAt, {
    ChartEntitySnapshot? related,
  }) {
    final songs = chartType == ChartType.songs;
    final first = (achievement.milestone ?? 1) == 1;
    final (type, threshold) = switch (achievement.type) {
      AllTimeAchievementType.debut => (ChartMomentEventType.debut, null),
      AllTimeAchievementType.top100Entry => (
        ChartMomentEventType.firstThresholdEntry,
        AllTimeHistoryReplay.hot100,
      ),
      AllTimeAchievementType.reentry => (ChartMomentEventType.reentry, null),
      AllTimeAchievementType.thresholdEntry => (
        ChartMomentEventType.firstThresholdEntry,
        achievement.zone,
      ),
      AllTimeAchievementType.newPeak => (
        ChartMomentEventType.newPeak,
        achievement.zone,
      ),
      AllTimeAchievementType.numberOne => (
        ChartMomentEventType.firstNumberOne,
        1,
      ),
      AllTimeAchievementType.returnsToNumberOne => (
        ChartMomentEventType.returnToNumberOne,
        1,
      ),
      AllTimeAchievementType.bigClimb => (ChartMomentEventType.rankRise, null),
      AllTimeAchievementType.thresholdReturn => (
        ChartMomentEventType.thresholdReturn,
        achievement.zone,
      ),
      AllTimeAchievementType.hot100Return => (
        ChartMomentEventType.thresholdReturn,
        AllTimeHistoryReplay.hot100,
      ),
      AllTimeAchievementType.hot100Exit => (
        ChartMomentEventType.thresholdExit,
        AllTimeHistoryReplay.hot100,
      ),
      AllTimeAchievementType.chartExit => (
        ChartMomentEventType.chartExit,
        null,
      ),
      // A daily #1 hold is stored with an existing type (rankSame, #1 to
      // #1, a `day:` source): Sonus 1.0 reads it and tells nothing.
      AllTimeAchievementType.numberOneDay => (ChartMomentEventType.rankSame, 1),
      AllTimeAchievementType.streamMilestone => (
        ChartMomentEventType.lifetimeStreamMilestone,
        null,
      ),
      AllTimeAchievementType.careerNumberOne => (
        switch ((songs, first)) {
          (true, true) => ChartMomentEventType.artistFirstNumberOneSong,
          (true, false) => ChartMomentEventType.artistNthNumberOneSong,
          (false, true) => ChartMomentEventType.artistFirstNumberOneAlbum,
          (false, false) => ChartMomentEventType.artistNthNumberOneAlbum,
        },
        1,
      ),
      AllTimeAchievementType.careerTop10 ||
      AllTimeAchievementType.careerTop100 => (
        switch ((songs, first)) {
          (true, true) => ChartMomentEventType.artistFirstThresholdSong,
          (true, false) => ChartMomentEventType.artistNthThresholdSong,
          (false, true) => ChartMomentEventType.artistFirstThresholdAlbum,
          (false, false) => ChartMomentEventType.artistNthThresholdAlbum,
        },
        achievement.type == AllTimeAchievementType.careerTop10
            ? 10
            : AllTimeHistoryReplay.hot100,
      ),
    };
    final carriesMilestone = switch (achievement.type) {
      AllTimeAchievementType.hot100Exit ||
      AllTimeAchievementType.chartExit ||
      AllTimeAchievementType.numberOneDay ||
      AllTimeAchievementType.streamMilestone ||
      AllTimeAchievementType.careerNumberOne ||
      AllTimeAchievementType.careerTop10 ||
      AllTimeAchievementType.careerTop100 => true,
      _ => false,
    };

    return _event(
      key: achievement.deduplicationKey(chartType.name),
      chartType: chartType,
      type: type,
      entity: entity,
      related: related,
      achievement: achievement,
      createdAt: createdAt,
      threshold: threshold,
      milestoneValue: carriesMilestone ? achievement.milestone : null,
    );
  }

  static DateTime _latest(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  /// What the App Update 1.5 milestone records are counted from: every
  /// song's reaches of the open-ended cadence (corrections at their own
  /// instant, as the Sonus 100 counts them), the track sets of every album
  /// edition, and their names. Singles (left out of [releases]) and
  /// blocked songs (left out of [songs]) take no part.
  Future<_MilestoneRecords> _milestoneRecords({
    required List<QualifiedPlay> plays,
    required List<ChartCountCorrection> corrections,
    required Map<String, ChartEntitySnapshot> songs,
    required Map<String, ChartEntitySnapshot> releases,
  }) async {
    final reaches = StreamThresholdReaches.atMilestones([
      for (final play in plays)
        ChartRankingEvent(
          entityId: play.songId,
          qualifiedAt: play.qualifiedAt,
          sourceEventId: play.id,
        ),
      for (final correction in corrections)
        ChartRankingEvent.correction(
          entityId: correction.songId,
          at: correction.atUtc,
          countDelta: correction.countDelta,
          correctionId: correction.id,
        ),
    ]);
    final library = _library;
    final editions =
        library is ReleaseEditionQueryRepository &&
            library is SongEditionMembershipQueryRepository
        ? [
            for (final release
                in await (library as ReleaseEditionQueryRepository)
                    .getReleaseEditions())
              if (releases.containsKey(release.edition.albumId))
                release.edition,
          ]
        : const <LibraryAlbumEdition>[];
    final members = <String, Set<String>>{};
    if (editions.isNotEmpty) {
      for (final membership
          in await (library as SongEditionMembershipQueryRepository)
              .getSongEditionMemberships()) {
        if (!songs.containsKey(membership.songId)) continue;
        members
            .putIfAbsent(membership.editionId, () => {})
            .add(membership.songId);
      }
    }
    final byRelease = <String, List<LibraryAlbumEdition>>{};
    for (final edition in editions) {
      byRelease.putIfAbsent(edition.albumId, () => []).add(edition);
    }
    final sets = <String, ChartEntitySnapshot>{};
    final exclusiveSets = <String, ChartEntitySnapshot>{};
    for (final MapEntry(key: releaseId, value: own) in byRelease.entries) {
      final release = releases[releaseId]!;
      final names = EditionMilestoneNames.of(
        baseTitle: release.title,
        editions: own,
      );
      for (final edition in own) {
        ChartEntitySnapshot named(String name) => ChartEntitySnapshot(
          entityId: edition.editionId,
          title: name,
          artistId: release.artistId,
          artistName: release.artistName,
          albumTitle: release.title,
        );
        sets[edition.editionId] = named(names[edition.editionId]!);
        exclusiveSets[edition.editionId] = named(
          EditionMilestoneNames.label(edition, baseTitle: release.title),
        );
      }
    }
    return _MilestoneRecords(
      reaches: reaches,
      songs: songs,
      editions: [
        for (final edition in editions)
          if (members[edition.editionId] case final songIds?)
            EditionTrackList(
              editionId: edition.editionId,
              songIds: songIds,
              releaseId: edition.albumId,
              type: edition.type,
            ),
      ],
      editionNames: sets,
      exclusiveNames: exclusiveSets,
    );
  }

  /// A milestone record as a stored Moment (see MilestoneRecordFact for
  /// which column holds what): told at the real play, in that play's
  /// chart week.
  ChartMomentEvent _recordEvent({
    required String key,
    required ChartMomentEventType type,
    required ChartEntitySnapshot song,
    required ChartEntitySnapshot? related,
    required String playId,
    required DateTime occurredAt,
    required DateTime createdAt,
    required int threshold,
    required int count,
  }) {
    final week = _weeks.resolve(occurredAt.toLocal());
    return ChartMomentEvent(
      id: key,
      deduplicationKey: key,
      sourceId: playId,
      chartType: ChartType.songs,
      scope: ChartMomentScope.allTime,
      eventType: type,
      entity: song,
      relatedEntity: related,
      weekStartUtc: week.startUtc,
      weekEndUtc: week.endUtc,
      occurredAt: occurredAt.toUtc(),
      createdAt: createdAt,
      qualifiedStreamCount: count,
      milestoneValue: threshold,
    );
  }

  static DateTime? _earliest(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isBefore(b) ? a : b;
  }

  /// The artist ranking: every play counts once, for its attributed
  /// artist. An artist passing the previous leader, and artist stream
  /// milestones, are told; leading with no one to pass is not.
  Iterable<ChartMomentEvent> _artistEvents({
    required List<QualifiedPlay> plays,
    List<ChartCountCorrection> corrections = const [],
    required ArtistAttributor attributor,
    required Map<String, String> names,
    required DateTime referenceLocal,
    required DateTime from,
    required DateTime createdAt,
  }) sync* {
    final result = _replay.run(
      events: [
        for (final play in plays)
          ChartRankingEvent(
            entityId: attributor.artistFor(
              artistId: play.artistId,
              albumId: play.albumId,
            ),
            qualifiedAt: play.qualifiedAt,
            sourceEventId: play.id,
          ),
        for (final correction in corrections)
          ChartRankingEvent.correction(
            entityId: correction.songId,
            at: correction.atUtc,
            countDelta: correction.countDelta,
            correctionId: correction.id,
          ),
      ],
      referenceLocal: referenceLocal,
      achievementsFromUtc: from,
      streamMilestones: artistStreamMilestones,
    );

    ChartEntitySnapshot? artist(String? id) {
      final name = id == null ? null : names[id];
      return id == null || name == null
          ? null
          : ChartEntitySnapshot(
              entityId: id,
              title: name,
              artistId: id,
              artistName: name,
            );
    }

    for (final achievement in result.achievements) {
      final entity = artist(achievement.entityId);
      if (entity == null) continue;

      switch (achievement.type) {
        case AllTimeAchievementType.numberOne ||
            AllTimeAchievementType.returnsToNumberOne:
          final passed = artist(achievement.displacedEntityId);
          if (passed == null) continue;
          yield _event(
            key:
                'alltime|artists|topArtist|${achievement.entityId}|'
                '${achievement.playId}',
            chartType: ChartType.songs,
            type: ChartMomentEventType.artistBecomesTopArtist,
            entity: entity,
            related: passed,
            achievement: achievement,
            createdAt: createdAt,
            threshold: 1,
          );
        case AllTimeAchievementType.streamMilestone:
          yield _event(
            key: achievement.deduplicationKey('artists'),
            chartType: ChartType.songs,
            type: ChartMomentEventType.artistStreamMilestone,
            entity: entity,
            achievement: achievement,
            createdAt: createdAt,
            milestoneValue: achievement.milestone,
          );
        default:
          continue;
      }
    }
  }

  ChartMomentEvent _event({
    required String key,
    required ChartType chartType,
    required ChartMomentEventType type,
    required ChartEntitySnapshot entity,
    required AllTimeAchievement achievement,
    required DateTime createdAt,
    ChartEntitySnapshot? related,
    int? threshold,
    int? milestoneValue,
  }) {
    final week = _weeks.resolve(achievement.occurredAt.toLocal());
    final rank = achievement.rank;
    final inStandings =
        rank >= 1 && rank <= ChartRankingEngine.extendedStandingsLimit;
    final previousPeak = achievement.previousPeakRank;

    return ChartMomentEvent(
      id: key,
      deduplicationKey: key,
      sourceId: achievement.sourceId ?? achievement.playId,
      chartType: chartType,
      scope: ChartMomentScope.allTime,
      eventType: type,
      entity: entity,
      relatedEntity: related,
      weekStartUtc: week.startUtc,
      weekEndUtc: week.endUtc,
      occurredAt: achievement.occurredAt.toUtc(),
      createdAt: createdAt,
      previousRank: achievement.previousRank,
      currentRank: inStandings ? rank : null,
      threshold: threshold,
      previousPeakRank: previousPeak,
      currentPeakRank: !inStandings
          ? previousPeak
          : previousPeak == null || rank < previousPeak
          ? rank
          : previousPeak,
      qualifiedStreamCount: achievement.streams,
      milestoneValue: milestoneValue,
    );
  }

  /// Songs (not blocked) and releases by id, and the blocked song ids. A
  /// song's artist is the artist its plays count for; its credit stays as
  /// tagged.
  Future<
    ({
      Map<ChartType, Map<String, ChartEntitySnapshot>> entities,
      Set<String> blockedSongIds,
    })
  >
  _entities(ArtistAttributor attributor) async {
    final tracks = await _library.getTracks();
    final albums = await _library.getAlbums();
    final entities = {
      ChartType.songs: {
        for (final track in tracks)
          if (!track.isBlocked)
            track.songId: ChartEntitySnapshot(
              entityId: track.songId,
              title: track.title,
              artistId: attributor.artistFor(
                artistId: track.artistId,
                albumId: track.albumId,
              ),
              artistName: track.artistName,
              albumTitle: track.albumTitle,
            ),
      },
      ChartType.albums: {
        for (final album in albums)
          album.albumId: ChartEntitySnapshot(
            entityId: album.albumId,
            title: album.title,
            artistId: album.artistId,
            artistName: album.artistName,
          ),
      },
    };
    return (
      entities: entities,
      blockedSongIds: {
        for (final track in tracks)
          if (track.isBlocked) track.songId,
      },
    );
  }

  Future<Map<String, String>> _artistNames() async => {
    for (final artist in await _library.getArtists())
      artist.artistId: artist.name,
  };
}

typedef _RecordEvent =
    ChartMomentEvent Function({
      required String key,
      required ChartMomentEventType type,
      required ChartEntitySnapshot song,
      required ChartEntitySnapshot? related,
      required String playId,
      required DateTime occurredAt,
      required DateTime createdAt,
      required int threshold,
      required int count,
    });

/// App Update 1.5 milestone records (owner approval 2026-12-09), counted
/// over the whole history and recorded from their own start:
///
/// - each album edition's 1st, 2nd, … track to reach a stream milestone,
///   and for a non-Standard edition its exclusive tracks' too, each set on
///   its own ([EditionMilestoneDetector]); the final track's milestone is
///   recorded once, as the set's completion (`editionComplete`), never also
///   as an ordinal;
/// - every artist's fastest song to each milestone: the first song sets
///   the benchmark and is recorded too, and every strictly faster later
///   song ([ArtistFastestRecordDetector]).
///
/// Every key is the detectors' own, so recording the same history again
/// writes nothing new; every time is the real play that reached the
/// milestone.
class _MilestoneRecords {
  const _MilestoneRecords({
    required this.reaches,
    required this.songs,
    required this.editions,
    required this.editionNames,
    required this.exclusiveNames,
  });

  final Map<String, Map<int, StreamThresholdReach>> reaches;

  /// Songs in the library that are not blocked, by id.
  final Map<String, ChartEntitySnapshot> songs;
  final List<EditionTrackList> editions;

  /// Each edition as its stories name it, and its exclusive tracks.
  final Map<String, ChartEntitySnapshot> editionNames;
  final Map<String, ChartEntitySnapshot> exclusiveNames;

  Iterable<ChartMomentEvent> events({
    required DateTime from,
    required DateTime createdAt,
    required _RecordEvent event,
  }) sync* {
    for (final milestone in EditionMilestoneDetector.detect(
      editions: editions,
      reaches: reaches,
      fromUtc: from,
    )) {
      final song = songs[milestone.songId];
      final set = milestone.isExclusive
          ? exclusiveNames[milestone.editionId]
          : editionNames[milestone.editionId];
      if (song == null || set == null) continue;
      yield event(
        key: milestone.completionKey ?? milestone.deduplicationKey,
        type: milestone.completes
            ? ChartMomentEventType.editionComplete
            : ChartMomentEventType.editionTrackMilestone,
        song: song,
        related: set,
        playId: milestone.playId,
        occurredAt: milestone.occurredAt,
        createdAt: createdAt,
        threshold: milestone.threshold,
        count: milestone.trackCount,
      );
    }
    for (final record in ArtistFastestRecordDetector.detect(
      reaches: reaches,
      artistOf: (songId) => songs[songId]?.artistId,
      fromUtc: from,
    )) {
      final song = songs[record.songId];
      if (song == null) continue;
      final previous = record.previousSongId;
      yield event(
        key: record.deduplicationKey,
        type: ChartMomentEventType.artistFastestToStreams,
        song: song,
        related: previous == null ? null : songs[previous],
        playId: record.playId,
        occurredAt: record.occurredAt,
        createdAt: createdAt,
        threshold: record.threshold,
        count: record.elapsed.inSeconds,
      );
    }
  }
}

/// CHART-ADMIN PHASE 2: what one all-time Moments pass told and held back.
class ProvenanceReport {
  const ProvenanceReport({
    required this.told,
    required this.withheld,
    required this.verdicts,
  });

  /// Told now (re-earned ones under their own identity).
  final List<ChartMomentEvent> told;

  /// Implied only by corrected history before a correction arrived:
  /// recognised, never told.
  final List<ChartMomentEvent> withheld;

  /// By achievement key.
  final Map<String, ProvenanceVerdict> verdicts;
}

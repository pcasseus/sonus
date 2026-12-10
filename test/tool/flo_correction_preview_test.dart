// CHART-ADMIN read-only correction impact preview (owner-approved
// direction, 2026-12-10). Computes, with the app's own repositories and
// services, what a Remove-sessions correction would change under the
// "corrected history is the official history" model: Sonus 100 and
// Bubbling Under positions and peaks, Albums & EPs, Chart Journey,
// reconstructed Sonus 100 weeks, the weekly-reset week, artist totals and
// ranks, and which stored all-time Moments the corrected replay no longer
// produces.
//
// It never writes to the database it is given. It makes two copies of it
// in the work directory: BEFORE is only read; AFTER gets the correction
// through the app's real ChartCorrectionService (SqliteChartCorrectionStore
// ledger), and is then read the same way. Last, today's all-time Moments
// recorder runs once on each copy (writing only into the copies) to show
// which stories the correction would newly publish under the 1.5 code.
// The input's sha256 is checked unchanged at the end.
//
// Runs only with
//   --dart-define=SONUS_PREVIEW_DB=<database copy>
//   --dart-define=SONUS_PREVIEW_WORK=<directory for the two copies>
//   --dart-define=SONUS_PREVIEW_SONG=<song id>
//   --dart-define=SONUS_PREVIEW_DATE=<YYYY-MM-DD, device-local>
//   --dart-define=SONUS_PREVIEW_AFTER=<HH:MM, device-local, exclusive>
//   --dart-define=SONUS_PREVIEW_AS_OF=<ISO local time the data was taken>
//   --dart-define=SONUS_PREVIEW_OUT=<report base path, no extension>
// and optionally SONUS_PREVIEW_ZONE_OFFSET_MINUTES (checked against this
// machine's zone on the correction date) and SONUS_PREVIEW_RULES_JSON (the
// device's Moments rule starts, read into in-memory preferences only).
//
// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): SONUS_PREVIEW_SELECTION
// chooses the plays: `qualified` (default; the app's window: plays whose
// qualifying instant is after the minute) or `started` (plays whose
// playback session STARTED after the minute). Sessions on either side of
// the boundary are flagged; neither selection is preferred. The run also
// shows what the in-app impact preview (ChartCorrectionImpactPreviewer)
// reports on its own copy, and what the next all-time Moments pass would
// publish with the Phase 1 guard and without it (the 1.5 behaviour), each
// on its own copy. The correction is applied, on the copies only, at the
// instant the data was taken.
//
// EXPR-1.5-FINAL (owner request 2026-12-10, FTH to zero): SONUS_PREVIEW_SELECTION
// may also be `all`: every counted qualified play of the song, on any day,
// as one Remove-sessions request; every session of the song is listed.
// On the device the same end state takes one Remove-sessions correction
// per day (the app's window is one day at a time). DATE then only names
// the reference day for the weekly-reset week.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/application/models/analytics_period.dart';
import 'package:sonus_next/features/analytics/application/models/analytics_ranked_entity.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_entity_ranking_service.dart';
import 'package:sonus_next/features/analytics/application/services/listening_artist_attribution.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_snapshot_builder_service.dart';
import 'package:sonus_next/features/charts/application/services/correction_impact/chart_correction_impact.dart';
import 'package:sonus_next/features/charts/application/services/correction_impact/chart_correction_impact_previewer.dart';
import 'package:sonus_next/features/charts/application/services/library_release_chart_eligibility.dart';
import 'package:sonus_next/features/charts/application/services/moment_chart_journey_service.dart';
import 'package:sonus_next/features/charts/application/services/sonus100_history_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_sonus100_history_store.dart';
import 'package:sonus_next/features/charts/data/services/shared_preferences_moment_rules_activation_store.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_view_size.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_effect_store.dart';
import 'package:sonus_next/features/charts/data/repositories/official_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_correction_effect_store.dart';
import 'package:sonus_next/features/charts/application/services/chart_audit_service.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/domain/services/chart_correction_play_window.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/domain/services/chart_week_resolver.dart';
import 'package:sonus_next/features/charts/domain/services/release_chart_eligibility.dart';
import 'package:sonus_next/features/charts/presentation/scopes/charts_scope.dart';
import 'package:sonus_next/features/library/application/services/library_organization_service.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_organization_repository.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_deletion_journal_reader.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/preview_input_guard.dart';

const String _source = String.fromEnvironment('SONUS_PREVIEW_DB');
const String _permittedBackupDb = String.fromEnvironment(
  'SONUS_PERMITTED_BACKUP_DB',
);
const String _work = String.fromEnvironment('SONUS_PREVIEW_WORK');
const String _song = String.fromEnvironment('SONUS_PREVIEW_SONG');
const String _date = String.fromEnvironment('SONUS_PREVIEW_DATE');
const String _after = String.fromEnvironment('SONUS_PREVIEW_AFTER');
const String _asOf = String.fromEnvironment('SONUS_PREVIEW_AS_OF');
const String _out = String.fromEnvironment('SONUS_PREVIEW_OUT');
const String _offset = String.fromEnvironment(
  'SONUS_PREVIEW_ZONE_OFFSET_MINUTES',
);
const String _rulesJson = String.fromEnvironment('SONUS_PREVIEW_RULES_JSON');

/// EXPR-1.5-FINAL (owner request 2026-12-10, combined FLO + FTH preview):
/// optional; a NEW file to receive a consistent copy (VACUUM INTO) of the
/// end-to-end path copy just after Confirm and its Moments pass, before
/// Undo, so a second preview can start from the first correction as the
/// app confirms it. Never the input; refused if the file exists.
const String _keepConfirmed = String.fromEnvironment(
  'SONUS_PREVIEW_KEEP_CONFIRMED',
);
const String _selection = String.fromEnvironment(
  'SONUS_PREVIEW_SELECTION',
  defaultValue: 'qualified',
);

/// SN-45 activation, as ChartsScope passes it to AllTimeMomentService.
final DateTime _momentsActivationUtc = DateTime(2026, 10, 25).toUtc();

String _hash(File f) => sha256.convert(f.readAsBytesSync()).toString();
String _localIso(DateTime t) => t.toLocal().toIso8601String();
String _utcIso(DateTime t) => t.toUtc().toIso8601String();
String _day(DateTime local) => AllTimeHistoryReplay.dayKey(local);

/// Everything the preview reads from one database, the same way the app's
/// screens read it.
class _Measure {
  _Measure(this.label, this.app);

  final String label;
  final AppDatabase app;

  late final SqliteChartCorrectionStore store;
  late final SqliteQualifiedPlayRepository plays;
  late final SqliteLibraryQueryRepository library;
  late final LibraryOrganizationService organization;
  late final ReleaseChartEligibility eligibility;
  late final ListeningArtistAttribution attribution;
  late final AllTimeChartService charts;

  late List<ChartEntry> songs;
  late List<ChartEntry> albums;
  late int songLifetime;
  late List<QualifiedPlay> countedSongPlays;
  late Map<String, int> songByChartWeek;
  late Map<String, int> songByMonth;
  late List<AnalyticsRankedEntity> artistsLifetime;
  late List<AnalyticsRankedEntity> artistsMonth;
  late List<AnalyticsRankedEntity> artistsWeek;
  late List<AnalyticsRankedEntity> albumsLifetimeInsights;
  MomentChartJourney? songJourney;
  MomentChartJourney? albumJourney;
  late Map<String, Map<String, ({int rank, int lifetime})>> sonus100Weeks;
  late Map<String, Map<String, ({int rank, int lifetime})>> albumWeeks;
  late Map<String, ({int rank, int streams})> weeklySongs;
  late Map<String, ({int rank, int streams})> weeklyAlbums;
  late Map<String, AllTimeAchievement> achievements;
  late Map<String, String> achievementChart;

  Future<void> run({
    required String songId,
    required String albumId,
    required String artistId,
    required DateTime asOfLocal,
    required DateTime correctionDayLocal,
    required ChartMomentRules rules,
  }) async {
    final db = await app.database;
    store = SqliteChartCorrectionStore(app);
    plays = SqliteQualifiedPlayRepository(QualifiedPlayDao(db));
    library = SqliteLibraryQueryRepository(LibraryQueryDao(db));
    final sessions = SqlitePlaybackSessionRepository(
      PlaybackSessionDao(db),
      appDatabase: app,
    );
    organization = LibraryOrganizationService(
      library: library,
      collaborators: library,
      organization: SqliteLibraryOrganizationRepository(
        app,
        changes: LibraryChangeSignal(),
      ),
    );
    eligibility = LibraryReleaseChartEligibility(organization);
    attribution = OrganizationArtistAttribution(organization);
    // As ChartsScope builds it.
    charts = AllTimeChartService(
      qualifiedPlays: plays,
      library: library,
      playbackSessions: sessions,
      releaseEligibility: eligibility,
      corrections: store,
    );

    // Sonus 100 + Bubbling Under (#1-200) and Albums & EPs, as of the
    // moment the data was taken.
    songs = (await charts.load(
      chartType: ChartType.songs,
      referenceLocal: asOfLocal,
      viewSize: ChartViewSize.top200,
      includeStats: false,
    )).entries;
    albums = (await charts.load(
      chartType: ChartType.albums,
      referenceLocal: asOfLocal,
      viewSize: ChartViewSize.top200,
      includeStats: false,
    )).entries;

    songLifetime = await store.effectiveTotal(songId);
    final all = await plays.getAll();
    countedSongPlays = [
      for (final p in all)
        if (p.songId == songId) p,
    ]..sort((a, b) => a.qualifiedAt.compareTo(b.qualifiedAt));
    const weeks = ChartWeekResolver();
    songByChartWeek = {};
    songByMonth = {};
    for (final p in countedSongPlays) {
      final local = p.qualifiedAt.toLocal();
      final week = _day(weeks.resolve(local).startUtc.toLocal());
      songByChartWeek[week] = (songByChartWeek[week] ?? 0) + 1;
      final month = '${local.year}-${local.month.toString().padLeft(2, '0')}';
      songByMonth[month] = (songByMonth[month] ?? 0) + 1;
    }

    // Insights / Artist Profile rankings (AnalyticsEntityRankingService,
    // with the library's artist attribution).
    final rankings = AnalyticsEntityRankingService(
      qualifiedPlays: plays,
      artistAttribution: attribution,
    );
    final lifetime = await rankings.load(
      period: AnalyticsPeriod.lifetime,
      referenceLocal: asOfLocal,
    );
    artistsLifetime = lifetime.artists;
    albumsLifetimeInsights = lifetime.albums;
    artistsMonth = (await rankings.load(
      period: AnalyticsPeriod.month,
      referenceLocal: correctionDayLocal,
    )).artists;
    artistsWeek = (await rankings.load(
      period: AnalyticsPeriod.week,
      referenceLocal: correctionDayLocal,
    )).artists;

    // Chart Journey (Daily / Intraday), as ChartsScope builds it.
    final journeys = MomentChartJourneyService(
      qualifiedPlays: plays,
      releaseEligibility: eligibility,
      blockedSongIds: () async => {
        for (final track in await library.getTracks())
          if (track.isBlocked) track.songId,
      },
      now: () => asOfLocal,
    );
    songJourney = await journeys.load(
      chartType: ChartType.songs,
      entityId: songId,
    );
    albumJourney = await journeys.load(
      chartType: ChartType.albums,
      entityId: albumId,
    );

    // Sonus 100 history: every completed week, reconstructed (none was
    // recorded on this database), read without recording anything.
    final history = Sonus100HistoryService(
      inputs: charts.inputs,
      store: SqliteSonus100HistoryStore(app),
      nowLocal: () => asOfLocal,
      correctedSince: store.correctedSince,
    );
    Future<Map<String, Map<String, ({int rank, int lifetime})>>> weeksOf(
      ChartType type,
    ) async {
      final out = <String, Map<String, ({int rank, int lifetime})>>{};
      for (final w in (await history.calendar(type)).weeks) {
        final week = await history.week(type, w.weekStartUtc);
        if (week == null) continue;
        out['${_day(w.weekStartUtc.toLocal())}|${week.source.name}'] = {
          for (final e in week.entries)
            e.entity.entityId: (rank: e.rank, lifetime: e.lifetimeStreams),
        };
      }
      return out;
    }

    sonus100Weeks = await weeksOf(ChartType.songs);
    albumWeeks = await weeksOf(ChartType.albums);

    // The weekly-reset chart of the correction's week, rebuilt from the
    // counted plays the way ThisWeekChartService builds a week.
    final builder = ChartSnapshotBuilderService(
      qualifiedPlays: plays,
      library: library,
      charts: SqliteChartRepository(app),
      playbackSessions: sessions,
    );
    final week = weeks.resolve(correctionDayLocal);
    Future<Map<String, ({int rank, int streams})>> weekly(
      ChartType type,
    ) async {
      final snapshot = await builder.build(
        chartType: type,
        weekStartUtc: week.startUtc,
        weekEndUtc: week.endUtc,
        excludedAlbumIds: type == ChartType.albums
            ? await excludedReleaseIds(eligibility)
            : const {},
      );
      return {
        for (final e in snapshot.entries)
          e.entity.entityId: (rank: e.rank, streams: e.qualifiedStreamCount),
      };
    }

    weeklySongs = await weekly(ChartType.songs);
    weeklyAlbums = await weekly(ChartType.albums);

    // All-time Moments: the achievements AllTimeMomentService's replays
    // produce (same replay, same arguments as its _eventsFor and
    // _artistEvents), from the SN-45 activation on, keyed exactly as it
    // keys stored Moments.
    final attributor = await ArtistAttributor.of(attribution);
    final tracks = await library.getTracks();
    final songArtist = {
      for (final t in tracks)
        if (!t.isBlocked)
          t.songId: attributor.artistFor(
            artistId: t.artistId,
            albumId: t.albumId,
          ),
    };
    final albumArtist = {
      for (final a in await library.getAlbums()) a.albumId: a.artistId,
    };
    final singles = await excludedReleaseIds(eligibility);
    const replay = AllTimeHistoryReplay();
    AllTimeReplayResult chartReplay(ChartType type) => replay.run(
      events: [
        for (final p in all)
          if (type == ChartType.songs || !singles.contains(p.albumId))
            ChartRankingEvent(
              entityId: type == ChartType.songs ? p.songId : p.albumId,
              qualifiedAt: p.qualifiedAt,
              sourceEventId: p.id,
            ),
      ],
      referenceLocal: asOfLocal,
      achievementsFromUtc: _momentsActivationUtc,
      everyClimbFromUtc: rules.devicePolishFromUtc,
      thresholdEntriesFromUtc: _earliest(
        rules.activatedAtUtc,
        rules.chronicleFromUtc,
      ),
      chronicleFromUtc: rules.chronicleFromUtc,
      streamMilestones: type == ChartType.songs
          ? AllTimeMomentService.songStreamMilestones
          : AllTimeMomentService.releaseStreamMilestones,
      streamMilestoneCadence: type == ChartType.songs
          ? AllTimeMomentService.songStreamMilestoneCadence(
              rules.milestoneCadenceFromUtc,
            )
          : null,
      groupOf: (id) =>
          type == ChartType.songs ? songArtist[id] : albumArtist[id],
    );
    achievements = {};
    achievementChart = {};
    for (final type in ChartType.values) {
      for (final a in chartReplay(type).achievements) {
        final key = a.deduplicationKey(type.name);
        achievements[key] = a;
        achievementChart[key] = type.name;
      }
    }
    final artistReplay = replay.run(
      events: [
        for (final p in all)
          ChartRankingEvent(
            entityId: attributor.artistFor(
              artistId: p.artistId,
              albumId: p.albumId,
            ),
            qualifiedAt: p.qualifiedAt,
            sourceEventId: p.id,
          ),
      ],
      referenceLocal: asOfLocal,
      achievementsFromUtc: _momentsActivationUtc,
      streamMilestones: AllTimeMomentService.artistStreamMilestones,
    );
    for (final a in artistReplay.achievements) {
      final String key;
      switch (a.type) {
        case AllTimeAchievementType.numberOne ||
            AllTimeAchievementType.returnsToNumberOne:
          if (a.displacedEntityId == null) continue;
          key = 'alltime|artists|topArtist|${a.entityId}|${a.playId}';
        case AllTimeAchievementType.streamMilestone:
          key = a.deduplicationKey('artists');
        default:
          continue;
      }
      achievements[key] = a;
      achievementChart[key] = 'artists';
    }
  }

  static DateTime? _earliest(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isBefore(b) ? a : b;
  }
}

Map<String, Object?> _entryJson(ChartEntry e) => {
  'rank': e.rank,
  'streams': e.qualifiedStreamCount,
  'peak': e.peakRank,
  'peak_at_local': _localIso(e.peakAchievedAt),
  'movement': e.movement.name,
  'previous_rank': e.previousFinalRank,
};

int? _rankIn(List<AnalyticsRankedEntity> list, String id) {
  final i = list.indexWhere((e) => e.entityId == id);
  return i < 0 ? null : i + 1;
}

int? _countIn(List<AnalyticsRankedEntity> list, String id) {
  for (final e in list) {
    if (e.entityId == id) return e.qualifiedStreamCount;
  }
  return null;
}

/// The in-app preview's copies, made here by copying [source] (the BEFORE
/// copy) to [path]; closed when disposed and kept in the run's folder.
class _FileCopies implements CorrectionPreviewCopies {
  _FileCopies(this.source, this.path);

  final File source;
  final String path;

  @override
  Future<CorrectionPreviewCopy> open() async {
    final file = source.copySync(path);
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: file.path,
    );
    return CorrectionPreviewCopy(database, database.close);
  }
}

void main() {
  sqfliteFfiInit();

  test(
    'previews a session removal under the corrected-official model',
    () async {
      // CHART-ADMIN PHASE 2: refuse archives, preferences, auth or session
      // records, and phone_backups but an explicitly permitted DB copy.
      PreviewInputGuard.check(
        _source,
        kind: PreviewInputKind.database,
        permittedBackupCopies: [_permittedBackupDb],
      );
      if (_work.isNotEmpty) {
        PreviewInputGuard.check(
          _work,
          kind: PreviewInputKind.outputFolder,
          permittedBackupCopies: [_permittedBackupDb],
        );
      }
      if (_out.isNotEmpty) {
        PreviewInputGuard.check(
          _out,
          kind: PreviewInputKind.outputFolder,
          permittedBackupCopies: [_permittedBackupDb],
        );
      }
      if (_rulesJson.isNotEmpty) {
        PreviewInputGuard.check(
          _rulesJson,
          kind: PreviewInputKind.json,
          permittedBackupCopies: [_permittedBackupDb],
        );
      }
      final source = File(_source);
      final sourceHashBefore = _hash(source);
      final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
      final work = Directory('$_work/run_$stamp')..createSync(recursive: true);
      final beforeFile = source.copySync('${work.path}/before.db');
      final afterFile = source.copySync('${work.path}/after.db');
      expect(_hash(beforeFile), sourceHashBefore);
      expect(_hash(afterFile), sourceHashBefore);

      // The device's Moments rule starts, in in-memory preferences only,
      // read through the app's own activation (as ChartsScope does).
      final ruleStarts = <String, Object>{};
      if (_rulesJson.isNotEmpty) {
        final decoded =
            jsonDecode(File(_rulesJson).readAsStringSync())
                as Map<String, Object?>;
        for (final MapEntry(:key, :value) in decoded.entries) {
          if (key.startsWith('charts.moments.') && value is String) {
            ruleStarts[key] = value;
          }
        }
      }
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData(ruleStarts);
      final rules = await deviceMomentRulesActivation(
        SharedPreferencesMomentRulesActivationStore(SharedPreferencesAsync()),
      ).rules();

      final date = DateTime.parse(_date);
      final parts = _after.split(':');
      final hour = int.parse(parts[0]);
      final minute = int.parse(parts[1]);
      final cutoff = DateTime(date.year, date.month, date.day, hour, minute);
      final dayStart = DateTime(date.year, date.month, date.day);
      final dayEnd = DateTime(date.year, date.month, date.day + 1);
      final zoneMinutes = cutoff.timeZoneOffset.inMinutes;
      if (_offset.isNotEmpty) {
        expect(zoneMinutes, int.parse(_offset), reason: 'machine zone');
      }
      final asOf = DateTime.parse(_asOf);

      final before = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: beforeFile.path,
      );
      final after = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: afterFile.path,
      );
      final bdb = await before.database;

      final song = (await bdb.rawQuery(
        'SELECT s.id, s.title, s.album_id, a.id AS artist_id, a.name AS artist, '
        'al.title AS album FROM songs s JOIN artists a ON a.id = s.artist_id '
        'JOIN albums al ON al.id = s.album_id WHERE s.id = ?',
        [_song],
      )).single;
      final albumId = song['album_id']! as String;
      final artistId = song['artist_id']! as String;
      final userVersion = (await bdb.rawQuery(
        'PRAGMA user_version',
      )).single.values.single;
      final existingCorrections = (await bdb.rawQuery(
        'SELECT COUNT(*) AS n FROM chart_corrections',
      )).single['n'];

      // ---- The exact event set ------------------------------------------
      final storeBefore = SqliteChartCorrectionStore(before);
      final songPlays = await storeBefore.songPlays(_song);
      final appWindow = ChartCorrectionPlayWindow.afterLocalTime(
        songPlays,
        date: date,
        hour: hour,
        minute: minute,
      );
      final appWindowIds = {for (final p in appWindow) p.playId};
      final sessionRows = await bdb.rawQuery(
        'SELECT s.id, s.started_at, s.ended_at, s.listened_duration_ms, '
        's.track_duration_ms, s.end_reason, s.source_context, '
        'q.id AS play_id, q.qualified_at, '
        'q.listened_duration_ms AS play_listened_ms '
        'FROM playback_sessions s '
        'LEFT JOIN qualified_plays q ON q.playback_session_id = s.id '
        'WHERE s.song_id = ? ORDER BY s.started_at',
        [_song],
      );
      final dayRows = <Map<String, Object?>>[];
      for (final r in sessionRows) {
        final started = DateTime.parse(r['started_at']! as String).toLocal();
        final qualified = switch (r['qualified_at']) {
          final String s => DateTime.parse(s).toLocal(),
          _ => null,
        };
        bool onDay(DateTime? t) =>
            t != null && !t.isBefore(dayStart) && t.isBefore(dayEnd);
        if (_selection != 'all' && !onDay(started) && !onDay(qualified)) {
          continue;
        }
        final playId = r['play_id'] as String?;
        dayRows.add({
          'session_id': r['id'],
          'play_id': playId,
          'started_local': started.toIso8601String(),
          'started_utc': _utcIso(started),
          'ended_local': switch (r['ended_at']) {
            final String s => _localIso(DateTime.parse(s)),
            _ => null,
          },
          'listened_ms': r['listened_duration_ms'],
          'track_ms': r['track_duration_ms'],
          'end_reason': r['end_reason'],
          'qualified': playId != null,
          'qualified_local': qualified?.toIso8601String(),
          'qualified_utc': qualified == null ? null : _utcIso(qualified),
          'counted_now': playId == null
              ? null
              : songPlays.firstWhere((p) => p.playId == playId).counted,
          'started_after_cutoff': started.isAfter(cutoff),
          'qualified_after_cutoff': qualified?.isAfter(cutoff),
          'selected_by_app_window': appWindowIds.contains(playId),
        });
      }

      // The selection this run previews (Phase 1 C: both are produced,
      // neither is chosen).
      expect(_selection, anyOf('qualified', 'started', 'all'));
      final chosenIds = _selection == 'all'
          ? {
              for (final p in songPlays)
                if (p.counted) p.playId,
            }
          : _selection == 'qualified'
          ? appWindowIds
          : {
              for (final r in dayRows)
                if (r['qualified'] == true &&
                    r['started_after_cutoff'] == true &&
                    DateTime.parse(
                      r['started_local']! as String,
                    ).isBefore(dayEnd) &&
                    (songPlays
                        .firstWhere((p) => p.playId == r['play_id'])
                        .counted))
                  r['play_id']! as String,
            };
      final chosen = [
        for (final p in songPlays)
          if (chosenIds.contains(p.playId)) p,
      ];
      for (final r in dayRows) {
        r['selected_by_this_run'] = chosenIds.contains(r['play_id']);
      }
      // Sessions whose start and qualifying instant lie on different sides
      // of the minute: the selections differ exactly here.
      final boundary = [
        for (final r in dayRows)
          if (r['qualified'] == true &&
              r['started_after_cutoff'] != r['qualified_after_cutoff'])
            {
              'session_id': r['session_id'],
              'play_id': r['play_id'],
              'started_local': r['started_local'],
              'qualified_local': r['qualified_local'],
              'in_started_selection': r['started_after_cutoff'],
              'in_qualified_selection': r['qualified_after_cutoff'],
            },
      ];

      // ---- BEFORE ------------------------------------------------------
      final measureBefore = _Measure('before', before);
      await measureBefore.run(
        songId: _song,
        albumId: albumId,
        artistId: artistId,
        asOfLocal: asOf,
        correctionDayLocal: dayStart.add(const Duration(hours: 12)),
        rules: rules,
      );

      // ---- Apply on the AFTER copy through the app's real service -------
      // The in-app impact preview, on its own copy of BEFORE (the app's
      // ChartCorrectionImpactPreviewer, as Chart Administration's review
      // runs it), before anything is applied to AFTER.
      final inAppImpact =
          await ChartCorrectionImpactPreviewer(
            copies: _FileCopies(beforeFile, '${work.path}/in_app_preview.db'),
            rules: () async => rules,
            nowLocal: () => asOf,
            momentsActivationUtc: _momentsActivationUtc,
          ).preview(
            RemoveSessionsRequest(
              id: 'chart-admin-preview-copy-only',
              song: ChartCorrectionSong(
                songId: _song,
                title: song['title']! as String,
                artistName: song['artist']! as String,
              ),
              playIds: chosenIds,
            ),
          );

      // Applied at the instant the data was taken (on the copy only).
      final service = ChartCorrectionService(
        store: SqliteChartCorrectionStore(after, nowUtc: () => asOf.toUtc()),
        changes: LibraryChangeSignal(),
      );
      final request = RemoveSessionsRequest(
        id: 'chart-admin-preview-copy-only',
        song: ChartCorrectionSong(
          songId: _song,
          title: song['title']! as String,
          artistName: song['artist']! as String,
        ),
        playIds: chosenIds,
        reason: 'CHART-ADMIN preview on a copy',
      );
      final preview = await service.preview(request);
      final outcome = await service.apply(request);
      final again = await service.apply(request);

      final measureAfter = _Measure('after', after);
      await measureAfter.run(
        songId: _song,
        albumId: albumId,
        artistId: artistId,
        asOfLocal: asOf,
        correctionDayLocal: dayStart.add(const Duration(hours: 12)),
        rules: rules,
      );

      // ---- Diffs -------------------------------------------------------
      final b = measureBefore;
      final a = measureAfter;
      final titles = <String, String>{
        for (final t in await b.library.getTracks())
          t.songId: '${t.title} · ${t.artistName}',
        for (final al in await b.library.getAlbums())
          al.albumId: '${al.title} · ${al.artistName}',
        for (final ar in await b.library.getArtists()) ar.artistId: ar.name,
      };
      for (final e in [...b.songs, ...b.albums]) {
        titles.putIfAbsent(
          e.entity.entityId,
          () => '${e.entity.title} · ${e.entity.artistName}',
        );
      }

      List<Map<String, Object?>> chartDiff(
        List<ChartEntry> x,
        List<ChartEntry> y,
      ) {
        final bx = {for (final e in x) e.entity.entityId: e};
        final by = {for (final e in y) e.entity.entityId: e};
        final out = <Map<String, Object?>>[];
        for (final id in {...bx.keys, ...by.keys}) {
          final p = bx[id];
          final q = by[id];
          if (p != null &&
              q != null &&
              p.rank == q.rank &&
              p.qualifiedStreamCount == q.qualifiedStreamCount &&
              p.peakRank == q.peakRank) {
            continue;
          }
          out.add({
            'id': id,
            'title': titles[id],
            'before': p == null ? null : _entryJson(p),
            'after': q == null ? null : _entryJson(q),
          });
        }
        out.sort(
          (m, n) => ((m['before'] as Map?)?['rank'] as int? ?? 999).compareTo(
            (n['before'] as Map?)?['rank'] as int? ?? 999,
          ),
        );
        return out;
      }

      ChartEntry? find(List<ChartEntry> list, String id) {
        for (final e in list) {
          if (e.entity.entityId == id) return e;
        }
        return null;
      }

      Map<String, Object?> journeyJson(MomentChartJourney? j) => j == null
          ? {'present': false}
          : {
              'present': true,
              'current_rank': j.currentRank,
              'peak_rank': j.peakRank,
              'first_charted_local': j.firstChartedAt == null
                  ? null
                  : _localIso(j.firstChartedAt!),
              'number_one_days': j.totals.numberOneDays,
              'hot100_days': j.totals.hot100Days,
              'chart_days': j.totals.chartDays,
              'days': {for (final d in j.days) _day(d.dayStartLocal): d.rank},
              'observations': [
                for (final o in j.observations)
                  {
                    'at_local': _localIso(o.at),
                    'rank': o.rank,
                    'previous_rank': o.previousRank,
                  },
              ],
            };

      Map<String, Object?> weeksDiff(
        Map<String, Map<String, ({int rank, int lifetime})>> x,
        Map<String, Map<String, ({int rank, int lifetime})>> y,
        String focus,
      ) {
        final out = <String, Object?>{};
        for (final week in {...x.keys, ...y.keys}) {
          final p = x[week] ?? const {};
          final q = y[week] ?? const {};
          final moved = [
            for (final id in {...p.keys, ...q.keys})
              if (p[id]?.rank != q[id]?.rank ||
                  p[id]?.lifetime != q[id]?.lifetime)
                id,
          ];
          out[week] = {
            'focus_before': p[focus] == null
                ? null
                : {'rank': p[focus]!.rank, 'lifetime': p[focus]!.lifetime},
            'focus_after': q[focus] == null
                ? null
                : {'rank': q[focus]!.rank, 'lifetime': q[focus]!.lifetime},
            'entries_changed': moved.length,
            'others_changed': [
              for (final id in moved)
                if (id != focus)
                  {
                    'id': id,
                    'title': titles[id],
                    'before': p[id]?.rank,
                    'after': q[id]?.rank,
                  },
            ],
          };
        }
        return out;
      }

      Map<String, Object?> weeklyDiff(
        Map<String, ({int rank, int streams})> x,
        Map<String, ({int rank, int streams})> y,
        String focus,
        List<Map<String, Object?>> stored,
      ) {
        final storedById = {for (final r in stored) r['entity_id']: r};
        final changed =
            [
              for (final id in {...x.keys, ...y.keys})
                if (x[id]?.rank != y[id]?.rank ||
                    x[id]?.streams != y[id]?.streams)
                  {
                    'id': id,
                    'title': titles[id],
                    'stored_rank': storedById[id]?['rank'],
                    'stored_streams': storedById[id]?['qualified_stream_count'],
                    'rebuilt_before_rank': x[id]?.rank,
                    'rebuilt_before_streams': x[id]?.streams,
                    'after_rank': y[id]?.rank,
                    'after_streams': y[id]?.streams,
                  },
            ]..sort(
              (m, n) => ((m['rebuilt_before_rank'] as int?) ?? 999).compareTo(
                (n['rebuilt_before_rank'] as int?) ?? 999,
              ),
            );
        var storedMatches = 0;
        for (final r in stored) {
          final id = r['entity_id']! as String;
          if (x[id]?.rank == r['rank'] &&
              x[id]?.streams == r['qualified_stream_count']) {
            storedMatches++;
          }
        }
        return {
          'stored_entries': stored.length,
          'stored_entries_matching_rebuilt_before': storedMatches,
          'rebuilt_entries_before': x.length,
          'rebuilt_entries_after': y.length,
          'focus': {
            'stored_rank': storedById[focus]?['rank'],
            'stored_streams': storedById[focus]?['qualified_stream_count'],
            'before': x[focus] == null
                ? null
                : {'rank': x[focus]!.rank, 'streams': x[focus]!.streams},
            'after': y[focus] == null
                ? null
                : {'rank': y[focus]!.rank, 'streams': y[focus]!.streams},
          },
          'changed': changed,
        };
      }

      // The stored weekly-reset snapshot of the correction's week.
      final week = const ChartWeekResolver().resolve(
        dayStart.add(const Duration(hours: 12)),
      );
      Future<List<Map<String, Object?>>> storedWeek(String type) =>
          bdb.rawQuery(
            'SELECT e.entity_id, e.rank, e.qualified_stream_count '
            'FROM chart_entries e JOIN chart_snapshots s '
            'ON s.id = e.chart_snapshot_id '
            'WHERE s.chart_type = ? AND s.week_start_utc = ?',
            [type, week.startUtc.toIso8601String()],
          );

      // ---- Stored Moments against the replays ---------------------------
      final storedAllTime = await bdb.rawQuery(
        "SELECT * FROM chart_moment_events WHERE scope = 'allTime'",
      );
      final reproducedBefore = <String>{};
      final retracted = <Map<String, Object?>>[];
      final changedMoments = <Map<String, Object?>>[];
      final unreproduced = <String, int>{};
      for (final m in storedAllTime) {
        final key = m['deduplication_key']! as String;
        final ob = b.achievements[key];
        final oa = a.achievements[key];
        if (ob == null) {
          final type = m['event_type']! as String;
          unreproduced[type] = (unreproduced[type] ?? 0) + 1;
          continue;
        }
        reproducedBefore.add(key);
        final row = {
          'key': key,
          'event_type': m['event_type'],
          'chart_type': m['chart_type'],
          'entity': titles[m['entity_id']] ?? m['entity_title'],
          'related': m['related_entity_id'] == null
              ? null
              : titles[m['related_entity_id']] ?? m['related_entity_title'],
          'occurred_local': _localIso(
            DateTime.parse(m['occurred_at']! as String),
          ),
          'source_play': m['source_id'],
          'source_play_removed': chosenIds.contains(m['source_id']),
          'stored_rank': m['current_rank'],
          'stored_peak': m['current_peak_rank'],
          'stored_streams': m['qualified_stream_count'],
          'stored_milestone': m['milestone_value'],
        };
        if (oa == null) {
          retracted.add(row);
        } else if (oa.playId != ob.playId ||
            oa.rank != ob.rank ||
            oa.streams != ob.streams ||
            oa.milestone != ob.milestone ||
            oa.previousRank != ob.previousRank) {
          changedMoments.add({
            ...row,
            'corrected_play': oa.playId,
            'corrected_occurred_local': _localIso(oa.occurredAt),
            'corrected_rank': oa.rank,
            'corrected_streams': oa.streams,
            'corrected_milestone': oa.milestone,
          });
        }
      }
      // Achievements the corrected history produces that the original
      // replay did not: what "recalculated" would newly imply.
      final implied =
          [
            for (final MapEntry(:key, :value) in a.achievements.entries)
              if (!b.achievements.containsKey(key))
                {
                  'key': key,
                  'type': value.type.name,
                  'chart': a.achievementChart[key],
                  'entity': titles[value.entityId] ?? value.entityId,
                  'occurred_local': _localIso(value.occurredAt),
                  'play': value.playId,
                  'rank': value.rank,
                  'milestone': value.milestone,
                  'stored_with_this_key': storedAllTime.any(
                    (m) => m['deduplication_key'] == key,
                  ),
                },
          ]..sort(
            (m, n) => (m['occurred_local']! as String).compareTo(
              n['occurred_local']! as String,
            ),
          );
      final droppedNotStored = [
        for (final key in b.achievements.keys)
          if (!a.achievements.containsKey(key) &&
              !storedAllTime.any((m) => m['deduplication_key'] == key))
            key,
      ];

      // Weekly (finalized) Moments of the correction's week, and every
      // stored weekly Moment of the song, its release or its artist.
      final finalized = await bdb.rawQuery(
        "SELECT deduplication_key, chart_type, event_type, entity_id, "
        "entity_title, related_entity_id, week_start_utc, occurred_at, "
        "previous_rank, current_rank, threshold, qualified_stream_count, "
        "milestone_value FROM chart_moment_events WHERE scope = 'finalized' "
        "AND (week_start_utc = ? OR entity_id IN (?, ?, ?))",
        [week.startUtc.toIso8601String(), _song, albumId, artistId],
      );
      final weeklyBeforeAll = {...b.weeklySongs, ...b.weeklyAlbums};
      final weeklyAfterAll = {...a.weeklySongs, ...a.weeklyAlbums};
      final finalizedRows = [
        for (final m in finalized)
          {
            'key': m['deduplication_key'],
            'chart_type': m['chart_type'],
            'event_type': m['event_type'],
            'entity': titles[m['entity_id']] ?? m['entity_title'],
            'week_start_local': _day(
              DateTime.parse(m['week_start_utc']! as String).toLocal(),
            ),
            'stored_rank': m['current_rank'],
            'stored_previous_rank': m['previous_rank'],
            'stored_streams': m['qualified_stream_count'],
            'threshold': m['threshold'],
            'milestone': m['milestone_value'],
            'in_correction_week':
                m['week_start_utc'] == week.startUtc.toIso8601String(),
            'corrected_week_rank':
                m['week_start_utc'] == week.startUtc.toIso8601String()
                ? weeklyAfterAll[m['entity_id']]?.rank
                : null,
            'rebuilt_week_rank_before':
                m['week_start_utc'] == week.startUtc.toIso8601String()
                ? weeklyBeforeAll[m['entity_id']]?.rank
                : null,
          },
      ];

      final songB = find(b.songs, _song);
      final songA = find(a.songs, _song);
      final albumB = find(b.albums, albumId);
      final albumA = find(a.albums, albumId);

      final report = <String, Object?>{
        'generated_utc': DateTime.now().toUtc().toIso8601String(),
        'harness': 'test/tool/flo_correction_preview_test.dart',
        'input_copy': _source,
        'input_sha256_before': sourceHashBefore,
        'work_dir': work.path,
        'database_version': userVersion,
        'corrections_already_in_ledger': existingCorrections,
        'as_of_local': asOf.toIso8601String(),
        'zone': {
          'name_on_correction_date': cutoff.timeZoneName,
          'offset_minutes_on_correction_date': zoneMinutes,
          'name_as_of': asOf.timeZoneName,
        },
        'moment_rules_used': {
          'activated_at_utc': rules.activatedAtUtc?.toIso8601String(),
          'device_polish_from_utc': rules.devicePolishFromUtc
              ?.toIso8601String(),
          'chronicle_from_utc': rules.chronicleFromUtc?.toIso8601String(),
          'milestone_cadence_from_utc': rules.milestoneCadenceFromUtc
              ?.toIso8601String(),
          'achievements_from_utc': _momentsActivationUtc.toIso8601String(),
        },
        'song': {
          'id': _song,
          'title': song['title'],
          'artist_id': artistId,
          'artist': song['artist'],
          'album_id': albumId,
          'album': song['album'],
        },
        'window': {
          'local_date': _date,
          'after_local_exclusive': cutoff.toIso8601String(),
          'after_utc_exclusive': _utcIso(cutoff),
          'end_local_exclusive': dayEnd.toIso8601String(),
          'rule':
              'ChartCorrectionPlayWindow.afterLocalTime: a qualified play is '
              'chosen when its qualifying instant is on the date, strictly '
              'after the minute, by this machine\'s local time',
          'this_run': _selection == 'all'
              ? 'all: every counted qualified play of the song, on any day'
              : _selection == 'qualified'
              ? 'qualified: the app window above'
              : 'started: counted qualified plays whose playback session '
                    'started on the date, strictly after the minute (local)',
        },
        'sessions_that_day': dayRows,
        'counts': {
          'sessions_that_day': dayRows.length,
          'qualified_plays_that_day': dayRows
              .where((r) => r['qualified'] == true)
              .length,
          'sessions_started_after_cutoff': dayRows
              .where((r) => r['started_after_cutoff'] == true)
              .length,
          'qualified_sessions_started_after_cutoff': dayRows
              .where(
                (r) =>
                    r['started_after_cutoff'] == true && r['qualified'] == true,
              )
              .length,
          'unqualified_sessions_started_after_cutoff': dayRows
              .where(
                (r) =>
                    r['started_after_cutoff'] == true && r['qualified'] != true,
              )
              .length,
          'qualified_after_cutoff_selected_by_app': appWindow.length,
          'selected_by_this_run': chosen.length,
        },
        'selected_play_ids': [for (final p in chosen) p.playId],
        'service_preview': {
          'kind': preview.kind.name,
          'previous_total': preview.previousTotal,
          'resulting_total': preview.resultingTotal,
          'play_count': preview.playCount,
        },
        'service_apply': {
          'correction_id': outcome.correction.id,
          'already_made': outcome.alreadyMade,
          'repeat_already_made': again.alreadyMade,
          'previous_total': outcome.correction.previousTotal,
          'resulting_total': outcome.correction.resultingTotal,
        },
        'song_totals': {
          'lifetime_before': b.songLifetime,
          'lifetime_after': a.songLifetime,
          'by_chart_week_before': b.songByChartWeek,
          'by_chart_week_after': a.songByChartWeek,
          'by_month_before': b.songByMonth,
          'by_month_after': a.songByMonth,
        },
        'sonus100': {
          'song_before': songB == null ? null : _entryJson(songB),
          'song_after': songA == null ? null : _entryJson(songA),
          'top200_size_before': b.songs.length,
          'top200_size_after': a.songs.length,
          'changed': chartDiff(b.songs, a.songs),
        },
        'albums_and_eps': {
          'release_before': albumB == null ? null : _entryJson(albumB),
          'release_after': albumA == null ? null : _entryJson(albumA),
          'changed': chartDiff(b.albums, a.albums),
        },
        'artist': {
          'id': artistId,
          'lifetime_streams_before': _countIn(b.artistsLifetime, artistId),
          'lifetime_streams_after': _countIn(a.artistsLifetime, artistId),
          'lifetime_rank_before': _rankIn(b.artistsLifetime, artistId),
          'lifetime_rank_after': _rankIn(a.artistsLifetime, artistId),
          'month_streams_before': _countIn(b.artistsMonth, artistId),
          'month_streams_after': _countIn(a.artistsMonth, artistId),
          'month_rank_before': _rankIn(b.artistsMonth, artistId),
          'month_rank_after': _rankIn(a.artistsMonth, artistId),
          'week_streams_before': _countIn(b.artistsWeek, artistId),
          'week_streams_after': _countIn(a.artistsWeek, artistId),
          'week_rank_before': _rankIn(b.artistsWeek, artistId),
          'week_rank_after': _rankIn(a.artistsWeek, artistId),
          'lifetime_others_changed': [
            for (final e in b.artistsLifetime)
              if (_rankIn(b.artistsLifetime, e.entityId) !=
                      _rankIn(a.artistsLifetime, e.entityId) &&
                  e.entityId != artistId)
                {
                  'id': e.entityId,
                  'name': titles[e.entityId],
                  'before': _rankIn(b.artistsLifetime, e.entityId),
                  'after': _rankIn(a.artistsLifetime, e.entityId),
                },
          ],
          'release_insights_streams_before': _countIn(
            b.albumsLifetimeInsights,
            albumId,
          ),
          'release_insights_streams_after': _countIn(
            a.albumsLifetimeInsights,
            albumId,
          ),
        },
        'chart_journey': {
          'song_before': journeyJson(b.songJourney),
          'song_after': journeyJson(a.songJourney),
          'release_before': journeyJson(b.albumJourney),
          'release_after': journeyJson(a.albumJourney),
        },
        'sonus100_history_weeks': weeksDiff(
          b.sonus100Weeks,
          a.sonus100Weeks,
          _song,
        ),
        'albums_history_weeks': weeksDiff(b.albumWeeks, a.albumWeeks, albumId),
        'weekly_reset_week': {
          'week_start_local': _day(week.startUtc.toLocal()),
          'songs': weeklyDiff(
            b.weeklySongs,
            a.weeklySongs,
            _song,
            await storedWeek('songs'),
          ),
          'albums': weeklyDiff(
            b.weeklyAlbums,
            a.weeklyAlbums,
            albumId,
            await storedWeek('albums'),
          ),
        },
        'moments_all_time': {
          'stored': storedAllTime.length,
          'stored_reproduced_by_original_replay': reproducedBefore.length,
          'stored_not_reproduced_by_type': unreproduced,
          'retracted_under_corrected_history': retracted,
          'changed_under_corrected_history': changedMoments,
          'implied_by_corrected_history': implied,
          'original_replay_achievements_not_stored_and_gone_after':
              droppedNotStored.length,
        },
        'moments_weekly_finalized': finalizedRows,
      };

      // ---- What the next all-time Moments pass would publish -----------
      // The app's real AllTimeMomentService.record (as ChartsScope builds
      // it) at the same instant on: BEFORE; AFTER with the Phase 1 guard;
      // and a copy of AFTER without it (the 1.5 behaviour). It writes
      // Moments into those copies only.
      final after15File = afterFile.copySync('${work.path}/after_1_5.db');
      // CHART-ADMIN PHASE 2: the same pass under the Phase 2 model, on its
      // own copy of AFTER.
      final afterP2File = afterFile.copySync('${work.path}/after_phase2.db');
      final afterP2 = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: afterP2File.path,
      );
      final phase2Effects = InMemoryCorrectionEffectStore();
      final phase2Reports = <ProvenanceReport>[];
      final after15 = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: after15File.path,
      );
      Future<(Set<String>, List<CorrectionGuardReport>)> recordPass(
        AppDatabase app, {
        required bool guarded,
        bool phase2 = false,
      }) async {
        final db = await app.database;
        final keysBefore = {
          for (final r in await db.rawQuery(
            'SELECT deduplication_key FROM chart_moment_events',
          ))
            r['deduplication_key']! as String,
        };
        final library = SqliteLibraryQueryRepository(LibraryQueryDao(db));
        final organization = LibraryOrganizationService(
          library: library,
          collaborators: library,
          organization: SqliteLibraryOrganizationRepository(
            app,
            changes: LibraryChangeSignal(),
          ),
        );
        final store = SqliteChartCorrectionStore(app);
        final journal = SqliteDeletionJournalReader(() async => db);
        final reports = <CorrectionGuardReport>[];
        await AllTimeMomentService(
          qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
          library: library,
          moments: SqliteChartMomentRepository(app),
          playbackSessions: SqlitePlaybackSessionRepository(
            PlaybackSessionDao(db),
            appDatabase: app,
          ),
          activationUtc: _momentsActivationUtc,
          now: () => asOf,
          restoreGeneration: () => app.mutationCoordinator.restoreGeneration,
          releaseEligibility: LibraryReleaseChartEligibility(organization),
          artistAttribution: OrganizationArtistAttribution(organization),
          momentsCutoff: journal.momentsCutoff,
          corrections: store,
          correctionStamps: guarded && !phase2 ? store.stamps : null,
          onCorrectionGuard: reports.add,
          correctionLedger: phase2 ? store : null,
          correctionEffects: phase2 ? phase2Effects : null,
          publishedMoments: phase2 ? SqlitePublishedAllTimeMoments(app) : null,
          onProvenance: phase2Reports.add,
        ).record(referenceLocal: asOf, rules: rules);
        return (
          {
            for (final r in await db.rawQuery(
              'SELECT deduplication_key FROM chart_moment_events',
            ))
              if (!keysBefore.contains(r['deduplication_key']))
                r['deduplication_key']! as String,
          },
          reports,
        );
      }

      Future<List<Map<String, Object?>>> describe(
        AppDatabase app,
        Iterable<String> keys,
      ) async {
        final db = await app.database;
        return [
          for (final key in keys)
            for (final r in await db.rawQuery(
              'SELECT deduplication_key, event_type, chart_type, entity_id, '
              'entity_title, occurred_at, created_at, current_rank, '
              'milestone_value FROM chart_moment_events '
              'WHERE deduplication_key = ?',
              [key],
            ))
              {
                'key': r['deduplication_key'],
                'event_type': r['event_type'],
                'chart_type': r['chart_type'],
                'entity': titles[r['entity_id']] ?? r['entity_title'],
                'occurred_local': _localIso(
                  DateTime.parse(r['occurred_at']! as String),
                ),
                'told_as_new_at_local': _localIso(
                  DateTime.parse(r['created_at']! as String),
                ),
                'rank': r['current_rank'],
                'milestone': r['milestone_value'],
              },
        ]..sort(
          (m, n) => (m['occurred_local']! as String).compareTo(
            n['occurred_local']! as String,
          ),
        );
      }

      final (newBefore, _) = await recordPass(before, guarded: true);
      final (newGuarded, guardReports) = await recordPass(after, guarded: true);
      final (newUnguarded, _) = await recordPass(after15, guarded: false);
      final (newPhase2, _) = await recordPass(
        afterP2,
        guarded: true,
        phase2: true,
      );
      final p2Ledger = await SqliteChartCorrectionStore(afterP2).ledger();
      final p2Effects = await phase2Effects.effects();
      final p2Db = await afterP2.database;
      Map<String, Object?> factJson(MomentFact? f) => f == null
          ? const {}
          : {
              'occurred_local': _localIso(f.occurredAtUtc),
              'source_play': f.sourceId,
              'rank': f.currentRank,
              'previous_rank': f.previousRank,
              'streams': f.streams,
              'milestone': f.milestone,
            };
      Future<String?> titleOf(String key) async {
        final rows = await p2Db.rawQuery(
          'SELECT entity_title FROM chart_moment_events WHERE id = ?',
          [key],
        );
        if (rows.isNotEmpty) return rows.first['entity_title'] as String?;
        final parts = key.split('|');
        return parts.length > 3 ? titles[parts[3]] ?? parts[3] : key;
      }

      report['phase2'] = {
        'model':
            'CHART-ADMIN PHASE 2 provenance guard and correction effects '
            '(AllTimeMomentService with correctionLedger, an in-memory '
            'effect store and the published all-time Moments), on its own '
            'copy of AFTER, at the instant the data was taken',
        'ledger': [
          for (final e in p2Ledger.entries)
            {
              'id': e.id,
              'kind': e.kind.wireName,
              'created_local': _localIso(e.createdAtUtc),
              'received_local': _localIso(e.receivedAtUtc),
              'removed_plays': e.removedPlayIds.length,
            },
        ],
        'effect_counts': {
          for (final kind in CorrectionEffectKind.values)
            kind.name: p2Effects.where((e) => e.kind == kind).length,
        },
        'audit_records_that_would_be_written': [
          for (final e in p2Effects)
            {
              'effect_id': e.id,
              'kind': e.kind.name,
              'achievement': e.key,
              'entity': await titleOf(e.key),
              'moment_row': e.momentId,
              'cause': e.causeId,
              'cause_kind': e.causeKind.wireName,
              'cause_created_local': _localIso(e.causeCreatedAtUtc),
              'cause_received_local': _localIso(e.causeReceivedAtUtc),
              'recorded_local': _localIso(e.recordedAtUtc),
              'previously_reported': factJson(e.previous),
              'corrected': factJson(e.corrected),
            },
        ],
        'next_pass_told': [
          for (final r in phase2Reports)
            for (final e in r.told)
              {
                'id': e.id,
                'occurred_local': _localIso(e.occurredAt),
                'reearned': e.id.contains('|reearned|'),
              },
        ],
        'next_pass_recognised_not_told': [
          for (final r in phase2Reports) ...r.withheld.map((e) => e.id),
        ].length,
        'new_rows_on_phase2_copy': newPhase2.length,
      };
      await afterP2.close();
      final correctionInstant = asOf.toUtc();
      report['next_recorder_pass'] = {
        'reference_local': asOf.toIso8601String(),
        'correction_applied_at_local': _localIso(correctionInstant),
        'new_on_before_copy': newBefore.length,
        'with_phase1_guard': {
          'new_on_after_copy': newGuarded.length,
          'only_after_correction': await describe(
            after,
            newGuarded.difference(newBefore),
          ),
          'told_before_the_correction_instant': [
            for (final m in await describe(after, newGuarded))
              if (DateTime.parse(
                m['occurred_local']! as String,
              ).toUtc().isBefore(correctionInstant))
                m['key'],
          ].length,
          'held_back_classified': [
            for (final r in guardReports)
              for (final m in r.withheld)
                {
                  'key': m.key,
                  'class': m.momentClass.number,
                  'occurred_local': _localIso(
                    (m.recalculated ?? m.published)!.occurredAtUtc,
                  ),
                  'correction_id': m.correctionId,
                  'correction_applied_at_local':
                      m.correctionAppliedAtUtc == null
                      ? null
                      : _localIso(m.correctionAppliedAtUtc!),
                },
          ],
        },
        'without_guard_1_5': {
          'new_on_after_copy': newUnguarded.length,
          'only_after_correction': await describe(
            after15,
            newUnguarded.difference(newBefore),
          ),
        },
      };
      await after15.close();

      // ---- The in-app impact preview's figures --------------------------
      String? figure(ImpactFigure<int> f) =>
          f.changes ? '${f.before} -> ${f.after}' : '${f.after} (unchanged)';
      report['in_app_impact_preview'] = {
        'lifetime_streams': figure(inAppImpact.lifetimeStreams),
        'sonus100_rank': figure(inAppImpact.sonus100.rank),
        'sonus100_peak': figure(inAppImpact.sonus100.peak),
        'sonus100_streams': figure(inAppImpact.sonus100.streams),
        'other_songs_moved': inAppImpact.otherSongsMoved,
        'album_rank': inAppImpact.album == null
            ? null
            : figure(inAppImpact.album!.rank),
        'other_albums_moved': inAppImpact.otherAlbumsMoved,
        'album_streams': figure(inAppImpact.albumStreams),
        'artist_lifetime_rank': figure(inAppImpact.artistLifetime),
        'artist_lifetime_streams': figure(inAppImpact.artistLifetimeStreams),
        'artist_month_rank': figure(inAppImpact.artistMonth),
        'artist_week_rank': figure(inAppImpact.artistWeek),
        'other_artists_moved': inAppImpact.otherArtistsMoved,
        'journey_peak': figure(inAppImpact.journeyPeak),
        'journey_chart_days': figure(inAppImpact.journeyChartDays),
        'journey_number_one_days': figure(inAppImpact.journeyNumberOneDays),
        'journey_days_changed': inAppImpact.journeyDaysChanged,
        'weeks_changed': [
          for (final w in inAppImpact.weeks)
            {
              'week_start_local': _day(w.weekStartUtc.toLocal()),
              'rank': figure(w.rank),
              'lifetime': figure(w.lifetime),
              'recorded': w.recorded,
              'others_changed': w.othersChanged,
            },
        ],
        'song_stats_weeks_changed': inAppImpact.songWeeksChanged,
        'song_stats_months_changed': inAppImpact.songMonthsChanged,
        'moments_kept_class1': inAppImpact.momentsKept,
        'moments_retracted_class2': [
          for (final m in inAppImpact.retracted) m.classified.key,
        ],
        'moments_revised_class2': [
          for (final m in inAppImpact.revised)
            {
              'key': m.classified.key,
              'told_local': _localIso(m.classified.published!.occurredAtUtc),
              'corrected_local': _localIso(
                m.classified.recalculated!.occurredAtUtc,
              ),
            },
        ],
        'moments_implied_class3': [
          for (final m in inAppImpact.implied)
            {
              'key': m.classified.key,
              'occurred_local': _localIso(
                m.classified.recalculated!.occurredAtUtc,
              ),
              'correction_id': m.classified.correctionId,
              'correction_applied_at_local': _localIso(
                m.classified.correctionAppliedAtUtc!,
              ),
            },
        ],
        'weekly_moments_kept': inAppImpact.weeklyMomentsKept,
      };
      // ---- THE PATH, END TO END (Chart Administration steps 1-7) -------
      // On its own fresh copy of the input, as the app runs it: review the
      // exact impact (timed), confirm, let the Moments pass record what
      // the correction did, read the Receipts, Undo, and check that every
      // official result is back exactly as it started.
      final pathFile = source.copySync('${work.path}/path.db');
      final path = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: pathFile.path,
      );
      final pathEffects = SqliteCorrectionEffectStore(
        path,
        nowUtc: () => asOf.toUtc(),
      );
      final pathStandings = SqliteChartAuditStandingStore(
        path,
        nowUtc: () => asOf.toUtc(),
      );
      final pathStore = SqliteChartCorrectionStore(
        path,
        nowUtc: () => asOf.toUtc(),
      );
      final pathService = ChartCorrectionService(
        store: pathStore,
        changes: LibraryChangeSignal(),
        impact: ChartCorrectionImpactPreviewer(
          copies: _FileCopies(pathFile, '${work.path}/path_review.db'),
          rules: () async => rules,
          nowLocal: () => asOf,
          momentsActivationUtc: _momentsActivationUtc,
        ),
        standings: pathStandings,
      );
      final timings = <String, int>{};
      Future<T> timed<T>(String stage, Future<T> Function() run) async {
        final watch = Stopwatch()..start();
        final result = await run();
        timings[stage] = watch.elapsedMilliseconds;
        return result;
      }

      Future<void> momentsPass() async {
        final db = await path.database;
        final library = SqliteLibraryQueryRepository(LibraryQueryDao(db));
        final organization = LibraryOrganizationService(
          library: library,
          collaborators: library,
          organization: SqliteLibraryOrganizationRepository(
            path,
            changes: LibraryChangeSignal(),
          ),
        );
        // As ChartsScope builds it.
        await AllTimeMomentService(
          qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
          library: library,
          moments: SqliteChartMomentRepository(path),
          playbackSessions: SqlitePlaybackSessionRepository(
            PlaybackSessionDao(db),
            appDatabase: path,
          ),
          activationUtc: _momentsActivationUtc,
          now: () => asOf,
          restoreGeneration: () => path.mutationCoordinator.restoreGeneration,
          releaseEligibility: LibraryReleaseChartEligibility(organization),
          artistAttribution: OrganizationArtistAttribution(organization),
          momentsCutoff: SqliteDeletionJournalReader(
            () async => db,
          ).momentsCutoff,
          corrections: pathStore,
          correctionLedger: pathStore,
          correctionEffects: pathEffects,
          publishedMoments: SqlitePublishedAllTimeMoments(path),
        ).record(referenceLocal: asOf, rules: rules);
      }

      Future<Map<String, String>> officialMoments() async {
        final view = OfficialChartMomentRepository(
          SqliteChartMomentRepository(path),
          state: OfficialMomentStateCache(pathEffects).read,
        );
        return {
          for (final e in await view.getPage(limit: 100000))
            e.id:
                '${_utcIso(e.occurredAt)} ${e.sourceId} '
                '${e.currentRank} ${e.qualifiedStreamCount} '
                '${e.milestoneValue}',
        };
      }

      Future<int> storedMomentCount() async =>
          ((await (await path.database).rawQuery(
                    'SELECT COUNT(*) AS n FROM chart_moment_events',
                  )).single['n']!
                  as num)
              .toInt();

      Map<String, Object?> officialResults(_Measure m) => {
        'songs': [
          for (final e in m.songs)
            '${e.entity.entityId} #${e.rank} peak ${e.peakRank} '
                '${e.qualifiedStreamCount}',
        ],
        'albums': [
          for (final e in m.albums)
            '${e.entity.entityId} #${e.rank} peak ${e.peakRank} '
                '${e.qualifiedStreamCount}',
        ],
        'song_lifetime': m.songLifetime,
        'artists_lifetime': [
          for (final e in m.artistsLifetime)
            '${e.entityId} ${e.qualifiedStreamCount}',
        ],
        'albums_lifetime_insights': [
          for (final e in m.albumsLifetimeInsights)
            '${e.entityId} ${e.qualifiedStreamCount}',
        ],
        'song_journey':
            '${m.songJourney?.currentRank} ${m.songJourney?.peakRank}',
        'album_journey':
            '${m.albumJourney?.currentRank} ${m.albumJourney?.peakRank}',
        'sonus100_weeks': m.sonus100Weeks.toString(),
        'album_weeks': m.albumWeeks.toString(),
        'weekly_songs': m.weeklySongs.toString(),
        'weekly_albums': m.weeklyAlbums.toString(),
      };

      Future<_Measure> measurePath(String label) async {
        final m = _Measure(label, path);
        await m.run(
          songId: _song,
          albumId: albumId,
          artistId: artistId,
          asOfLocal: asOf,
          correctionDayLocal: dayStart.add(const Duration(hours: 12)),
          rules: rules,
        );
        return m;
      }

      // Steps 1-2: Chart Administration open on the song, these streams
      // selected (the same selection as above).
      await timed('moments_pass_start', momentsPass);
      final start = await timed('measure_start', () => measurePath('start'));
      final startResults = officialResults(start);
      final startMoments = await officialMoments();
      final startStored = await storedMomentCount();

      // Step 3: the exact effects before confirming (the review's impact,
      // computed on its own copy).
      // EXPR-1.5-FINAL: the path's ids name the song, so a preview that
      // starts from another song's kept confirmed copy never reuses its id
      // (the app gives every correction a new id).
      final pathRequest = RemoveSessionsRequest(
        id: 'chart-admin-path-copy-only-$_song',
        song: ChartCorrectionSong(
          songId: _song,
          title: song['title']! as String,
          artistName: song['artist']! as String,
        ),
        playIds: chosenIds,
        reason: 'CHART-ADMIN end-to-end path on a copy',
      );
      final review = await timed(
        'review_impact',
        () => pathService.impact(pathRequest),
      );

      // Step 4: confirm.
      final confirmed = await timed(
        'confirm',
        () => pathService.apply(pathRequest),
      );
      // Step 5: every surface updates (the Moments pass records what the
      // correction did; every other surface reads the ledger).
      await timed('moments_pass_after_confirm', momentsPass);
      final corrected = await timed(
        'measure_after_confirm',
        () => measurePath('corrected'),
      );
      final correctedResults = officialResults(corrected);
      final correctedMoments = await officialMoments();
      if (_keepConfirmed.isNotEmpty) {
        expect(File(_keepConfirmed).existsSync(), isFalse);
        expect(
          File(_keepConfirmed).absolute.path,
          isNot(File(_source).absolute.path),
        );
        await (await path.database).execute('VACUUM INTO ?', [
          _keepConfirmed,
        ]);
      }

      // Step 6: the Receipts (Chart Audit).
      ChartAuditService audit() => ChartAuditService(
        history: pathStore.history,
        ledger: pathStore.ledger,
        effects: pathEffects,
        standings: pathStandings,
        storedMoment: SqliteChartMomentRepository(path).getById,
      );
      final receipts = await audit().records();
      final receipt = receipts.singleWhere(
        (r) => r.correction.id == confirmed.correction.id,
      );

      // Step 7: Undo; everything official back exactly as it was.
      final undo = await timed(
        'undo',
        () => pathService.apply(
          UndoCorrectionRequest(
            id: 'chart-admin-path-undo-copy-only-$_song',
            correctionId: pathRequest.id,
          ),
        ),
      );
      await timed('moments_pass_after_undo', momentsPass);
      final undone = await timed(
        'measure_after_undo',
        () => measurePath('undone'),
      );
      final undoneResults = officialResults(undone);
      final undoneMoments = await officialMoments();
      final undoneStored = await storedMomentCount();
      final receiptsAfterUndo = await audit().records();

      final identicalAfterUndo = <String, bool>{
        for (final key in startResults.keys)
          key: '${startResults[key]}' == '${undoneResults[key]}',
        'official_moments': '$startMoments' == '$undoneMoments',
      };
      report['end_to_end_path'] = {
        'copy': 'path.db (a fresh copy of the input; input never written)',
        'correction_id': confirmed.correction.id,
        'undo_id': undo.correction.id,
        'timings_ms': timings,
        'review': {
          'sonus100_rank_before': review.sonus100.rank.before,
          'sonus100_rank_after': review.sonus100.rank.after,
          'sonus100_peak_before': review.sonus100.peak.before,
          'sonus100_peak_after': review.sonus100.peak.after,
        },
        'changed_by_confirm': {
          for (final key in startResults.keys)
            key: '${startResults[key]}' != '${correctedResults[key]}',
          'official_moments': '$startMoments' != '$correctedMoments',
        },
        'song_lifetime': {
          'start': start.songLifetime,
          'corrected': corrected.songLifetime,
          'undone': undone.songLifetime,
        },
        'receipt': {
          'kind': receipt.correction.kind.name,
          'standing_rank':
              '${receipt.standing?.rankBefore} -> '
              '${receipt.standing?.rankAfter}',
          'standing_peak':
              '${receipt.standing?.peakBefore} -> '
              '${receipt.standing?.peakAfter}',
          'effects': [
            for (final e in receipt.effects) '${e.kind.name} ${e.key}',
          ],
        },
        'receipts_after_undo': [
          for (final r in receiptsAfterUndo)
            {
              'id': r.correction.id,
              'kind': r.correction.kind.name,
              'undone_by': r.undoneBy?.id,
              'effects': [for (final e in r.effects) '${e.kind.name} ${e.key}'],
            },
        ],
        'moments': {
          'official_start': startMoments.length,
          'official_corrected': correctedMoments.length,
          'official_undone': undoneMoments.length,
          'stored_start': startStored,
          'stored_undone': undoneStored,
          'retracted_by_correction': [
            for (final id in startMoments.keys)
              if (!correctedMoments.containsKey(id)) id,
          ],
          'revised_by_correction': [
            for (final id in startMoments.keys)
              if (correctedMoments.containsKey(id) &&
                  correctedMoments[id] != startMoments[id])
                id,
          ],
        },
        'identical_after_undo': identicalAfterUndo,
      };
      await path.close();

      report['selection'] = _selection;
      report['boundary_sessions'] = boundary;

      await before.close();
      await after.close();
      final sourceHashAfter = _hash(source);
      report['input_sha256_after'] = sourceHashAfter;
      expect(sourceHashAfter, sourceHashBefore, reason: 'input never written');

      final json = const JsonEncoder.withIndent('  ').convert(report);
      File('$_out.json').writeAsStringSync(json);
      // ignore: avoid_print
      print('preview written: $_out.json');

      // The app's own figures must agree with each other.
      expect(preview.playCount, chosen.length);
      expect(outcome.alreadyMade, isFalse);
      expect(again.alreadyMade, isTrue);
      expect(a.songLifetime, preview.resultingTotal);
      expect(b.songLifetime, preview.previousTotal);

      // The path, end to end: every official result back exactly after
      // Undo, nothing stored deleted.
      final endToEnd = report['end_to_end_path']! as Map<String, Object?>;
      final identical = endToEnd['identical_after_undo']! as Map<String, bool>;
      expect(
        identical.entries.where((e) => !e.value).map((e) => e.key),
        isEmpty,
      );
      final moments = endToEnd['moments']! as Map<String, Object?>;
      expect(moments['stored_undone'], moments['stored_start']);
    },
    timeout: const Timeout(Duration(minutes: 20)),
    skip: _source.isEmpty ? 'set --dart-define=SONUS_PREVIEW_DB' : false,
  );
}

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:saf/saf.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/library_mutation_coordinator.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../../account/application/controllers/account_controller.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../library/application/services/artist_creation_service.dart';
import '../../../library/application/services/malformed_artist_identity_repair_scan_service.dart';
import '../../../library/application/services/malformed_artist_identity_repair_service.dart';
import '../../../library/data/daos/artist_dao.dart';
import '../../../library/data/repositories/sqlite_artist_repository.dart';
import '../../../library/application/services/track_profile_editing_service.dart';
import '../../../library/data/daos/song_artist_credit_dao.dart';
import '../../../library/data/daos/song_dao.dart';
import '../../../library/data/repositories/sqlite_song_artist_credit_repository.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../library/data/repositories/sqlite_song_repository.dart';
import '../../../../core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import '../../../../core/lyrics/sqlite_lyrics_provenance_store.dart';
import '../../../sync/data/repositories/sync_mutation_transaction_runner.dart';
import '../../application/services/atomic_library_importer.dart';
import '../../application/services/device_music_access.dart';
import '../../application/services/import_batch_executor.dart';
import '../../application/services/import_duration_repair_service.dart';
import '../../application/services/import_release_review_service.dart';
import '../../application/services/import_review_cleanup_service.dart';
import '../../application/services/import_review_reconciliation_trigger.dart';
import '../../application/services/import_review_service.dart';
import '../../application/services/import_source_picker.dart';
import '../../application/services/import_source_reconciliation_service.dart';
import '../../application/services/import_workflow_service.dart';
import '../../application/services/library_import_service.dart';
import '../../application/services/possible_recording_review_service.dart';
import '../../application/lyrics/id3_lyrics_reader.dart';
import '../../application/services/lyrics_ingestion_service.dart';
import '../../application/services/metadata_resolver.dart';
import '../../data/daos/import_batch_dao.dart';
import '../../data/services/method_channel_device_music_access.dart';
import '../../data/daos/import_source_dao.dart';
import '../../data/daos/media_file_binding_dao.dart';
import '../../data/daos/song_import_review_dao.dart';
import '../../data/repositories/sqlite_import_batch_repository.dart';
import '../../data/repositories/sqlite_import_source_repository.dart';
import '../../data/repositories/sqlite_media_file_binding_repository.dart';
import '../../data/repositories/sqlite_song_import_review_repository.dart';
import '../../data/services/file_system_import_candidate_discovery.dart';
import '../../data/services/local_lyrics_source_reader.dart';
import '../../data/services/local_import_file_probe.dart';
import '../../data/services/media_metadata_reader.dart';
import '../../data/services/path_fallback_metadata_reader.dart';
import '../../data/services/possible_recording_store.dart';
import '../../data/services/saf_import_candidate_discovery.dart';
import '../services/file_picker_import_source_picker.dart';
import '../../../library/application/services/duplicate_album_reconciliation_service.dart';
import '../../../library/application/services/duplicate_reconciliation_policy.dart';
import '../../application/services/existing_song_release_mover.dart';
import '../../application/services/existing_song_tag_updater.dart';
import '../../application/services/file_identity_service.dart';
import '../../data/services/audio_byte_sources.dart';

typedef ImportMaintenanceLogger =
    void Function(String message, {required int level, StackTrace? stackTrace});

/// Repairs song durations, then reconciles Import Review with the library
/// (EXPR-1.5-ACCEPTANCE item 13: every reason, not only missing duration).
///
/// Reconciliation only runs after a successful repair. Each stage reports its own
/// failure, by stage and error type only, so diagnostics never carry user
/// data. A restore in progress stops the chain without retrying; the restart
/// that follows a restore runs it again.
Future<void> runStartupDurationMaintenance({
  required Future<void> Function() repairDurations,
  required Future<void> Function() cleanupReviews,
  ImportMaintenanceLogger log = _logImportMaintenance,
}) async {
  if (await runStartupMaintenanceStage(
    'duration repair',
    repairDurations,
    log: log,
  )) {
    await runStartupMaintenanceStage(
      'review cleanup',
      cleanupReviews,
      log: log,
    );
  }
}

/// Runs duration repair, then reports how many songs could not be repaired.
/// A refused write propagates, so the stage reports it as stopped instead.
Future<void> repairDurationsReportingFailures(
  Future<ImportDurationRepairSummary> Function() repair, {
  ImportMaintenanceLogger log = _logImportMaintenance,
}) async {
  final summary = await repair();

  if (summary.failed > 0) {
    log(
      'Startup duration repair could not repair ${summary.failed} of '
      '${summary.examined} songs.',
      level: 900,
    );
  }
}

/// Runs one startup maintenance stage, reporting its outcome by stage name
/// and error type only. Nothing escapes, so the stage can run unawaited, and
/// nothing is retried: a restore stops the stage until the next start.
/// Returns whether the stage completed.
Future<bool> runStartupMaintenanceStage(
  String stage,
  Future<void> Function() action, {
  ImportMaintenanceLogger log = _logImportMaintenance,
}) async {
  try {
    await action();
    return true;
  } on LibraryMutationUnavailable {
    log('Startup $stage stopped: library restoration is active.', level: 800);
  } catch (error, stackTrace) {
    log(
      'Startup $stage failed: ${error.runtimeType}.',
      level: 1000,
      stackTrace: stackTrace,
    );
  }

  return false;
}

void _logImportMaintenance(
  String message, {
  required int level,
  StackTrace? stackTrace,
}) {
  developer.log(
    message,
    name: 'sonus.import',
    level: level,
    stackTrace: stackTrace,
  );
}

class ImportScope extends StatefulWidget {
  const ImportScope({super.key, required this.child});

  final Widget child;

  @override
  State<ImportScope> createState() => _ImportScopeState();
}

class _ImportScopeState extends State<ImportScope> {
  final Saf _saf = Saf();

  AppDatabase? _database;
  String? _userId;
  LibraryQueryRepository? _libraryQueryRepository;
  ArtistCreationService? _artistCreationService;
  TrackProfileEditingService? _trackProfileEditingService;
  PlaybackCoordinator? _playbackCoordinator;
  ImportWorkflowService? _workflowService;
  ImportReviewService? _reviewService;
  int _initializationVersion = 0;
  bool _durationRepairStarted = false;
  bool _artistIdentityRepairStarted = false;
  ImportReviewReconciliationTrigger? _reviewReconciliationTrigger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final database = context.watch<AppDatabase>();
    final accountController = context.watch<AccountController?>();
    final libraryQueryRepository = context.watch<LibraryQueryRepository?>();
    final artistCreationService = context.watch<ArtistCreationService?>();
    final trackProfileEditingService = context
        .watch<TrackProfileEditingService?>();
    final playbackCoordinator = context.read<PlaybackCoordinator>();
    final rawUserId = accountController?.user?.id.trim();
    final userId = rawUserId == null || rawUserId.isEmpty ? null : rawUserId;

    if (identical(database, _database) &&
        userId == _userId &&
        identical(libraryQueryRepository, _libraryQueryRepository) &&
        identical(trackProfileEditingService, _trackProfileEditingService) &&
        identical(artistCreationService, _artistCreationService) &&
        identical(playbackCoordinator, _playbackCoordinator)) {
      return;
    }

    _database = database;
    _userId = userId;
    _libraryQueryRepository = libraryQueryRepository;
    _artistCreationService = artistCreationService;
    _trackProfileEditingService = trackProfileEditingService;
    _playbackCoordinator = playbackCoordinator;
    _workflowService = null;
    _reviewService = null;

    final version = ++_initializationVersion;
    _initialize(
      database: database,
      userId: userId,
      libraryQueryRepository: libraryQueryRepository,
      trackProfileEditingService: trackProfileEditingService,
      artistCreationService: artistCreationService,
      playbackCoordinator: playbackCoordinator,
      version: version,
    );
  }

  Future<void> _initialize({
    required AppDatabase database,
    required String? userId,
    required LibraryQueryRepository? libraryQueryRepository,
    required TrackProfileEditingService? trackProfileEditingService,
    required ArtistCreationService? artistCreationService,
    required PlaybackCoordinator playbackCoordinator,
    required int version,
  }) async {
    final sqliteDatabase = await database.database;

    if (!mounted || version != _initializationVersion) {
      return;
    }

    final batchRepository = SqliteImportBatchRepository(
      ImportBatchDao(sqliteDatabase),
      appDatabase: database,
    );

    final importSourceRepository = SqliteImportSourceRepository(
      ImportSourceDao(sqliteDatabase),
      appDatabase: database,
    );

    // Standalone binding writes, such as reactivating an existing binding
    // during import, participate in restore admission.
    final mediaFileBindingRepository = SqliteMediaFileBindingRepository(
      MediaFileBindingDao(sqliteDatabase),
      appDatabase: database,
    );

    // Sidecar lyrics are written after the song import commits, so the write
    // must participate in restore admission on its own.
    final lyricsWriter = SqliteLyricsProvenanceStore(appDatabase: database);

    // Review resolution and reconciliation write outside any caller-owned
    // transaction, so both participate in restore admission.
    final reviewRepository = SqliteSongImportReviewRepository(
      SongImportReviewDao(sqliteDatabase),
      appDatabase: database,
    );
    final reviewCleanupService = ImportReviewCleanupService(
      reviewRepository: reviewRepository,
      songRepository: SqliteSongRepository(SongDao(sqliteDatabase)),
      appDatabase: database,
    );

    final mediaMetadataReader = MediaMetadataReader(
      saf: Platform.isAndroid ? _saf : null,
    );

    final metadataResolver = MetadataResolver(
      primaryReader: mediaMetadataReader,
      fallbackReader: const PathFallbackMetadataReader(),
    );

    final durationRepairService = ImportDurationRepairService(
      mediaFileBindingRepository: mediaFileBindingRepository,
      metadataReader: mediaMetadataReader,
      mutationRunner: SyncMutationTransactionRunner(appDatabase: database),
    );

    final artistIdentityRepairService = MalformedArtistIdentityRepairService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: database),
    );

    final artistIdentityRepairScanService =
        MalformedArtistIdentityRepairScanService(
          artistRepository: SqliteArtistRepository(ArtistDao(sqliteDatabase)),
          repairArtist: artistIdentityRepairService.repairArtist,
        );

    final atomicImporter = AtomicLibraryImporter(
      appDatabase: database,
      userId: userId,
    );

    final openAudio = audioByteSourceOpener(
      saf: Platform.isAndroid ? _saf : null,
    );
    final lyricsIngestionService = LyricsIngestionService(
      sourceReader: LocalLyricsSourceReader(
        saf: Platform.isAndroid ? _saf : null,
      ),
      lyricsWriter: lyricsWriter,
      // App Update 1.3 (REF-1.3-07): lyrics in the song's own ID3 tag,
      // read locally (bounded reads, never the audio itself).
      embeddedReader: (candidate) async {
        final source = await openAudio(candidate.filePath);
        if (source == null) return null;
        try {
          return await Id3LyricsReader.read(source);
        } finally {
          await source.close();
        }
      },
    );

    final possibleRecordingStore = PossibleRecordingStore();

    // BUG-09: renamed, moved, rewritten and retagged files are recognised
    // by their audio, read-only.
    final fileIdentityService = FileIdentityService(
      appDatabase: database,
      openSource: openAudio,
      metadataResolver: metadataResolver,
      tagUpdater: ExistingSongTagUpdater(userId: userId),
      reviewStore: possibleRecordingStore,
      releaseMover: ExistingSongReleaseMover(
        appDatabase: database,
        userId: userId,
      ),
    );

    final libraryImportService = LibraryImportService(
      metadataResolver: metadataResolver,
      atomicImporter: atomicImporter,
      mediaFileBindingRepository: mediaFileBindingRepository,
      lyricsIngestionService: lyricsIngestionService,
      // Sonus 1.7 AutoLyrics (AL1): device-local status only; nothing is
      // generated or scheduled.
      missingLyricsDetection: SqliteAutoLyricsStatusStore(
        appDatabase: database,
      ),
      possibleRecordingStore: possibleRecordingStore,
      fileIdentityService: fileIdentityService,
    );

    final reviewService =
        libraryQueryRepository != null &&
            trackProfileEditingService != null &&
            artistCreationService != null
        ? ImportReviewService(
            reviewRepository: reviewRepository,
            libraryQueryRepository: libraryQueryRepository,
            trackProfileEditingService: trackProfileEditingService,
            artistCreationService: artistCreationService,
            songArtistCreditRepository: SqliteSongArtistCreditRepository(
              SongArtistCreditDao(sqliteDatabase),
            ),
            // The count and the queue reflect current metadata.
            reconcile: reviewCleanupService.reconcile,
            releaseReview: ImportReleaseReviewService(appDatabase: database),
            possibleRecordings: PossibleRecordingReviewService(
              store: possibleRecordingStore,
              libraryImportService: libraryImportService,
              mediaFileBindingRepository: mediaFileBindingRepository,
              songRepository: SqliteSongRepository(SongDao(sqliteDatabase)),
              fileProbe: LocalImportFileProbe(
                saf: Platform.isAndroid ? _saf : null,
              ),
              fileIdentityService: fileIdentityService,
            ),
          )
        : null;

    final batchExecutor = ImportBatchExecutor(
      libraryImportService: libraryImportService,
      batchRepository: batchRepository,
    );

    final workflowService = ImportWorkflowService(
      candidateDiscovery: Platform.isAndroid
          ? SafImportCandidateDiscovery(saf: _saf)
          : const FileSystemImportCandidateDiscovery(),
      batchRunner: batchExecutor,
      importSourceRepository: importSourceRepository,
      mediaFileBindingRepository: mediaFileBindingRepository,
      onSongsBecameUnavailable: playbackCoordinator.removeSongsFromQueue,
      sourceReconciliationService: ImportSourceReconciliationService(
        appDatabase: database,
      ),
      afterSourceScan: DuplicateReconciliationPolicy.automaticAfterScan
          ? () => DuplicateAlbumReconciliationService(
              appDatabase: database,
              userId: userId,
            ).reconcile()
          : null,
    );

    if (!mounted || version != _initializationVersion) {
      return;
    }

    setState(() {
      _workflowService = workflowService;
      _reviewService = reviewService;
    });

    // Track Studio and Release Studio saves (any library edit) re-evaluate
    // the queue, for every song a release edit reaches.
    _reviewReconciliationTrigger?.dispose();
    _reviewReconciliationTrigger = ImportReviewReconciliationTrigger(
      signal: LibraryChangeSignal.shared,
      reconcile: reviewCleanupService.reconcile,
      onError: _reportReconciliationFailure,
    );

    if (!_durationRepairStarted) {
      _durationRepairStarted = true;

      unawaited(
        runStartupDurationMaintenance(
          repairDurations: () => repairDurationsReportingFailures(
            () => durationRepairService.repair(userId: userId),
          ),
          cleanupReviews: reviewCleanupService.reconcile,
        ),
      );
    }

    if (!_artistIdentityRepairStarted) {
      _artistIdentityRepairStarted = true;

      // Independent of the duration chain, as before; failures are reported
      // instead of escaping the unawaited future.
      unawaited(
        runStartupMaintenanceStage(
          'artist identity repair',
          () => artistIdentityRepairScanService.repairAll(userId: userId),
        ),
      );
    }
  }

  static void _reportReconciliationFailure(Object error, StackTrace stack) {
    if (error is LibraryMutationUnavailable) {
      _logImportMaintenance(
        'Review reconciliation stopped: library restoration is active.',
        level: 800,
      );
      return;
    }

    _logImportMaintenance(
      'Review reconciliation failed: ${error.runtimeType}.',
      level: 1000,
      stackTrace: stack,
    );
  }

  @override
  void dispose() {
    _reviewReconciliationTrigger?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ImportWorkflowService?>.value(value: _workflowService),
        Provider<ImportReviewService?>.value(value: _reviewService),
        Provider<ImportSourcePicker>.value(
          value: FilePickerImportSourcePicker(saf: _saf),
        ),
        Provider<DeviceMusicAccess?>.value(
          value: Platform.isAndroid
              ? const MethodChannelDeviceMusicAccess()
              : null,
        ),
      ],
      child: widget.child,
    );
  }
}

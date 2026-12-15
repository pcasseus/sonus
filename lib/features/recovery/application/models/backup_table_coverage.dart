import '../../../../core/database/database_tables.dart';
import '../../../../core/database/schema/sync_schema.dart';

enum BackupTablePolicy { portableData, deviceLocal, internalState }

class BackupTableCoverage {
  const BackupTableCoverage({
    required this.table,
    required this.policy,
    this.requiredInEveryBackup = true,
    this.columnsAddedLater = const {},
  });

  final String table;
  final BackupTablePolicy policy;

  /// Nullable columns added after backups of this table already existed.
  /// Rows from older backups may lack them; they restore as null.
  final Set<String> columnsAddedLater;

  /// False for portable tables that older backups do not contain. New
  /// backups always include them; restoring a backup without one leaves
  /// that table's local rows as they are.
  final bool requiredInEveryBackup;

  bool get isPortable => policy == BackupTablePolicy.portableData;
}

abstract final class BackupCoverageContract {
  static const List<BackupTableCoverage> tables = [
    // Library identities and relationships.
    BackupTableCoverage(
      table: DatabaseTables.artists,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.albums,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.albumEditions,
      policy: BackupTablePolicy.portableData,
      // How much of the release date is known (database version 39).
      columnsAddedLater: {'release_date_precision'},
    ),
    BackupTableCoverage(
      table: DatabaseTables.albumEditionTracks,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.songs,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.songArtistCredits,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.artworkAssets,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.metadataFieldStates,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.trackLyrics,
      policy: BackupTablePolicy.portableData,
      // Where each text came from (database version 48); lyrics in older
      // backups restore as legacy (source not recorded). Display-only
      // provider text is never exported.
      columnsAddedLater: {
        'plain_source',
        'plain_user_edited_at',
        'plain_updated_at',
        'plain_confidence',
        'synced_source',
        'synced_user_edited_at',
        'synced_updated_at',
        'synced_confidence',
        'offset_ms',
        'offset_user_edited_at',
        'provider',
        'provider_ref',
        'provider_licence',
        'language',
      },
    ),

    // Listening history and analytics.
    BackupTableCoverage(
      table: DatabaseTables.playbackSessions,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.playbackListeningSegments,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.qualifiedPlays,
      policy: BackupTablePolicy.portableData,
    ),

    // Historical charts.
    BackupTableCoverage(
      table: DatabaseTables.chartSnapshots,
      policy: BackupTablePolicy.portableData,
      // Where each week came from (database version 46); weeks in older
      // backups restore as unknown.
      columnsAddedLater: {'provenance'},
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartEntries,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartMomentEvents,
      policy: BackupTablePolicy.portableData,
    ),

    // Playlists.
    BackupTableCoverage(
      table: DatabaseTables.playlists,
      policy: BackupTablePolicy.portableData,
    ),
    BackupTableCoverage(
      table: DatabaseTables.playlistItems,
      policy: BackupTablePolicy.portableData,
    ),

    // Device-specific information.
    BackupTableCoverage(
      table: DatabaseTables.mediaFileBindings,
      policy: BackupTablePolicy.deviceLocal,
    ),
    BackupTableCoverage(
      table: DatabaseTables.importBatches,
      policy: BackupTablePolicy.deviceLocal,
    ),
    BackupTableCoverage(
      table: DatabaseTables.importSources,
      policy: BackupTablePolicy.deviceLocal,
    ),
    BackupTableCoverage(
      table: DatabaseTables.songImportReviews,
      policy: BackupTablePolicy.deviceLocal,
    ),
    // User-made organization and crop positions. Portable, but backups made
    // before they were included restore without them.
    BackupTableCoverage(
      table: DatabaseTables.albumReleaseClassifications,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
      // Release formats (database version 38), Live (version 40) and
      // Leaked (version 41).
      columnsAddedLater: {
        'format',
        'format_authority',
        'format_source_reference',
        'live',
        'live_authority',
        'live_source_reference',
        'leaked',
      },
    ),
    BackupTableCoverage(
      table: DatabaseTables.artistProjectAssignments,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.artworkCrops,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // Disc names (database version 45). Backups made before restore
    // without them.
    BackupTableCoverage(
      table: DatabaseTables.albumEditionDiscLabels,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // Singles' own release dates and covers (database version 47). Backups
    // made before restore without them.
    BackupTableCoverage(
      table: DatabaseTables.songSinglePresentations,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // Published new-release debut stories (database version 48). Backups
    // made before restore without them.
    BackupTableCoverage(
      table: DatabaseTables.newReleaseDebutPublications,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // The Sonus Cover Archive's finalized weekly issues (database version
    // 49). Backups made before restore without them.
    BackupTableCoverage(
      table: DatabaseTables.magazineCoverIssues,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // The Sonus 100's recorded weeks and the chart correction ledger
    // (database version 50). Backups made before restore without them; a
    // restore without the ledger clears it (the restored plays predate
    // every correction).
    BackupTableCoverage(
      table: DatabaseTables.sonus100WeekSnapshots,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.sonus100WeekEntries,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartCorrections,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
      // CHART-ADMIN PHASE 2 (database version 53): when an entry
      // reached this device. Older backups restore it as null (arrived
      // when made).
      columnsAddedLater: {'received_at_utc'},
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartCorrectionPlays,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // CHART-ADMIN PHASE 2 (database version 53): the correction
    // effects, their marks and the audit standings. Backups made before
    // restore without them: the effects are worked out again from the
    // restored ledger; a standing not in the backup is not recorded.
    BackupTableCoverage(
      table: DatabaseTables.chartCorrectionEffects,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartCorrectionEffectMarks,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartAuditStandings,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // Sonus App Update 1.6 (database version 54): Living Playlist
    // definitions, hand exclusions, vinyl sleeve presentations and the
    // published chart forecast editions. Backups made before restore
    // without them (this device keeps its own).
    BackupTableCoverage(
      table: DatabaseTables.livingPlaylists,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.playlistExclusions,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.playlistPresentations,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartForecastSnapshots,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.chartForecastEntries,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.editorialPosts,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // Profile Title Typography (database version 51): hero title styles and
    // the fonts and wordmarks the listener imported (their files travel in
    // the backup's typography/ folder). Local only, never synced. Backups
    // made before restore without them (this device keeps its own).
    BackupTableCoverage(
      table: DatabaseTables.typographyAssets,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.entityTitleStyles,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // Stage 2 (database version 52; 51 on its own branch): where each
    // Moments rule started and the words each published story was first
    // told with, so a restore onto a new install tells every story as it
    // was. Backups made before restore without them (the install keeps its
    // own starts).
    BackupTableCoverage(
      table: DatabaseTables.momentRuleStarts,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.momentStoryWordings,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    // Sonus App Update 1.7 Audio Lab, S1 (database version 56): Audio Edits
    // and Song Highlights. Local only, never synced in 1.7. Backups made
    // before restore without them (this device keeps its own).
    BackupTableCoverage(
      table: DatabaseTables.audioEdits,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),
    BackupTableCoverage(
      table: DatabaseTables.songMarks,
      policy: BackupTablePolicy.portableData,
      requiredInEveryBackup: false,
    ),

    // Never restore as another device's active sync/ownership state.
    BackupTableCoverage(
      table: DatabaseTables.syncState,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: DatabaseTables.syncOutbox,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: DatabaseTables.localAccountBinding,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: DatabaseTables.cloudArchiveState,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: SyncSchema.cloudRevisionBaselinesTable,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: SyncSchema.artistWriteJournalTable,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: SyncSchema.artistDependencyJournalTable,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: SyncSchema.inboundDeferredRecordsTable,
      policy: BackupTablePolicy.internalState,
    ),
    BackupTableCoverage(
      table: SyncSchema.outboundConflictsTable,
      policy: BackupTablePolicy.internalState,
    ),

    // App Update 1.2. The ledger and journal stay on the device through a
    // restore, so an older backup cannot bring back what was deleted here,
    // and recalculated chart weeks never publish new stories.
    BackupTableCoverage(
      table: DatabaseTables.libraryDeletionLedger,
      policy: BackupTablePolicy.deviceLocal,
    ),
    BackupTableCoverage(
      table: DatabaseTables.libraryDeletionJournal,
      policy: BackupTablePolicy.deviceLocal,
    ),
    // The audio of permanently deleted files (database version 43).
    BackupTableCoverage(
      table: DatabaseTables.deletedAudioSignatures,
      policy: BackupTablePolicy.deviceLocal,
    ),
    // App Update 1.7 (version 55): the audio analysis cache. Derived from
    // the audio on this device and rebuilt by analysing it again, so it is
    // never backed up, and a restore leaves it as it is.
    BackupTableCoverage(
      table: DatabaseTables.audioAnalysis,
      policy: BackupTablePolicy.deviceLocal,
    ),
    // Sonus 1.7 AutoLyrics, AL1 (version 57): what AutoLyrics found and did
    // on this device. Never backed up, and a restore leaves it as it is,
    // like the generated text it describes (owner decision O5).
    BackupTableCoverage(
      table: DatabaseTables.autoLyricsStatus,
      policy: BackupTablePolicy.deviceLocal,
    ),
    // Sonus 1.7 D3 (version 58): how listening sessions ended while a
    // transition setting was on. Diagnostics of this device's engine, never
    // backed up (owner decision Q4, 2026-12-15). A restore replaces the
    // listening history, and records of replaced sessions go with them
    // (ON DELETE CASCADE).
    BackupTableCoverage(
      table: DatabaseTables.playbackSessionEndings,
      policy: BackupTablePolicy.deviceLocal,
    ),
    // When this database's chart history began (version 46): internal
    // bookkeeping, never described to users and never taken from a backup
    // (a restore starts it again at the restore). Not sync state, so it is
    // not in RecoveryFingerprintService.syncStateTables.
    BackupTableCoverage(
      table: DatabaseTables.chartHistoryOrigin,
      policy: BackupTablePolicy.internalState,
    ),
    // When the Sonus Cover Archive began and the latest week it decided
    // (version 49): internal bookkeeping, never taken from a backup and
    // kept through a restore, so a restore never makes the archive decide
    // a week again from different data.
    BackupTableCoverage(
      table: DatabaseTables.magazineCoverArchiveState,
      policy: BackupTablePolicy.internalState,
    ),
    // When the Sonus 100's history began and the latest week it recorded
    // (version 50): kept through a restore, so a restore never makes a
    // week be recorded again from different data.
    BackupTableCoverage(
      table: DatabaseTables.sonus100HistoryState,
      policy: BackupTablePolicy.internalState,
    ),
  ];

  static List<BackupTableCoverage> get portableTables =>
      List.unmodifiable(tables.where((entry) => entry.isPortable));

  /// Portable tables every restorable backup must contain.
  static Set<String> get requiredPortableTableNames => {
    for (final entry in portableTables)
      if (entry.requiredInEveryBackup) entry.table,
  };

  static Set<String> get portableTableNames => {
    for (final entry in portableTables) entry.table,
  };

  /// Whether [names] is a valid set of backed-up tables: every required
  /// table, any optional ones, and nothing else.
  static bool isValidBackupTableSet(Set<String> names) =>
      names.containsAll(requiredPortableTableNames) &&
      portableTableNames.containsAll(names);
}

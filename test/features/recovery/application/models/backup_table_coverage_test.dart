import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/sync_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_fingerprint_service.dart';

void main() {
  test('every declared table appears exactly once', () {
    final tables = BackupCoverageContract.tables;
    final names = tables.map((entry) => entry.table).toSet();

    expect(tables.length, 65);
    expect(names.length, tables.length);
    expect(names.every((name) => name.trim().isNotEmpty), isTrue);
  });

  test('preserves the complete portable data categories', () {
    final names = BackupCoverageContract.portableTables
        .map((entry) => entry.table)
        .toSet();

    expect(names.length, 43);

    expect(
      names,
      containsAll([
        DatabaseTables.artists,
        DatabaseTables.albums,
        DatabaseTables.albumEditions,
        DatabaseTables.albumEditionTracks,
        DatabaseTables.songs,
        DatabaseTables.songArtistCredits,
        DatabaseTables.artworkAssets,
        DatabaseTables.metadataFieldStates,
        DatabaseTables.trackLyrics,
        DatabaseTables.playbackSessions,
        DatabaseTables.playbackListeningSegments,
        DatabaseTables.qualifiedPlays,
        DatabaseTables.chartSnapshots,
        DatabaseTables.chartEntries,
        DatabaseTables.chartMomentEvents,
        DatabaseTables.playlists,
        DatabaseTables.playlistItems,
        // User-made organization and crop positions (post-SN-45).
        DatabaseTables.albumReleaseClassifications,
        DatabaseTables.artistProjectAssignments,
        DatabaseTables.artworkCrops,
        // Singles' own dates and covers (App Update 1.3, version 47).
        DatabaseTables.songSinglePresentations,
        // Published new-release debut stories (App Update 1.3, version 48).
        DatabaseTables.newReleaseDebutPublications,
        // The Sonus Cover Archive (App Update 1.4, version 49).
        DatabaseTables.magazineCoverIssues,
        // The Sonus 100's weeks and the chart corrections (App Update 1.5,
        // version 50).
        DatabaseTables.sonus100WeekSnapshots,
        DatabaseTables.sonus100WeekEntries,
        DatabaseTables.chartCorrections,
        DatabaseTables.chartCorrectionPlays,
        // Profile Title Typography (version 51).
        DatabaseTables.typographyAssets,
        DatabaseTables.entityTitleStyles,
        // The Moments starts and published wording (Stage 2, version 52).
        DatabaseTables.momentRuleStarts,
        DatabaseTables.momentStoryWordings,
        // Chart Administration Phase 2 (version 53, proposed).
        DatabaseTables.chartCorrectionEffects,
        DatabaseTables.chartCorrectionEffectMarks,
        DatabaseTables.chartAuditStandings,
        // App Update 1.6 (version 54): Living Playlists, sleeves,
        // exclusions, chart forecasts and Sonus Base posts.
        DatabaseTables.livingPlaylists,
        DatabaseTables.playlistExclusions,
        DatabaseTables.playlistPresentations,
        DatabaseTables.chartForecastSnapshots,
        DatabaseTables.chartForecastEntries,
        DatabaseTables.editorialPosts,
        // App Update 1.7 S1 (version 56): Audio Edits and Song Highlights.
        DatabaseTables.audioEdits,
        DatabaseTables.songMarks,
      ]),
    );
  });

  test('only the newest portable tables may be missing from a backup', () {
    expect(
      BackupCoverageContract.portableTableNames.difference(
        BackupCoverageContract.requiredPortableTableNames,
      ),
      {
        DatabaseTables.albumReleaseClassifications,
        DatabaseTables.artistProjectAssignments,
        DatabaseTables.artworkCrops,
        DatabaseTables.albumEditionDiscLabels,
        DatabaseTables.songSinglePresentations,
        DatabaseTables.newReleaseDebutPublications,
        DatabaseTables.magazineCoverIssues,
        // The Sonus 100's weeks and the chart corrections (App Update 1.5,
        // version 50).
        DatabaseTables.sonus100WeekSnapshots,
        DatabaseTables.sonus100WeekEntries,
        DatabaseTables.chartCorrections,
        DatabaseTables.chartCorrectionPlays,
        // Profile Title Typography (version 51).
        DatabaseTables.typographyAssets,
        DatabaseTables.entityTitleStyles,
        // The Moments starts and published wording (Stage 2, version 52).
        DatabaseTables.momentRuleStarts,
        DatabaseTables.momentStoryWordings,
        // Chart Administration Phase 2 (version 53, proposed).
        DatabaseTables.chartCorrectionEffects,
        DatabaseTables.chartCorrectionEffectMarks,
        DatabaseTables.chartAuditStandings,
        // App Update 1.6 (version 54): Living Playlists, sleeves,
        // exclusions, chart forecasts and Sonus Base posts.
        DatabaseTables.livingPlaylists,
        DatabaseTables.playlistExclusions,
        DatabaseTables.playlistPresentations,
        DatabaseTables.chartForecastSnapshots,
        DatabaseTables.chartForecastEntries,
        DatabaseTables.editorialPosts,
        // App Update 1.7 S1 (version 56): Audio Edits and Song Highlights.
        DatabaseTables.audioEdits,
        DatabaseTables.songMarks,
      },
    );
    expect(
      BackupCoverageContract.isValidBackupTableSet(
        BackupCoverageContract.requiredPortableTableNames,
      ),
      isTrue,
      reason: 'an older backup',
    );
    expect(
      BackupCoverageContract.isValidBackupTableSet({
        ...BackupCoverageContract.portableTableNames,
        DatabaseTables.syncOutbox,
      }),
      isFalse,
      reason: 'never a sync table',
    );
    expect(
      BackupCoverageContract.isValidBackupTableSet(
        BackupCoverageContract.requiredPortableTableNames.difference({
          DatabaseTables.songs,
        }),
      ),
      isFalse,
      reason: 'never without a required table',
    );
  });

  test('does not treat device-local paths as portable data', () {
    final local = BackupCoverageContract.tables
        .where((entry) => entry.policy == BackupTablePolicy.deviceLocal)
        .map((entry) => entry.table)
        .toSet();

    expect(local, {
      DatabaseTables.mediaFileBindings,
      DatabaseTables.importSources,
      DatabaseTables.importBatches,
      DatabaseTables.songImportReviews,
      DatabaseTables.libraryDeletionLedger,
      DatabaseTables.libraryDeletionJournal,
      DatabaseTables.deletedAudioSignatures,
      DatabaseTables.audioAnalysis,
      DatabaseTables.autoLyricsStatus,
      DatabaseTables.playbackSessionEndings,
    });
  });

  test('protects sync and ownership state from direct restoration', () {
    final internal = BackupCoverageContract.tables
        .where((entry) => entry.policy == BackupTablePolicy.internalState)
        .map((entry) => entry.table)
        .toSet();

    expect(internal.length, 12);
    expect(internal, contains(DatabaseTables.sonus100HistoryState));
    expect(internal, contains(DatabaseTables.chartHistoryOrigin));
    expect(internal, contains(DatabaseTables.magazineCoverArchiveState));
    expect(internal, contains(DatabaseTables.syncState));
    expect(internal, contains(DatabaseTables.syncOutbox));
    expect(internal, contains(DatabaseTables.localAccountBinding));
    expect(internal, contains(SyncSchema.cloudRevisionBaselinesTable));
    expect(internal, contains(SyncSchema.artistWriteJournalTable));
    expect(internal, contains(SyncSchema.artistDependencyJournalTable));
    expect(internal, contains(SyncSchema.inboundDeferredRecordsTable));
    expect(internal, contains(SyncSchema.outboundConflictsTable));
    expect(internal, contains(DatabaseTables.cloudArchiveState));
  });

  test('every internal sync table is watched as sync state', () {
    final internal =
        BackupCoverageContract.tables
            .where((entry) => entry.policy == BackupTablePolicy.internalState)
            .map((entry) => entry.table)
            .toSet()
          // The chart history origin (version 46) is internal but not sync
          // state: a restore resets it, which must never read as a change of
          // sync state or as a cloud association.
          ..remove(DatabaseTables.chartHistoryOrigin)
          // Likewise the Cover Archive's bookkeeping (version 49).
          ..remove(DatabaseTables.magazineCoverArchiveState)
          // And the Sonus 100's history bookkeeping (version 50).
          ..remove(DatabaseTables.sonus100HistoryState);

    // Restore change detection and the post-restore sync assessment both
    // rely on this list; an internal table missing here goes unnoticed.
    expect(RecoveryFingerprintService.syncStateTables.toSet(), internal);
  });

  test('coverage collections cannot be modified', () {
    expect(
      () => BackupCoverageContract.portableTables.clear(),
      throwsUnsupportedError,
    );
  });
}

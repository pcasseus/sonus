import '../../../../core/database/database_tables.dart';
import '../../../recovery/application/models/backup_table_coverage.dart';
import '../../../sync/domain/models/cloud_archive_record.dart';
import '../../../sync/domain/models/sync_data_contract.dart';

/// Plain-language descriptions of where each kind of Sonus data lives,
/// derived from the real sync and backup contracts so Settings never claims
/// more (or less) than the app actually does.
abstract final class SettingsDataCoverage {
  /// What cloud sync uploads to the signed-in account: the library tables
  /// and the cloud archive's kinds (App Update 1.1 onwards; corrected in
  /// EXPR-1.5-FINAL-POLISH, when Settings still said history, playlists
  /// and lyrics were never synced).
  static List<String> get cloudSynced {
    final labels = <String>[
      for (final entity in SyncDataContract.cloudEntities) _cloudLabel(entity),
    ];
    for (final kind in CloudArchiveKind.values) {
      if (needsCloudSupport.contains(kind)) continue;
      final label = _archiveLabel(kind);
      if (!labels.contains(label)) labels.add(label);
    }
    return labels;
  }

  /// Archive kinds the server must announce before Sonus sends them.
  static const Set<CloudArchiveKind> needsCloudSupport = {
    // CHART-ADMIN PHASE 3: a correction travels with its effects and
    // standing, all three only with chart_corrections_v2.
    CloudArchiveKind.chartCorrection,
    CloudArchiveKind.chartCorrectionEffect,
    CloudArchiveKind.chartAuditStanding,
  };

  /// What syncs only once the account's cloud supports it; until then it
  /// stays on this device and in its backups.
  static List<String> get syncedWhenCloudSupports => [
    ...{
      for (final kind in CloudArchiveKind.values)
        if (needsCloudSupport.contains(kind)) _archiveLabel(kind),
    },
  ];

  /// Data cloud sync deliberately keeps on this device.
  static List<String> get syncKeepsOnDevice => [
    for (final entity in SyncDataContract.deviceLocalEntities)
      _deviceLocalLabel(entity),
  ];

  /// Data cloud sync never sends. Backups still include everything here
  /// except preferences. Metadata authority is not listed: it travels inside
  /// each synced artist, album, edition and song. Lifetime standings are
  /// worked out on each device from the synced listening history.
  static const List<String> neverSynced = [
    'Weekly charts and their stories',
    "The Sonus 100's recorded weeks",
    'Sonus Cover Archive',
    // Profile Title Typography: kept on this device and in local backups.
    'Title styles, fonts and wordmarks',
    // App Update 1.7 S1: kept on this device and in local backups
    // (wording pending owner review).
    'Song Highlights and Audio Edits',
    'Appearance and playback preferences',
  ];

  /// What a Sonus backup preserves, grouped for people rather than tables.
  static List<String> get inBackups =>
      _labelsFor(BackupTablePolicy.portableData);

  /// What a backup leaves out because it only makes sense on this device.
  static List<String> get notInBackups => [
    ..._labelsFor(BackupTablePolicy.deviceLocal),
    'Audio files',
    'Appearance and playback preferences',
  ];

  /// The category each backed-up or device-local table is described as.
  /// Internal sync and ownership tables are never described to users.
  static const Map<String, String> backupTableLabels = {
    DatabaseTables.artists: 'Artists, albums, editions and songs',
    DatabaseTables.albums: 'Artists, albums, editions and songs',
    DatabaseTables.albumEditions: 'Artists, albums, editions and songs',
    DatabaseTables.albumEditionTracks: 'Artists, albums, editions and songs',
    DatabaseTables.songs: 'Artists, albums, editions and songs',
    DatabaseTables.songArtistCredits: 'Artists, albums, editions and songs',
    DatabaseTables.artworkAssets: 'Artwork you added or chose',
    DatabaseTables.metadataFieldStates:
        'Metadata authority and review decisions',
    DatabaseTables.trackLyrics: 'Lyrics',
    DatabaseTables.playbackSessions: 'Listening history and qualified streams',
    DatabaseTables.playbackListeningSegments:
        'Listening history and qualified streams',
    DatabaseTables.qualifiedPlays: 'Listening history and qualified streams',
    DatabaseTables.chartSnapshots: 'Personal charts and chart moments',
    DatabaseTables.chartEntries: 'Personal charts and chart moments',
    DatabaseTables.chartMomentEvents: 'Personal charts and chart moments',
    // App Update 1.3: published new-release stories are chart moments.
    DatabaseTables.newReleaseDebutPublications:
        'Personal charts and chart moments',
    // App Update 1.4: the weekly Artist covers (awaiting wording review).
    DatabaseTables.magazineCoverIssues: 'Sonus Cover Archive',
    // App Update 1.5 (B7): the Sonus 100's weeks and chart corrections.
    DatabaseTables.sonus100WeekSnapshots: 'Personal charts and chart moments',
    DatabaseTables.sonus100WeekEntries: 'Personal charts and chart moments',
    DatabaseTables.chartCorrections: 'Chart corrections',
    DatabaseTables.chartCorrectionPlays: 'Chart corrections',
    DatabaseTables.chartCorrectionEffects: 'Chart corrections',
    DatabaseTables.chartCorrectionEffectMarks: 'Chart corrections',
    DatabaseTables.chartAuditStandings: 'Chart corrections',
    // Profile Title Typography (database version 51; wording for review).
    DatabaseTables.entityTitleStyles: 'Title styles, fonts and wordmarks',
    DatabaseTables.typographyAssets: 'Title styles, fonts and wordmarks',
    // Stage 2 (database version 52): Moments starting points and published
    // wording.
    DatabaseTables.momentRuleStarts: 'Personal charts and chart moments',
    DatabaseTables.momentStoryWordings: 'Personal charts and chart moments',
    DatabaseTables.playlists: 'Playlists',
    DatabaseTables.playlistItems: 'Playlists',
    // Sonus App Update 1.6 (database version 54).
    DatabaseTables.livingPlaylists: 'Playlists',
    DatabaseTables.playlistExclusions: 'Playlists',
    DatabaseTables.playlistPresentations: 'Playlists',
    DatabaseTables.chartForecastSnapshots: 'Personal charts and chart moments',
    DatabaseTables.chartForecastEntries: 'Personal charts and chart moments',
    DatabaseTables.editorialPosts: 'Personal charts and chart moments',
    // App Update 1.7 S1 (database version 56; wording pending owner
    // review, D2 names).
    DatabaseTables.audioEdits: 'Song Highlights and Audio Edits',
    DatabaseTables.songMarks: 'Song Highlights and Audio Edits',
    DatabaseTables.mediaFileBindings:
        'Locations of your audio files on this device',
    DatabaseTables.importBatches: 'Import history and music folders',
    DatabaseTables.importSources: 'Import history and music folders',
    DatabaseTables.songImportReviews: 'Pending import reviews',
    // App Update 1.2 (wording approved 2026-11-07).
    DatabaseTables.libraryDeletionLedger:
        'What you permanently deleted, so it never comes back',
    DatabaseTables.libraryDeletionJournal:
        'What you permanently deleted, so it never comes back',
    // BUG-09: the same approved label; it is part of the same record.
    DatabaseTables.deletedAudioSignatures:
        'What you permanently deleted, so it never comes back',
    // App Update 1.7 F1-1: wording approved by the owner (2026-12-13).
    DatabaseTables.audioAnalysis:
        'Audio analysis of your music (loudness, silence and waveforms)',
    // Sonus 1.7 AutoLyrics AL1: proposed wording, pending owner approval.
    // Generated lyrics stay on this device too (O5).
    DatabaseTables.autoLyricsStatus: 'Generated lyrics and their status',
    // Sonus 1.7 D3: proposed wording, pending owner review.
    DatabaseTables.playbackSessionEndings:
        'How songs ended while crossfade, Fusion or skip silence was on',
    DatabaseTables.albumReleaseClassifications:
        'Soundtrack and collaborator organization',
    DatabaseTables.artistProjectAssignments:
        'Soundtrack and collaborator organization',
    DatabaseTables.artworkCrops: 'How covers and artist photos are cropped',
    DatabaseTables.albumEditionDiscLabels: 'Disc names',
    DatabaseTables.songSinglePresentations: 'Single dates and covers',
  };

  static List<String> _labelsFor(BackupTablePolicy policy) {
    final labels = <String>[];

    for (final entry in BackupCoverageContract.tables) {
      if (entry.policy != policy) {
        continue;
      }

      final label = backupTableLabels[entry.table];
      if (label != null && !labels.contains(label)) {
        labels.add(label);
      }
    }

    return labels;
  }

  static String _cloudLabel(CloudDataEntity entity) => switch (entity) {
    CloudDataEntity.artist => 'Artists',
    CloudDataEntity.album => 'Albums',
    CloudDataEntity.albumEdition => 'Album editions',
    CloudDataEntity.song => 'Songs',
    CloudDataEntity.artworkAsset => 'Artwork',
  };

  static String _archiveLabel(CloudArchiveKind kind) => switch (kind) {
    CloudArchiveKind.playlist => 'Playlists',
    CloudArchiveKind.listeningSession =>
      'Listening history and qualified streams',
    CloudArchiveKind.lyrics => 'Lyrics',
    CloudArchiveKind.artworkCrop => 'How covers and artist photos are cropped',
    CloudArchiveKind.releaseClassification ||
    CloudArchiveKind.projectAssignment =>
      'Soundtrack and collaborator organization',
    // Stage 2: stored Moments, their starts and their words are the same
    // Moments to the listener (no new wording).
    CloudArchiveKind.allTimeMoment ||
    CloudArchiveKind.momentEvent ||
    CloudArchiveKind.momentRuleStart ||
    CloudArchiveKind.momentWording => 'Sonus 100 Moments',
    CloudArchiveKind.libraryDeletion =>
      'What you permanently deleted, so it never comes back',
    // CHART-ADMIN PHASE 3: what each correction did, kept with it (no new
    // wording).
    CloudArchiveKind.chartCorrection ||
    CloudArchiveKind.chartCorrectionEffect ||
    CloudArchiveKind.chartAuditStanding => 'Chart corrections',
    // App Update 1.6.
    CloudArchiveKind.livingPlaylist ||
    CloudArchiveKind.playlistPresentation ||
    CloudArchiveKind.playlistExclusions => 'Playlists',
    CloudArchiveKind.editorialPost => 'Sonus 100 Moments',
  };

  static String _deviceLocalLabel(DeviceLocalDataEntity entity) =>
      switch (entity) {
        DeviceLocalDataEntity.mediaFileBinding =>
          'Locations of your audio files',
        DeviceLocalDataEntity.importBatch => 'Import history',
      };
}

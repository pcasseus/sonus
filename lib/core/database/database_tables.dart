abstract final class DatabaseTables {
  static const String artists = 'artists';
  static const String albums = 'albums';
  static const String albumEditions = 'album_editions';
  static const String albumEditionTracks = 'album_edition_tracks';
  static const String albumEditionDiscLabels = 'album_edition_disc_labels';
  static const String songSinglePresentations = 'song_single_presentations';
  static const String songs = 'songs';
  static const String songArtistCredits = 'song_artist_credits';
  static const String mediaFileBindings = 'media_file_bindings';
  static const String importBatches = 'import_batches';
  static const String importSources = 'import_sources';
  static const String songImportReviews = 'song_import_reviews';
  static const String trackLyrics = 'track_lyrics';
  static const String artworkAssets = 'artwork_assets';
  static const String metadataFieldStates = 'metadata_field_states';
  static const String albumReleaseClassifications =
      'album_release_classifications';
  static const String artistProjectAssignments = 'artist_project_assignments';
  static const String artworkCrops = 'artwork_crops';

  static const String playbackSessions = 'playback_sessions';
  static const String playbackListeningSegments = 'playback_listening_segments';
  static const String qualifiedPlays = 'qualified_plays';

  // Sonus 1.7 D3 (database version 58): how each listening session ended
  // when a transition setting was on. Device-local: never backed up or
  // synced in 1.7.
  static const String playbackSessionEndings = 'playback_session_endings';

  static const String chartSnapshots = 'chart_snapshots';
  static const String chartEntries = 'chart_entries';
  static const String chartMomentEvents = 'chart_moment_events';
  static const String chartHistoryOrigin = 'chart_history_origin';
  static const String newReleaseDebutPublications =
      'new_release_debut_publications';

  // The Sonus Cover Archive (App Update 1.4, database version 49).
  static const String magazineCoverIssues = 'magazine_cover_issues';
  static const String magazineCoverArchiveState =
      'magazine_cover_archive_state';

  // The lifetime Sonus 100's recorded weeks and the chart correction
  // ledger (App Update 1.5 Expression B7, database version 50).
  static const String sonus100WeekSnapshots = 'sonus100_week_snapshots';
  static const String sonus100WeekEntries = 'sonus100_week_entries';
  static const String sonus100HistoryState = 'sonus100_history_state';
  static const String chartCorrections = 'chart_corrections';
  static const String chartCorrectionPlays = 'chart_correction_plays';

  // CHART-ADMIN PHASE 2 (local schema v53): what each correction
  // did to the published Moments, which entries have been worked out, and
  // the standing the review showed.
  static const String chartCorrectionEffects = 'chart_correction_effects';
  static const String chartCorrectionEffectMarks =
      'chart_correction_effect_marks';
  static const String chartAuditStandings = 'chart_audit_standings';

  // Profile Title Typography (App Update 1.5 refinement, database version
  // 51): per-entity hero title styles and the fonts and PNG wordmarks the
  // listener imported. Local only: never synced.
  static const String entityTitleStyles = 'entity_title_styles';
  static const String typographyAssets = 'typography_assets';
  // Moments starting points and published wording (Stage 2, database
  // version 52; version 51 on its own branch).
  static const String momentRuleStarts = 'moment_rule_starts';
  static const String momentStoryWordings = 'moment_story_wordings';

  // Sonus App Update 1.6 (Intelligence, Playlists & Records, database
  // version 54): Living Playlists, hand exclusions, vinyl sleeve
  // presentations and the published chart forecast editions.
  static const String livingPlaylists = 'living_playlists';
  static const String playlistExclusions = 'playlist_exclusions';
  static const String playlistPresentations = 'playlist_presentations';
  static const String chartForecastSnapshots = 'chart_forecast_snapshots';
  static const String chartForecastEntries = 'chart_forecast_entries';
  static const String editorialPosts = 'editorial_posts';

  // Sonus App Update 1.7 Audio Lab, F1-1 (database version 55): the
  // device-local analysis cache, keyed by audio content.
  static const String audioAnalysis = 'audio_analysis';

  // Sonus App Update 1.7 Audio Lab, S1 (database version 56): Audio Edits
  // and Song Highlights (D2 names). Portable in local backups, never synced.
  static const String audioEdits = 'audio_edits';
  static const String songMarks = 'song_marks';

  // Sonus 1.7 AutoLyrics, AL1 (database version 57): the device-local
  // AutoLyrics status per song. Never backed up or synced.
  static const String autoLyricsStatus = 'auto_lyrics_status';

  static const String playlists = 'playlists';
  static const String playlistItems = 'playlist_items';

  static const String syncState = 'sync_state';
  static const String syncOutbox = 'sync_outbox';
  static const String localAccountBinding = 'local_account_binding';
  static const String cloudArchiveState = 'cloud_archive_state';

  static const String libraryDeletionLedger = 'library_deletion_ledger';
  static const String libraryDeletionJournal = 'library_deletion_journal';
  static const String deletedAudioSignatures = 'deleted_audio_signatures';
}

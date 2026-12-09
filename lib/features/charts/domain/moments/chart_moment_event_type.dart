enum ChartMomentEventType {
  // Rank state.
  rankRise,
  rankFall,
  rankSame,

  // Chart lifecycle.
  debut,
  reentry,
  chartExit,

  // Peak behavior.
  newPeak,
  peakMatch,

  // Tier behavior.
  firstThresholdEntry,
  thresholdReturn,
  thresholdExit,

  // Number-one behavior.
  firstNumberOne,
  returnToNumberOne,
  losesNumberOne,

  // Longevity.
  consecutiveWeeksMilestone,
  totalWeeksMilestone,
  consecutiveThresholdWeeksMilestone,
  totalThresholdWeeksMilestone,

  // Listening milestones.
  lifetimeStreamMilestone,

  // Artist/catalog accomplishments.
  artistFirstThresholdSong,
  artistFirstThresholdAlbum,
  artistNthThresholdSong,
  artistNthThresholdAlbum,
  artistHighestChartingSong,
  artistHighestChartingAlbum,
  artistFirstNumberOneSong,
  artistFirstNumberOneAlbum,
  artistNthNumberOneSong,
  artistNthNumberOneAlbum,

  // Rich artist/catalog accomplishments.
  artistReturnsToNumberOneSong,
  artistReturnsToNumberOneAlbum,
  artistSimultaneousThresholdSongs,
  artistSimultaneousThresholdAlbums,

  // Artist ranking (SN-45): from the same qualified plays, with each play
  // counted once for the artist it is attributed to.

  /// The artist becomes the most-streamed artist, passing the previous
  /// leader (the related entity).
  artistBecomesTopArtist,

  /// The artist's qualified plays reach a milestone.
  artistStreamMilestone,

  // Compatibility (App Update 1.1): stored event types are read by name,
  // and Sonus 1.0 fails to load Moments on a name it does not know. Never
  // add a type here without a plan for older builds; App Update 1.1 adds
  // none (a daily #1 hold is a [rankSame] event, see
  // ChartMomentEvent.isDailyNumberOneHold).
  //
  // App Update 1.5 (owner approval 2026-12-09) adds the three milestone
  // record types below. The plan for older builds: App Update 1.1 and
  // later skip a type they do not know (ChartMomentEventRowMapper
  // .tryFromRow); Sonus 1.0 never sees one, because these rows stay on the
  // device and are never uploaded to the cloud archive
  // (MilestoneRecordFact.localOnlyTypes, SqliteCloudArchiveStore.collect).
  // Their fields are read by MilestoneRecordFact.

  /// A track of an album edition (or of a Deluxe edition's exclusive
  /// tracks) reaching a stream milestone: the set's 1st, 2nd, … track to
  /// get there, never its final one.
  editionTrackMilestone,

  /// The final track of an album edition (or of its exclusive tracks)
  /// reaching a stream milestone: every track of the set has now reached
  /// it.
  editionComplete,

  /// A song setting or breaking its artist's fastest-to-threshold record.
  artistFastestToStreams,
}

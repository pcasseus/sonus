/// Sonus 1.7 AutoLyrics: the run budget and cool-down that bound every
/// AutoLyrics job (D6-A, AL0 §8.2; required by the owner before automatic
/// background transcription is enabled in production).
///
/// The defaults are deliberately conservative engineering values. They are
/// provisional until the device benchmark (AL0 §9) measures real run times
/// and heat on the phone; nothing here has been verified on a device.
library;

class AutoLyricsWorkBudget {
  const AutoLyricsWorkBudget({
    this.perSong = const Duration(minutes: 5),
    this.cooldown = const Duration(minutes: 2),
    this.cooldownAfterTimeLimit = const Duration(minutes: 15),
  });

  /// No limit and no rest: for tests that are not about the budget only.
  static const AutoLyricsWorkBudget unlimitedForTesting = AutoLyricsWorkBudget(
    perSong: Duration(days: 365),
    cooldown: Duration.zero,
    cooldownAfterTimeLimit: Duration.zero,
  );

  /// The longest one run of one song may take (wall time, from the moment
  /// its job starts). When it is used up the job is asked to stop at its
  /// next step, the engine through `AsrRequest.shouldStop`; nothing it
  /// made is stored. The song is recorded once with the retryable reason
  /// `timeLimit` (not a transcription failure), never retried
  /// automatically, and queued again only at the listener's request.
  final Duration perSong;

  /// The rest after any job that ran, before the next song starts, so the
  /// device can cool between songs.
  final Duration cooldown;

  /// The longer rest after a song used up its whole budget.
  final Duration cooldownAfterTimeLimit;
}

/// Sonus 1.7 AutoLyrics AL5: every user-visible string of AutoLyrics.
///
/// **Approved** (owner, 2026-12-15): `SONUS_1_7_DECISIONS_D3_A6_AL5.md`
/// §3.2–§3.3 with the §7.4 revisions, used verbatim. **New wording for
/// owner review** is marked; it is listed in
/// `docs/sonus-1.7/SONUS_1_7_AUTOLYRICS_AL5.md`.
library;

import '../../../../../core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import '../../../../../core/lyrics/auto_lyrics/engine/asr_model_store.dart';
import '../../../../../core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';

abstract final class AutoLyricsWording {
  // Lyrics page states (approved, §3.2).
  static const generatingTitle = 'Generating lyrics…';
  static const generatingMessage =
      'This happens on your device and can take a few minutes.';
  static const waitingTitle = 'Waiting to generate lyrics';
  static const waitingMessage =
      'Sonus makes lyrics while your phone is charging and idle.';
  static const withheldTitle = "Couldn't make reliable lyrics for this song";
  static const withheldMessage =
      "Sonus didn't keep them because they were likely to be wrong.";

  /// §7.4 (replaces "No singing detected").
  static const instrumentalTitle = 'No sung words recognised';
  static const failedTitle = "Couldn't generate lyrics";

  // Actions (approved).
  static const cancel = 'Cancel';
  static const generateNow = 'Generate now';
  static const tryAgain = 'Try again';
  static const addLyrics = 'Add lyrics';
  static const importFromFile = 'Import from file';
  static const regenerateLyrics = 'Regenerate lyrics';
  static const regenerateTiming = 'Regenerate timing';
  static const removeTiming = 'Remove timing';
  // Confirmations name their action on the button (owner, 2026-12-15):
  // never a generic "Replace".
  static const regenerateLyricsConfirm =
      "Regenerate these lyrics? Sonus removes the generated lyrics and makes "
      "new ones. This can't be undone.";
  static const regenerateTimingConfirm =
      "Regenerate the timing? Sonus removes the generated timing and times "
      "the words again. The words aren't changed. This can't be undone.";

  // Labels (approved).
  static const aiGenerated = 'AI-generated · May contain errors';
  static const autoSynced = 'Auto-synced · Timing may be off';
  static const autoSyncedPartial = "Auto-synced · Some lines aren't timed";
  static const labelHint = 'Double tap for details';

  // The explanation sheet (approved, §3.3).
  static const aboutTitle = 'About these lyrics';
  static const aboutFirstTranscribed =
      'Sonus made these on your device using speech recognition.';
  static const aboutFirstAligned =
      'Sonus timed these lyrics on your device by listening to the song. '
      'The words are your existing lyrics; the timing can be off.';
  static const aboutRest =
      'They can contain wrong words or timing. They stay on this device and '
      "aren't included in backups or sync. If you edit them, they become "
      'your lyrics and are kept with your library.';

  // Failure reason lines (approved, §3.2 and §7.4).
  static const reasonFileUnreadable = "The song's file couldn't be read.";
  static const reasonNoRoom = "There wasn't enough room on your device.";
  static const reasonModelMissing = "The lyrics model isn't downloaded.";
  static const reasonStopped = 'Generating was stopped.';
  static const reasonGeneric = 'Something went wrong.';
  static const reasonTimeLimit = 'Generating took too long. You can try again.';
  static const reasonTooLong = 'This song is too long to generate lyrics for.';

  /// The reason line of a failed song, from its `failure_code`.
  static String failureReason(AutoLyricsStatus status) =>
      switch (status.failureCode) {
        AutoLyricsStatus.timeLimitFailureCode => reasonTimeLimit,
        AutoLyricsWorkQueue.cancelledFailureCode => reasonStopped,
        'audioTooLong' => reasonTooLong,
        'audioUnavailable' ||
        'audioUndecodable' ||
        AutoLyricsWorkQueue.noResultFailureCode => reasonFileUnreadable,
        'notEnoughSpace' => reasonNoRoom,
        'modelUnavailable' => reasonModelMissing,
        AutoLyricsWorkQueue.tooWarmFailureCode => reasonTooWarm,
        AutoLyricsWorkQueue.batterySaverFailureCode => reasonBatterySaver,
        _ => reasonGeneric,
      };

  // Generate now and the existing library (owner decisions round 2,
  // §8.2–§8.3). **New wording for owner review (round 2).**
  static const waitingForPlayback =
      "Sonus will start when the music stops, so playback isn't interrupted.";
  static const waitingForOtherSong =
      'Sonus is finishing another song first. This one is next.';
  static const waitingForRest =
      'Sonus will start after a short rest, so your phone stays cool.';
  static const waitingStarting = 'Starting…';
  static const waitingExisting =
      'This song was already in your library when AutoLyrics was turned '
      'on. Tap Generate now, or include your existing library in '
      'AutoLyrics settings.';
  static const refusedTooWarm =
      'Your phone is too warm to generate lyrics now. Try again when it has '
      'cooled down.';
  static const refusedBatterySaver =
      'Battery saver is on. Turn it off to generate lyrics now.';
  static const reasonTooWarm =
      'Generating stopped because your phone got too warm. You can try '
      'again.';
  static const reasonBatterySaver =
      'Generating stopped because battery saver came on. You can try again.';
  static const includeExistingTitle = 'Include songs already in your library';
  static const includeExistingSubtitle =
      'Songs you add after turning on AutoLyrics are always included. Turn '
      'this on to include the songs you already had too. Sonus works '
      'through them while your phone is charging and idle.';

  // Menu and confirmations. **New wording for owner review.**
  static const removeLyrics = 'Remove lyrics';
  static const removeLyricsConfirm = 'Remove these generated lyrics?';
  static const removeTimingConfirm =
      'Remove the generated timing? The words are kept.';
  static const remove = 'Remove';
  static const removeModel = 'Remove model';
  static const regenerating = 'Sonus will generate them again.';
  static const notChangedAnymore =
      "These lyrics aren't Sonus's anymore, so they weren't changed.";

  // Settings (new wording for owner review, except where noted).
  static const settingsEntryTitle = 'AutoLyrics';
  static const settingsEntrySubtitle =
      "Make lyrics on your device for songs that don't have any.";
  static const settingsPageTitle = 'AutoLyrics';
  static const switchTitle = 'Generate lyrics automatically';
  static const switchSubtitle =
      "For songs without lyrics, or without timing. Sonus works while your "
      'phone is charging and idle, one song at a time.';
  static const modelSection = 'Lyrics model';
  static const modelTitle = 'Speech recognition model';
  static const modelNotDownloaded = 'Not downloaded · about 190 MB';
  static const modelChecking = 'Checking…';
  static String modelDownloading(int percent) => 'Downloading… $percent%';
  static String modelReady(String size) => 'Downloaded · $size';
  static const modelFailed = "Couldn't download";
  static const download = 'Download';
  static const useMobileData = 'Use mobile data';
  static const notNow = 'Not now';
  static const consentTitle = 'Download the lyrics model?';
  static const consentBody =
      'AutoLyrics needs a speech recognition model, about 190 MB. Sonus '
      'downloads it once from Hugging Face, over Wi-Fi, and then it runs on '
      'your device, even offline. Your music never leaves your device. '
      'Hugging Face, which hosts the file, can see your internet address '
      'when it sends it.';
  static const removeModelTitle = 'Remove the lyrics model?';
  static const removeModelBody =
      "AutoLyrics can't make lyrics until you download it again. Lyrics "
      'already made are kept.';
  static const aboutSection = 'How it works';
  static const onDeviceTitle = 'On your device';
  static const onDeviceBody =
      'Lyrics are made on this device. Your music is never uploaded. '
      "Generated lyrics stay on this device and aren't included in backups "
      'or sync.';
  static const qualityTitle = 'Lyrics may contain errors';
  static const qualityBody =
      'Generated lyrics are marked in the lyrics view. Edit them and they '
      'become your lyrics. Lyrics from your files and your own lyrics are '
      'never replaced.';

  /// The reason a model download failed.
  static String downloadFailure(AsrModelDownloadResult? result) =>
      switch (result) {
        AsrModelDownloadResult.meteredNetwork =>
          'Connect to Wi-Fi to download the model, or use mobile data.',
        AsrModelDownloadResult.notEnoughSpace => reasonNoRoom,
        AsrModelDownloadResult.networkError =>
          "Couldn't connect. Check your connection and try again.",
        AsrModelDownloadResult.fileUnavailable =>
          "The model isn't available to download right now. Try again later.",
        AsrModelDownloadResult.serverError =>
          'The download server had a problem. Try again later.',
        AsrModelDownloadResult.integrityFailed =>
          "The downloaded file wasn't complete or correct, so it was deleted. "
              'Try again.',
        AsrModelDownloadResult.storageError =>
          "Sonus couldn't save the model on this device.",
        AsrModelDownloadResult.hostingUndecided =>
          "Downloading the model isn't available in this version.",
        AsrModelDownloadResult.installed ||
        AsrModelDownloadResult.cancelled ||
        AsrModelDownloadResult.notConsented ||
        null => reasonGeneric,
      };
}

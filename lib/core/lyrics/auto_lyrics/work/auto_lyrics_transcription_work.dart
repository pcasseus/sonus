import '../transcription/auto_lyrics_transcription_job.dart';
import 'auto_lyrics_work_queue.dart';

/// AL3 transcription as queued work: [AutoLyricsTranscriptionJob] with its
/// stop checks wired to the queue's [AutoLyricsWorkToken], so the per-song
/// time limit, cancel and stop-all reach the engine (cooperative
/// cancellation) and an interrupted run stores nothing.
class AutoLyricsTranscriptionWork implements AutoLyricsWorkJob {
  const AutoLyricsTranscriptionWork(this.job);

  final AutoLyricsTranscriptionJob job;

  @override
  Future<AutoLyricsWorkResult> run(
    String songId,
    AutoLyricsWorkToken token,
  ) async {
    final outcome = await job.run(songId, shouldStop: () => token.shouldStop);
    return switch (outcome) {
      AutoLyricsTranscriptionOutcome.engineUnavailable =>
        AutoLyricsWorkResult.unavailable,
      AutoLyricsTranscriptionOutcome.interrupted =>
        AutoLyricsWorkResult.interrupted,
      AutoLyricsTranscriptionOutcome.notNeeded ||
      AutoLyricsTranscriptionOutcome.noAudio ||
      AutoLyricsTranscriptionOutcome.generated ||
      AutoLyricsTranscriptionOutcome.withheld ||
      AutoLyricsTranscriptionOutcome.instrumental ||
      AutoLyricsTranscriptionOutcome.failed ||
      AutoLyricsTranscriptionOutcome.superseded =>
        AutoLyricsWorkResult.finished,
    };
  }
}

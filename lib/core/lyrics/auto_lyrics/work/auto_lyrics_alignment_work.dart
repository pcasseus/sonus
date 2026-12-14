import '../alignment/auto_lyrics_alignment_job.dart';
import 'auto_lyrics_work_queue.dart';

/// AL2 alignment as queued work: [AutoLyricsAlignmentJob] with its stop
/// checks wired to the queue's [AutoLyricsWorkToken]. Every guard of the
/// job (the precedence rule, the trusted-text check, the change check
/// before storing) applies unchanged.
class AutoLyricsAlignmentWork implements AutoLyricsWorkJob {
  const AutoLyricsAlignmentWork(this.job);

  final AutoLyricsAlignmentJob job;

  @override
  Future<AutoLyricsWorkResult> run(
    String songId,
    AutoLyricsWorkToken token,
  ) async {
    final outcome = await job.run(songId, shouldStop: () => token.shouldStop);
    return switch (outcome) {
      AutoLyricsAlignmentOutcome.engineUnavailable =>
        AutoLyricsWorkResult.unavailable,
      AutoLyricsAlignmentOutcome.interrupted =>
        AutoLyricsWorkResult.interrupted,
      AutoLyricsAlignmentOutcome.notNeeded ||
      AutoLyricsAlignmentOutcome.noAudio ||
      AutoLyricsAlignmentOutcome.generated ||
      AutoLyricsAlignmentOutcome.withheld ||
      AutoLyricsAlignmentOutcome.failed ||
      AutoLyricsAlignmentOutcome.superseded => AutoLyricsWorkResult.finished,
    };
  }
}

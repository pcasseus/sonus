import '../../alignment/asr_word_timestamps.dart';
import '../../engine/whisper_cpp_asr_provider.dart';
import 'auto_lyrics_background_results.dart';
import 'auto_lyrics_background_scheduler.dart';

/// Sonus 1.7 AutoLyrics: recognition that first uses what the background
/// work already recognised for exactly this song, file, model and settings
/// ([AutoLyricsBackgroundResults.find]), so a song finished while Sonus was
/// closed is never recognised twice.
///
/// - A kept transcript is returned as the engine's own would be; the job
///   then runs the same gate and alignment (unchanged thresholds).
/// - A kept failure of the song is thrown as the same [AsrEngineFailure]
///   the engine would give (`time_limit` → `timeLimit`, retryable on
///   request only).
/// - Without a kept result, [fallback] recognises the song. With no
///   fallback (the queue's ingest lane) it throws [AsrEngineUnavailable]
///   and nothing is recorded, so the song simply waits for a normal run.
class BackgroundTranscriptProvider implements AsrWordTimestampProvider {
  BackgroundTranscriptProvider({
    required this.results,
    required this.engine,
    this.fallback,
  });

  final AutoLyricsBackgroundResults results;

  /// The model and settings now; null when no verified model is ready.
  final Future<AutoLyricsBackgroundEngine?> Function() engine;
  final AsrWordTimestampProvider? fallback;

  @override
  bool get isAvailable => fallback?.isAvailable ?? true;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) async {
    final current = await engine();
    if (current != null) {
      final kept = await results.find(
        songId: request.songId,
        audioPath: request.audioPath,
        audioSignature: request.audioSignature,
        modelSha256: current.modelSha256,
        optionsKey: current.optionsKey,
      );
      if (kept != null) {
        if (request.shouldStop?.call() ?? false) throw const AsrCancelled();
        final json = kept.transcriptJson;
        if (json == null) {
          throw AsrEngineFailure(
            WhisperCppAsrProvider.songFailureCodeOf(kept.failureCode),
          );
        }
        return AsrTranscriptJson.parse(json, engine: kept.engine);
      }
    }
    final fallback = this.fallback;
    if (fallback == null) throw const AsrEngineUnavailable();
    return fallback.transcribe(request);
  }
}

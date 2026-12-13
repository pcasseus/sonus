import 'audio_decode_models.dart';

/// Decodes local audio into reduced mono PCM for analysis (App Update 1.7,
/// F0-1). Read-only: it never writes to the source, the library or
/// listening history, and it is independent of playback.
abstract interface class AudioDecoder {
  /// The analysis rates the decoder produces.
  static const Set<int> supportedTargetSampleRates = {11025, 22050};

  /// Prepares a decode of [source]. It starts when [AudioDecodeJob.events]
  /// is listened to. [chunkFrames] defaults to one second of output.
  ///
  /// [measureLevels] (F0-2) adds [AudioDecodeLevels] events measured at full
  /// fidelity. [decoderName] is for diagnostics only: it asks for a specific
  /// installed decoder.
  AudioDecodeJob decode(
    String source, {
    int targetSampleRate = 11025,
    int? chunkFrames,
    bool measureLevels = false,
    String? decoderName,
  });
}

/// One decode. Its [events] stream can be listened to once; it ends after
/// the terminal event. Cancelling the subscription cancels the decode.
abstract interface class AudioDecodeJob {
  String get id;

  Stream<AudioDecodeEvent> get events;

  /// Asks the decode to stop. The stream then ends with
  /// [AudioDecodeCancelled], unless the decode had already ended.
  Future<void> cancel();
}

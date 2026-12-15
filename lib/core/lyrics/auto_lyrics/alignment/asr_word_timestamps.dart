/// Sonus 1.7 AutoLyrics, AL2: the engine-agnostic contract for automatic
/// speech recognition (ASR) with word-level timestamps.
///
/// Sonus only ever runs recognition on this device (owner decisions O1,
/// O7): no implementation may upload audio or lyrics, call a network
/// service or use a paid API. The intended engine is whisper.cpp with the
/// `small.en` model (O1, approved conditionally), through a native binding
/// that is separate, later work. Until it exists the production binding is
/// [UnavailableAsrWordTimestampProvider]: nothing is recognised, and
/// AutoLyrics records nothing for a song.
library;

/// One recognised word, as the engine heard it.
class AsrWord {
  const AsrWord({required this.text, required this.start, this.probability});

  /// The raw word, punctuation included ("Hello," or "(upbeat" are
  /// possible). The aligner normalises it.
  final String text;

  /// When the word starts in the recording.
  final Duration start;

  /// The engine's own probability for the word, 0 to 1, when it has one.
  /// Not a validated accuracy measure.
  final double? probability;
}

/// What an engine recognised in one recording.
class AsrTranscript {
  const AsrTranscript({required this.words, required this.engine});

  /// In time order.
  final List<AsrWord> words;

  /// The engine and model that produced it (for example
  /// `whisper.cpp small.en q5_1`), recorded with every result.
  final String engine;
}

/// The recording to recognise. The engine reads and decodes the audio on
/// the device itself; Dart never holds the PCM (AL0 §8.1).
class AsrRequest {
  const AsrRequest({
    required this.songId,
    required this.audioPath,
    this.languageHint = 'en',
    this.shouldStop,
  });

  final String songId;

  /// The bound audio file (a path or a content URI), as the media binding
  /// records it.
  final String audioPath;
  final String languageHint;

  /// Cooperative cancellation. An engine must ask this between its units
  /// of work (for whisper.cpp, each decoding window, through its abort
  /// callback) and, once it answers true, stop promptly, release what it
  /// holds and throw [AsrCancelled]. Nothing recognised so far is returned.
  final bool Function()? shouldStop;
}

/// Thrown by [AsrWordTimestampProvider.transcribe] when
/// [AsrRequest.shouldStop] asked the engine to stop. It is not a failure:
/// the caller records nothing.
class AsrCancelled implements Exception {
  const AsrCancelled();

  @override
  String toString() => 'AsrCancelled';
}

/// Thrown by [AsrWordTimestampProvider.transcribe] when no engine is
/// available on this device.
class AsrEngineUnavailable implements Exception {
  const AsrEngineUnavailable();

  @override
  String toString() => 'AsrEngineUnavailable';
}

/// Recognises the words of a recording, with their start times.
abstract interface class AsrWordTimestampProvider {
  /// Whether an engine (runtime and model) is installed and usable now.
  bool get isAvailable;

  /// Recognises [request]'s recording on this device. Throws
  /// [AsrEngineUnavailable] when not [isAvailable], and [AsrCancelled] when
  /// [AsrRequest.shouldStop] asked it to stop.
  Future<AsrTranscript> transcribe(AsrRequest request);
}

/// The production binding until the native engine (whisper.cpp) is built:
/// no engine, nothing recognised. AutoLyrics records no outcome for a song
/// it could not run, so nothing is blocked once the engine arrives.
class UnavailableAsrWordTimestampProvider implements AsrWordTimestampProvider {
  const UnavailableAsrWordTimestampProvider();

  @override
  bool get isAvailable => false;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) =>
      Future.error(const AsrEngineUnavailable());
}

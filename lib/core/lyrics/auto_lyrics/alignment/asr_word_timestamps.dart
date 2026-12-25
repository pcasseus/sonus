/// Sonus 1.7 AutoLyrics, AL2: the engine-agnostic contract for automatic
/// speech recognition (ASR) with word-level timestamps.
///
/// Sonus only ever runs recognition on this device (owner decisions O1,
/// O7): no implementation may upload audio or lyrics, call a network
/// service or use a paid API. The engine is whisper.cpp with the `small.en`
/// model (O1, approved conditionally): `WhisperCppAsrProvider` (AL3,
/// `../engine/`), which recognises nothing until a verified model is
/// installed. [UnavailableAsrWordTimestampProvider] stands for a device with
/// no engine: nothing is recognised, and AutoLyrics records nothing for a
/// song. Another engine or model can replace whisper.cpp by implementing
/// [AsrWordTimestampProvider].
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

/// One stretch of recognised speech, as the engine segmented it (for
/// whisper.cpp, one decoded segment, usually a sung phrase).
class AsrSegment {
  const AsrSegment({
    required this.start,
    required this.end,
    required this.text,
    required this.words,
    this.noSpeechProbability,
  });

  final Duration start;
  final Duration end;

  /// The segment's text as the engine wrote it.
  final String text;

  /// The segment's words, in time order.
  final List<AsrWord> words;

  /// The engine's probability that the stretch holds no speech, when it
  /// has one. Not a validated measure.
  final double? noSpeechProbability;
}

/// What an engine recognised in one recording.
class AsrTranscript {
  const AsrTranscript({
    required this.words,
    required this.engine,
    this.segments = const [],
  });

  /// In time order.
  final List<AsrWord> words;

  /// The same words grouped into the engine's segments, when the engine
  /// reports them (empty otherwise). Transcription (AL3) builds its lines
  /// from them.
  final List<AsrSegment> segments;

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
    this.audioSignature,
    this.languageHint = 'en',
    this.shouldStop,
  });

  final String songId;

  /// The bound audio file (a path or a content URI), as the media binding
  /// records it.
  final String audioPath;

  /// The media binding's audio signature, when it has one. A recognition
  /// kept from the background work is used only for the same signature.
  final String? audioSignature;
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

/// Thrown by [AsrWordTimestampProvider.transcribe] when the engine ran but
/// could not recognise this recording (its audio could not be read or
/// decoded, it is too long, or the engine failed on it). The caller records
/// the song as failed with [failureCode]; nothing recognised is returned.
///
/// A problem with the engine itself (no engine, no verified model) is
/// [AsrEngineUnavailable] instead: no song is blamed for it.
class AsrEngineFailure implements Exception {
  const AsrEngineFailure(this.failureCode);

  /// `audioUnavailable`, `audioUndecodable`, `audioTooLong` or
  /// `engineError`: stored as the status `failure_code`.
  final String failureCode;

  @override
  String toString() => 'AsrEngineFailure($failureCode)';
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

/// A device with no engine: nothing recognised. AutoLyrics records no outcome for a song
/// it could not run, so nothing is blocked once the engine arrives.
class UnavailableAsrWordTimestampProvider implements AsrWordTimestampProvider {
  const UnavailableAsrWordTimestampProvider();

  @override
  bool get isAvailable => false;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) =>
      Future.error(const AsrEngineUnavailable());
}

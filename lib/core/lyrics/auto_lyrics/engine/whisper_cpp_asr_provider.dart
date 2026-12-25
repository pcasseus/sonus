import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../alignment/asr_word_timestamps.dart';
import '../work/background/auto_lyrics_background_scheduler.dart';
import 'asr_model.dart';
import 'asr_model_store.dart';

/// Sonus 1.7 AutoLyrics, AL3: whisper.cpp on the device, through the
/// `sonus/autolyrics_asr` channel (AutoLyricsAsrChannel.kt).
///
/// - **On the device only.** The app decodes the audio and runs the model
///   itself; nothing is uploaded (O1, O7).
/// - **Verified model.** The native side checks the model's pinned size
///   and SHA-256 before loading it; a file that does not match is never
///   loaded, and the engine reports itself unavailable.
/// - **Cooperative cancellation.** While a song runs, [AsrRequest.shouldStop]
///   is asked every [pollInterval]; once it answers true the engine is told
///   to stop (whisper.cpp's abort callback) and [transcribe] throws
///   [AsrCancelled]. A stopped run never returns a transcript, complete or
///   partial.
/// - **Replaceable.** Everything engine-specific is here and in the native
///   layer; another engine implements [AsrWordTimestampProvider].
///
/// [isAvailable] is what the last [refresh] found: the native library is
/// present for this device and the model file is installed.
class WhisperCppAsrProvider implements AsrWordTimestampProvider {
  WhisperCppAsrProvider({
    required this.store,
    this.model = AsrModelCatalog.defaultModel,
    this.threads = 4,
    this.pollInterval = const Duration(milliseconds: 200),
    @visibleForTesting MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'sonus/autolyrics_asr';

  /// The beam search width of every run (AL0's settings).
  static const int beamSize = 5;

  final AsrModelStore store;
  final AsrModelDescriptor model;
  final int threads;
  final Duration pollInterval;
  final MethodChannel _channel;

  bool _available = false;
  String _engineLabel = 'whisper.cpp';
  int _jobs = 0;

  @override
  bool get isAvailable => _available;

  /// The engine label the native layer reported ("whisper.cpp v1.9.6").
  String get engineLabel => _engineLabel;

  /// The model and settings the background work must use, so its results
  /// are the same as this provider's own runs; null unless [isAvailable].
  Future<AutoLyricsBackgroundEngine?> backgroundEngine() async {
    if (!_available) return null;
    final file = await store.fileFor(model);
    return AutoLyricsBackgroundEngine(
      modelPath: file.path,
      modelSizeBytes: model.sizeBytes,
      modelSha256: model.sha256,
      modelLabel: model.label,
      threads: threads,
      language: model.language,
      dtwPreset: model.dtwPreset,
      beamSize: beamSize,
    );
  }

  /// Checks the native engine and the model file, and updates
  /// [isAvailable]. Never throws.
  Future<bool> refresh() async {
    try {
      final engine = await _channel.invokeMapMethod<String, Object?>('engine');
      final native = engine?['available'] == true;
      final label = engine?['label'];
      if (label is String && label.isNotEmpty) _engineLabel = label;
      _available =
          native &&
          await store.stateOf(model) == AsrModelInstallState.installed;
    } on PlatformException {
      _available = false;
    } on MissingPluginException {
      _available = false;
    }
    return _available;
  }

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) async {
    if (!_available) throw const AsrEngineUnavailable();
    bool stopping() => request.shouldStop?.call() ?? false;
    if (stopping()) throw const AsrCancelled();

    final jobId = 'al3-${DateTime.now().microsecondsSinceEpoch}-${_jobs++}';
    final modelFile = await store.fileFor(model);
    var cancelSent = false;
    void cancelIfAsked() {
      if (cancelSent || !stopping()) return;
      cancelSent = true;
      unawaited(
        _channel
            .invokeMethod<void>('cancel', {'jobId': jobId})
            .catchError((Object _) {}),
      );
    }

    final poll = Timer.periodic(pollInterval, (_) => cancelIfAsked());
    final Map<String, Object?>? reply;
    try {
      reply = await _channel.invokeMapMethod<String, Object?>('transcribe', {
        'jobId': jobId,
        'audioPath': request.audioPath,
        'modelPath': modelFile.path,
        'modelSizeBytes': model.sizeBytes,
        'modelSha256': model.sha256,
        'threads': threads,
        'language': model.language,
        'dtwPreset': model.dtwPreset,
        'beamSize': beamSize,
      });
    } on PlatformException {
      throw const AsrEngineFailure('engineError');
    } on MissingPluginException {
      _available = false;
      throw const AsrEngineUnavailable();
    } finally {
      poll.cancel();
    }

    // Asked again: a run stopped at the very end is still a stopped run.
    if (cancelSent || stopping()) throw const AsrCancelled();
    switch (reply?['status']) {
      case 'ok':
        final json = reply!['transcript'];
        if (json is! String) throw const AsrEngineFailure('engineError');
        return AsrTranscriptJson.parse(
          json,
          engine: '$_engineLabel ${model.label}',
        );
      case 'cancelled':
        throw const AsrCancelled();
      case 'failed':
        throw _failureOf(reply!['code']);
      default:
        throw const AsrEngineFailure('engineError');
    }
  }

  Exception _failureOf(Object? code) {
    switch (code) {
      case 'engine_unavailable':
      case 'model_missing':
      case 'model_integrity':
      case 'model_error':
        // The engine or its model, not this song: nothing is blamed on the
        // song, and nothing runs until the model is fixed and [refresh]ed.
        _available = false;
        return const AsrEngineUnavailable();
      case 'busy':
        return const AsrEngineUnavailable();
      default:
        return AsrEngineFailure(songFailureCodeOf(code));
    }
  }

  /// The `failure_code` recorded for a failure of one song, from its wire
  /// code: the same for the app's own runs and for a result kept by the
  /// background work. `time_limit` (background only) is the queue's
  /// retryable `timeLimit`.
  static String songFailureCodeOf(Object? code) => switch (code) {
    'audio_unavailable' => 'audioUnavailable',
    'audio_undecodable' => 'audioUndecodable',
    'audio_too_long' => 'audioTooLong',
    'time_limit' => 'timeLimit',
    _ => 'engineError',
  };
}

/// Reads the native layer's transcript JSON (sonus_asr.cpp):
/// `{"engine", "segments": [{"startMs", "endMs", "noSpeech", "text",
/// "words": [{"text", "startMs", "p"}]}]}`. Words are trimmed; empty ones
/// are dropped. Anything malformed is an engine failure, never a partial
/// transcript.
abstract final class AsrTranscriptJson {
  static AsrTranscript parse(String json, {required String engine}) {
    try {
      final root = jsonDecode(json) as Map<String, Object?>;
      final segments = <AsrSegment>[];
      for (final raw in root['segments']! as List<Object?>) {
        final segment = raw! as Map<String, Object?>;
        final words = <AsrWord>[];
        for (final rawWord in segment['words']! as List<Object?>) {
          final word = rawWord! as Map<String, Object?>;
          final text = (word['text']! as String).trim();
          if (text.isEmpty) continue;
          words.add(
            AsrWord(
              text: text,
              start: Duration(milliseconds: (word['startMs']! as num).toInt()),
              probability: (word['p'] as num?)?.toDouble(),
            ),
          );
        }
        segments.add(
          AsrSegment(
            start: Duration(milliseconds: (segment['startMs']! as num).toInt()),
            end: Duration(milliseconds: (segment['endMs']! as num).toInt()),
            text: (segment['text']! as String).trim(),
            words: words,
            noSpeechProbability: (segment['noSpeech'] as num?)?.toDouble(),
          ),
        );
      }
      return AsrTranscript(
        words: [for (final s in segments) ...s.words],
        segments: segments,
        engine: engine,
      );
    } on Object {
      throw const AsrEngineFailure('engineError');
    }
  }
}

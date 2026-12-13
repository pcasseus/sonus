import 'dart:async';
import 'dart:math' as math;

import 'audio_decode_models.dart';
import 'audio_decoder.dart';

/// The result of measuring one decode (F0-1 measurement harness).
///
/// Holds counts and timings only; no samples are kept. Producing it reads the
/// source and nothing else.
class AudioDecodeMeasurement {
  AudioDecodeMeasurement({
    required this.source,
    required this.targetSampleRate,
    required this.cancelRequested,
  });

  final String source;
  final int targetSampleRate;

  /// Whether this run asked for a cancellation part-way through.
  final bool cancelRequested;

  AudioSourceInfo? info;
  AudioDecodeStats? stats;
  String outcome = 'pending';
  AudioDecodeErrorCode? errorCode;
  String? errorMessage;
  int chunkCount = 0;
  int totalFrames = 0;

  /// Whether every chunk arrived in order and contiguous (checked again
  /// here, independently of the decoder).
  bool orderingOk = true;

  /// Dart-side wall time from listening until the terminal event.
  Duration? wallTime;
  Duration? timeToFirstChunk;

  /// Dart-side time from `cancel()` until the cancelled event.
  Duration? cancelRoundTrip;
  double peakAbs = 0;
  double _sumSquares = 0;

  double get rms => totalFrames == 0 ? 0 : math.sqrt(_sumSquares / totalFrames);

  /// The decoded mono duration at the analysis rate.
  Duration get outputDuration => Duration(
    microseconds: targetSampleRate == 0
        ? 0
        : totalFrames * 1000000 ~/ targetSampleRate,
  );

  Map<String, Object?> toJson() => {
    'source': source,
    'outcome': outcome,
    'errorCode': errorCode?.wireName,
    'errorMessage': errorMessage,
    'mime': info?.mime,
    'decoder': info?.decoderName,
    'sourceSampleRate': info?.sampleRate,
    'channels': info?.channelCount,
    'containerDurationMs': info?.duration?.inMilliseconds,
    'bitrate': info?.bitrate,
    'targetSampleRate': targetSampleRate,
    'decodedAudioMs': stats?.decodedAudio.inMilliseconds,
    'outputFrames': totalFrames,
    'chunks': chunkCount,
    'orderingOk': orderingOk,
    'nativeElapsedMs': stats?.elapsed.inMicroseconds == null
        ? null
        : stats!.elapsed.inMicroseconds / 1000,
    'realtimeFactor': stats?.realtimeFactor,
    'wallTimeMs': wallTime?.inMicroseconds == null
        ? null
        : wallTime!.inMicroseconds / 1000,
    'timeToFirstChunkMs': timeToFirstChunk?.inMicroseconds == null
        ? null
        : timeToFirstChunk!.inMicroseconds / 1000,
    'startMemoryBytes': stats?.startMemoryBytes,
    'peakMemoryBytes': stats?.peakMemoryBytes,
    'peakMemoryDeltaBytes': stats == null
        ? null
        : stats!.peakMemoryBytes - stats!.startMemoryBytes,
    'cancelRequested': cancelRequested,
    'nativeCancelLatencyMs': stats?.cancelLatency?.inMicroseconds == null
        ? null
        : stats!.cancelLatency!.inMicroseconds / 1000,
    'cancelRoundTripMs': cancelRoundTrip?.inMicroseconds == null
        ? null
        : cancelRoundTrip!.inMicroseconds / 1000,
    'peakAbs': peakAbs,
    'rms': rms,
  };
}

/// Runs decodes and records [AudioDecodeMeasurement]s.
class AudioDecodeMeasurer {
  AudioDecodeMeasurer(this._decoder, {Stopwatch Function()? stopwatch})
    : _stopwatch = stopwatch ?? Stopwatch.new;

  final AudioDecoder _decoder;
  final Stopwatch Function() _stopwatch;

  /// Decodes [source] completely, or, with [cancelAtFraction], cancels once
  /// that fraction of the expected output has arrived (after the first chunk
  /// when the duration is unknown).
  Future<AudioDecodeMeasurement> measure(
    String source, {
    int targetSampleRate = 11025,
    double? cancelAtFraction,
    String? decoderName,
  }) async {
    final result = AudioDecodeMeasurement(
      source: source,
      targetSampleRate: targetSampleRate,
      cancelRequested: cancelAtFraction != null,
    );
    final job = _decoder.decode(
      source,
      targetSampleRate: targetSampleRate,
      decoderName: decoderName,
    );
    final wall = _stopwatch()..start();
    Stopwatch? cancelWatch;
    var cancelFrame = -1;

    await for (final event in job.events) {
      switch (event) {
        case AudioDecodeInfo(:final info):
          result.info = info;
          if (cancelAtFraction != null) {
            final duration = info.duration;
            cancelFrame = duration == null
                ? 1
                : math.max(
                    1,
                    (duration.inMicroseconds *
                            targetSampleRate *
                            cancelAtFraction /
                            1000000)
                        .floor(),
                  );
          }
        case AudioDecodeLevels():
          // Not requested by the measurer.
          break;
        case AudioDecodeChunk(:final index, :final startFrame, :final samples):
          result.timeToFirstChunk ??= wall.elapsed;
          if (index != result.chunkCount || startFrame != result.totalFrames) {
            result.orderingOk = false;
          }
          result.chunkCount++;
          result.totalFrames += samples.length;
          for (final sample in samples) {
            final magnitude = sample.abs();
            if (magnitude > result.peakAbs) result.peakAbs = magnitude;
            result._sumSquares += sample * sample;
          }
          if (cancelFrame > 0 &&
              cancelWatch == null &&
              result.totalFrames >= cancelFrame) {
            cancelWatch = _stopwatch()..start();
            unawaited(job.cancel());
          }
        case AudioDecodeCompleted(:final stats):
          result.stats = stats;
          result.outcome = 'completed';
        case AudioDecodeCancelled(:final stats):
          result.stats = stats;
          result.outcome = 'cancelled';
          result.cancelRoundTrip = cancelWatch?.elapsed;
        case AudioDecodeFailed(:final code, :final message):
          result.outcome = 'failed';
          result.errorCode = code;
          result.errorMessage = message;
      }
    }
    result.wallTime = wall.elapsed;
    return result;
  }
}

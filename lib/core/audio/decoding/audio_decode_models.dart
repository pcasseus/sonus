import 'package:flutter/foundation.dart';

// App Update 1.7 Audio Lab, F0-1: the native decoder's data, as Dart sees it.
// Decoding is read-only and never touches playback, the library or listening
// history. Nothing in the app uses it yet; the debug measurement harness does.

/// Why a decode failed. The wire names match the Android channel and are
/// permanent.
enum AudioDecodeErrorCode {
  invalidArgument('invalid_argument'),
  notFound('not_found'),
  permissionDenied('permission_denied'),
  unreadable('unreadable'),
  noAudioTrack('no_audio_track'),
  unsupportedFormat('unsupported_format'),
  malformedStream('malformed_stream'),
  decoderFailure('decoder_failure'),
  busy('busy'),

  /// The channel broke its own event contract (checked in Dart).
  protocol('protocol'),

  /// Anything else, including codes this build does not know.
  internal('internal');

  const AudioDecodeErrorCode(this.wireName);

  final String wireName;

  static AudioDecodeErrorCode fromWire(Object? value) {
    for (final code in values) {
      if (code.wireName == value) return code;
    }
    return internal;
  }
}

/// A local audio source the decoder accepts: an absolute file path, a
/// `file://` URI, or an Android `content://` URI. Nothing remote.
@immutable
class AudioDecodeSource {
  const AudioDecodeSource._(this.value, this.isContentUri);

  final String value;
  final bool isContentUri;

  /// The source, or null when it is blank, relative or not local.
  static AudioDecodeSource? tryParse(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final schemeEnd = value.indexOf('://');
    if (schemeEnd > 0) {
      return switch (value.substring(0, schemeEnd).toLowerCase()) {
        'content' => AudioDecodeSource._(value, true),
        'file' => AudioDecodeSource._(value, false),
        _ => null,
      };
    }
    return value.startsWith('/') ? AudioDecodeSource._(value, false) : null;
  }
}

/// What the container and decoder report about a source.
@immutable
class AudioSourceInfo {
  const AudioSourceInfo({
    required this.mime,
    required this.decoderName,
    required this.sampleRate,
    required this.channelCount,
    required this.duration,
    required this.bitrate,
    required this.targetSampleRate,
  });

  final String mime;
  final String? decoderName;
  final int sampleRate;
  final int channelCount;
  final Duration? duration;
  final int? bitrate;

  /// The rate of the mono PCM this decode produces.
  final int targetSampleRate;
}

/// Native measurements of one decode.
@immutable
class AudioDecodeStats {
  const AudioDecodeStats({
    required this.inputFrames,
    required this.inputSampleRate,
    required this.outputFrames,
    required this.outputSampleRate,
    required this.elapsed,
    required this.startMemoryBytes,
    required this.peakMemoryBytes,
    required this.cancelLatency,
  });

  final int inputFrames;
  final int inputSampleRate;
  final int outputFrames;
  final int outputSampleRate;

  /// Native wall time, from job start until every resource was released.
  final Duration elapsed;

  /// Java heap in use plus native heap allocated by the app process. Codec
  /// buffers that live in Android's media processes are not included.
  final int startMemoryBytes;
  final int peakMemoryBytes;

  /// Time from the cancel request until the job had stopped and released
  /// its decoder. Null unless the decode was cancelled.
  final Duration? cancelLatency;

  /// How much audio was decoded.
  Duration get decodedAudio => inputSampleRate <= 0
      ? Duration.zero
      : Duration(microseconds: inputFrames * 1000000 ~/ inputSampleRate);

  /// Decoded audio time divided by decode time; null when not measurable.
  double? get realtimeFactor {
    if (elapsed <= Duration.zero || decodedAudio <= Duration.zero) return null;
    return decodedAudio.inMicroseconds / elapsed.inMicroseconds;
  }
}

/// One event of a decode. A job emits [AudioDecodeInfo] first, then
/// [AudioDecodeChunk]s in order, then exactly one terminal event
/// ([AudioDecodeCompleted], [AudioDecodeCancelled] or [AudioDecodeFailed]).
@immutable
sealed class AudioDecodeEvent {
  const AudioDecodeEvent();

  bool get isTerminal => false;
}

final class AudioDecodeInfo extends AudioDecodeEvent {
  const AudioDecodeInfo(this.info);

  final AudioSourceInfo info;
}

/// Mono samples at the target rate, nominally in [-1, 1]. Lossy decoders
/// can overshoot a little: device QA measured peaks up to 1.10 on loud
/// masters, so analysis must not assume the range is clamped.
/// [startFrame] is the index of the first sample in the whole decode;
/// chunks are contiguous.
final class AudioDecodeChunk extends AudioDecodeEvent {
  const AudioDecodeChunk({
    required this.index,
    required this.startFrame,
    required this.samples,
  });

  final int index;
  final int startFrame;
  final Float32List samples;
}

final class AudioDecodeCompleted extends AudioDecodeEvent {
  const AudioDecodeCompleted(this.stats);

  final AudioDecodeStats stats;

  @override
  bool get isTerminal => true;
}

final class AudioDecodeCancelled extends AudioDecodeEvent {
  const AudioDecodeCancelled(this.stats);

  /// Null when the decode was cancelled before it started.
  final AudioDecodeStats? stats;

  @override
  bool get isTerminal => true;
}

final class AudioDecodeFailed extends AudioDecodeEvent {
  const AudioDecodeFailed(this.code, this.message);

  final AudioDecodeErrorCode code;
  final String message;

  @override
  bool get isTerminal => true;
}

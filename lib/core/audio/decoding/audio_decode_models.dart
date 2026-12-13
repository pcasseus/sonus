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
    this.trace,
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

  /// How the stream ended (F0-2); null from sources that do not trace.
  final AudioStreamTrace? trace;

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

/// What the extractor delivered and what the decoder returned (F0-2). Used
/// to tell a decoder that dropped its last frames from a source that really
/// is shorter. Times are presentation times.
@immutable
class AudioStreamTrace {
  const AudioStreamTrace({
    required this.inputUnits,
    required this.firstInputTime,
    required this.lastInputTime,
    required this.outputBuffers,
    required this.firstOutputTime,
    required this.lastOutputTime,
    required this.lastOutputFrames,
    required this.endOfStreamFrames,
    required this.sawEndOfStream,
    this.timestampGaps = 0,
    this.timestampGap = Duration.zero,
    this.firstGapBuffer,
    this.firstGap,
    this.firstOutputFrames = 0,
    this.encoderDelayFrames,
    this.encoderPaddingFrames,
    this.leadingTrim = Duration.zero,
  });

  /// Compressed access units (for FLAC: frames) given to the decoder.
  final int inputUnits;
  final Duration? firstInputTime;
  final Duration? lastInputTime;

  /// Non-empty PCM buffers the decoder returned.
  final int outputBuffers;
  final Duration? firstOutputTime;
  final Duration? lastOutputTime;
  final int lastOutputFrames;

  /// Frames carried by the buffer flagged end-of-stream (0 when empty).
  final int endOfStreamFrames;

  /// Whether the decoder signalled end-of-stream, rather than the decode
  /// stopping for another reason.
  final bool sawEndOfStream;

  /// Output buffers that started later than the previous one ended, and the
  /// time they skipped: audio the decoder never returned (for example after
  /// resynchronising past damage). Measured from decoder timestamps, which
  /// some decoders may not keep exact.
  final int timestampGaps;
  final Duration timestampGap;

  /// The first late buffer (0 = the first output buffer) and how late it
  /// was; with [firstOutputFrames] and the container's declared encoder
  /// delay and padding, these tell a decoder trimming its priming samples
  /// apart from audio skipped mid-stream.
  final int? firstGapBuffer;
  final Duration? firstGap;
  final int firstOutputFrames;
  final int? encoderDelayFrames;
  final int? encoderPaddingFrames;

  /// Priming samples (encoder plus decoder delay) the decoder trimmed from
  /// its first buffer. Not missing audio, and not counted in
  /// [timestampGaps]: device QA (F0-2-D) found Samsung's MP3 and E-AC-3
  /// decoders stamp the shortened first buffer at the frame's start, so the
  /// second buffer looked late by exactly this much.
  final Duration leadingTrim;

  Map<String, Object?> toJson() => {
    'inputUnits': inputUnits,
    'firstInputTimeUs': firstInputTime?.inMicroseconds,
    'lastInputTimeUs': lastInputTime?.inMicroseconds,
    'outputBuffers': outputBuffers,
    'firstOutputTimeUs': firstOutputTime?.inMicroseconds,
    'lastOutputTimeUs': lastOutputTime?.inMicroseconds,
    'lastOutputFrames': lastOutputFrames,
    'endOfStreamFrames': endOfStreamFrames,
    'sawEndOfStream': sawEndOfStream,
    'timestampGaps': timestampGaps,
    'timestampGapUs': timestampGap.inMicroseconds,
    'firstGapBuffer': firstGapBuffer,
    'firstGapUs': firstGap?.inMicroseconds,
    'firstOutputFrames': firstOutputFrames,
    'encoderDelayFrames': encoderDelayFrames,
    'encoderPaddingFrames': encoderPaddingFrames,
    'leadingTrimUs': leadingTrim.inMicroseconds,
  };
}

/// One event of a decode. A job emits [AudioDecodeInfo] first, then
/// [AudioDecodeChunk]s (and, when requested, [AudioDecodeLevels]) in order,
/// then exactly one terminal event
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

/// Full-fidelity level segments (F0-2), measured natively at the source
/// rate on every channel before the mono analysis stream is made. Segment
/// `k` covers source frames `floor(k * rate / 10)` up to
/// `floor((k + 1) * rate / 10)`; batches are contiguous.
final class AudioDecodeLevels extends AudioDecodeEvent {
  const AudioDecodeLevels({
    required this.firstSegment,
    required this.sampleRate,
    required this.channels,
    required this.channelWeights,
    required this.knownLayout,
    required this.oversampling,
    required this.frames,
    required this.weightedMeanSquare,
    required this.samplePeak,
    required this.truePeak,
    required this.overs,
  });

  /// Segments per second of source audio.
  static const int segmentsPerSecond = 10;

  final int firstSegment;
  final int sampleRate;
  final int channels;

  /// The BS.1770 channel weights used (LFE 0, surrounds 1.41).
  final Float64List channelWeights;

  /// False when the channel layout was assumed (all weights 1.0).
  final bool knownLayout;

  /// The true-peak oversampling factor (4 below 96 kHz).
  final int oversampling;

  /// Source frames in each segment.
  final Int32List frames;

  /// K-weighted, channel-weighted mean square of each segment
  /// (BS.1770: the sum over channels of G * mean(y^2)).
  final Float64List weightedMeanSquare;

  /// Largest absolute sample per segment, unclamped.
  final Float32List samplePeak;

  /// Oversampled (true-peak) estimate per segment, unclamped.
  final Float32List truePeak;

  /// Samples with |x| > 1 (over full scale) per segment.
  final Int32List overs;

  int get length => frames.length;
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

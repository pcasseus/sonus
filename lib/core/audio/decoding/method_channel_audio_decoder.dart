import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'audio_decode_models.dart';
import 'audio_decoder.dart';

/// [AudioDecoder] over the Android `audio_decode` channels (F0-1).
///
/// Dart chooses each job's id, so events can never arrive for a job Dart
/// does not know yet. Every native event is checked against the contract
/// (info first, chunks numbered and contiguous, one terminal event); a
/// violation fails the job with [AudioDecodeErrorCode.protocol] and cancels
/// the native decode.
class MethodChannelAudioDecoder implements AudioDecoder {
  MethodChannelAudioDecoder({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    String? jobIdPrefix,
  }) : _methods = methodChannel ?? const MethodChannel(methodChannelName),
       _eventChannel = eventChannel ?? const EventChannel(eventChannelName),
       _prefix =
           jobIdPrefix ?? 'decode-${DateTime.now().microsecondsSinceEpoch}';

  static const String methodChannelName = 'com.sonus.sonus_next/audio_decode';
  static const String eventChannelName =
      'com.sonus.sonus_next/audio_decode/events';
  static const int minChunkFrames = 1024;
  static const int maxChunkFrames = 88200;

  final MethodChannel _methods;
  final EventChannel _eventChannel;
  final String _prefix;
  final Map<String, _ChannelDecodeJob> _jobs = {};
  StreamSubscription<Object?>? _events;
  int _nextJob = 0;

  @override
  AudioDecodeJob decode(
    String source, {
    int targetSampleRate = 11025,
    int? chunkFrames,
  }) {
    final frames = chunkFrames ?? targetSampleRate;
    final parsed = AudioDecodeSource.tryParse(source);
    final String? invalid;
    if (parsed == null) {
      invalid = 'Only local files and content:// sources can be decoded.';
    } else if (!AudioDecoder.supportedTargetSampleRates.contains(
      targetSampleRate,
    )) {
      invalid = 'The analysis rate must be 11025 or 22050 Hz.';
    } else if (frames < minChunkFrames || frames > maxChunkFrames) {
      invalid =
          'chunkFrames must be between $minChunkFrames and '
          '$maxChunkFrames.';
    } else {
      invalid = null;
    }

    return _ChannelDecodeJob(
      decoder: this,
      id: '$_prefix-${_nextJob++}',
      source: parsed?.value ?? source,
      targetSampleRate: targetSampleRate,
      chunkFrames: frames,
      invalidReason: invalid,
    );
  }

  void _attach(_ChannelDecodeJob job) {
    _jobs[job.id] = job;
    _events ??= _eventChannel.receiveBroadcastStream().listen(
      _onEvent,
      onError: _onChannelError,
      onDone: () => _onChannelError('The decode event channel closed.'),
    );
  }

  void _detach(_ChannelDecodeJob job) {
    _jobs.remove(job.id);
    if (_jobs.isEmpty) {
      final events = _events;
      _events = null;
      unawaited(events?.cancel());
    }
  }

  void _onEvent(Object? event) {
    if (event is! Map) return;
    final job = _jobs[event['jobId']];
    job?._handle(event);
  }

  void _onChannelError(Object error) {
    for (final job in _jobs.values.toList()) {
      job._fail(
        AudioDecodeErrorCode.internal,
        'The decode event channel failed: $error',
      );
    }
  }

  Future<void> _invokeStart(_ChannelDecodeJob job) =>
      _methods.invokeMethod<void>('start', {
        'jobId': job.id,
        'source': job.source,
        'targetSampleRate': job.targetSampleRate,
        'chunkFrames': job.chunkFrames,
      });

  Future<void> _invokeCancel(String jobId) async {
    try {
      await _methods.invokeMethod<void>('cancel', {'jobId': jobId});
    } on PlatformException {
      // The job has already gone; nothing is left to cancel.
    } on MissingPluginException {
      // No native decoder on this platform.
    }
  }
}

class _ChannelDecodeJob implements AudioDecodeJob {
  _ChannelDecodeJob({
    required this.decoder,
    required this.id,
    required this.source,
    required this.targetSampleRate,
    required this.chunkFrames,
    required this.invalidReason,
  }) {
    _controller = StreamController<AudioDecodeEvent>(
      onListen: _begin,
      onCancel: _onSubscriptionCancelled,
    );
  }

  final MethodChannelAudioDecoder decoder;
  @override
  final String id;
  final String source;
  final int targetSampleRate;
  final int chunkFrames;
  final String? invalidReason;

  late final StreamController<AudioDecodeEvent> _controller;
  bool _started = false;
  bool _startAcknowledged = false;
  bool _cancelRequested = false;
  bool _ended = false;
  bool _sawInfo = false;
  int _nextIndex = 0;
  int _nextFrame = 0;

  @override
  Stream<AudioDecodeEvent> get events => _controller.stream;

  @override
  Future<void> cancel() async {
    if (_ended || _cancelRequested) return;
    _cancelRequested = true;
    if (!_started) {
      _end(const AudioDecodeCancelled(null));
      return;
    }
    if (_startAcknowledged) await decoder._invokeCancel(id);
    // Otherwise the cancel is sent as soon as `start` returns.
  }

  Future<void> _begin() async {
    if (_ended) return;
    final invalid = invalidReason;
    if (invalid != null) {
      _end(AudioDecodeFailed(AudioDecodeErrorCode.invalidArgument, invalid));
      return;
    }
    _started = true;
    decoder._attach(this);
    try {
      await decoder._invokeStart(this);
      _startAcknowledged = true;
      if (_cancelRequested && !_ended) await decoder._invokeCancel(id);
    } on PlatformException catch (error) {
      _fail(
        AudioDecodeErrorCode.fromWire(error.code),
        error.message ?? 'The decode could not be started.',
      );
    } on MissingPluginException {
      _fail(
        AudioDecodeErrorCode.internal,
        'Audio decoding is not available on this platform.',
      );
    }
  }

  void _onSubscriptionCancelled() {
    if (_ended) return;
    _ended = true;
    decoder._detach(this);
    if (_started && !_cancelRequested) {
      _cancelRequested = true;
      unawaited(decoder._invokeCancel(id));
    }
  }

  void _handle(Map<Object?, Object?> event) {
    if (_ended) return;
    switch (event['type']) {
      case 'info':
        if (_sawInfo || _nextIndex > 0) {
          return _violation('A second info event arrived.');
        }
        _sawInfo = true;
        final durationUs = event['durationUs'];
        _controller.add(
          AudioDecodeInfo(
            AudioSourceInfo(
              mime: event['mime'] as String? ?? '',
              decoderName: event['decoderName'] as String?,
              sampleRate: _int(event['sampleRate']),
              channelCount: _int(event['channelCount']),
              duration: durationUs is int
                  ? Duration(microseconds: durationUs)
                  : null,
              bitrate: event['bitrate'] as int?,
              targetSampleRate: _int(event['targetSampleRate']),
            ),
          ),
        );
      case 'chunk':
        final samples = event['samples'];
        if (!_sawInfo) return _violation('A chunk arrived before info.');
        if (samples is! Float32List) {
          return _violation('A chunk carried no float samples.');
        }
        if (event['index'] != _nextIndex || event['startFrame'] != _nextFrame) {
          return _violation(
            'Chunk ${event['index']} at ${event['startFrame']} arrived; '
            'expected $_nextIndex at $_nextFrame.',
          );
        }
        _nextIndex++;
        _nextFrame += samples.length;
        _controller.add(
          AudioDecodeChunk(
            index: _nextIndex - 1,
            startFrame: _nextFrame - samples.length,
            samples: samples,
          ),
        );
      case 'completed':
        final stats = _stats(event);
        if (stats.outputFrames != _nextFrame) {
          return _violation(
            'The decode reported ${stats.outputFrames} frames but sent '
            '$_nextFrame.',
          );
        }
        _end(AudioDecodeCompleted(stats));
      case 'cancelled':
        _end(AudioDecodeCancelled(_stats(event)));
      case 'failed':
        _end(
          AudioDecodeFailed(
            AudioDecodeErrorCode.fromWire(event['code']),
            event['message'] as String? ?? 'The decode failed.',
          ),
        );
      default:
        _violation('An unknown event arrived: ${event['type']}.');
    }
  }

  void _violation(String message) {
    _fail(AudioDecodeErrorCode.protocol, message);
    unawaited(decoder._invokeCancel(id));
  }

  void _fail(AudioDecodeErrorCode code, String message) =>
      _end(AudioDecodeFailed(code, message));

  void _end(AudioDecodeEvent terminal) {
    if (_ended) return;
    _ended = true;
    decoder._detach(this);
    _controller.add(terminal);
    unawaited(_controller.close());
  }

  static int _int(Object? value) => value is int ? value : 0;

  static AudioDecodeStats _stats(Map<Object?, Object?> event) {
    final cancelUs = event['cancelLatencyUs'];
    return AudioDecodeStats(
      inputFrames: _int(event['inputFrames']),
      inputSampleRate: _int(event['inputSampleRate']),
      outputFrames: _int(event['outputFrames']),
      outputSampleRate: _int(event['outputSampleRate']),
      elapsed: Duration(microseconds: _int(event['elapsedUs'])),
      startMemoryBytes: _int(event['startMemoryBytes']),
      peakMemoryBytes: _int(event['peakMemoryBytes']),
      cancelLatency: cancelUs is int ? Duration(microseconds: cancelUs) : null,
    );
  }
}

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

  /// The app's one decoder (F1-2). Every caller shares it: the native side
  /// has one event stream, and a second decoder listening to it would take
  /// the other's events and, on cancel, stop its jobs.
  static final MethodChannelAudioDecoder shared = MethodChannelAudioDecoder();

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
    bool measureLevels = false,
    String? decoderName,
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
    } else if (decoderName != null && !_decoderName.hasMatch(decoderName)) {
      invalid = 'The decoder name is not valid.';
    } else {
      invalid = null;
    }

    return _ChannelDecodeJob(
      decoder: this,
      id: '$_prefix-${_nextJob++}',
      source: parsed?.value ?? source,
      targetSampleRate: targetSampleRate,
      chunkFrames: frames,
      measureLevels: measureLevels,
      decoderName: decoderName,
      invalidReason: invalid,
    );
  }

  static final RegExp _decoderName = RegExp(r'^[A-Za-z0-9._-]{1,128}$');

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
        if (job.measureLevels) 'measureLevels': true,
        'decoderName': ?job.decoderName,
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
    required this.measureLevels,
    required this.decoderName,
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
  final bool measureLevels;
  final String? decoderName;
  final String? invalidReason;

  late final StreamController<AudioDecodeEvent> _controller;
  bool _started = false;
  bool _startAcknowledged = false;
  bool _cancelRequested = false;
  bool _ended = false;
  bool _sawInfo = false;
  int _nextIndex = 0;
  int _nextFrame = 0;
  int _nextSegment = 0;
  int _levelFrames = 0;
  int? _levelRate;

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
      case 'levels':
        final levels = _levels(event);
        if (levels == null) return;
        _nextSegment += levels.length;
        for (final n in levels.frames) {
          _levelFrames += n;
        }
        _controller.add(levels);
      case 'completed':
        final stats = _stats(event);
        if (stats.outputFrames != _nextFrame) {
          return _violation(
            'The decode reported ${stats.outputFrames} frames but sent '
            '$_nextFrame.',
          );
        }
        if (measureLevels && _levelFrames != stats.inputFrames) {
          return _violation(
            'Levels covered $_levelFrames frames of ${stats.inputFrames}.',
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

  AudioDecodeLevels? _levels(Map<Object?, Object?> event) {
    if (!measureLevels) {
      _violation('Levels arrived but were not requested.');
      return null;
    }
    if (!_sawInfo) {
      _violation('Levels arrived before info.');
      return null;
    }
    final weights = event['channelWeights'];
    final frames = event['frames'];
    final meanSquare = event['weightedMeanSquare'];
    final samplePeak = event['samplePeak'];
    final truePeak = event['truePeak'];
    final overs = event['overs'];
    final rate = _int(event['sampleRate']);
    final channels = _int(event['channels']);
    if (weights is! Float64List ||
        frames is! Int32List ||
        meanSquare is! Float64List ||
        samplePeak is! Float32List ||
        truePeak is! Float32List ||
        overs is! Int32List) {
      _violation('A levels event carried the wrong data types.');
      return null;
    }
    final n = frames.length;
    if (n == 0 ||
        meanSquare.length != n ||
        samplePeak.length != n ||
        truePeak.length != n ||
        overs.length != n ||
        weights.length != channels ||
        rate <= 0) {
      _violation('A levels event was inconsistent.');
      return null;
    }
    if (event['firstSegment'] != _nextSegment) {
      _violation(
        'Level segment ${event['firstSegment']} arrived; expected '
        '$_nextSegment.',
      );
      return null;
    }
    if (_levelRate != null && _levelRate != rate) {
      _violation('The level sample rate changed.');
      return null;
    }
    _levelRate = rate;
    return AudioDecodeLevels(
      firstSegment: _nextSegment,
      sampleRate: rate,
      channels: channels,
      channelWeights: weights,
      knownLayout: event['knownLayout'] == true,
      oversampling: _int(event['oversampling']),
      frames: frames,
      weightedMeanSquare: meanSquare,
      samplePeak: samplePeak,
      truePeak: truePeak,
      overs: overs,
    );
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
      trace: _trace(event['trace']),
    );
  }

  static AudioStreamTrace? _trace(Object? value) {
    if (value is! Map) return null;
    Duration? time(Object? us) => us is int ? Duration(microseconds: us) : null;
    return AudioStreamTrace(
      inputUnits: _int(value['inputUnits']),
      firstInputTime: time(value['firstInputTimeUs']),
      lastInputTime: time(value['lastInputTimeUs']),
      outputBuffers: _int(value['outputBuffers']),
      firstOutputTime: time(value['firstOutputTimeUs']),
      lastOutputTime: time(value['lastOutputTimeUs']),
      lastOutputFrames: _int(value['lastOutputFrames']),
      endOfStreamFrames: _int(value['endOfStreamFrames']),
      sawEndOfStream: value['sawEndOfStream'] == true,
      timestampGaps: _int(value['timestampGaps']),
      timestampGap: Duration(microseconds: _int(value['timestampGapUs'])),
      firstGapBuffer: value['firstGapBuffer'] is int
          ? value['firstGapBuffer']! as int
          : null,
      firstGap: time(value['firstGapUs']),
      firstOutputFrames: _int(value['firstOutputFrames']),
      encoderDelayFrames: value['encoderDelayFrames'] is int
          ? value['encoderDelayFrames']! as int
          : null,
      encoderPaddingFrames: value['encoderPaddingFrames'] is int
          ? value['encoderPaddingFrames']! as int
          : null,
      leadingTrim: Duration(microseconds: _int(value['leadingTrimUs'])),
    );
  }
}

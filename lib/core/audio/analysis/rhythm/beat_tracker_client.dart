import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';

import 'tracked_rhythm.dart';

/// Sonus 1.7 Fusion: one recording's beats from the on-device beat tracker.
abstract interface class BeatTracker {
  /// Starts tracking [source] (a local path or content:// URI).
  BeatTrackingJob track(String source);
}

abstract interface class BeatTrackingJob {
  /// The beats, or null when the tracker is unavailable, failed or was
  /// cancelled (the analysis then keeps its own estimate). Never throws.
  Future<TrackedBeats?> get result;

  /// Stops the run; [result] then completes with null.
  Future<void> cancel();
}

/// [BeatTracker] over `sonus/beat_tracker` (BeatTrackerChannel.kt). Audio
/// and weights stay on the device.
class MethodChannelBeatTracker implements BeatTracker {
  MethodChannelBeatTracker({
    this.channel = const MethodChannel('sonus/beat_tracker'),
    this.threads = 2,
  });

  static final MethodChannelBeatTracker shared = MethodChannelBeatTracker();

  final MethodChannel channel;

  /// Threads for the tracker.
  final int threads;
  int _next = 0;

  /// The native side tracks one file at a time (and refuses a second as
  /// busy), so runs are queued here: each starts when the one before ends.
  Future<void> _queue = Future<void>.value();

  @override
  BeatTrackingJob track(String source) {
    final job = _ChannelJob(channel, 'beat-${_next++}', source, threads);
    final previous = _queue;
    _queue = job.result.then((_) {});
    previous.then((_) => job._start());
    return job;
  }
}

class _ChannelJob implements BeatTrackingJob {
  _ChannelJob(this._channel, this._id, this._source, this._threads);

  final MethodChannel _channel;
  final String _id;
  final String _source;
  final int _threads;
  final Completer<TrackedBeats?> _result = Completer<TrackedBeats?>();
  bool _started = false;

  @override
  Future<TrackedBeats?> get result => _result.future;

  void _start() {
    if (_result.isCompleted) return;
    _started = true;
    _channel
        .invokeMapMethod<String, Object?>('track', {
          'jobId': _id,
          'audioPath': _source,
          'threads': _threads,
        })
        .then(
          _complete,
          onError: (Object error) {
            _log('the beat tracker could not run', error);
            _done(null);
          },
        );
  }

  void _complete(Map<String, Object?>? reply) {
    switch (reply?['status']) {
      case 'ok':
        final beats = reply!['beats'];
        final downbeats = reply['downbeats'];
        if (beats is List && downbeats is List) {
          _done(
            TrackedBeats(
              beats: [for (final b in beats) (b as num).toDouble()],
              downbeats: [for (final d in downbeats) (d as num).toDouble()],
            ),
          );
          return;
        }
        _log('the beat tracker returned a malformed result', reply);
      case 'cancelled':
        break;
      default:
        _log(
          'the beat tracker failed',
          '${reply?['code']}: ${reply?['message']}',
        );
    }
    _done(null);
  }

  @override
  Future<void> cancel() async {
    if (_result.isCompleted) return;
    if (!_started) {
      _done(null);
      return;
    }
    try {
      await _channel.invokeMethod<void>('cancel', {'jobId': _id});
    } on PlatformException catch (error) {
      _log('the beat tracker could not be cancelled', error);
    }
  }

  void _done(TrackedBeats? beats) {
    if (!_result.isCompleted) _result.complete(beats);
  }

  static void _log(String what, Object? detail) =>
      developer.log('$what ($detail)', name: 'sonus.beat_tracker');
}

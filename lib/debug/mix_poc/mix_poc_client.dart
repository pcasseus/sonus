import 'package:flutter/services.dart';

/// App Update 1.7 Audio Lab, F2-1: one scripted two-deck transition for
/// the mixing proof of concept. Times are positions in milliseconds.
class MixPocPlan {
  const MixPocPlan({
    required this.sourceA,
    required this.sourceB,
    required this.startAMs,
    required this.transitionAtMs,
    required this.durationMs,
    required this.startBMs,
    this.curve = 'equalPower',
    this.bassSwap = false,
    this.soakMinutes = 0,
  });

  final String sourceA;
  final String sourceB;
  final int startAMs;

  /// Position in A at which the transition starts.
  final int transitionAtMs;
  final int durationMs;
  final int startBMs;

  /// A permanent curve key: linear, equalPower or exponential.
  final String curve;
  final bool bassSwap;

  /// Repeat the plan until this many minutes have passed (soak test).
  final int soakMinutes;

  Map<String, Object> toArguments() => {
    'sourceA': sourceA,
    'sourceB': sourceB,
    'startAMs': startAMs,
    'transitionAtMs': transitionAtMs,
    'durationMs': durationMs,
    'startBMs': startBMs,
    'curve': curve,
    'bassSwap': bassSwap,
    'soakMinutes': soakMinutes,
  };
}

/// The debug harness's view of the native mixing proof of concept.
abstract interface class MixPocClient {
  Future<void> start(MixPocPlan plan);
  Future<void> stop();

  /// The engine's measurements, or null before it was started.
  Future<Map<String, Object?>?> stats();
  Future<void> release();
}

/// [MixPocClient] over the `sonus/mix_poc` method channel.
class MethodChannelMixPocClient implements MixPocClient {
  const MethodChannelMixPocClient([
    this._channel = const MethodChannel('sonus/mix_poc'),
  ]);

  final MethodChannel _channel;

  @override
  Future<void> start(MixPocPlan plan) =>
      _channel.invokeMethod<void>('start', plan.toArguments());

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');

  @override
  Future<Map<String, Object?>?> stats() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('stats');
    return raw;
  }

  @override
  Future<void> release() => _channel.invokeMethod<void>('release');
}

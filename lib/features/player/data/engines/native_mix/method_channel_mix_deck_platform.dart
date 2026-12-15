import 'dart:async';

import 'package:flutter/services.dart';

import '../../../domain/transitions/transition_plan.dart';
import 'mix_deck_platform.dart';

/// App Update 1.7 Audio Lab, F3-1: [MixDeckPlatform] over the native mix
/// player's channels (`sonus/mix_player` and `sonus/mix_player/events`).
///
/// Event maps: `{type: position, token, ms}`, `{type: duration, token,
/// ms|null}`, `{type: buffering, value}`, `{type: advanced, token}`,
/// `{type: ended}`, `{type: error, token, code, message}`,
/// `{type: interrupted, reason}`, `{type: resumable}`; Sonus 1.7 adds
/// `{type: transitionStarted, from, token}`, `{type: crossover, from,
/// token, ms}` and `{type: transitionCancelled, token, reason}`. Unknown
/// types are ignored, so the native side can add events without breaking
/// Dart.
class MethodChannelMixDeckPlatform implements MixDeckPlatform {
  MethodChannelMixDeckPlatform({
    this._methods = const MethodChannel('sonus/mix_player'),
    EventChannel events = const EventChannel('sonus/mix_player/events'),
  }) : _events = events
           .receiveBroadcastStream()
           .map(parseEvent)
           .where((e) => e != null)
           .cast<MixDeckEvent>()
           .asBroadcastStream();

  final MethodChannel _methods;
  final Stream<MixDeckEvent> _events;

  @override
  Stream<MixDeckEvent> get events => _events;

  @override
  Future<void> load({
    required MixDeckItem current,
    required MixDeckItem? next,
    required Duration position,
    required bool playWhenReady,
  }) => _methods.invokeMethod<void>('load', {
    'current': current.toMap(),
    'next': next?.toMap(),
    'positionMs': position.inMilliseconds,
    'playWhenReady': playWhenReady,
  });

  @override
  Future<void> setNext(MixDeckItem? next, {TransitionPlan? plan}) =>
      _methods.invokeMethod<void>('setNext', {
        'next': next?.toMap(),
        if (plan != null && next != null) 'plan': MixDeckItem.planMap(plan),
      });

  @override
  Future<Duration?> promoteIncoming() async {
    final ms = await _methods.invokeMethod<num>('promoteIncoming');
    return ms == null ? null : Duration(milliseconds: ms.toInt());
  }

  @override
  Future<void> play() => _methods.invokeMethod<void>('play');

  @override
  Future<void> pause() => _methods.invokeMethod<void>('pause');

  @override
  Future<void> seek(Duration position) => _methods.invokeMethod<void>('seek', {
    'positionMs': position.inMilliseconds,
  });

  @override
  Future<void> setItemGain(int token, double gainDb) => _methods
      .invokeMethod<void>('setItemGain', {'token': token, 'gainDb': gainDb});

  @override
  Future<void> setEq(double lowDb, double midDb, double highDb) =>
      _methods.invokeMethod<void>('setEq', {
        'lowDb': lowDb,
        'midDb': midDb,
        'highDb': highDb,
      });

  @override
  Future<void> setRepeatOne(bool enabled) =>
      _methods.invokeMethod<void>('setRepeatOne', {'enabled': enabled});

  @override
  Future<void> stop() => _methods.invokeMethod<void>('stop');

  @override
  Future<void> dispose() => _methods.invokeMethod<void>('dispose');

  /// One event map from the native side, or null if it is not understood.
  static MixDeckEvent? parseEvent(Object? raw) {
    if (raw is! Map) return null;
    int? integer(String key) => (raw[key] as num?)?.toInt();
    final token = integer('token');
    switch (raw['type']) {
      case 'position':
        final ms = integer('ms');
        if (token == null || ms == null) return null;
        return MixDeckPosition(token, Duration(milliseconds: ms));
      case 'duration':
        if (token == null) return null;
        final ms = integer('ms');
        return MixDeckDuration(
          token,
          ms == null ? null : Duration(milliseconds: ms),
        );
      case 'buffering':
        return MixDeckBuffering(raw['value'] == true);
      case 'advanced':
        return token == null ? null : MixDeckAdvanced(token);
      case 'ended':
        return const MixDeckEnded();
      case 'error':
        return MixDeckError(
          token ?? -1,
          integer('code') ?? 0,
          '${raw['message'] ?? 'Playback error'}',
        );
      case 'interrupted':
        return MixDeckInterrupted('${raw['reason'] ?? 'focusLoss'}');
      case 'resumable':
        return const MixDeckResumable();
      case 'transitionStarted':
        final from = integer('from');
        if (from == null || token == null) return null;
        return MixDeckTransitionStarted(from, token);
      case 'crossover':
        final from = integer('from');
        final ms = integer('ms');
        if (from == null || token == null || ms == null) return null;
        return MixDeckCrossover(from, token, Duration(milliseconds: ms));
      case 'transitionCancelled':
        if (token == null) return null;
        return MixDeckTransitionCancelled(
          token,
          '${raw['reason'] ?? 'replaced'}',
        );
    }
    return null;
  }
}

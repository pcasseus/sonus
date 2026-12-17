import 'dart:typed_data';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/beat_tracker_client.dart';

// Sonus 1.7 Fusion: the Dart side of sonus/beat_tracker.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/beat_tracker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Map<String, Completer<Object?>> pending;

  setUp(() {
    calls = [];
    pending = {};
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      final args = call.arguments as Map<Object?, Object?>;
      if (call.method == 'cancel') {
        pending[args['jobId']]?.complete({'status': 'cancelled'});
        return Future.value();
      }
      return (pending[args['jobId'] as String] = Completer<Object?>()).future;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  MethodChannelBeatTracker tracker() =>
      MethodChannelBeatTracker(channel: channel, threads: 3);

  test('a successful run returns its beats and downbeats', () async {
    final job = tracker().track('/music/a.flac');
    await pumpEventQueue();
    expect(calls.single.method, 'track');
    expect(calls.single.arguments, {
      'jobId': 'beat-0',
      'audioPath': '/music/a.flac',
      'threads': 3,
    });
    pending['beat-0']!.complete({
      'status': 'ok',
      'beats': Float64List.fromList([0.5, 1.0, 1.5]),
      'downbeats': Float64List.fromList([0.5]),
    });
    final beats = (await job.result)!;
    expect(beats.beats, [0.5, 1.0, 1.5]);
    expect(beats.downbeats, [0.5]);
  });

  test('a failure, a malformed reply or a channel error is null', () async {
    final t = tracker();
    final failed = t.track('/a');
    await pumpEventQueue();
    pending['beat-0']!.complete({
      'status': 'failed',
      'code': 'weights_integrity',
      'message': 'x',
    });
    expect(await failed.result, isNull);

    final malformed = t.track('/b');
    await pumpEventQueue();
    pending['beat-1']!.complete({'status': 'ok', 'beats': 'nope'});
    expect(await malformed.result, isNull);

    final error = t.track('/c');
    await pumpEventQueue();
    pending['beat-2']!.completeError(PlatformException(code: 'boom'));
    expect(await error.result, isNull);
  });

  test('runs are queued: the next starts when the one before ends', () async {
    final t = tracker();
    final first = t.track('/a');
    final second = t.track('/b');
    await pumpEventQueue();
    expect(calls.map((c) => c.method), ['track']);
    pending['beat-0']!.complete({'status': 'cancelled'});
    expect(await first.result, isNull);
    await pumpEventQueue();
    expect(calls.map((c) => (c.arguments as Map)['jobId']), [
      'beat-0',
      'beat-1',
    ]);
    pending['beat-1']!.complete({
      'status': 'ok',
      'beats': <double>[1],
      'downbeats': <double>[],
    });
    expect((await second.result)!.beats, [1]);
  });

  test('cancelling a running job asks the native side', () async {
    final job = tracker().track('/a');
    await pumpEventQueue();
    await job.cancel();
    expect(calls.map((c) => c.method), ['track', 'cancel']);
    expect(await job.result, isNull);
  });

  test('a queued job cancelled before it starts never runs', () async {
    final t = tracker();
    final first = t.track('/a');
    final second = t.track('/b');
    await pumpEventQueue();
    await second.cancel();
    expect(await second.result, isNull);
    pending['beat-0']!.complete({'status': 'cancelled'});
    await first.result;
    await pumpEventQueue();
    expect(calls.map((c) => c.method), ['track']);
  });
}

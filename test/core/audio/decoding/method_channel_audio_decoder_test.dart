import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';
import 'package:sonus_next/core/audio/decoding/method_channel_audio_decoder.dart';

/// Stands in for the Android side of the `audio_decode` channels.
class _FakeNative {
  _FakeNative() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      if (call.method == 'start') {
        final error = startError;
        if (error != null) throw error;
        final args = Map<Object?, Object?>.from(call.arguments as Map);
        final jobId = args['jobId']! as String;
        startedJobs.add(jobId);
        // Like the real channel: events follow on the platform thread.
        scheduleMicrotask(() => onStart?.call(jobId, args));
      }
      return null;
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, sink) {
          this.sink = sink;
          listens++;
        },
        onCancel: (arguments) {
          sink = null;
          cancels++;
        },
      ),
    );
  }

  final methods = const MethodChannel('com.sonus.sonus_next/audio_decode');
  final events = const EventChannel('com.sonus.sonus_next/audio_decode/events');
  final calls = <MethodCall>[];
  final startedJobs = <String>[];
  MockStreamHandlerEventSink? sink;
  PlatformException? startError;
  void Function(String jobId, Map<Object?, Object?> args)? onStart;
  int listens = 0;
  int cancels = 0;

  List<String> cancelledJobs() => [
    for (final call in calls)
      if (call.method == 'cancel') (call.arguments as Map)['jobId'] as String,
  ];

  void info(String jobId, {int? durationUs = 2000000}) => sink!.success({
    'jobId': jobId,
    'type': 'info',
    'mime': 'audio/mpeg',
    'decoderName': 'c2.android.mp3.decoder',
    'sampleRate': 44100,
    'channelCount': 2,
    'durationUs': durationUs,
    'bitrate': 320000,
    'targetSampleRate': 11025,
  });

  void chunk(String jobId, int index, int startFrame, int frames) =>
      sink!.success({
        'jobId': jobId,
        'type': 'chunk',
        'index': index,
        'startFrame': startFrame,
        'samples': Float32List(frames)..fillRange(0, frames, 0.25),
      });

  void terminal(
    String jobId,
    String type, {
    int outputFrames = 0,
    int? cancelLatencyUs,
  }) => sink!.success({
    'jobId': jobId,
    'type': type,
    'inputFrames': outputFrames * 4,
    'inputSampleRate': 44100,
    'outputFrames': outputFrames,
    'outputSampleRate': 11025,
    'elapsedUs': 50000,
    'startMemoryBytes': 100,
    'peakMemoryBytes': 200,
    'cancelLatencyUs': cancelLatencyUs,
  });

  void failed(String jobId, String code) => sink!.success({
    'jobId': jobId,
    'type': 'failed',
    'code': code,
    'message': 'native says $code',
  });

  /// Sends a well-formed decode of [chunks] chunks of [frames] each.
  void completeDecode(String jobId, {int chunks = 3, int frames = 11025}) {
    info(jobId);
    for (var i = 0; i < chunks; i++) {
      chunk(jobId, i, i * frames, frames);
    }
    terminal(jobId, 'completed', outputFrames: chunks * frames);
  }

  void dispose() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeNative native;
  late MethodChannelAudioDecoder decoder;

  setUp(() {
    native = _FakeNative();
    decoder = MethodChannelAudioDecoder(jobIdPrefix: 'test');
  });

  tearDown(() => native.dispose());

  test('a decode delivers info, ordered chunks, then completion', () async {
    native.onStart = (jobId, _) => native.completeDecode(jobId);

    final events = await decoder.decode('/music/a.mp3').events.toList();

    expect(events.first, isA<AudioDecodeInfo>());
    final info = (events.first as AudioDecodeInfo).info;
    expect(info.mime, 'audio/mpeg');
    expect(info.sampleRate, 44100);
    expect(info.channelCount, 2);
    expect(info.duration, const Duration(seconds: 2));
    expect(info.targetSampleRate, 11025);

    final chunks = events.whereType<AudioDecodeChunk>().toList();
    expect([for (final c in chunks) c.index], [0, 1, 2]);
    expect([for (final c in chunks) c.startFrame], [0, 11025, 22050]);
    expect(chunks.first.samples.first, 0.25);

    final done = events.last as AudioDecodeCompleted;
    expect(done.stats.outputFrames, 33075);
    expect(done.stats.decodedAudio, const Duration(seconds: 3));
    expect(done.stats.realtimeFactor, closeTo(60, 0.01));
    expect(done.stats.cancelLatency, isNull);
  });

  test('file paths and content URIs reach the native side unchanged', () async {
    native.onStart = (jobId, _) => native.completeDecode(jobId, chunks: 1);
    const content =
        'content://com.android.externalstorage.documents/document/primary%3AMusic%2Fa.flac';

    await decoder
        .decode('  /storage/emulated/0/Music/a b.mp3 ')
        .events
        .drain<void>();
    await decoder.decode(content, targetSampleRate: 22050).events.drain<void>();

    final starts = [
      for (final call in native.calls)
        if (call.method == 'start') call.arguments as Map,
    ];
    expect(starts[0]['source'], '/storage/emulated/0/Music/a b.mp3');
    expect(starts[0]['targetSampleRate'], 11025);
    expect(starts[0]['chunkFrames'], 11025);
    expect(starts[1]['source'], content);
    expect(starts[1]['targetSampleRate'], 22050);
    expect(starts[1]['chunkFrames'], 22050);
    expect(starts[0]['jobId'], isNot(starts[1]['jobId']));
  });

  test(
    'sources, rates and chunk sizes are validated before reaching native',
    () async {
      for (final job in [
        decoder.decode(''),
        decoder.decode('https://example.com/a.mp3'),
        decoder.decode('Music/a.mp3'),
        decoder.decode('/a.mp3', targetSampleRate: 44100),
        decoder.decode('/a.mp3', chunkFrames: 10),
      ]) {
        final events = await job.events.toList();
        expect(events.single, isA<AudioDecodeFailed>());
        expect(
          (events.single as AudioDecodeFailed).code,
          AudioDecodeErrorCode.invalidArgument,
        );
      }
      expect(native.calls, isEmpty);
    },
  );

  test('native failures arrive as structured codes', () async {
    for (final code in [
      'not_found',
      'permission_denied',
      'unreadable',
      'no_audio_track',
      'unsupported_format',
      'malformed_stream',
      'decoder_failure',
      'internal',
    ]) {
      native.onStart = (jobId, _) => native.failed(jobId, code);
      final events = await decoder.decode('/x.mp3').events.toList();
      final failure = events.single as AudioDecodeFailed;
      expect(failure.code.wireName, code);
      expect(failure.message, 'native says $code');
    }
  });

  test('a malformed source fails after the chunks decoded before it', () async {
    native.onStart = (jobId, _) {
      native.info(jobId);
      native.chunk(jobId, 0, 0, 11025);
      native.failed(jobId, 'malformed_stream');
    };
    final events = await decoder.decode('/broken.mp3').events.toList();
    expect(events.whereType<AudioDecodeChunk>(), hasLength(1));
    expect(
      (events.last as AudioDecodeFailed).code,
      AudioDecodeErrorCode.malformedStream,
    );
  });

  test('an unknown native code becomes internal', () {
    expect(
      AudioDecodeErrorCode.fromWire('something_new'),
      AudioDecodeErrorCode.internal,
    );
    expect(AudioDecodeErrorCode.fromWire(null), AudioDecodeErrorCode.internal);
  });

  test('a refused start (busy) is reported as a failure', () async {
    native.startError = PlatformException(code: 'busy', message: 'Too many');
    final events = await decoder.decode('/x.mp3').events.toList();
    final failure = events.single as AudioDecodeFailed;
    expect(failure.code, AudioDecodeErrorCode.busy);
    expect(failure.message, 'Too many');
  });

  test(
    'out-of-order chunks fail the job and cancel the native decode',
    () async {
      native.onStart = (jobId, _) {
        native.info(jobId);
        native.chunk(jobId, 0, 0, 100);
        native.chunk(jobId, 2, 100, 100); // index 1 is missing
      };
      final job = decoder.decode('/x.mp3');
      final events = await job.events.toList();
      expect(events.whereType<AudioDecodeChunk>(), hasLength(1));
      final failure = events.last as AudioDecodeFailed;
      expect(failure.code, AudioDecodeErrorCode.protocol);
      await pumpEventQueue();
      expect(native.cancelledJobs(), [job.id]);
    },
  );

  test(
    'a gap in start frames and a chunk before info are violations',
    () async {
      native.onStart = (jobId, _) {
        native.info(jobId);
        native.chunk(jobId, 0, 0, 100);
        native.chunk(jobId, 1, 150, 100);
      };
      var events = await decoder.decode('/x.mp3').events.toList();
      expect(
        (events.last as AudioDecodeFailed).code,
        AudioDecodeErrorCode.protocol,
      );

      native.onStart = (jobId, _) => native.chunk(jobId, 0, 0, 100);
      events = await decoder.decode('/x.mp3').events.toList();
      expect(
        (events.last as AudioDecodeFailed).code,
        AudioDecodeErrorCode.protocol,
      );
    },
  );

  test(
    'a completion that disagrees with the chunks sent is a violation',
    () async {
      native.onStart = (jobId, _) {
        native.info(jobId);
        native.chunk(jobId, 0, 0, 100);
        native.terminal(jobId, 'completed', outputFrames: 999);
      };
      final events = await decoder.decode('/x.mp3').events.toList();
      expect(
        (events.last as AudioDecodeFailed).code,
        AudioDecodeErrorCode.protocol,
      );
    },
  );

  test('cancel asks native to stop and the job ends cancelled', () async {
    final started = Completer<String>();
    native.onStart = (jobId, _) {
      native.info(jobId);
      native.chunk(jobId, 0, 0, 100);
      started.complete(jobId);
    };
    final job = decoder.decode('/x.mp3');
    final events = <AudioDecodeEvent>[];
    final done = job.events.forEach(events.add);

    final jobId = await started.future;
    await job.cancel();
    expect(native.cancelledJobs(), [jobId]);
    native.terminal(
      jobId,
      'cancelled',
      outputFrames: 100,
      cancelLatencyUs: 4200,
    );
    await done;

    final cancelled = events.last as AudioDecodeCancelled;
    expect(cancelled.stats!.cancelLatency, const Duration(microseconds: 4200));
  });

  test(
    'cancelling before listening ends the job without native calls',
    () async {
      final job = decoder.decode('/x.mp3');
      await job.cancel();
      final events = await job.events.toList();
      expect(events.single, isA<AudioDecodeCancelled>());
      expect((events.single as AudioDecodeCancelled).stats, isNull);
      expect(native.calls, isEmpty);
    },
  );

  test('cancelling the subscription cancels the native decode', () async {
    final started = Completer<String>();
    native.onStart = (jobId, _) {
      native.info(jobId);
      started.complete(jobId);
    };
    final subscription = decoder.decode('/x.mp3').events.listen((_) {});
    final jobId = await started.future;
    await subscription.cancel();
    await pumpEventQueue();
    expect(native.cancelledJobs(), [jobId]);
  });

  test('concurrent jobs only see their own events', () async {
    native.onStart = (jobId, _) {
      if (native.startedJobs.length == 2) {
        // Interleave both jobs' events.
        final first = native.startedJobs[0];
        final second = native.startedJobs[1];
        native.info(first);
        native.info(second);
        native.chunk(second, 0, 0, 10);
        native.chunk(first, 0, 0, 20);
        native.terminal(first, 'completed', outputFrames: 20);
        native.terminal(second, 'completed', outputFrames: 10);
      }
    };
    final a = decoder.decode('/a.mp3').events.toList();
    final b = decoder.decode('/b.mp3').events.toList();
    final aEvents = await a;
    final bEvents = await b;
    expect(aEvents.whereType<AudioDecodeChunk>().single.samples.length, 20);
    expect(bEvents.whereType<AudioDecodeChunk>().single.samples.length, 10);
    expect(aEvents.last, isA<AudioDecodeCompleted>());
    expect(bEvents.last, isA<AudioDecodeCompleted>());
  });

  test('the event channel is released once no job is running', () async {
    native.onStart = (jobId, _) => native.completeDecode(jobId, chunks: 1);
    await decoder.decode('/a.mp3').events.drain<void>();
    await pumpEventQueue();
    expect(native.listens, 1);
    expect(native.cancels, 1);
  });

  test('the event channel failing fails running jobs', () async {
    final started = Completer<void>();
    native.onStart = (jobId, _) => started.complete();
    final events = decoder.decode('/x.mp3').events.toList();
    await started.future;
    native.sink!.error(code: 'boom', message: 'broken');
    final result = await events;
    expect(
      (result.single as AudioDecodeFailed).code,
      AudioDecodeErrorCode.internal,
    );
  });

  test('without a native decoder the job fails cleanly', () async {
    native.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          native.events,
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
    final events = await decoder.decode('/x.mp3').events.toList();
    expect(
      (events.single as AudioDecodeFailed).code,
      AudioDecodeErrorCode.internal,
    );
  });
}

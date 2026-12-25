// Sonus 1.7 AutoLyrics, AL3: the whisper.cpp provider over its channel,
// with a mocked platform side. No engine, model or audio is used.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/whisper_cpp_asr_provider.dart';

const _model = AsrModelDescriptor(
  id: 'test',
  fileName: 'test-model.bin',
  sizeBytes: 5,
  sha256: '2c26b46b68ffc68ff99b453c1d30413413422d706483bfa0f98a5e886266e7ae',
  label: 'test q5',
  dtwPreset: 'small.en',
  language: 'en',
);

final _transcript = jsonEncode({
  'engine': 'whisper.cpp v1.9.6',
  'segments': [
    {
      'startMs': 1000,
      'endMs': 3000,
      'noSpeech': 0.01,
      'text': ' Hello, world',
      'words': [
        {'text': ' Hello,', 'startMs': 1100, 'p': 0.9},
        {'text': ' world', 'startMs': 1500, 'p': 0.8},
        {'text': ' ', 'startMs': 1600, 'p': 0.1},
      ],
    },
    {
      'startMs': 4000,
      'endMs': 5000,
      'noSpeech': 0.02,
      'text': ' [MUSIC]',
      'words': [
        {'text': ' [MUSIC]', 'startMs': 4000, 'p': 0.5},
      ],
    },
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(WhisperCppAsrProvider.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory root;
  late AsrModelStore store;
  late List<MethodCall> calls;
  late Map<String, Object?> engineReply;
  late Future<Object?> Function(MethodCall call) onTranscribe;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_al3_provider');
    store = AsrModelStore(supportDirectory: () async => root);
    calls = [];
    engineReply = {'available': true, 'label': 'whisper.cpp v1.9.6'};
    onTranscribe = (_) async => {'status': 'ok', 'transcript': _transcript};
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'engine' => engineReply,
        'transcribe' => onTranscribe(call),
        'cancel' => null,
        _ => throw MissingPluginException(),
      };
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  Future<void> installModel([String bytes = 'model']) async {
    final file = await store.fileFor(_model);
    await file.parent.create(recursive: true);
    await file.writeAsString(bytes);
  }

  WhisperCppAsrProvider provider() => WhisperCppAsrProvider(
    store: store,
    model: _model,
    pollInterval: const Duration(milliseconds: 5),
  );

  group('availability', () {
    test('unavailable until refreshed with the engine and the model', () async {
      final asr = provider();
      expect(asr.isAvailable, isFalse);
      expect(await asr.refresh(), isFalse, reason: 'no model file');
      await installModel();
      expect(await asr.refresh(), isTrue);
    });

    test('a model file of the wrong size is not available', () async {
      await installModel('mode');
      expect(await provider().refresh(), isFalse);
    });

    test('no native library for this device: unavailable', () async {
      await installModel();
      engineReply = {'available': false, 'label': 'unavailable'};
      expect(await provider().refresh(), isFalse);
    });

    test(
      'no channel (tests, other platforms): unavailable, no throw',
      () async {
        messenger.setMockMethodCallHandler(channel, null);
        await installModel();
        expect(await provider().refresh(), isFalse);
      },
    );

    test('transcribing while unavailable never reaches the engine', () async {
      await expectLater(
        provider().transcribe(
          const AsrRequest(songId: 's', audioPath: '/a.mp3'),
        ),
        throwsA(isA<AsrEngineUnavailable>()),
      );
      expect(calls.where((c) => c.method == 'transcribe'), isEmpty);
    });
  });

  group('background work (AL5 §11)', () {
    test('hands the background work the same model and settings as its '
        'own runs, only once available', () async {
      final asr = provider();
      expect(await asr.backgroundEngine(), isNull);
      await installModel();
      await asr.refresh();
      final engine = (await asr.backgroundEngine())!;
      expect(engine.modelPath, (await store.fileFor(_model)).path);
      expect(engine.modelSizeBytes, _model.sizeBytes);
      expect(engine.modelSha256, _model.sha256);
      expect(engine.modelLabel, _model.label);
      expect(engine.optionsKey, 'threads=4;language=en;dtw=small.en;beam=5');
      expect(asr.engineLabel, 'whisper.cpp v1.9.6');
    });

    test('song failure codes are the same for both sides', () {
      expect(
        WhisperCppAsrProvider.songFailureCodeOf('audio_unavailable'),
        'audioUnavailable',
      );
      expect(
        WhisperCppAsrProvider.songFailureCodeOf('time_limit'),
        'timeLimit',
      );
      expect(
        WhisperCppAsrProvider.songFailureCodeOf('internal'),
        'engineError',
      );
      expect(WhisperCppAsrProvider.songFailureCodeOf(null), 'engineError');
    });
  });

  group('a run', () {
    late WhisperCppAsrProvider asr;

    setUp(() async {
      await installModel();
      asr = provider();
      await asr.refresh();
    });

    test(
      'asks for the pinned model by size and checksum, on the device',
      () async {
        await asr.transcribe(
          const AsrRequest(songId: 's', audioPath: '/music/a.mp3'),
        );
        final args =
            calls.singleWhere((c) => c.method == 'transcribe').arguments
                as Map<Object?, Object?>;
        expect(args['audioPath'], '/music/a.mp3');
        expect(args['modelPath'], (await store.fileFor(_model)).path);
        expect(args['modelSizeBytes'], 5);
        expect(args['modelSha256'], _model.sha256);
        expect(args['dtwPreset'], 'small.en');
        expect(args['language'], 'en');
        expect(args['beamSize'], 5);
      },
    );

    test(
      'reads words and segments, trimmed, with the engine and model',
      () async {
        final t = await asr.transcribe(
          const AsrRequest(songId: 's', audioPath: '/a.mp3'),
        );
        expect(t.engine, 'whisper.cpp v1.9.6 test q5');
        expect(t.words.map((w) => w.text), ['Hello,', 'world', '[MUSIC]']);
        expect(t.words.first.start, const Duration(milliseconds: 1100));
        expect(t.words.first.probability, 0.9);
        expect(t.segments, hasLength(2));
        expect(t.segments.first.text, 'Hello, world');
        expect(t.segments.first.noSpeechProbability, 0.01);
      },
    );

    test('a stop asked during the run cancels the engine and returns no '
        'transcript, even if the engine finished', () async {
      final release = Completer<void>();
      onTranscribe = (_) async {
        await release.future;
        return {'status': 'ok', 'transcript': _transcript};
      };
      var stop = false;
      final run = asr.transcribe(
        AsrRequest(songId: 's', audioPath: '/a.mp3', shouldStop: () => stop),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls.where((c) => c.method == 'cancel'), isEmpty);
      stop = true;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final cancels = calls.where((c) => c.method == 'cancel').toList();
      expect(cancels, hasLength(1));
      final transcribeCall = calls.singleWhere((c) => c.method == 'transcribe');
      expect(
        (cancels.single.arguments as Map)['jobId'],
        (transcribeCall.arguments as Map)['jobId'],
      );
      release.complete();
      await expectLater(run, throwsA(isA<AsrCancelled>()));
    });

    test(
      'a stop asked before the run starts never reaches the engine',
      () async {
        await expectLater(
          asr.transcribe(
            AsrRequest(
              songId: 's',
              audioPath: '/a.mp3',
              shouldStop: () => true,
            ),
          ),
          throwsA(isA<AsrCancelled>()),
        );
        expect(calls.where((c) => c.method == 'transcribe'), isEmpty);
      },
    );

    test('the engine reporting cancelled is AsrCancelled', () async {
      onTranscribe = (_) async => {'status': 'cancelled'};
      await expectLater(
        asr.transcribe(const AsrRequest(songId: 's', audioPath: '/a.mp3')),
        throwsA(isA<AsrCancelled>()),
      );
    });

    for (final code in [
      'model_integrity',
      'model_missing',
      'model_error',
      'engine_unavailable',
    ]) {
      test(
        '$code is the engine, not the song: unavailable until refreshed',
        () async {
          onTranscribe = (_) async => {'status': 'failed', 'code': code};
          await expectLater(
            asr.transcribe(const AsrRequest(songId: 's', audioPath: '/a.mp3')),
            throwsA(isA<AsrEngineUnavailable>()),
          );
          expect(asr.isAvailable, isFalse);
        },
      );
    }

    for (final (code, failure) in [
      ('audio_unavailable', 'audioUnavailable'),
      ('audio_undecodable', 'audioUndecodable'),
      ('audio_too_long', 'audioTooLong'),
      ('engine_error', 'engineError'),
      ('internal', 'engineError'),
    ]) {
      test('$code fails the song as $failure', () async {
        onTranscribe = (_) async => {'status': 'failed', 'code': code};
        await expectLater(
          asr.transcribe(const AsrRequest(songId: 's', audioPath: '/a.mp3')),
          throwsA(
            isA<AsrEngineFailure>().having(
              (f) => f.failureCode,
              'failureCode',
              failure,
            ),
          ),
        );
        expect(asr.isAvailable, isTrue);
      });
    }

    test(
      'a malformed transcript is an engine failure, never partial text',
      () async {
        onTranscribe = (_) async => {
          'status': 'ok',
          'transcript': '{"segments":[{"startMs":1',
        };
        await expectLater(
          asr.transcribe(const AsrRequest(songId: 's', audioPath: '/a.mp3')),
          throwsA(isA<AsrEngineFailure>()),
        );
      },
    );
  });
}

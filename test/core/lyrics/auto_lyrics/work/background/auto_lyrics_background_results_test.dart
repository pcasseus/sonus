// Sonus 1.7 AutoLyrics: the background results the app reads, and the
// provider that uses them before the engine. Temporary folders and invented
// text only; no engine, model or audio.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/auto_lyrics_background_results.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/auto_lyrics_background_scheduler.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/background_transcript_provider.dart';

/// Exactly what BackgroundResultTest.writesTheContractFileExactly (Kotlin)
/// asserts the worker writes.
const _kotlinContract =
    r'{"version":1,"songId":"s1","audioPath":"/music/a.mp3",'
    r'"audioSignature":"sig-a","modelSha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",'
    r'"optionsKey":"threads=4;language=en;dtw=small.en;beam=5",'
    r'"engine":"whisper.cpp v1.9.6 small.en q5_1","createdAtMs":42,"status":"ok",'
    r'"transcriptSha256":"cf84482b9efdd9291a36643471c6e09c79a69623f87a7b61265b660e54e69eaf",'
    r'"transcript":"{\"segments\":[]}"}';

final _sha = 'b' * 64;
const _options = 'threads=4;language=en;dtw=small.en;beam=5';

const _engine = AutoLyricsBackgroundEngine(
  modelPath: '/models/m.bin',
  modelSizeBytes: 10,
  modelSha256:
      'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
  modelLabel: 'small.en q5_1',
  threads: 4,
  language: 'en',
  dtwPreset: 'small.en',
  beamSize: 5,
);

final _transcript = jsonEncode({
  'segments': [
    {
      'startMs': 1000,
      'endMs': 3000,
      'noSpeech': 0.01,
      'text': ' Hello world',
      'words': [
        {'text': ' Hello', 'startMs': 1100, 'p': 0.9},
        {'text': ' world', 'startMs': 1500, 'p': 0.8},
      ],
    },
  ],
});

String _result({
  String songId = 's1',
  String audioPath = '/music/a.mp3',
  String? signature = 'sig-a',
  String? modelSha,
  String options = _options,
  String? transcript,
  String? failure,
  String? digest,
  int version = 1,
}) {
  final body = <String, Object?>{
    'version': version,
    'songId': songId,
    'audioPath': audioPath,
    'audioSignature': signature,
    'modelSha256': modelSha ?? _sha,
    'optionsKey': options,
    'engine': 'whisper.cpp v1.9.6 small.en q5_1',
    'createdAtMs': 1,
  };
  if (failure != null) {
    body['status'] = 'failed';
    body['code'] = failure;
  } else {
    final text = transcript ?? _transcript;
    body['status'] = 'ok';
    body['transcriptSha256'] =
        digest ?? sha256.convert(utf8.encode(text)).toString();
    body['transcript'] = text;
  }
  return jsonEncode(body);
}

class _Engine implements AsrWordTimestampProvider {
  final requests = <AsrRequest>[];

  @override
  bool get isAvailable => true;

  @override
  Future<AsrTranscript> transcribe(AsrRequest request) async {
    requests.add(request);
    return const AsrTranscript(words: [], engine: 'engine');
  }
}

void main() {
  late Directory root;
  late AutoLyricsBackgroundResults results;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_al_background');
    results = AutoLyricsBackgroundResults(directory: () async => root.path);
  });

  tearDown(() => root.delete(recursive: true));

  Future<File> write(String name, String json) =>
      File('${root.path}/$name.json').writeAsString(json);

  Future<AutoLyricsBackgroundResult?> find({
    String songId = 's1',
    String audioPath = '/music/a.mp3',
    String? signature = 'sig-a',
    String? modelSha,
    String options = _options,
  }) => results.find(
    songId: songId,
    audioPath: audioPath,
    audioSignature: signature,
    modelSha256: modelSha ?? _sha,
    optionsKey: options,
  );

  group('parse', () {
    test('reads the file Kotlin writes', () {
      final result = AutoLyricsBackgroundResult.parse(_kotlinContract)!;
      expect(result.songId, 's1');
      expect(result.audioPath, '/music/a.mp3');
      expect(result.audioSignature, 'sig-a');
      expect(result.modelSha256, _sha);
      expect(result.optionsKey, _options);
      expect(result.engine, 'whisper.cpp v1.9.6 small.en q5_1');
      expect(result.transcriptJson, '{"segments":[]}');
      expect(result.failureCode, isNull);
    });

    test('the settings key is the one Kotlin builds', () {
      expect(_engine.optionsKey, _options);
    });

    test('reads a failure', () {
      final result = AutoLyricsBackgroundResult.parse(
        _result(failure: 'time_limit', signature: null),
      )!;
      expect(result.failureCode, AutoLyricsBackgroundResult.timeLimitCode);
      expect(result.transcriptJson, isNull);
      expect(result.audioSignature, isNull);
    });

    test('refuses anything damaged, foreign or of another version', () {
      expect(AutoLyricsBackgroundResult.parse(''), isNull);
      expect(AutoLyricsBackgroundResult.parse('[1]'), isNull);
      expect(AutoLyricsBackgroundResult.parse(_result(version: 2)), isNull);
      expect(
        AutoLyricsBackgroundResult.parse(_result(digest: 'c' * 64)),
        isNull,
      );
      final torn = _kotlinContract.substring(0, _kotlinContract.length - 3);
      expect(AutoLyricsBackgroundResult.parse(torn), isNull);
      final noSong = jsonDecode(_result()) as Map<String, Object?>
        ..remove('songId');
      expect(AutoLyricsBackgroundResult.parse(jsonEncode(noSong)), isNull);
      final otherStatus = jsonDecode(_result()) as Map<String, Object?>
        ..['status'] = 'maybe';
      expect(AutoLyricsBackgroundResult.parse(jsonEncode(otherStatus)), isNull);
    });
  });

  group('the results folder', () {
    test('finds the result for exactly this recognition', () async {
      await write('k1', _result());
      expect((await find())!.transcriptJson, _transcript);
      // Found again: finding does not consume it.
      expect(await find(), isNotNull);
    });

    test('deletes results of the song made for another file, signature, '
        'model or setting, and keeps other songs', () async {
      for (final (name, json) in [
        ('path', _result(audioPath: '/music/old.mp3')),
        ('sig', _result(signature: 'old')),
        ('model', _result(modelSha: 'c' * 64)),
        ('options', _result(options: 'threads=2')),
        ('other', _result(songId: 's2')),
      ]) {
        await write(name, json);
      }
      expect(await find(), isNull);
      final left = root.listSync().map((e) => e.uri.pathSegments.last);
      expect(left, ['other.json']);
      expect(await results.songIds(), {'s2'});
    });

    test('damaged files are deleted; temporary files are left to the '
        'writer', () async {
      await write('bad', '{"version":1,');
      await File('${root.path}/k.json.tmp').writeAsString('half');
      await write('good', _result());
      expect(await results.songIds(), {'s1'});
      final left = root.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(left, {'good.json', 'k.json.tmp'});
    });

    test('discard removes every result of a song', () async {
      await write('a', _result());
      await write('b', _result(songId: 's2'));
      await results.discard('s1');
      expect(await results.songIds(), {'s2'});
    });

    test('no folder: nothing', () async {
      final none = AutoLyricsBackgroundResults(directory: () async => null);
      expect(await none.songIds(), isEmpty);
      await none.discard('s1');
      final missing = AutoLyricsBackgroundResults(
        directory: () async => '${root.path}/missing',
      );
      expect(await missing.songIds(), isEmpty);
    });
  });

  group('BackgroundTranscriptProvider', () {
    late _Engine engine;
    late BackgroundTranscriptProvider provider;

    setUp(() {
      engine = _Engine();
      provider = BackgroundTranscriptProvider(
        results: results,
        engine: () async => _engine,
        fallback: engine,
      );
    });

    AsrRequest request({bool Function()? stop, String? signature = 'sig-a'}) =>
        AsrRequest(
          songId: 's1',
          audioPath: '/music/a.mp3',
          audioSignature: signature,
          shouldStop: stop,
        );

    test('uses a kept transcript and never runs the engine', () async {
      await write('k', _result());
      final transcript = await provider.transcribe(request());
      expect(engine.requests, isEmpty);
      expect(transcript.engine, 'whisper.cpp v1.9.6 small.en q5_1');
      expect(transcript.words.map((w) => w.text), ['Hello', 'world']);
      expect(transcript.segments.single.text, 'Hello world');
    });

    test('a kept failure is the same failure as the engine would give; a '
        'time limit is the retryable timeLimit', () async {
      for (final (wire, code) in [
        ('time_limit', 'timeLimit'),
        ('audio_unavailable', 'audioUnavailable'),
        ('audio_undecodable', 'audioUndecodable'),
        ('audio_too_long', 'audioTooLong'),
        ('engine_error', 'engineError'),
        ('internal', 'engineError'),
      ]) {
        await write('k', _result(failure: wire));
        await expectLater(
          provider.transcribe(request()),
          throwsA(
            isA<AsrEngineFailure>().having(
              (f) => f.failureCode,
              'failureCode',
              code,
            ),
          ),
          reason: wire,
        );
      }
      expect(engine.requests, isEmpty);
    });

    test('without a matching result the engine runs', () async {
      await write('k', _result(signature: 'other'));
      await provider.transcribe(request());
      expect(engine.requests, hasLength(1));
      expect(engine.requests.single.audioSignature, 'sig-a');
      expect(root.listSync(), isEmpty);
    });

    test('without a model nothing kept is used', () async {
      await write('k', _result());
      final noModel = BackgroundTranscriptProvider(
        results: results,
        engine: () async => null,
        fallback: engine,
      );
      await noModel.transcribe(request());
      expect(engine.requests, hasLength(1));
    });

    test('a stop asked for is honoured before a kept result is used', () async {
      await write('k', _result());
      await expectLater(
        provider.transcribe(request(stop: () => true)),
        throwsA(isA<AsrCancelled>()),
      );
    });

    test('kept results only: nothing kept means unavailable, and nothing '
        'runs', () async {
      final keptOnly = BackgroundTranscriptProvider(
        results: results,
        engine: () async => _engine,
      );
      expect(keptOnly.isAvailable, isTrue);
      await expectLater(
        keptOnly.transcribe(request()),
        throwsA(isA<AsrEngineUnavailable>()),
      );
      await write('k', _result());
      expect((await keptOnly.transcribe(request())).words, hasLength(2));
    });
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_service.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_measurement.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';
import 'package:sonus_next/core/audio/decoding/audio_decoder.dart';
import 'package:sonus_next/debug/audio_decode_harness/audio_decode_harness_page.dart';
import 'package:sonus_next/debug/audio_decode_harness/analysis_plan_record.dart';
import 'package:sonus_next/debug/audio_decode_harness/decode_measurement_plan.dart';

const _stats = AudioDecodeStats(
  inputFrames: 44100,
  inputSampleRate: 44100,
  outputFrames: 2000,
  outputSampleRate: 11025,
  elapsed: Duration(milliseconds: 20),
  startMemoryBytes: 1,
  peakMemoryBytes: 2,
  cancelLatency: null,
);

/// Decodes every source as two 1000-frame chunks; `cancel()` ends it.
class _FakeDecoder implements AudioDecoder {
  _FakeDecoder({this.chunkDelay = Duration.zero});

  final Duration chunkDelay;
  final calls = <String>[];
  final decoderNames = <String?>[];
  final levelRequests = <bool>[];

  @override
  AudioDecodeJob decode(
    String source, {
    int targetSampleRate = 11025,
    int? chunkFrames,
    bool measureLevels = false,
    String? decoderName,
  }) {
    calls.add('$source@$targetSampleRate');
    decoderNames.add(decoderName);
    levelRequests.add(measureLevels);
    return _FakeJob(source, chunkDelay);
  }
}

class _FakeJob implements AudioDecodeJob {
  _FakeJob(this.id, [this.chunkDelay = Duration.zero]);

  final Duration chunkDelay;

  @override
  final String id;
  bool _cancelled = false;

  @override
  Stream<AudioDecodeEvent> get events async* {
    yield const AudioDecodeInfo(
      AudioSourceInfo(
        mime: 'audio/mpeg',
        decoderName: 'fake',
        sampleRate: 44100,
        channelCount: 2,
        duration: Duration(milliseconds: 181),
        bitrate: 320000,
        targetSampleRate: 11025,
      ),
    );
    for (var i = 0; i < 2; i++) {
      await Future<void>.delayed(chunkDelay);
      if (_cancelled) {
        yield const AudioDecodeCancelled(_stats);
        return;
      }
      yield AudioDecodeChunk(
        index: i,
        startFrame: i * 1000,
        samples: Float32List(1000),
      );
    }
    yield const AudioDecodeCompleted(_stats);
  }

  @override
  Future<void> cancel() async => _cancelled = true;
}

class _FakeProbe implements PlaybackProbe {
  final log = <String>[];

  @override
  Future<void> start(String source, {required double volume}) async =>
      log.add('start $source $volume');

  @override
  void beginWindow() => log.add('begin');

  @override
  Map<String, Object?> endWindow() {
    log.add('end');
    return {'notPlayingSamples': 0};
  }

  @override
  Future<void> stop() async => log.add('stop');
}

Map<String, Object?> _plan({Object? playback}) => {
  'label': 'pass-1',
  'repeats': 2,
  'cancelRepeats': 1,
  'sources': [
    {'id': 'A', 'source': '/a.mp3'},
    {'id': 'B', 'source': 'content://media/external/audio/media/7'},
  ],
  'playback': ?playback,
};

/// Advances the page's two-second plan poll until [file] appears.
Future<void> _pumpUntil(WidgetTester tester, File file) async {
  for (var i = 0; i < 40 && !file.existsSync(); i++) {
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  group('plans', () {
    test('a valid plan is read with its defaults', () {
      final plan = DecodeMeasurementPlan.parse({
        'label': ' p ',
        'sources': [
          {'id': 'A', 'source': '/a.mp3'},
        ],
      });
      expect(plan.label, 'p');
      expect(plan.repeats, 3);
      expect(plan.cancelRepeats, 3);
      expect(plan.cancelAtFraction, 0.3);
      expect(plan.targetSampleRate, 11025);
      expect(plan.playbackSource, isNull);
      expect(plan.analyse, isFalse);
      expect(plan.decoderName, isNull);
    });

    test('F0-2 options are read', () {
      final plan = DecodeMeasurementPlan.parse({
        ..._plan(),
        'analyse': true,
        'decoderName': 'c2.android.flac.decoder',
      });
      expect(plan.analyse, isTrue);
      expect(plan.decoderName, 'c2.android.flac.decoder');
    });

    test('invalid plans are refused with a reason', () {
      for (final bad in <Object?>[
        null,
        <String, Object?>{},
        {'label': 'x', 'sources': <Object?>[]},
        {
          'label': 'x',
          'sources': [
            {'id': 'A'},
          ],
        },
        {..._plan(), 'repeats': 99},
        {..._plan(), 'cancelAtFraction': 1.5},
        {..._plan(), 'targetSampleRate': 44100},
        _plan(playback: {'volume': 0.1}),
        _plan(playback: {'source': '/b.flac', 'volume': 3}),
        {..._plan(), 'analyse': 'yes'},
        {..._plan(), 'decoderName': 'c2 sec; rm'},
        {..._plan(), 'decoderName': 7},
      ]) {
        expect(
          () => DecodeMeasurementPlan.parse(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });
  });

  group('the plan runner', () {
    test('runs full decodes and cancellations for every source', () async {
      final decoder = _FakeDecoder();
      final records = <Map<String, Object?>>[];
      await DecodeMeasurementPlanRunner(
        AudioDecodeMeasurer(decoder),
      ).run(DecodeMeasurementPlan.parse(_plan()), onRecord: records.add);

      expect(decoder.calls, hasLength(6));
      expect(
        [for (final r in records) '${r['id']} ${r['kind']} ${r['repeat']}'],
        [
          'A full 0',
          'A full 1',
          'A cancel 0',
          'B full 0',
          'B full 1',
          'B cancel 0',
        ],
      );
      expect(records.first['outcome'], 'completed');
      expect(records.first['plan'], 'pass-1');
      expect(records.first['playbackActive'], isFalse);
      expect(records.first.containsKey('playback'), isFalse);
      expect(records[2]['outcome'], 'cancelled');
      expect(records[2]['cancelRequested'], isTrue);
    });

    test('with playback, each run is a probe window', () async {
      final probe = _FakeProbe();
      final records = <Map<String, Object?>>[];
      await DecodeMeasurementPlanRunner(
        AudioDecodeMeasurer(_FakeDecoder()),
        playbackProbe: probe,
      ).run(
        DecodeMeasurementPlan.parse(
          _plan(playback: {'source': '/bed.flac', 'volume': 0.1}),
        ),
        onRecord: records.add,
      );
      expect(probe.log.first, 'start /bed.flac 0.1');
      expect(probe.log.last, 'stop');
      expect(probe.log.where((e) => e == 'begin'), hasLength(6));
      expect(records.every((r) => r['playbackActive'] == true), isTrue);
      expect(records.first['playback'], {'notPlayingSamples': 0});
    });

    test('the player is stopped even when recording fails', () async {
      final probe = _FakeProbe();
      await expectLater(
        DecodeMeasurementPlanRunner(
          AudioDecodeMeasurer(_FakeDecoder()),
          playbackProbe: probe,
        ).run(
          DecodeMeasurementPlan.parse(_plan(playback: {'source': '/bed.flac'})),
          onRecord: (_) => throw StateError('disk full'),
        ),
        throwsStateError,
      );
      expect(probe.log.last, 'stop');
    });

    test(
      'an analysis plan analyses and cancels through the analyser',
      () async {
        final decoder = _FakeDecoder();
        final analysed = <String>[];
        final records = <Map<String, Object?>>[];
        await DecodeMeasurementPlanRunner(
          AudioDecodeMeasurer(decoder),
          analyser:
              (
                source, {
                required targetSampleRate,
                decoderName,
                cancelAtFraction,
                measureLevels = true,
                detail = false,
              }) async {
                analysed.add(
                  '$source@$targetSampleRate/$decoderName/$cancelAtFraction/'
                  '$measureLevels/$detail',
                );
                return {'analysis': 'ok'};
              },
        ).run(
          DecodeMeasurementPlan.parse({
            ..._plan(),
            'analyse': true,
            'measureLevels': false,
            'detail': true,
            'decoderName': 'c2.android.flac.decoder',
          }),
          onRecord: records.add,
        );
        expect(analysed, hasLength(6));
        expect(
          analysed.first,
          '/a.mp3@11025/c2.android.flac.decoder/null/false/true',
        );
        expect(analysed[2], endsWith('/0.3/false/true'));
        expect(decoder.calls, isEmpty);
        expect(
          [for (final r in records) '${r['id']} ${r['kind']}'],
          [
            'A analysis',
            'A analysis',
            'A analysisCancel',
            'B analysis',
            'B analysis',
            'B analysisCancel',
          ],
        );
        expect(records.first['analysis'], 'ok');
      },
    );

    test('plan option types are checked', () {
      for (final bad in [
        {..._plan(), 'measureLevels': 'no'},
        {..._plan(), 'detail': 1},
      ]) {
        expect(() => DecodeMeasurementPlan.parse(bad), throwsFormatException);
      }
    });

    test('an analysis record can cancel and carry detail', () async {
      final record = await analysePlanSource(
        AudioAnalysisService(_FakeDecoder()),
        '/a.mp3',
        targetSampleRate: 11025,
        detail: true,
      );
      final detail = record['detail']! as Map<String, Object?>;
      expect(detail['energyDbfs'], isA<List<double>>());
      expect(detail['waveform100msMax'], isA<List<double>>());
      expect(record['cancelRoundTripMs'], isNull);

      final cancelled = await analysePlanSource(
        AudioAnalysisService(
          _FakeDecoder(chunkDelay: const Duration(milliseconds: 30)),
        ),
        '/a.mp3',
        targetSampleRate: 11025,
        cancelAtFraction: 0.01,
      );
      expect(cancelled['cancelRequested'], isTrue);
      expect((cancelled['analysis']! as Map)['status'], 'cancelled');
      expect(cancelled['cancelRoundTripMs'], isA<double>());
    });

    test('an analysis plan without an analyser is refused', () async {
      await expectLater(
        DecodeMeasurementPlanRunner(AudioDecodeMeasurer(_FakeDecoder())).run(
          DecodeMeasurementPlan.parse({..._plan(), 'analyse': true}),
          onRecord: (_) {},
        ),
        throwsStateError,
      );
    });

    test(
      'an analysis record carries the result and the decode measurements',
      () async {
        final decoder = _FakeDecoder();
        final record = await analysePlanSource(
          AudioAnalysisService(decoder),
          '/a.mp3',
          targetSampleRate: 11025,
          decoderName: 'c2.android.mp3.decoder',
        );
        expect(decoder.decoderNames.single, 'c2.android.mp3.decoder');
        expect(decoder.levelRequests.single, isTrue);
        expect(record['realtimeFactor'], closeTo(50, 0.01));
        expect(record['computeTimeMs'], isA<double>());
        final analysis = record['analysis']! as Map<String, Object?>;
        expect(analysis['version'], 2);
        // The fake decoder sends no levels: the record says so.
        expect(analysis['limitations'], contains('levels_unavailable'));
        expect(jsonEncode(record), isA<String>());
      },
    );

    test('a playback plan without a player is refused', () async {
      await expectLater(
        DecodeMeasurementPlanRunner(AudioDecodeMeasurer(_FakeDecoder())).run(
          DecodeMeasurementPlan.parse(_plan(playback: {'source': '/bed.flac'})),
          onRecord: (_) {},
        ),
        throwsStateError,
      );
    });
  });

  testWidgets('the harness runs a plan dropped into its folder', (
    tester,
  ) async {
    final folder = await tester.runAsync(
      () => Directory.systemTemp.createTemp('f01d_plan_test'),
    );
    addTearDown(() => folder!.deleteSync(recursive: true));
    final decoder = _FakeDecoder();

    await tester.pumpWidget(
      MaterialApp(
        home: AudioDecodeHarnessPage(
          decoder: decoder,
          planFolder: () async => folder,
          playbackProbe: _FakeProbe.new,
        ),
      ),
    );
    await tester.runAsync(
      () async => File(
        '${folder!.path}/plan.json',
      ).writeAsStringSync(jsonEncode(_plan())),
    );
    await _pumpUntil(tester, File('${folder!.path}/pass-1.done.json'));
    await tester.pump();

    expect(File('${folder.path}/pass-1.done.json').existsSync(), isTrue);
    expect(File('${folder.path}/plan.json').existsSync(), isFalse);
    final lines = File('${folder.path}/results/pass-1.jsonl').readAsLinesSync();
    expect(lines, hasLength(6));
    expect(jsonDecode(lines.first), containsPair('outcome', 'completed'));
    expect(find.text('Plan pass-1 finished: 6 runs'), findsOneWidget);

    // An invalid plan is set aside, not run.
    File('${folder.path}/plan.json').writeAsStringSync('{"label": ""}');
    await _pumpUntil(tester, File('${folder.path}/plan.invalid.json'));
    await tester.pump();
    expect(File('${folder.path}/plan.invalid.json').existsSync(), isTrue);
    expect(decoder.calls, hasLength(6));

    // Stop the poll timer.
    await tester.pumpWidget(const SizedBox());
  });
}

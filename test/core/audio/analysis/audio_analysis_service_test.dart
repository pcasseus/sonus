import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/analysis_parameters.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_service.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/beat_tracker_client.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/tracked_rhythm.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';
import 'package:sonus_next/core/audio/decoding/audio_decoder.dart';

import 'analysis_test_signals.dart';
import 'rhythm/rhythm_test_signals.dart';

// F0-2 pipeline: the service over a scripted decoder.

const int rate = 11025;

/// A decode that plays a script of events once listened to. With
/// [manual], the test pushes events itself.
class _FakeJob implements AudioDecodeJob {
  _FakeJob(this.id, this.script, {this.manual = false}) {
    controller = StreamController<AudioDecodeEvent>(
      onListen: () {
        if (!manual) unawaited(_play());
      },
      onCancel: () => subscriptionCancelled = true,
    );
  }

  @override
  final String id;
  final List<AudioDecodeEvent> script;
  final bool manual;
  late final StreamController<AudioDecodeEvent> controller;
  bool cancelCalled = false;
  bool subscriptionCancelled = false;

  @override
  Stream<AudioDecodeEvent> get events => controller.stream;

  Future<void> _play() async {
    for (final event in script) {
      await Future<void>.delayed(Duration.zero);
      if (controller.isClosed) return;
      controller.add(event);
      if (event.isTerminal) {
        await controller.close();
        return;
      }
    }
  }

  void push(AudioDecodeEvent event) => controller.add(event);

  @override
  Future<void> cancel() async {
    cancelCalled = true;
    if (controller.isClosed) return;
    controller.add(const AudioDecodeCancelled(null));
    await controller.close();
  }
}

class _FakeDecoder implements AudioDecoder {
  _FakeDecoder(this.scriptFor, {this.manual = false});

  final List<AudioDecodeEvent> Function(String source) scriptFor;
  final bool manual;
  final jobs = <_FakeJob>[];
  final requests = <({String source, int rate, bool levels})>[];

  @override
  AudioDecodeJob decode(
    String source, {
    int targetSampleRate = 11025,
    int? chunkFrames,
    bool measureLevels = false,
    String? decoderName,
  }) {
    requests.add((
      source: source,
      rate: targetSampleRate,
      levels: measureLevels,
    ));
    final job = _FakeJob(
      'job-${jobs.length}',
      scriptFor(source),
      manual: manual,
    );
    jobs.add(job);
    return job;
  }
}

/// A beat tracker whose runs the test completes.
class _FakeBeatTracker implements BeatTracker {
  final jobs = <_FakeTracking>[];

  @override
  BeatTrackingJob track(String source) {
    final job = _FakeTracking(source);
    jobs.add(job);
    return job;
  }
}

class _FakeTracking implements BeatTrackingJob {
  _FakeTracking(this.source);

  final String source;
  final completer = Completer<TrackedBeats?>();
  bool cancelled = false;

  @override
  Future<TrackedBeats?> get result => completer.future;

  @override
  Future<void> cancel() async {
    cancelled = true;
    if (!completer.isCompleted) completer.complete(null);
  }
}

/// Waits until the analysis has asked [tracker] for beats (after its
/// decode completed).
Future<void> _untilTracking(_FakeBeatTracker tracker) async {
  for (var i = 0; i < 100000 && tracker.jobs.isEmpty; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

AudioDecodeInfo _info({int durationMs = 4000, String mime = 'audio/flac'}) =>
    AudioDecodeInfo(
      AudioSourceInfo(
        mime: mime,
        decoderName: 'fake',
        sampleRate: 44100,
        channelCount: 2,
        duration: Duration(milliseconds: durationMs),
        bitrate: null,
        targetSampleRate: rate,
      ),
    );

AudioDecodeStats _stats(int inputFrames) => AudioDecodeStats(
  inputFrames: inputFrames,
  inputSampleRate: 44100,
  outputFrames: inputFrames ~/ 4,
  outputSampleRate: rate,
  elapsed: const Duration(milliseconds: 40),
  startMemoryBytes: 0,
  peakMemoryBytes: 0,
  cancelLatency: null,
);

/// One second of chunks per second of [samples], plus levels for [seconds]
/// of a stereo programme at [lufs].
List<AudioDecodeEvent> _decode(
  Float32List samples, {
  double lufs = -20,
  int durationMs = 4000,
  bool levels = true,
  bool complete = true,
}) {
  final seconds = samples.length / rate;
  final segments = segmentsFor([(seconds, lufs)], rate: 44100);
  final events = <AudioDecodeEvent>[_info(durationMs: durationMs)];
  var segment = 0;
  for (var i = 0, index = 0; i < samples.length; i += rate, index++) {
    final end = i + rate < samples.length ? i + rate : samples.length;
    events.add(
      AudioDecodeChunk(
        index: index,
        startFrame: i,
        samples: Float32List.sublistView(samples, i, end),
      ),
    );
    if (levels) {
      final count = (segments.length - segment).clamp(0, 10);
      if (count > 0) {
        events.add(
          AudioDecodeLevels(
            firstSegment: segment,
            sampleRate: 44100,
            channels: 2,
            channelWeights: Float64List.fromList([1, 1]),
            knownLayout: true,
            oversampling: 4,
            frames: Int32List.sublistView(
              segments.frames,
              segment,
              segment + count,
            ),
            weightedMeanSquare: Float64List.sublistView(
              segments.weightedMeanSquare,
              segment,
              segment + count,
            ),
            samplePeak: Float32List(count)..fillRange(0, count, 0.1),
            truePeak: Float32List(count)..fillRange(0, count, 0.11),
            overs: Int32List(count),
          ),
        );
        segment += count;
      }
    }
  }
  if (complete) events.add(AudioDecodeCompleted(_stats(samples.length * 4)));
  return events;
}

/// Exactly 4 s (44,100 frames): 0.5 s zeros, 3 s tone, 0.5 s zeros.
Float32List _programme() =>
    concat([zeros(5512), sine(33076, rate: rate), zeros(5512)]);

void main() {
  test('a decode is analysed end to end in a background isolate', () async {
    final decoder = _FakeDecoder((_) => _decode(_programme()));
    final service = AudioAnalysisService(decoder);
    final job = service.analyse('/music/a.flac');
    final result = await job.result;

    expect(decoder.requests.single, (
      source: '/music/a.flac',
      rate: 11025,
      levels: true,
    ));
    expect(result.status, AudioAnalysisStatus.complete);
    expect(result.limitations, isEmpty);
    expect(result.silence!.leading.inMilliseconds, closeTo(500, 10));
    expect(result.silence!.trailing!.inMilliseconds, closeTo(500, 10));
    expect(result.loudness!.integratedLufs, closeTo(-20, 1e-6));
    expect(result.peaks!.truePeak, closeTo(0.11, 1e-6));
    expect(result.energy!.length, 40);
    expect(result.waveform!.length, 400);
    expect(job.isDone, isTrue);
  });

  test('a slow final computation is not mistaken for a lost decode', () async {
    // Regression: the decode stream closes right after its completed
    // event; that must not fail an analysis whose computation is running.
    final decoder = _FakeDecoder((_) => _decode(_programme()));
    final service = AudioAnalysisService(
      decoder,
      runner: (compute) => Future<void>.delayed(
        const Duration(milliseconds: 50),
      ).then((_) => compute()),
    );
    final result = await service.analyse('/a').result;
    expect(result.status, AudioAnalysisStatus.complete);
  });

  test('the background isolate and inline give identical results', () async {
    final isolate = await AudioAnalysisService(
      _FakeDecoder((_) => _decode(_programme())),
    ).analyse('/a').result;
    final inline = await AudioAnalysisService(
      _FakeDecoder((_) => _decode(_programme())),
      runner: runAnalysisInline,
    ).analyse('/a').result;
    expect(inline.toJson(), isolate.toJson());
    expect(inline.waveform!.maximums, isolate.waveform!.maximums);
    expect(inline.energy!.levelsDbfs, isolate.energy!.levelsDbfs);
  });

  test('repeat analysis of the same source is identical', () async {
    final service = AudioAnalysisService(
      _FakeDecoder((_) => _decode(_programme())),
      runner: runAnalysisInline,
    );
    final a = await service.analyse('/a').result;
    final b = await service.analyse('/a').result;
    expect(b.toJson(), a.toJson());
    expect(b.loudness!.momentaryLufs, a.loudness!.momentaryLufs);
  });

  test('concurrent analyses stay independent', () async {
    final decoder = _FakeDecoder(
      (source) => source == '/loud'
          ? _decode(
              sine(framesOf(3, rate), rate: rate, dbfs: -6),
              lufs: -8,
              durationMs: 3000,
            )
          : _decode(_programme(), lufs: -30),
    );
    final service = AudioAnalysisService(decoder);
    final results = await Future.wait([
      service.analyse('/loud').result,
      service.analyse('/quiet').result,
    ]);
    expect(results[0].loudness!.integratedLufs, closeTo(-8, 1e-6));
    expect(results[1].loudness!.integratedLufs, closeTo(-30, 1e-6));
    expect(results[0].silence!.leading, Duration.zero);
    expect(results[1].silence!.leading.inMilliseconds, closeTo(500, 10));
  });

  test('cancelling stops the decode and the result is cancelled', () async {
    final decoder = _FakeDecoder((_) => const [], manual: true);
    final job = AudioAnalysisService(decoder).analyse('/a');
    final fake = decoder.jobs.single;
    fake.push(_info());
    fake.push(
      AudioDecodeChunk(index: 0, startFrame: 0, samples: Float32List(rate)),
    );
    await Future<void>.delayed(Duration.zero);
    expect(job.analysed, const Duration(seconds: 1));

    await job.cancel();
    final result = await job.result;
    expect(fake.cancelCalled, isTrue);
    expect(result.status, AudioAnalysisStatus.cancelled);
    expect(result.hasValues, isFalse);
    expect(job.analysed, Duration.zero); // accumulators released
    await job.cancel(); // a second cancel is harmless
  });

  test('cancelling after completion changes nothing', () async {
    final decoder = _FakeDecoder((_) => _decode(_programme()));
    final job = AudioAnalysisService(
      decoder,
      runner: runAnalysisInline,
    ).analyse('/a');
    final result = await job.result;
    await job.cancel();
    expect(decoder.jobs.single.cancelCalled, isFalse);
    expect(result.status, AudioAnalysisStatus.complete);
  });

  test('a decoder failure becomes a failed analysis with its code', () async {
    final decoder = _FakeDecoder(
      (_) => [
        _info(),
        AudioDecodeChunk(index: 0, startFrame: 0, samples: Float32List(rate)),
        const AudioDecodeFailed(AudioDecodeErrorCode.malformedStream, 'broken'),
      ],
    );
    final result = await AudioAnalysisService(decoder).analyse('/a').result;
    expect(result.status, AudioAnalysisStatus.failed);
    expect(result.failure!.code, 'malformed_stream');
    expect(result.hasValues, isFalse);
  });

  test('a decoder that is busy fails cleanly', () async {
    final decoder = _FakeDecoder(
      (_) => [
        const AudioDecodeFailed(
          AudioDecodeErrorCode.busy,
          'Too many decodes are running.',
        ),
      ],
    );
    final result = await AudioAnalysisService(decoder).analyse('/a').result;
    expect(result.failure!.code, 'busy');
  });

  test('a decode shorter than declared is incomplete', () async {
    // 4 s decoded of 6 s declared (lossless).
    final decoder = _FakeDecoder(
      (_) => _decode(_programme(), durationMs: 6000),
    );
    final result = await AudioAnalysisService(decoder).analyse('/a').result;
    expect(result.status, AudioAnalysisStatus.incomplete);
    expect(result.silence!.trailing, isNull);
    expect(result.completeness!.missing, const Duration(seconds: 2));
  });

  test('a stream that ends without a terminal event fails', () async {
    final decoder = _FakeDecoder((_) => const [], manual: true);
    final job = AudioAnalysisService(decoder).analyse('/a');
    final fake = decoder.jobs.single;
    fake.push(_info());
    await fake.controller.close();
    final result = await job.result;
    expect(result.status, AudioAnalysisStatus.failed);
    expect(result.failure!.code, AudioAnalysisFailure.analysisError);
    expect(result.failure!.message, contains('without a result'));
  });

  test('a stream error fails the analysis', () async {
    final decoder = _FakeDecoder((_) => const [], manual: true);
    final job = AudioAnalysisService(decoder).analyse('/a');
    decoder.jobs.single.controller.addError(StateError('channel broke'));
    final result = await job.result;
    expect(result.status, AudioAnalysisStatus.failed);
    expect(result.failure!.message, contains('channel broke'));
  });

  test('completion without info fails', () async {
    final decoder = _FakeDecoder((_) => [AudioDecodeCompleted(_stats(0))]);
    final result = await AudioAnalysisService(decoder).analyse('/a').result;
    expect(result.status, AudioAnalysisStatus.failed);
  });

  test('an error in the final computation fails the analysis', () async {
    final decoder = _FakeDecoder((_) => _decode(_programme()));
    final service = AudioAnalysisService(
      decoder,
      runner: (_) => Future.error(StateError('isolate died')),
    );
    final result = await service.analyse('/a').result;
    expect(result.status, AudioAnalysisStatus.failed);
    expect(result.failure!.message, contains('isolate died'));
  });

  test('the decode subscription is released when the analysis ends', () async {
    final decoder = _FakeDecoder((_) => const [], manual: true);
    final job = AudioAnalysisService(decoder).analyse('/a');
    final fake = decoder.jobs.single;
    fake.push(const AudioDecodeFailed(AudioDecodeErrorCode.unreadable, 'x'));
    await job.result;
    await Future<void>.delayed(Duration.zero);
    expect(fake.subscriptionCancelled, isTrue);
  });

  test('without levels the result says loudness is unavailable', () async {
    final decoder = _FakeDecoder((_) => _decode(_programme(), levels: false));
    final result = await AudioAnalysisService(decoder)
        .analyse(
          '/a',
          parameters: const AnalysisParameters(measureLevels: false),
        )
        .result;
    expect(decoder.requests.single.levels, isFalse);
    expect(result.status, AudioAnalysisStatus.complete);
    expect(result.loudness, isNull);
    expect(result.peaks!.truePeak, isNull);
    expect(result.limitations, contains(AnalysisLimitation.levelsUnavailable));
  });

  test('the analysis rate is passed to the decoder', () async {
    final decoder = _FakeDecoder(
      (_) => [const AudioDecodeFailed(AudioDecodeErrorCode.busy, 'x')],
    );
    await AudioAnalysisService(decoder)
        .analyse(
          '/a',
          parameters: const AnalysisParameters(targetSampleRate: 22050),
        )
        .result;
    expect(decoder.requests.single.rate, 22050);
  });

  group('F6 rhythm in the pipeline', () {
    final track = renderTrack(const TrackSpec(bpm: 120, seconds: 30));
    List<AudioDecodeEvent> script(String _) =>
        _decode(track.samples, durationMs: 30000);
    // The rhythm analysis is off by default (owner, 2026-12-14); these
    // tests exercise it through the controlled activation path.
    const on = AnalysisParameters(rhythm: RhythmParameters(enabled: true));

    test('off by default: the analysis is exactly as before F6', () async {
      expect(rhythmAnalysisActivated, isFalse);
      expect(AudioAnalysis.currentVersion, 1);
      expect(const AnalysisParameters().rhythm.enabled, isFalse);
      final result = await AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
      ).analyse('/a').result;
      expect(result.version, 1);
      expect(result.rhythm, isNull);
    });

    test('release builds never activate the rhythm analysis', () {
      final script = File('tool/build-release.ps1').readAsStringSync();
      expect(script, isNot(contains('SONUS_RHYTHM_ANALYSIS')));
    });

    test('a groove gets its tempo, beats and downbeats', () async {
      final result = await AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
      ).analyse('/a', parameters: on).result;
      expect(result.version, AudioAnalysis.currentVersion);
      final rhythm = result.rhythm!;
      expect(rhythm.tempo!.bpm, closeTo(120, 0.6));
      expect(fMeasure(rhythm.beats!.times, track.beats), greaterThan(0.97));
      expect(rhythm.downbeats, isNotNull);
      // Everything F0-2 measured is unchanged by the rhythm analysis.
      final without =
          await AudioAnalysisService(
                _FakeDecoder(script),
                runner: runAnalysisInline,
              )
              .analyse(
                '/a',
                parameters: const AnalysisParameters(
                  rhythm: RhythmParameters(enabled: false),
                ),
              )
              .result;
      expect(without.rhythm, isNull);
      expect(without.silence!.toJson(), result.silence!.toJson());
      expect(without.loudness!.toJson(), result.loudness!.toJson());
      expect(without.energy!.levelsDbfs, result.energy!.levelsDbfs);
    });

    test('the background isolate and inline agree on the rhythm', () async {
      final isolate = await AudioAnalysisService(
        _FakeDecoder(script),
      ).analyse('/a', parameters: on).result;
      final inline = await AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
      ).analyse('/a', parameters: on).result;
      expect(isolate.rhythm!.toJson(), inline.rhythm!.toJson());
      expect(isolate.rhythm!.beats!.times, inline.rhythm!.beats!.times);
    });

    test('the beat tracker\'s beats replace the heuristic\'s', () async {
      final tracker = _FakeBeatTracker();
      final job = AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
        beatTracker: tracker,
      ).analyse('/a', parameters: on);
      await _untilTracking(tracker);
      expect(tracker.jobs.single.source, '/a');
      expect(job.isDone, isFalse);
      // A grid a little off the true one, so its use is visible.
      final shifted = [for (final b in track.beats) b + 0.01];
      final downbeats = [
        for (var i = 0; i < shifted.length; i += 4) shifted[i],
      ];
      tracker.jobs.single.completer.complete(
        TrackedBeats(beats: shifted, downbeats: downbeats),
      );
      final result = await job.result;
      expect(result.status, AudioAnalysisStatus.complete);
      expect(result.rhythm!.beats!.times, shifted);
      expect(result.rhythm!.downbeats!.times, downbeats);
      expect(result.rhythm!.tempo!.bpm, closeTo(120, 0.1));
    });

    test('a tracker failure keeps the heuristic\'s beats', () async {
      final tracker = _FakeBeatTracker();
      final job = AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
        beatTracker: tracker,
      ).analyse('/a', parameters: on);
      await _untilTracking(tracker);
      tracker.jobs.single.completer.complete(null);
      final result = await job.result;
      final heuristic = await AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
      ).analyse('/a', parameters: on).result;
      expect(result.status, AudioAnalysisStatus.complete);
      expect(result.rhythm!.toJson(), heuristic.rhythm!.toJson());
      expect(result.rhythm!.beats!.times, heuristic.rhythm!.beats!.times);
    });

    test('cancelling while the tracker runs cancels both', () async {
      final tracker = _FakeBeatTracker();
      final job = AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
        beatTracker: tracker,
      ).analyse('/a', parameters: on);
      await _untilTracking(tracker);
      await job.cancel();
      expect(tracker.jobs.single.cancelled, isTrue);
      final result = await job.result;
      expect(result.status, AudioAnalysisStatus.cancelled);
    });

    test('without the rhythm analysis the tracker never runs', () async {
      final tracker = _FakeBeatTracker();
      final result = await AudioAnalysisService(
        _FakeDecoder(script),
        runner: runAnalysisInline,
        beatTracker: tracker,
      ).analyse('/a').result;
      expect(tracker.jobs, isEmpty);
      expect(result.rhythm, isNull);
    });

    test('a 4 s recording is analysed, with its tempo unknown', () async {
      final result = await AudioAnalysisService(
        _FakeDecoder((_) => _decode(_programme())),
        runner: runAnalysisInline,
      ).analyse('/a', parameters: on).result;
      expect(result.status, AudioAnalysisStatus.complete);
      expect(result.rhythm!.tempo, isNull);
    });
  });
}

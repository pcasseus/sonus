import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_measurement.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';
import 'package:sonus_next/core/audio/decoding/audio_decoder.dart';

/// Plays a scripted list of events; `cancel()` ends the stream cancelled.
class _ScriptedDecoder implements AudioDecoder {
  _ScriptedDecoder(this.script);

  final List<AudioDecodeEvent> Function(String source) script;
  final cancels = <String>[];

  @override
  AudioDecodeJob decode(
    String source, {
    int targetSampleRate = 11025,
    int? chunkFrames,
    bool measureLevels = false,
    String? decoderName,
  }) => _ScriptedJob(this, source, script(source));
}

class _ScriptedJob implements AudioDecodeJob {
  _ScriptedJob(this.decoder, this.id, this.script);

  final _ScriptedDecoder decoder;
  @override
  final String id;
  final List<AudioDecodeEvent> script;
  bool _cancelled = false;

  @override
  Stream<AudioDecodeEvent> get events async* {
    for (final event in script) {
      await Future<void>.delayed(Duration.zero);
      if (_cancelled) {
        yield const AudioDecodeCancelled(
          AudioDecodeStats(
            inputFrames: 4000,
            inputSampleRate: 44100,
            outputFrames: 1000,
            outputSampleRate: 11025,
            elapsed: Duration(milliseconds: 5),
            startMemoryBytes: 10,
            peakMemoryBytes: 20,
            cancelLatency: Duration(milliseconds: 3),
          ),
        );
        return;
      }
      yield event;
    }
  }

  @override
  Future<void> cancel() async {
    _cancelled = true;
    decoder.cancels.add(id);
  }
}

AudioDecodeChunk _chunk(int index, int frames, double value) =>
    AudioDecodeChunk(
      index: index,
      startFrame: index * frames,
      samples: Float32List(frames)..fillRange(0, frames, value),
    );

const _info = AudioDecodeInfo(
  AudioSourceInfo(
    mime: 'audio/flac',
    decoderName: 'c2.android.flac.decoder',
    sampleRate: 48000,
    channelCount: 2,
    duration: Duration(seconds: 1),
    bitrate: null,
    targetSampleRate: 11025,
  ),
);

const _stats = AudioDecodeStats(
  inputFrames: 48000,
  inputSampleRate: 48000,
  outputFrames: 11025,
  outputSampleRate: 11025,
  elapsed: Duration(milliseconds: 40),
  startMemoryBytes: 1000,
  peakMemoryBytes: 5000,
  cancelLatency: null,
);

void main() {
  test('a completed decode records counts, timings and levels', () async {
    final decoder = _ScriptedDecoder(
      (_) => [
        _info,
        for (var i = 0; i < 5; i++) _chunk(i, 2205, 0.5),
        const AudioDecodeCompleted(_stats),
      ],
    );
    final result = await AudioDecodeMeasurer(decoder).measure('/a.flac');

    expect(result.outcome, 'completed');
    expect(result.info!.mime, 'audio/flac');
    expect(result.chunkCount, 5);
    expect(result.totalFrames, 11025);
    expect(result.orderingOk, isTrue);
    expect(result.outputDuration, const Duration(seconds: 1));
    expect(result.peakAbs, 0.5);
    expect(result.rms, closeTo(0.5, 1e-9));
    expect(result.stats!.realtimeFactor, closeTo(25, 1e-9));
    expect(result.wallTime, isNotNull);
    expect(result.timeToFirstChunk, isNotNull);

    final json = result.toJson();
    expect(json['realtimeFactor'], closeTo(25, 1e-9));
    expect(json['peakMemoryDeltaBytes'], 4000);
    expect(json['orderingOk'], isTrue);
    expect(json['cancelRequested'], isFalse);
  });

  test('ordering problems are recorded independently', () async {
    final decoder = _ScriptedDecoder(
      (_) => [_info, _chunk(0, 100, 0.1), _chunk(2, 100, 0.1)],
    );
    final result = await AudioDecodeMeasurer(decoder).measure('/a.flac');
    expect(result.orderingOk, isFalse);
  });

  test('a cancellation test cancels at the requested fraction', () async {
    final decoder = _ScriptedDecoder(
      (_) => [
        _info,
        for (var i = 0; i < 10; i++) _chunk(i, 1103, 0.2),
        const AudioDecodeCompleted(_stats),
      ],
    );
    final result = await AudioDecodeMeasurer(
      decoder,
    ).measure('/a.flac', cancelAtFraction: 0.3);

    expect(result.outcome, 'cancelled');
    expect(decoder.cancels, hasLength(1));
    // 30 % of 11025 frames is 3307: the third chunk (3309 frames) crosses it.
    expect(result.chunkCount, 3);
    expect(result.cancelRoundTrip, isNotNull);
    expect(result.stats!.cancelLatency, const Duration(milliseconds: 3));
    expect(result.toJson()['nativeCancelLatencyMs'], 3.0);
  });

  test('failures keep their code and message', () async {
    final decoder = _ScriptedDecoder(
      (_) => [const AudioDecodeFailed(AudioDecodeErrorCode.notFound, 'gone')],
    );
    final result = await AudioDecodeMeasurer(decoder).measure('/missing.mp3');
    expect(result.outcome, 'failed');
    expect(result.errorCode, AudioDecodeErrorCode.notFound);
    expect(result.toJson()['errorCode'], 'not_found');
    expect(result.totalFrames, 0);
    expect(result.rms, 0);
  });
}

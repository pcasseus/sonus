// Offline Fusion evaluation: runs the app's own rhythm analysis (F6-1..3)
// on real recordings prepared as raw mono float32 PCM at 11,025 Hz
// (research/fusion-eval/scripts/prep_pcm.py), and writes one JSON per song.
// The audio never enters the repository; only this harness does.
//
// Usage (the app's code imports Flutter, so it runs under the test runner):
//   flutter test tool/fusion_eval/analyse_rhythm_test.dart \
//     --dart-define=PCM_DIR=<pcm_dir> --dart-define=OUT_DIR=<out_dir>
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sonus_next/core/audio/analysis/rhythm/onset_accumulator.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_analysis.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';

const _rate = 11025;
const _chunk = 4096;

/// The shipped gates, and the same analysis with the downbeat and phrase
/// gates opened so the raw confidences can be studied.
const _shipped = RhythmParameters(enabled: true);
const _open = RhythmParameters(
  enabled: true,
  downbeatMinConfidence: 0,
  phraseMinConfidence: 0,
);

void analyseAll(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('usage: analyse_rhythm.dart <pcm_dir> <out_dir>');
    exitCode = 64;
    return;
  }
  final out = Directory(args[1])..createSync(recursive: true);
  final files =
      Directory(args[0])
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.f32'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceAll('.f32', '');
    final features = onsetFeaturesOf(file);
    final watch = Stopwatch()..start();
    final shipped = computeRhythm(features, _shipped);
    final ms = watch.elapsedMilliseconds;
    final open = computeRhythm(features, _open);
    File('${out.path}/$name.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'song': name,
        'durationS': features.length / features.framesPerSecond,
        'computeMs': ms,
        'shipped': _json(shipped),
        'openGates': _json(open),
        'chroma': features.chroma,
      }),
    );
    stdout.writeln('$name: ${_summary(shipped)} | open: ${_summary(open)}');
  }
}

OnsetFeatures onsetFeaturesOf(File file) {
  final bytes = file.readAsBytesSync();
  final pcm = bytes.buffer.asFloat32List(0, bytes.lengthInBytes ~/ 4);
  final accumulator = OnsetAccumulator(_rate, _shipped);
  for (var i = 0; i < pcm.length; i += _chunk) {
    final end = i + _chunk < pcm.length ? i + _chunk : pcm.length;
    accumulator.add(Float32List.sublistView(pcm, i, end));
  }
  accumulator.finish();
  return accumulator.snapshot();
}

Map<String, Object?> _json(RhythmAnalysis r) => {
  ...r.toJson(),
  'beats': r.beats?.times.toList(),
  'beatConfidence': r.beats?.confidence,
  'downbeats': r.downbeats?.times.toList(),
  'downbeatConfidence': r.downbeats?.confidence,
  'phrases': [
    for (final p in r.phrases)
      {'t': p.time, 'bars': p.barsSincePrevious, 'c': p.confidence},
  ],
};

String _summary(RhythmAnalysis r) {
  final t = r.tempo;
  final tempo = t == null
      ? 'tempo ${r.tempoUnknown?.key}'
      : '${t.bpm.toStringAsFixed(1)} bpm c${t.confidence.toStringAsFixed(2)}';
  final down = r.downbeats == null
      ? 'downbeats ${r.downbeatsUnknown?.key}'
      : 'downbeats c${r.downbeats!.confidence.toStringAsFixed(2)}';
  return '$tempo, $down, phrases ${r.phrases.length}';
}

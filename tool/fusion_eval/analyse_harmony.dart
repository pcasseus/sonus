// Offline Fusion evaluation: the harmony (key) analysis on real
// recordings (raw mono float32 PCM at 11,025 Hz, see analyse_rhythm.dart).
// Usage: flutter test tool/fusion_eval/analyse_harmony_test.dart \
//   --dart-define=PCM_DIR=<pcm_dir> --dart-define=OUT_DIR=<out_dir>
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sonus_next/core/audio/analysis/harmony/harmony_analysis.dart';
import 'package:sonus_next/features/player/domain/transitions/harmonic_compatibility.dart';

const _rate = 11025;
const _names = [
  'C',
  'C#',
  'D',
  'Eb',
  'E',
  'F',
  'F#',
  'G',
  'Ab',
  'A',
  'Bb',
  'B',
];

void analyseHarmony(List<String> args) {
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
    final bytes = file.readAsBytesSync();
    final pcm = bytes.buffer.asFloat32List(0, bytes.lengthInBytes ~/ 4);
    final watch = Stopwatch()..start();
    final accumulator = HarmonyAccumulator(_rate);
    for (var i = 0; i < pcm.length; i += 4096) {
      accumulator.add(
        Float32List.sublistView(
          pcm,
          i,
          i + 4096 < pcm.length ? i + 4096 : pcm.length,
        ),
      );
    }
    accumulator.finish();
    final h = computeHarmony(accumulator.snapshot());
    final ms = watch.elapsedMilliseconds;
    String key(List<double>? c) {
      final k = c == null ? null : HarmonicCompatibility.estimateKey(c);
      if (k == null) return '-';
      return '${_names[k.tonic]}${k.minor ? 'm' : ''}'
          '(${k.camelot}${k.minor ? 'A' : 'B'} r${k.correlation.toStringAsFixed(2)})';
    }

    File('${out.path}/$name.json').writeAsStringSync(
      jsonEncode({
        'song': name,
        'ms': ms,
        'tuningCents': h.tuningCents,
        'intro': h.intro,
        'outro': h.outro,
        'whole': h.whole,
        'introConfidence': h.introConfidence,
        'outroConfidence': h.outroConfidence,
      }),
    );
    stdout.writeln(
      '$name | whole ${key(h.whole)} | intro ${key(h.intro)} '
      'c${h.introConfidence.toStringAsFixed(2)} | outro ${key(h.outro)} '
      'c${h.outroConfidence.toStringAsFixed(2)} | tune '
      '${h.tuningCents.toStringAsFixed(0)}c | ${ms}ms',
    );
  }
}

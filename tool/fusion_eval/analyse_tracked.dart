// Sonus 1.7 Fusion research harness: the rhythm facts the app would keep
// from the on-device beat tracker's beats (tracked_rhythm.dart), per song.
// Research tooling; nothing here ships. See analyse_tracked_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/tracked_rhythm.dart';

import 'analyse_rhythm.dart';

/// [pcmDir]: 11025 Hz mono f32 (`<song>.f32`); [trackedDir]: the tracker's
/// `<song>.json` (`{beats, downbeats}`); writes `<outDir>/<song>.json`.
void analyseTracked(String pcmDir, String trackedDir, String outDir) {
  final out = Directory(outDir)..createSync(recursive: true);
  const params = RhythmParameters(enabled: true);
  final files =
      Directory(pcmDir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.f32'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceAll('.f32', '');
    final trackedFile = File('$trackedDir/$name.json');
    if (!trackedFile.existsSync()) continue;
    final json =
        jsonDecode(trackedFile.readAsStringSync()) as Map<String, dynamic>;
    final tracked = TrackedBeats(
      beats: [for (final b in json['beats'] as List) (b as num).toDouble()],
      downbeats: [
        for (final b in json['downbeats'] as List) (b as num).toDouble(),
      ],
    );
    final r = rhythmFromTrackedBeats(tracked, onsetFeaturesOf(file), params);
    final row = {
      'song': name,
      'bpm': r.tempo?.bpm,
      'tempoConfidence': r.tempo?.confidence,
      'stability': r.tempo?.stability,
      'beatConfidence': r.beats?.confidence,
      'beats': r.beats?.times.length,
      'downbeatConfidence': r.downbeats?.confidence,
      'downbeats': r.downbeats?.times.length,
      'downbeatsUnknown': r.downbeatsUnknown?.key,
      'phrases': r.phrases.length,
      'phrasesUnknown': r.phrasesUnknown?.key,
    };
    File(
      '${out.path}/$name.json',
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(row));
    stdout.writeln(row.values.join('\t'));
  }
}

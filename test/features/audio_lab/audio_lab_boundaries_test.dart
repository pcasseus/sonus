// App Update 1.7 Audio Lab, S1-S4 boundaries: Audio Lab's code never
// reaches the main player, its engines, listening analytics, charts,
// Moments, sync or lyrics, and never writes audio files. A preview must
// never count as listening (proposed D3 rule A8), and Audio Edits are
// metadata only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final sources = [
    for (final entity in Directory(
      'lib/features/audio_lab',
    ).listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.dart')) entity,
  ];

  test('Audio Lab has source files to check', () {
    expect(sources.length, greaterThan(5));
  });

  test('imports nothing from playback, analytics, charts, Moments, sync or '
      'lyrics', () {
    final forbidden = RegExp(
      r"import '[^']*("
      r'playback_coordinator|player/application/engines|'
      r'player/application/services/playback|features/analytics/|'
      r'features/charts/|moments|features/sync/|features/lyrics/'
      r")[^']*'",
    );
    for (final file in sources) {
      final text = file.readAsStringSync();
      expect(
        forbidden.allMatches(text).map((m) => m.group(0)).toList(),
        isEmpty,
        reason: file.path,
      );
      expect(text, isNot(contains('PlaybackCoordinator(')), reason: file.path);
    }
  });

  test('never writes, deletes or re-encodes a file', () {
    // `marks.delete` / `edits.delete` are the repositories' soft deletes.
    final writes = RegExp(
      r'\.(writeAsBytes|writeAsString|openWrite|rename|copy)\(|'
      r'(?<!marks|edits)\.delete(Sync)?\(|'
      r'RandomAccessFile|FileMode\.write',
    );
    for (final file in sources) {
      expect(
        writes.allMatches(file.readAsStringSync()).toList(),
        isEmpty,
        reason: file.path,
      );
    }
  });
}

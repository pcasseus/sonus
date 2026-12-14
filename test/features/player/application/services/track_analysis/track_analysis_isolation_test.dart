// App Update 1.7 Audio Lab, F1-2: track analysis only reads playback state
// and writes its own cache. It reaches no listening, chart, sync, library
// write or playback-command code, so it cannot create a session, a
// qualified stream, a chart event or an edit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _directory = 'lib/features/player/application/services/track_analysis';

Iterable<String> _imports(File file) => RegExp(
  r'''^import\s+'([^']+)';''',
  multiLine: true,
).allMatches(file.readAsStringSync()).map((match) => match.group(1)!);

void main() {
  test('track analysis imports no listening, chart, sync or write code', () {
    const forbidden = [
      'features/analytics',
      'features/charts',
      'features/sync',
      'features/recovery',
      'features/library/application/services',
      'features/import/application',
      'application/controllers/playback_coordinator',
      'data/engines',
      'just_audio',
      'audio_service',
    ];
    final files = Directory(_directory)
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    final offenders = [
      for (final file in files)
        for (final import in _imports(file))
          if (forbidden.any(import.contains)) '${file.path}: $import',
    ];
    expect(offenders, isEmpty);
  });

  test('its only database writes are to the analysis cache', () {
    final sources = Directory(_directory)
        .listSync()
        .whereType<File>()
        .map((file) => file.readAsStringSync())
        .join('\n');
    expect(
      sources,
      isNot(
        matches(
          RegExp(
            r'\.(insert|update|delete|execute|rawInsert|rawUpdate|rawDelete)\(',
          ),
        ),
      ),
    );
  });
}

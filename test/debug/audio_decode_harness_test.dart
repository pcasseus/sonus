import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';
import 'package:sonus_next/core/audio/decoding/audio_decoder.dart';
import 'package:sonus_next/debug/audio_decode_harness/audio_decode_harness_main.dart';
import 'package:sonus_next/debug/audio_decode_harness/audio_decode_harness_page.dart';

class _OneShotDecoder implements AudioDecoder {
  final sources = <String>[];

  @override
  AudioDecodeJob decode(
    String source, {
    int targetSampleRate = 11025,
    int? chunkFrames,
    bool measureLevels = false,
    String? decoderName,
  }) {
    sources.add(source);
    return _Job(source);
  }
}

class _Job implements AudioDecodeJob {
  _Job(this.id);

  @override
  final String id;

  @override
  Stream<AudioDecodeEvent> get events => Stream.fromIterable(const [
    AudioDecodeFailed(
      AudioDecodeErrorCode.notFound,
      'The file does not exist.',
    ),
  ]);

  @override
  Future<void> cancel() async {}
}

Iterable<File> _dartFiles(String directory) => Directory(directory)
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'));

Iterable<String> _imports(File file) => RegExp(
  r'''^import\s+'([^']+)';''',
  multiLine: true,
).allMatches(file.readAsStringSync()).map((match) => match.group(1)!);

void main() {
  group('the decode harness is isolated from the app', () {
    test('nothing outside lib/debug imports it', () {
      final offenders = [
        for (final file in _dartFiles('lib'))
          if (!file.path.replaceAll(r'\', '/').contains('lib/debug/'))
            for (final import in _imports(file))
              if (import.contains('debug/audio_decode_harness')) file.path,
      ];
      expect(offenders, isEmpty);
    });

    test('the F0-2 analysis core is called only by the analysis cache and '
        'the F1-2 track analysis', () {
      // F1-2 is its first production caller. Playback, listening and stats
      // code still never use it directly.
      const callers = [
        'lib/core/audio/analysis/',
        'lib/core/audio/analysis_cache/',
        'lib/features/player/application/services/track_analysis/',
        'lib/debug/',
      ];
      final offenders = [
        for (final file in _dartFiles('lib'))
          if (!callers.any(file.path.replaceAll(r'\', '/').contains))
            for (final import in _imports(file))
              if (import.contains('core/audio/analysis/')) file.path,
      ];
      expect(offenders, isEmpty);
    });

    test('it reaches no library, playback, listening or sync code', () {
      const forbidden = [
        'core/database',
        'core/identity',
        'core/lyrics',
        'features/',
        'app/',
        'supabase',
        'sqflite',
        'audio_service',
      ];
      for (final directory in [
        'lib/debug/audio_decode_harness',
        'lib/core/audio/decoding',
        'lib/core/audio/analysis',
      ]) {
        for (final file in _dartFiles(directory)) {
          for (final import in _imports(file)) {
            for (final banned in forbidden) {
              expect(
                import.contains(banned),
                isFalse,
                reason: '${file.path} imports $import',
              );
            }
          }
        }
      }
    });

    test('only the harness playback probe uses a player', () {
      // F0-1-D: the probe plays with its own plain just_audio player inside
      // the QA install. The decoder and the rest of the harness never do.
      final users = [
        for (final directory in [
          'lib/debug/audio_decode_harness',
          'lib/core/audio/decoding',
          'lib/core/audio/analysis',
        ])
          for (final file in _dartFiles(directory))
            if (_imports(
              file,
            ).any((import) => import.startsWith('package:just_audio/')))
              file.path.replaceAll(r'\', '/'),
      ];
      expect(users, [
        'lib/debug/audio_decode_harness/just_audio_playback_probe.dart',
      ]);
    });
  });

  testWidgets('release builds refuse to run the harness', (tester) async {
    await tester.pumpWidget(const AudioDecodeHarnessApp(releaseBuild: true));
    expect(
      find.text('The decode harness is not available in release builds.'),
      findsOneWidget,
    );
    expect(find.byType(AudioDecodeHarnessPage), findsNothing);
  });

  testWidgets('it measures picked sources and shows structured errors', (
    tester,
  ) async {
    // Tall enough for every result card to be built.
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final decoder = _OneShotDecoder();
    await tester.pumpWidget(
      MaterialApp(
        home: AudioDecodeHarnessPage(
          decoder: decoder,
          pickSources: () async => ['content://media/audio/1'],
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('harness-pick')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('harness-path')),
      '/sdcard/a.mp3',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('harness-run')));
    await tester.pumpAndSettle();

    // Each source: one full decode and one cancellation run.
    expect(decoder.sources, [
      'content://media/audio/1',
      'content://media/audio/1',
      '/sdcard/a.mp3',
      '/sdcard/a.mp3',
    ]);
    expect(find.textContaining('not_found'), findsNWidgets(4));
    expect(find.text('Finished 4 runs'), findsOneWidget);
  });
}

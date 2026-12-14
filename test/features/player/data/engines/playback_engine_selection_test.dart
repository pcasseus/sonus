import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/data/engines/playback_engine_selection.dart';

void main() {
  test('just_audio stays the default engine', () {
    expect(
      selectPlaybackEngine(requested: '', isAndroid: true),
      PlaybackEngineKind.justAudio,
    );
  });

  test('the native mix engine is opt-in and Android only', () {
    expect(
      selectPlaybackEngine(requested: 'nativeMix', isAndroid: true),
      PlaybackEngineKind.nativeMix,
    );
    expect(
      selectPlaybackEngine(requested: 'nativeMix', isAndroid: false),
      PlaybackEngineKind.justAudio,
    );
    expect(
      selectPlaybackEngine(requested: 'somethingElse', isAndroid: true),
      PlaybackEngineKind.justAudio,
    );
  });

  test('this test build uses just_audio', () {
    expect(selectPlaybackEngine(), PlaybackEngineKind.justAudio);
  });

  test('release builds never opt in to the native engine (D4)', () {
    final script = File('tool/build-release.ps1').readAsStringSync();
    expect(script, isNot(contains('SONUS_PLAYBACK_ENGINE')));
  });
}

// App Update 1.7 (D1, F4-1): the Full Player's menu has an "Audio &
// Playback" shortcut that opens the same Settings page (no second settings
// system) over Now Playing. Back returns to the player; playback is never
// touched; End session still works.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/application/controllers/playback_preferences_controller.dart';
import 'package:sonus_next/features/player/data/services/playback_preferences_store.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/settings/presentation/pages/playback_settings_page.dart';

import '../../../../support/settings_test_fakes.dart';
import '../../../shell/presentation/widgets/shell_playback_slot_test.dart'
    as shell;

Finder _key(String value) => find.byKey(ValueKey<String>(value));

const _playing = PlaybackState(
  queue: PlaybackQueue(tracks: [shell.track1, shell.track2], currentIndex: 0),
  status: PlaybackStatus.playing,
  position: Duration(minutes: 1),
  duration: Duration(minutes: 3),
);

Future<PlaybackPreferencesController> _preferences() async {
  final storage = <String, String>{};
  final controller = PlaybackPreferencesController(
    store: PlaybackPreferencesStore.forTesting(
      getString: (key) async => storage[key],
      setString: (key, value) async => storage[key] = value,
    ),
    coordinator: PlaybackCoordinator(engine: FakeModeEngine()),
  );
  await controller.load();
  return controller;
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(_key('mini-player-open'));
  await tester.pumpAndSettle();
  await tester.tap(_key('now-playing-more'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the menu offers Audio & Playback before End session', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = shell.FakePlaybackEngine(initialState: _playing);
    addTearDown(engine.dispose);
    await tester.pumpWidget(shell.buildSubject(engine));
    await _openMenu(tester);

    final shortcut = _key('now-playing-audio-playback');
    final endSession = _key('now-playing-end-session');
    expect(
      find.descendant(of: shortcut, matching: find.text('Audio & Playback')),
      findsOneWidget,
    );
    expect(endSession, findsOneWidget);
    expect(
      tester.getRect(shortcut).top,
      lessThan(tester.getRect(endSession).top),
    );
    expect(tester.getSize(shortcut).height, greaterThanOrEqualTo(48));
  });

  testWidgets('opens the same Audio & Playback page over the player, with '
      'the shared preferences; Back returns to the player and playback is '
      'untouched', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = shell.FakePlaybackEngine(initialState: _playing);
    addTearDown(engine.dispose);
    final preferences = await _preferences();
    addTearDown(preferences.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<PlaybackPreferencesController?>.value(
        value: preferences,
        child: shell.buildSubject(engine),
      ),
    );
    await _openMenu(tester);

    await tester.tap(_key('now-playing-audio-playback'));
    await tester.pumpAndSettle();

    // The Settings page itself, not a copy.
    expect(find.byType(PlaybackSettingsPage), findsOneWidget);
    expect(_key('playback-settings-page'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Audio & Playback'),
      ),
      findsOneWidget,
    );
    // Its switch writes the one shared preference.
    await tester.tap(_key('playback-remember-shuffle-repeat'));
    await tester.pumpAndSettle();
    expect(preferences.preferences.rememberShuffleAndRepeat, isTrue);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackSettingsPage), findsNothing);
    expect(_key('now-playing-more'), findsOneWidget, reason: 'the player');

    expect(engine.stopCalls, 0);
    expect(engine.pauseCalls, 0);
    expect(engine.playCalls, 0);
    expect(engine.loadCalls, 0);
    expect(engine.seekCount, 0);
  });

  testWidgets('End session still stops and keeps the queue', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = shell.FakePlaybackEngine(initialState: _playing);
    addTearDown(engine.dispose);
    await tester.pumpWidget(shell.buildSubject(engine));
    await _openMenu(tester);

    await tester.tap(_key('now-playing-end-session'));
    await tester.pumpAndSettle();

    expect(engine.stopCalls, 1);
    expect(engine.loadCalls, 0);
    expect(find.byType(PlaybackSettingsPage), findsNothing);
  });
}

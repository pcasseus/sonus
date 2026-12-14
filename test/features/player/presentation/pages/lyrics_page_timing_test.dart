// App Update 1.7 L2: the Lyrics page's timing controls move synchronised
// lyrics earlier or later through the listener's stored offset.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/repositories/lyrics_editing_repository.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/player/presentation/pages/lyrics_page.dart';

import 'lyrics_page_test.dart' show FakePlaybackEngine, playbackState;
import 'lyrics_row_store.dart';

const _synced =
    '[00:05.00]First lyric\n[00:10.00]Second lyric\n'
    '[00:15.00]Third lyric';

class _Harness {
  _Harness({Duration position = const Duration(seconds: 6)})
    : engine = FakePlaybackEngine(
        initialState: playbackState(position: position),
      ) {
    coordinator = PlaybackCoordinator(engine: engine);
    playback = PlaybackStateController(coordinator: coordinator);
    lyrics = LyricsController(
      playbackCoordinator: coordinator,
      repository: store,
    );
  }

  final FakePlaybackEngine engine;
  final store = LyricsRowStore();
  late final PlaybackCoordinator coordinator;
  late final PlaybackStateController playback;
  late final LyricsController lyrics;

  Widget build({double textScale = 1}) => MultiProvider(
    providers: [
      Provider<PlaybackCoordinator>.value(value: coordinator),
      ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
      ChangeNotifierProvider<LyricsController?>.value(value: lyrics),
      Provider<LyricsEditingRepository>.value(value: store),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const LyricsPage(),
    ),
  );

  Future<void> dispose() async {
    lyrics.dispose();
    playback.dispose();
    await engine.dispose();
  }
}

Future<_Harness> _open(
  WidgetTester tester, {
  Map<String, Object?> row = const {'synced_text': _synced},
  Duration position = const Duration(seconds: 6),
  Size size = const Size(430, 932),
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final harness = _Harness(position: position);
  addTearDown(harness.dispose);
  harness.store.rows['song-1'] = {'song_id': 'song-1', ...row};
  await tester.pumpWidget(harness.build(textScale: textScale));
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _openTiming(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('lyrics-timing-toggle')));
  await tester.pumpAndSettle();
}

String _value(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey<String>('lyrics-timing-value')))
    .data!;

String _active(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey<String>('lyrics-active-line')))
    .data!;

void main() {
  testWidgets('timing is offered for synced lyrics only', (tester) async {
    await _open(tester, row: const {'plain_text': 'Just words'});

    expect(
      find.byKey(const ValueKey<String>('lyrics-timing-toggle')),
      findsNothing,
    );
  });

  testWidgets('the stored offset is shown and already applied', (tester) async {
    await _open(
      tester,
      row: const {'synced_text': _synced, 'offset_ms': 300},
      position: const Duration(milliseconds: 9800),
    );

    expect(_active(tester), 'Second lyric');
    await _openTiming(tester);
    expect(_value(tester), '0.3 s earlier');
  });

  testWidgets('earlier saves the offset and moves the current line at once', (
    tester,
  ) async {
    final harness = await _open(
      tester,
      position: const Duration(milliseconds: 9600),
    );
    expect(_active(tester), 'First lyric');
    await _openTiming(tester);
    expect(_value(tester), 'Original timing');

    await tester.tap(find.byTooltip('Earlier by 0.5 s'));
    await tester.pumpAndSettle();

    expect(harness.store.offsets, [const Duration(milliseconds: 500)]);
    expect(harness.store.rows['song-1']!['offset_ms'], 500);
    expect(_value(tester), '0.5 s earlier');
    expect(_active(tester), 'Second lyric');
  });

  testWidgets('later steps and reset', (tester) async {
    final harness = await _open(tester);
    await _openTiming(tester);
    final reset = find.byKey(const ValueKey<String>('lyrics-timing-reset'));
    expect(
      tester
          .widget<IconButton>(
            find.descendant(of: reset, matching: find.byType(IconButton)),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.byTooltip('Later by 0.1 s'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Later by 0.1 s'));
    await tester.pumpAndSettle();
    expect(_value(tester), '0.2 s later');

    await tester.tap(find.byTooltip('Earlier by 0.1 s'));
    await tester.pumpAndSettle();
    expect(_value(tester), '0.1 s later');

    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(_value(tester), 'Original timing');
    expect(harness.store.offsets.map((o) => o.inMilliseconds), [
      -100,
      -200,
      -100,
      0,
    ]);
  });

  testWidgets('quick taps are saved in order and none is lost', (tester) async {
    final harness = await _open(tester);
    await _openTiming(tester);

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Earlier by 0.1 s'));
      await tester.pump();
    }
    expect(_value(tester), '0.3 s earlier');
    await tester.pumpAndSettle();

    expect(harness.store.offsets.map((o) => o.inMilliseconds), [100, 200, 300]);
    expect(_value(tester), '0.3 s earlier');
  });

  testWidgets('tapping a line seeks to where that line is shown', (
    tester,
  ) async {
    final harness = await _open(tester);
    await _openTiming(tester);
    await tester.tap(find.byTooltip('Earlier by 0.5 s'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('lyrics-line-2')));
    await tester.pump();

    expect(
      harness.engine.lastSeekPosition,
      const Duration(milliseconds: 14500),
    );
  });

  testWidgets('a failed save says so and shows the stored timing', (
    tester,
  ) async {
    final harness = await _open(tester);
    harness.store.failOffsets = true;
    await _openTiming(tester);

    await tester.tap(find.byTooltip('Later by 0.5 s'));
    await tester.pumpAndSettle();

    expect(find.text('Could not save the timing.'), findsOneWidget);
    expect(_value(tester), 'Original timing');
  });

  testWidgets('fits 320 dp at 2x text with 48 dp buttons', (tester) async {
    await _open(tester, size: const Size(320, 640), textScale: 2);
    await _openTiming(tester);

    expect(tester.takeException(), isNull);
    for (final name in [
      'earlier-large',
      'earlier-small',
      'later-small',
      'later-large',
      'reset',
    ]) {
      final size = tester.getSize(
        find.byKey(ValueKey<String>('lyrics-timing-$name')),
      );
      expect(size.width >= 48 && size.height >= 48, isTrue, reason: name);
    }
  });

  testWidgets('the value is announced', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester);
    await _openTiming(tester);

    expect(
      find.bySemanticsLabel('Lyrics timing: Original timing'),
      findsOneWidget,
    );
    semantics.dispose();
  });
}

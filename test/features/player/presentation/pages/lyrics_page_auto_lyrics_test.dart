// Sonus 1.7 AutoLyrics AL5: the Lyrics page's generated-lyrics label, the
// explanation sheet, the AutoLyrics states of a song without lyrics, and
// Regenerate and Remove. A fake AutoLyrics service and invented text only.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/aligned_lyrics_text.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_controller.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';
import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/application/services/lyrics/lyrics_file_importer.dart';
import 'package:sonus_next/features/player/domain/repositories/lyrics_editing_repository.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/player/presentation/pages/lyrics_page.dart';
import 'package:sonus_next/features/player/presentation/widgets/auto_lyrics/auto_lyrics_wording.dart';
import 'package:sonus_next/features/player/presentation/widgets/auto_lyrics/generated_lyrics_label.dart';

import 'lyrics_page_test.dart' show FakePlaybackEngine, playbackState;
import 'lyrics_row_store.dart';

class _FakeModel extends ChangeNotifier implements AsrModelController {
  _FakeModel({this.ready = true});

  bool ready;

  @override
  bool get isReady => ready;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAutoLyrics extends ChangeNotifier implements AutoLyricsService {
  _FakeAutoLyrics({this.enabled = true, bool modelReady = true})
    : model = _FakeModel(ready: modelReady);

  @override
  bool enabled;

  @override
  final _FakeModel model;

  AutoLyricsStatus? status;
  String? running;
  bool regenerateResult = true;
  AutoLyricsRequestResult requestResult = AutoLyricsRequestResult.accepted;
  AutoLyricsRequestWait? wait;
  bool existing = false;

  @override
  bool includeExisting = false;

  @override
  AutoLyricsRequestWait? requestWaitOf(String songId) => wait;

  @override
  Future<bool> isExistingSong(String songId) async => existing;
  final calls = <String>[];
  final changes = StreamController<String>.broadcast();

  @override
  Stream<String> get songChanges => changes.stream;

  @override
  Future<AutoLyricsStatus?> statusOf(String songId) async => status;

  @override
  bool isRunning(String songId) => running == songId;

  @override
  Future<void> cancel(String songId) async => calls.add('cancel:$songId');

  @override
  Future<AutoLyricsRequestResult> generateNow(String songId) async {
    calls.add('generateNow:$songId');
    return requestResult;
  }

  @override
  Future<AutoLyricsRequestResult> tryAgain(String songId) async {
    calls.add('tryAgain:$songId');
    return requestResult;
  }

  @override
  Future<bool> regenerate(String songId) async {
    calls.add('regenerate:$songId');
    return regenerateResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AutoLyricsStatus _status(
  AutoLyricsState state, {
  AutoLyricsNeed need = AutoLyricsNeed.transcription,
  String? failureCode,
}) => AutoLyricsStatus(
  songId: 'song-1',
  state: state,
  need: need,
  method: state == AutoLyricsState.generated
      ? AutoLyricsMethod.transcription
      : null,
  failureCode: failureCode,
  detectedAt: '2026-12-15T00:00:00.000Z',
  updatedAt: '2026-12-15T00:00:00.000Z',
);

const _transcribed = {
  'plain_text': 'Paper moon\nOver the bay',
  'plain_source': 'generated',
  'synced_text':
      '[sonus-transcribed:v1]\n[00:00.50]Paper moon\n[00:03.00]Over the bay',
  'synced_source': 'generated',
};

Map<String, Object?> _aligned({required List<int> timed}) {
  const plain = 'Lantern light\n[Chorus]\nHold on';
  final lines = plain.split('\n');
  return {
    'plain_text': plain,
    'plain_source': 'embedded',
    'synced_text': [
      AlignedLyricsText.header(plain, timed),
      for (final (i, index) in timed.indexed)
        '[00:0${i + 1}.00]${lines[index]}',
    ].join('\n'),
    'synced_source': 'generated',
  };
}

class _Picker implements LyricsFilePicker {
  @override
  Future<PickedLyricsFile?> pick() async => null;
}

class _Harness {
  _Harness(this.auto)
    : engine = FakePlaybackEngine(
        initialState: playbackState(position: const Duration(seconds: 1)),
      ) {
    coordinator = PlaybackCoordinator(engine: engine);
    playback = PlaybackStateController(coordinator: coordinator);
    lyrics = LyricsController(
      playbackCoordinator: coordinator,
      repository: store,
    );
  }

  final _FakeAutoLyrics? auto;
  final FakePlaybackEngine engine;
  final store = LyricsRowStore();
  late final PlaybackCoordinator coordinator;
  late final PlaybackStateController playback;
  late final LyricsController lyrics;

  Widget build() => MultiProvider(
    providers: [
      Provider<PlaybackCoordinator>.value(value: coordinator),
      ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
      ChangeNotifierProvider<LyricsController?>.value(value: lyrics),
      Provider<LyricsEditingRepository>.value(value: store),
      Provider<LyricsFilePicker>.value(value: _Picker()),
      ChangeNotifierProvider<AutoLyricsService?>.value(value: auto),
    ],
    child: const MaterialApp(home: LyricsPage()),
  );

  Future<void> dispose() async {
    lyrics.dispose();
    playback.dispose();
    await engine.dispose();
  }
}

Future<_Harness> _open(
  WidgetTester tester, {
  Map<String, Object?>? row,
  _FakeAutoLyrics? auto,
}) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final harness = _Harness(auto);
  addTearDown(harness.dispose);
  if (row != null) harness.store.rows['song-1'] = {'song_id': 'song-1', ...row};
  await tester.pumpWidget(harness.build());
  await tester.pumpAndSettle();
  return harness;
}

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Future<void> _menu(WidgetTester tester, String item) async {
  await tester.tap(_key('lyrics-menu'));
  await tester.pumpAndSettle();
  await tester.tap(_key('lyrics-menu-$item'));
  await tester.pumpAndSettle();
}

void main() {
  group('the label', () {
    testWidgets('draft transcription: "AI-generated · May contain errors", '
        'in the lyrics scroll, with its icon and screen-reader text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, row: _transcribed);

      expect(find.text(AutoLyricsWording.aiGenerated), findsOneWidget);
      expect(
        find.descendant(
          of: _key('synced-lyrics-list'),
          matching: _key('lyrics-generated-label'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('lyrics-generated-label'),
          matching: find.byIcon(Icons.auto_awesome),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'AI-generated · May contain errors. Double tap for details',
        ),
        findsOneWidget,
      );
      final size = tester.getSize(_key('lyrics-generated-label'));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));
      handle.dispose();
    });

    testWidgets('timing of existing words: "Auto-synced · Timing may be off"', (
      tester,
    ) async {
      await _open(tester, row: _aligned(timed: [0, 1, 2]));
      expect(find.text(AutoLyricsWording.autoSynced), findsOneWidget);
      expect(
        find.descendant(
          of: _key('lyrics-generated-label'),
          matching: find.byIcon(Icons.schedule),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'some lines untimed: "Auto-synced · Some lines aren\'t timed"',
      (tester) async {
        await _open(tester, row: _aligned(timed: [0, 2]));
        expect(find.text(AutoLyricsWording.autoSyncedPartial), findsOneWidget);
      },
    );

    testWidgets('untimed draft text is still "AI-generated"', (tester) async {
      await _open(
        tester,
        row: {'plain_text': 'Paper moon', 'plain_source': 'generated'},
      );
      expect(find.text(AutoLyricsWording.aiGenerated), findsOneWidget);
    });

    for (final entry in <String, Map<String, Object?>>{
      'the listener\'s': {
        'synced_text': '[00:01.00]Mine',
        'synced_source': 'user',
        'synced_user_edited_at': '2026-12-15T00:00:00.000Z',
      },
      'a file\'s': {
        'synced_text': '[00:01.00]Sidecar',
        'synced_source': 'sidecarLrc',
      },
      'embedded plain': {'plain_text': 'Embedded', 'plain_source': 'embedded'},
      'legacy': {'plain_text': 'Old words'},
    }.entries) {
      testWidgets('no label on ${entry.key} lyrics', (tester) async {
        await _open(tester, row: entry.value);
        expect(_key('lyrics-generated-label'), findsNothing);
      });
    }

    testWidgets('editing draft lyrics makes them the listener\'s: no label', (
      tester,
    ) async {
      final harness = await _open(tester, row: _transcribed);
      await harness.store.saveText(
        'song-1',
        LyricsTextKind.synced,
        '[00:01.00]Paper moon, corrected',
      );
      await harness.lyrics.reload();
      await tester.pumpAndSettle();
      expect(_key('lyrics-generated-label'), findsNothing);
    });

    testWidgets('a tap opens "About these lyrics" (transcription)', (
      tester,
    ) async {
      await _open(tester, row: _transcribed);
      await tester.tap(_key('lyrics-generated-label'));
      await tester.pumpAndSettle();
      expect(find.text(AutoLyricsWording.aboutTitle), findsOneWidget);
      expect(
        tester.widget<Text>(_key('lyrics-generated-sheet-body')).data,
        'Sonus made these on your device using speech recognition. They can '
        'contain wrong words or timing. They stay on this device and aren\'t '
        'included in backups or sync. If you edit them, they become your '
        'lyrics and are kept with your library.',
      );
      await tester.tap(_key('lyrics-generated-sheet-close'));
      await tester.pumpAndSettle();
      expect(find.text(AutoLyricsWording.aboutTitle), findsNothing);
    });

    testWidgets('the sheet for timing starts with the alignment sentence', (
      tester,
    ) async {
      await _open(tester, row: _aligned(timed: [0, 1, 2]));
      await tester.tap(_key('lyrics-generated-label'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('lyrics-generated-sheet-body')).data,
        startsWith(
          'Sonus timed these lyrics on your device by listening to the song. '
          'The words are your existing lyrics; the timing can be off. ',
        ),
      );
    });

    testWidgets('the label is reachable by keyboard', (tester) async {
      await _open(tester, row: _transcribed);
      bool labelFocused() {
        final focus = FocusManager.instance.primaryFocus?.context;
        return focus != null &&
            find
                .ancestor(
                  of: find.byWidget(focus.widget),
                  matching: _key('lyrics-generated-label'),
                )
                .evaluate()
                .isNotEmpty;
      }

      for (var i = 0; i < 12 && !labelFocused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(labelFocused(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text(AutoLyricsWording.aboutTitle), findsOneWidget);
    });
  });

  test('the label reaches 4.5:1 on both lyrics backgrounds in every theme, '
      'high contrast included', () {
    for (final id in SonusThemeId.values) {
      for (final highContrast in [false, true]) {
        final colors = SonusThemeFactory.build(
          SonusAppearanceSpec(themeId: id, highContrast: highContrast),
        ).extension<SonusColors>()!;
        final color = lyricsLabelColor(colors, colors.background);
        for (final background in [colors.background, colors.surface]) {
          expect(
            lyricsLabelContrast(color, background),
            greaterThanOrEqualTo(4.5),
            reason: '${id.label} highContrast=$highContrast',
          );
        }
      }
    }
  });

  group('a song without lyrics, AutoLyrics on', () {
    testWidgets('waiting: Generate now and Cancel', (tester) async {
      final auto = _FakeAutoLyrics()..status = _status(AutoLyricsState.pending);
      await _open(tester, auto: auto);

      expect(find.text(AutoLyricsWording.waitingTitle), findsOneWidget);
      expect(find.text(AutoLyricsWording.waitingMessage), findsOneWidget);
      await tester.tap(_key('lyrics-auto-generate-now'));
      await tester.pumpAndSettle();
      await tester.tap(_key('lyrics-auto-cancel'));
      await tester.pumpAndSettle();
      expect(auto.calls, ['generateNow:song-1', 'cancel:song-1']);
    });

    testWidgets(
      'waiting without the model says so and offers no Generate now',
      (tester) async {
        final auto = _FakeAutoLyrics(modelReady: false)
          ..status = _status(AutoLyricsState.none);
        await _open(tester, auto: auto);
        expect(find.text(AutoLyricsWording.reasonModelMissing), findsOneWidget);
        expect(_key('lyrics-auto-generate-now'), findsNothing);
      },
    );

    testWidgets('generating: Cancel', (tester) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.pending)
        ..running = 'song-1';
      await _open(tester, auto: auto);
      expect(find.text(AutoLyricsWording.generatingTitle), findsOneWidget);
      expect(find.text(AutoLyricsWording.generatingMessage), findsOneWidget);
      expect(_key('lyrics-auto-generate-now'), findsNothing);
      await tester.tap(_key('lyrics-auto-cancel'));
      await tester.pumpAndSettle();
      expect(auto.calls, ['cancel:song-1']);
    });

    for (final entry in <String, String>{
      AutoLyricsStatus.timeLimitFailureCode: AutoLyricsWording.reasonTimeLimit,
      'audioTooLong': AutoLyricsWording.reasonTooLong,
      'audioUnavailable': AutoLyricsWording.reasonFileUnreadable,
      AutoLyricsWorkQueue.cancelledFailureCode: AutoLyricsWording.reasonStopped,
      'engineError': AutoLyricsWording.reasonGeneric,
    }.entries) {
      testWidgets('failed (${entry.key}): its reason, Try again, Add lyrics', (
        tester,
      ) async {
        final auto = _FakeAutoLyrics()
          ..status = _status(AutoLyricsState.failed, failureCode: entry.key);
        await _open(tester, auto: auto);
        expect(find.text(AutoLyricsWording.failedTitle), findsOneWidget);
        expect(find.text(entry.value), findsOneWidget);
        expect(_key('lyrics-auto-add'), findsOneWidget);
        await tester.tap(_key('lyrics-auto-try-again'));
        await tester.pumpAndSettle();
        expect(auto.calls, ['tryAgain:song-1']);
      });
    }

    testWidgets('withheld: Add lyrics and Import from file', (tester) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.withheld);
      await _open(tester, auto: auto);
      expect(find.text(AutoLyricsWording.withheldTitle), findsOneWidget);
      expect(find.text(AutoLyricsWording.withheldMessage), findsOneWidget);
      expect(_key('lyrics-auto-add'), findsOneWidget);
      expect(_key('lyrics-auto-import'), findsOneWidget);
      expect(_key('lyrics-auto-try-again'), findsNothing);
    });

    testWidgets('no words recognised: "No sung words recognised"', (
      tester,
    ) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.skippedInstrumental);
      await _open(tester, auto: auto);
      expect(find.text('No sung words recognised'), findsOneWidget);
      expect(find.text('No singing detected'), findsNothing);
      expect(_key('lyrics-auto-add'), findsOneWidget);
    });

    // Owner decisions round 2 (§8.2, §8.3).
    for (final entry in <AutoLyricsRequestWait, String>{
      AutoLyricsRequestWait.playback: AutoLyricsWording.waitingForPlayback,
      AutoLyricsRequestWait.otherSong: AutoLyricsWording.waitingForOtherSong,
      AutoLyricsRequestWait.rest: AutoLyricsWording.waitingForRest,
      AutoLyricsRequestWait.starting: AutoLyricsWording.waitingStarting,
    }.entries) {
      testWidgets('Generate now asked, waiting (${entry.key.name}): says why; '
          'Cancel only', (tester) async {
        final auto = _FakeAutoLyrics()
          ..status = _status(AutoLyricsState.pending)
          ..wait = entry.key;
        await _open(tester, auto: auto);
        expect(find.text(AutoLyricsWording.waitingTitle), findsOneWidget);
        expect(find.text(entry.value), findsOneWidget);
        expect(find.text(AutoLyricsWording.waitingMessage), findsNothing);
        expect(_key('lyrics-auto-generate-now'), findsNothing);
        await tester.tap(_key('lyrics-auto-cancel'));
        await tester.pumpAndSettle();
        expect(auto.calls, ['cancel:song-1']);
      });
    }

    testWidgets('Generate now then starting: the page shows Generating… with '
        'Cancel', (tester) async {
      final auto = _FakeAutoLyrics()..status = _status(AutoLyricsState.none);
      await _open(tester, auto: auto);
      await tester.tap(_key('lyrics-auto-generate-now'));
      auto
        ..status = _status(AutoLyricsState.pending)
        ..running = 'song-1';
      auto.changes.add('song-1');
      await tester.pumpAndSettle();
      expect(find.text(AutoLyricsWording.generatingTitle), findsOneWidget);
      expect(_key('lyrics-auto-cancel'), findsOneWidget);
    });

    for (final entry in <AutoLyricsRequestResult, String>{
      AutoLyricsRequestResult.tooWarm: AutoLyricsWording.refusedTooWarm,
      AutoLyricsRequestResult.batterySaver:
          AutoLyricsWording.refusedBatterySaver,
    }.entries) {
      testWidgets('Generate now refused (${entry.key.name}) says why', (
        tester,
      ) async {
        final auto = _FakeAutoLyrics()
          ..status = _status(AutoLyricsState.none)
          ..requestResult = entry.key;
        await _open(tester, auto: auto);
        await tester.tap(_key('lyrics-auto-generate-now'));
        await tester.pump();
        await tester.pump();
        expect(find.text(entry.value), findsOneWidget);
        expect(auto.calls, ['generateNow:song-1']);
      });
    }

    testWidgets('Try again refused when too warm says why', (tester) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.failed, failureCode: 'engineError')
        ..requestResult = AutoLyricsRequestResult.tooWarm;
      await _open(tester, auto: auto);
      await tester.tap(_key('lyrics-auto-try-again'));
      await tester.pump();
      await tester.pump();
      expect(find.text(AutoLyricsWording.refusedTooWarm), findsOneWidget);
    });

    for (final entry in <String, String>{
      AutoLyricsWorkQueue.tooWarmFailureCode: AutoLyricsWording.reasonTooWarm,
      AutoLyricsWorkQueue.batterySaverFailureCode:
          AutoLyricsWording.reasonBatterySaver,
    }.entries) {
      testWidgets('stopped by the device (${entry.key}): its reason and Try '
          'again', (tester) async {
        final auto = _FakeAutoLyrics()
          ..status = _status(AutoLyricsState.failed, failureCode: entry.key);
        await _open(tester, auto: auto);
        expect(find.text(entry.value), findsOneWidget);
        expect(_key('lyrics-auto-try-again'), findsOneWidget);
      });
    }

    testWidgets('an existing song, library not included: says it is made on '
        'request, with Generate now', (tester) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.none)
        ..existing = true;
      await _open(tester, auto: auto);
      expect(find.text(AutoLyricsWording.waitingExisting), findsOneWidget);
      expect(_key('lyrics-auto-generate-now'), findsOneWidget);
    });

    testWidgets('an existing song, library included: the ordinary waiting '
        'line', (tester) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.none)
        ..existing = true
        ..includeExisting = true;
      await _open(tester, auto: auto);
      expect(find.text(AutoLyricsWording.waitingMessage), findsOneWidget);
      expect(find.text(AutoLyricsWording.waitingExisting), findsNothing);
    });

    testWidgets('the page follows the song as AutoLyrics works on it', (
      tester,
    ) async {
      final auto = _FakeAutoLyrics()..status = _status(AutoLyricsState.pending);
      final harness = await _open(tester, auto: auto);
      expect(find.text(AutoLyricsWording.waitingTitle), findsOneWidget);

      harness.store.rows['song-1'] = {'song_id': 'song-1', ..._transcribed};
      auto.status = _status(AutoLyricsState.generated);
      auto.changes.add('song-1');
      await tester.pumpAndSettle();
      expect(find.text(AutoLyricsWording.aiGenerated), findsOneWidget);
    });
  });

  testWidgets('every state and the label lay out at 320dp with 2x text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (row, status, running)
        in <(Map<String, Object?>?, AutoLyricsStatus, bool)>[
          (_transcribed, _status(AutoLyricsState.generated), false),
          (null, _status(AutoLyricsState.pending), true),
          (null, _status(AutoLyricsState.pending), false),
          (null, _status(AutoLyricsState.withheld), false),
          (null, _status(AutoLyricsState.skippedInstrumental), false),
          (
            null,
            _status(AutoLyricsState.failed, failureCode: 'timeLimit'),
            false,
          ),
        ]) {
      final auto = _FakeAutoLyrics()
        ..status = status
        ..running = running ? 'song-1' : null;
      final harness = _Harness(auto);
      if (row != null) {
        harness.store.rows['song-1'] = {'song_id': 'song-1', ...row};
      }
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: harness.build(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: status.state.name);
      await tester.pumpWidget(const SizedBox());
      await harness.dispose();
    }
  });

  testWidgets('the round 2 waiting lines lay out at 320dp with 2x text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (wait, existing, code)
        in <(AutoLyricsRequestWait?, bool, String?)>[
          (AutoLyricsRequestWait.playback, false, null),
          (AutoLyricsRequestWait.otherSong, false, null),
          (AutoLyricsRequestWait.rest, false, null),
          (null, true, null),
          (null, false, AutoLyricsWorkQueue.tooWarmFailureCode),
          (null, false, AutoLyricsWorkQueue.batterySaverFailureCode),
        ]) {
      final auto = _FakeAutoLyrics()
        ..status = code == null
            ? _status(AutoLyricsState.pending)
            : _status(AutoLyricsState.failed, failureCode: code)
        ..wait = wait
        ..existing = existing;
      final harness = _Harness(auto);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: harness.build(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$wait $existing $code');
      await tester.pumpWidget(const SizedBox());
      await harness.dispose();
    }
  });

  testWidgets('AutoLyrics off: the ordinary empty state', (tester) async {
    final auto = _FakeAutoLyrics(enabled: false)
      ..status = _status(AutoLyricsState.pending);
    await _open(tester, auto: auto);
    expect(_key('lyrics-empty'), findsOneWidget);
    expect(find.text(AutoLyricsWording.waitingTitle), findsNothing);
  });

  group('Regenerate and Remove', () {
    testWidgets('Regenerate lyrics asks first, then asks AutoLyrics', (
      tester,
    ) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.generated);
      await _open(tester, row: _transcribed, auto: auto);

      await _menu(tester, 'regenerate');
      expect(
        find.text(AutoLyricsWording.regenerateLyricsConfirm),
        findsOneWidget,
      );
      // Each button says what it does; no generic "Replace".
      expect(
        find.descendant(
          of: _key('lyrics-regenerate-confirm-accept'),
          matching: find.text(AutoLyricsWording.regenerateLyrics),
        ),
        findsOneWidget,
      );
      expect(find.text('Replace'), findsNothing);
      await tester.tap(_key('lyrics-regenerate-confirm-cancel'));
      await tester.pumpAndSettle();
      expect(auto.calls, isEmpty);

      await _menu(tester, 'regenerate');
      await tester.tap(_key('lyrics-regenerate-confirm-accept'));
      await tester.pumpAndSettle();
      expect(auto.calls, ['regenerate:song-1']);
    });

    testWidgets('timing offers "Regenerate timing" and "Remove timing"', (
      tester,
    ) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(
          AutoLyricsState.generated,
          need: AutoLyricsNeed.timing,
        );
      await _open(
        tester,
        row: _aligned(timed: [0, 1, 2]),
        auto: auto,
      );
      await tester.tap(_key('lyrics-menu'));
      await tester.pumpAndSettle();
      expect(find.text(AutoLyricsWording.regenerateTiming), findsOneWidget);
      expect(find.text(AutoLyricsWording.removeTiming), findsOneWidget);

      await tester.tap(_key('lyrics-menu-regenerate'));
      await tester.pumpAndSettle();
      expect(
        find.text(AutoLyricsWording.regenerateTimingConfirm),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('lyrics-regenerate-confirm-accept'),
          matching: find.text(AutoLyricsWording.regenerateTiming),
        ),
        findsOneWidget,
      );
      await tester.tap(_key('lyrics-regenerate-confirm-cancel'));
      await tester.pumpAndSettle();

      await _menu(tester, 'remove-generated');
      expect(find.text(AutoLyricsWording.removeTimingConfirm), findsOneWidget);
      expect(
        find.descendant(
          of: _key('lyrics-remove-confirm-accept'),
          matching: find.text(AutoLyricsWording.removeTiming),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('lyrics-remove-confirm-cancel'),
          matching: find.text(AutoLyricsWording.cancel),
        ),
        findsOneWidget,
      );
    });

    testWidgets('no Regenerate for lyrics that are not Sonus\'s', (
      tester,
    ) async {
      final auto = _FakeAutoLyrics()
        ..status = _status(AutoLyricsState.generated);
      await _open(
        tester,
        row: {'plain_text': 'Embedded', 'plain_source': 'embedded'},
        auto: auto,
      );
      await tester.tap(_key('lyrics-menu'));
      await tester.pumpAndSettle();
      expect(_key('lyrics-menu-regenerate'), findsNothing);
      expect(_key('lyrics-menu-remove-generated'), findsNothing);
    });

    testWidgets('Remove timing clears only the generated timing, as the '
        'listener\'s choice', (tester) async {
      final harness = await _open(tester, row: _aligned(timed: [0, 1, 2]));
      await _menu(tester, 'remove-generated');
      await tester.tap(_key('lyrics-remove-confirm-accept'));
      await tester.pumpAndSettle();
      expect(harness.store.saved, [(LyricsTextKind.synced, null)]);
      expect(_key('lyrics-generated-label'), findsNothing);
    });

    testWidgets('Remove lyrics clears both draft texts', (tester) async {
      final harness = await _open(tester, row: _transcribed);
      await _menu(tester, 'remove-generated');
      expect(find.text(AutoLyricsWording.removeLyricsConfirm), findsOneWidget);
      expect(
        find.descendant(
          of: _key('lyrics-remove-confirm-accept'),
          matching: find.text(AutoLyricsWording.removeLyrics),
        ),
        findsOneWidget,
      );
      await tester.tap(_key('lyrics-remove-confirm-accept'));
      await tester.pumpAndSettle();
      expect(harness.store.saved, [
        (LyricsTextKind.synced, null),
        (LyricsTextKind.plain, null),
      ]);
      expect(_key('lyrics-empty'), findsOneWidget);
    });

    testWidgets('Remove lyrics never clears lyrics the listener edited '
        'while the dialog was open', (tester) async {
      final harness = await _open(tester, row: _transcribed);
      await _menu(tester, 'remove-generated');
      // The listener's own lyrics replace the draft before confirming.
      harness.store.rows['song-1'] = {
        'song_id': 'song-1',
        'plain_text': 'My own words',
        'plain_source': 'user',
        'plain_user_edited_at': '2026-12-15T00:00:00.000Z',
      };
      await tester.tap(_key('lyrics-remove-confirm-accept'));
      await tester.pumpAndSettle();
      expect(harness.store.saved, isEmpty);
      expect(find.text(AutoLyricsWording.notChangedAnymore), findsOneWidget);
    });

    testWidgets('Remove lyrics keeps plain lyrics that are not Sonus\'s', (
      tester,
    ) async {
      final harness = await _open(
        tester,
        row: {
          ..._transcribed,
          'plain_source': 'user',
          'plain_user_edited_at': '2026-12-15T00:00:00.000Z',
        },
      );
      await _menu(tester, 'remove-generated');
      await tester.tap(_key('lyrics-remove-confirm-accept'));
      await tester.pumpAndSettle();
      expect(harness.store.saved, [(LyricsTextKind.synced, null)]);
    });
  });
}

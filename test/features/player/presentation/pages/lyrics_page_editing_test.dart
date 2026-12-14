// App Update 1.7 L3: importing a lyrics file for a song and editing lyrics
// by hand, from the Lyrics page.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/application/services/lyrics/lyrics_file_importer.dart';
import 'package:sonus_next/features/player/domain/repositories/lyrics_editing_repository.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/player/presentation/pages/lyrics_page.dart';

import 'lyrics_page_test.dart' show FakePlaybackEngine, playbackState;
import 'lyrics_row_store.dart';

class _File implements PickedLyricsFile {
  _File(this.name, String text) : bytes = Uint8List.fromList(utf8.encode(text));

  @override
  final String name;
  final Uint8List bytes;

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

class _Picker implements LyricsFilePicker {
  PickedLyricsFile? next;
  var picks = 0;

  @override
  Future<PickedLyricsFile?> pick() async {
    picks++;
    return next;
  }
}

class _Harness {
  _Harness()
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

  final FakePlaybackEngine engine;
  final store = LyricsRowStore();
  final picker = _Picker();
  late final PlaybackCoordinator coordinator;
  late final PlaybackStateController playback;
  late final LyricsController lyrics;

  Widget build({bool editable = true, double textScale = 1}) => MultiProvider(
    providers: [
      Provider<PlaybackCoordinator>.value(value: coordinator),
      ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
      ChangeNotifierProvider<LyricsController?>.value(value: lyrics),
      if (editable) Provider<LyricsEditingRepository>.value(value: store),
      Provider<LyricsFilePicker>.value(value: picker),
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
  Map<String, Object?>? row = const {'plain_text': 'Old words'},
  bool editable = true,
  Size size = const Size(430, 932),
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final harness = _Harness();
  addTearDown(harness.dispose);
  if (row != null) harness.store.rows['song-1'] = {'song_id': 'song-1', ...row};
  await tester.pumpWidget(
    harness.build(editable: editable, textScale: textScale),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _menu(WidgetTester tester, String item) async {
  await tester.tap(find.byKey(const ValueKey<String>('lyrics-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey<String>('lyrics-menu-$item')));
  await tester.pumpAndSettle();
}

Finder _plainField() =>
    find.byKey(const ValueKey<String>('lyrics-editor-plain'));
Finder _syncedField() =>
    find.byKey(const ValueKey<String>('lyrics-editor-synced'));
Finder _save() => find.byKey(const ValueKey<String>('lyrics-editor-save'));

bool _saveEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_save()).onPressed != null;

void main() {
  testWidgets('nothing to edit with is offered where nothing can be saved', (
    tester,
  ) async {
    await _open(tester, editable: false);

    expect(find.byKey(const ValueKey<String>('lyrics-menu')), findsNothing);
  });

  group('import', () {
    testWidgets('a .lrc file becomes the song\'s synced lyrics at once', (
      tester,
    ) async {
      final harness = await _open(tester);
      harness.picker.next = _File(
        'song.lrc',
        '[00:00.50]Imported one\n[00:05.00]Imported two\n',
      );

      await _menu(tester, 'import');

      expect(harness.store.saved, [
        (
          LyricsTextKind.synced,
          '[00:00.50]Imported one\n[00:05.00]Imported two',
        ),
      ]);
      expect(
        find.text('Synced lyrics imported: 2 timed lines.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('synced-lyrics-list')),
        findsOneWidget,
      );
      expect(find.text('Imported one'), findsOneWidget);
    });

    testWidgets('a .txt file becomes plain lyrics; synced ones still show', (
      tester,
    ) async {
      final harness = await _open(
        tester,
        row: const {'synced_text': '[00:00.50]Timed'},
      );
      harness.picker.next = _File('song.txt', 'Plain words\n');

      await _menu(tester, 'import');

      expect(harness.store.saved, [(LyricsTextKind.plain, 'Plain words')]);
      expect(
        find.text('Plain lyrics imported. Synced lyrics still show first.'),
        findsOneWidget,
      );
      expect(find.text('Timed'), findsOneWidget);
    });

    testWidgets('a file that cannot be used says why and saves nothing', (
      tester,
    ) async {
      final harness = await _open(tester);
      harness.picker.next = _File('song.lrc', '[ti:Only tags]\n');

      await _menu(tester, 'import');

      expect(find.text('This .lrc file has no timed lines.'), findsOneWidget);
      expect(harness.store.saved, isEmpty);

      harness.picker.next = _File('cover.jpg', 'x');
      await _menu(tester, 'import');
      expect(find.text('Choose a .lrc or .txt file.'), findsOneWidget);
      expect(harness.store.saved, isEmpty);
    });

    testWidgets('cancelling the picker changes nothing', (tester) async {
      final harness = await _open(tester);

      await _menu(tester, 'import');

      expect(harness.picker.picks, 1);
      expect(harness.store.saved, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a failed save is reported', (tester) async {
      final harness = await _open(tester);
      harness.store.failSaves = true;
      harness.picker.next = _File('song.txt', 'Words');

      await _menu(tester, 'import');

      expect(find.text('Could not import lyrics.'), findsOneWidget);
    });

    testWidgets('a song without lyrics offers import and adding', (
      tester,
    ) async {
      final harness = await _open(tester, row: null);
      expect(
        find.byKey(const ValueKey<String>('lyrics-empty')),
        findsOneWidget,
      );
      harness.picker.next = _File('song.txt', 'New words');

      await tester.tap(
        find.byKey(const ValueKey<String>('lyrics-empty-import')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('lyrics-empty')), findsNothing);
      expect(find.text('New words'), findsOneWidget);
    });
  });

  group('editor', () {
    testWidgets('saves only the changed text and the page shows it', (
      tester,
    ) async {
      final harness = await _open(tester);
      await _menu(tester, 'edit');

      expect(
        find.byKey(const ValueKey<String>('lyrics-editor-page')),
        findsOneWidget,
      );
      expect(_saveEnabled(tester), isFalse);
      await tester.enterText(_plainField(), 'New words');
      await tester.pump();
      expect(_saveEnabled(tester), isTrue);

      await tester.tap(_save());
      await tester.pumpAndSettle();

      expect(harness.store.saved, [(LyricsTextKind.plain, 'New words')]);
      expect(
        find.byKey(const ValueKey<String>('lyrics-editor-page')),
        findsNothing,
      );
      expect(find.text('New words'), findsOneWidget);
    });

    testWidgets('synced text is checked as it is typed', (tester) async {
      final harness = await _open(tester);
      await _menu(tester, 'edit');

      await tester.enterText(_syncedField(), 'No times here');
      await tester.pump();
      expect(
        find.text(
          'No timed lines. Start each line with a time, like [00:12.30].',
        ),
        findsOneWidget,
      );
      expect(_saveEnabled(tester), isFalse);

      await tester.enterText(_syncedField(), '[00:01.00]One\n[00:02.00]Two');
      await tester.pump();
      expect(find.text('2 timed lines'), findsOneWidget);

      await tester.tap(_save());
      await tester.pumpAndSettle();
      expect(harness.store.saved, [
        (LyricsTextKind.synced, '[00:01.00]One\n[00:02.00]Two'),
      ]);
      expect(find.text('One'), findsOneWidget);
    });

    testWidgets('clearing text asks first, then clears it', (tester) async {
      final harness = await _open(tester);
      await _menu(tester, 'edit');
      await tester.enterText(_plainField(), '');
      await tester.pump();

      await tester.tap(_save());
      await tester.pumpAndSettle();
      expect(find.text('Clear lyrics?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(harness.store.saved, isEmpty);

      await tester.tap(_save());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('lyrics-editor-clear-confirm')),
      );
      await tester.pumpAndSettle();

      expect(harness.store.saved, [(LyricsTextKind.plain, null)]);
      expect(
        find.byKey(const ValueKey<String>('lyrics-empty')),
        findsOneWidget,
      );
    });

    testWidgets('leaving with changes asks before discarding them', (
      tester,
    ) async {
      final harness = await _open(tester);
      await _menu(tester, 'edit');
      await tester.enterText(_plainField(), 'Unsaved');
      await tester.pump();

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('lyrics-editor-page')),
        findsOneWidget,
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('lyrics-editor-discard')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('lyrics-editor-page')),
        findsNothing,
      );
      expect(harness.store.saved, isEmpty);
      expect(find.text('Old words'), findsOneWidget);
    });

    testWidgets('a failed save keeps the editor open and says so', (
      tester,
    ) async {
      final harness = await _open(tester);
      harness.store.failSaves = true;
      await _menu(tester, 'edit');
      await tester.enterText(_plainField(), 'New words');
      await tester.pump();

      await tester.tap(_save());
      await tester.pumpAndSettle();

      expect(find.text('Could not save lyrics.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('lyrics-editor-page')),
        findsOneWidget,
      );
    });

    testWidgets('works at 320 dp with 2x text', (tester) async {
      await _open(tester, size: const Size(320, 640), textScale: 2);
      await _menu(tester, 'edit');
      await tester.enterText(_syncedField(), 'No times here');
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(tester.getSize(_save()).height, greaterThanOrEqualTo(48));
    });
  });
}

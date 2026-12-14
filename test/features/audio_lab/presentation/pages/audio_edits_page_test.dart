// App Update 1.7 Audio Lab, S4: Audio Edits. Named edits with a trim,
// fades with permanent curve keys and gain; one default, stored and shown
// but (until A7 and the new playback engine) not played; the file's
// signature recorded at creation, with a warning when it changes. Edits
// are metadata only. Every theme, normal and high contrast, fits 320 dp
// with 2x text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/audio_lab/application/studio_preview_player.dart';
import 'package:sonus_next/features/audio_lab/application/studio_waveform_source.dart';
import 'package:sonus_next/features/audio_lab/domain/audio_edit.dart';
import 'package:sonus_next/features/audio_lab/presentation/pages/audio_edits_page.dart';
import 'package:sonus_next/features/audio_lab/presentation/widgets/studio_waveform_view.dart';

import '../../support/studio_app.dart';
import '../../support/studio_fakes.dart';

const _list = 'audio-edits-list';
const _editor = 'audio-edit-editor-list';

Future<FakeStudio> _open(
  WidgetTester tester, {
  FakeStudio? studio,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
  Size size = const Size(400, 900),
}) async {
  final fake = studio ?? FakeStudio();
  await useSurface(tester, size);
  await tester.pumpWidget(
    studioApp(
      AudioEditsPage(studio: fake.studio, songId: testSong.id),
      spec: spec,
      textScale: textScale,
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(byKey('audio-edit-save'));
  await tester.pumpAndSettle();
}

Future<void> _tapIn(WidgetTester tester, String key) async {
  await scrollTo(tester, byKey(key), _editor);
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

Future<AudioEdit> _seed(
  FakeStudio fake, {
  String name = 'Radio cut',
  bool isDefault = false,
  String? signature = 'sig-a',
}) => fake.edits.create(
  testSong.id,
  AudioEditDraft(
    name: name,
    startMs: 1000,
    endMs: 181000,
    fadeOutMs: 3000,
    fadeOutCurve: FadeCurve.equalPower,
    gainDb: -1.5,
    isDefault: isDefault,
  ),
  sourceSignature: signature,
);

void main() {
  testWidgets('starts empty, says edits never change the file, and that '
      'previews are not available yet', (tester) async {
    await _open(tester);
    expect(byKey('audio-edits-empty'), findsOneWidget);
    expect(find.textContaining('never change your audio file'), findsOneWidget);
    expect(
      find.text(UnavailableStudioPreviewPlayer.explanation),
      findsOneWidget,
    );
    expect(byKey('studio-preview-button'), findsNothing);
    expect(find.textContaining('Moment'), findsNothing);
  });

  testWidgets('creates a named edit with trim, fades, curves and gain, '
      "recording the song's file signature", (tester) async {
    final fake = FakeStudio();
    fake.songs.signatures[testSong.id] = {'sig-now'};
    await _open(tester, studio: fake);

    await tester.tap(byKey('audio-edit-add'));
    await tester.pumpAndSettle();
    expect(find.text('New Audio Edit'), findsOneWidget);
    await tester.enterText(byKey('audio-edit-name'), 'Radio cut');
    await tester.tap(find.bySemanticsLabel('Start: forward 1 second'));
    await tester.pump();

    await _tapIn(tester, 'audio-edit-trim-end');
    await scrollTo(
      tester,
      find.bySemanticsLabel('End: back 1 second'),
      _editor,
    );
    await tester.tap(find.bySemanticsLabel('End: back 1 second'));
    await tester.pump();

    await scrollTo(
      tester,
      find.bySemanticsLabel('Fade in: forward 1 second'),
      _editor,
    );
    await tester.tap(find.bySemanticsLabel('Fade in: forward 1 second'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Fade out: forward 1 second'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Fade out: forward 1 second'));
    await tester.pump();

    await _tapIn(tester, 'audio-edit-fade-out-curve');
    await tester.tap(find.text('Exponential').last);
    await tester.pumpAndSettle();

    await scrollTo(
      tester,
      find.bySemanticsLabel('Gain: 3 decibels quieter'),
      _editor,
    );
    await tester.tap(find.bySemanticsLabel('Gain: 3 decibels quieter'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Gain: half a decibel louder'));
    await tester.pump();
    expect(find.text('−2.5 dB'), findsOneWidget);

    await _save(tester);

    final edit = fake.edits.live.single;
    expect(edit.name, 'Radio cut');
    expect(edit.startMs, 1000);
    expect(edit.endMs, 199000);
    expect(edit.fadeInMs, 1000);
    expect(edit.fadeOutMs, 2000);
    expect(edit.fadeInCurve, FadeCurve.linear);
    expect(edit.fadeOutCurve, FadeCurve.exponential);
    expect(edit.gainDb, -2.5);
    expect(edit.sourceSignature, 'sig-now');
    expect(edit.isDefault, isFalse);
    expect(find.text('Radio cut'), findsOneWidget);
    expect(
      find.text(
        '0:01.0 – 3:19.0 · fade in 1.0 s (Linear) · '
        'fade out 2.0 s (Exponential) · −2.5 dB',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a nameless edit is explained and not saved', (tester) async {
    final fake = await _open(tester);
    await tester.tap(byKey('audio-edit-add'));
    await tester.pumpAndSettle();
    await _save(tester);
    expect(fake.edits.live, isEmpty);
    expect(byKey('audio-edit-editor'), findsOneWidget);
    await scrollTo(tester, find.text('Give the edit a name.'), _editor);
  });

  testWidgets('one default: making another the default replaces it, and the '
      'page says the original still plays for now', (tester) async {
    final fake = FakeStudio();
    final radio = await _seed(fake, isDefault: true);
    final extended = await _seed(fake, name: 'Extended');
    await _open(tester, studio: fake);

    expect(find.text('Default edit'), findsOneWidget);
    expect(find.text(audioEditDefaultExplanation), findsOneWidget);
    expect(
      audioEditDefaultExplanation,
      contains('Sonus still plays the original song for now'),
    );

    await scrollTo(tester, byKey('audio-edit-default-${extended.id}'), _list);
    await tester.tap(byKey('audio-edit-default-${extended.id}'));
    await tester.pumpAndSettle();
    final live = {for (final e in fake.edits.live) e.id: e};
    expect(live[extended.id]!.isDefault, isTrue);
    expect(live[radio.id]!.isDefault, isFalse);
    expect(find.text('Extended is now the default edit.'), findsOneWidget);

    await scrollTo(tester, byKey('audio-edit-default-${extended.id}'), _list);
    expect(
      find.descendant(
        of: byKey('audio-edit-default-${extended.id}'),
        matching: find.text('Stop using as default'),
      ),
      findsOneWidget,
    );
    await tester.tap(byKey('audio-edit-default-${extended.id}'));
    await tester.pumpAndSettle();
    expect(fake.edits.live.where((e) => e.isDefault), isEmpty);
  });

  testWidgets('warns, in words and with an icon, when the file changed since '
      'the edit was made; never when unknown', (tester) async {
    final fake = FakeStudio();
    final changed = await _seed(fake, signature: 'sig-old');
    final unknown = await _seed(fake, name: 'Unknown', signature: null);
    fake.songs.signatures[testSong.id] = {'sig-new'};
    await _open(tester, studio: fake);

    expect(byKey('audio-edit-changed-${changed.id}'), findsOneWidget);
    expect(byKey('audio-edit-changed-${unknown.id}'), findsNothing);
    expect(
      find.textContaining("The song's file has changed since this edit"),
      findsOneWidget,
    );
  });

  testWidgets('edits an existing edit, keeping its signature', (tester) async {
    final fake = FakeStudio();
    final edit = await _seed(fake, signature: 'sig-a');
    fake.songs.signatures[testSong.id] = {'sig-b'};
    await _open(tester, studio: fake);

    await tester.tap(byKey('audio-edit-edit-${edit.id}'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Audio Edit'), findsOneWidget);
    await tester.enterText(byKey('audio-edit-name'), 'Short');
    await _tapIn(tester, 'audio-edit-default');
    await _save(tester);

    final saved = fake.edits.live.single;
    expect(saved.name, 'Short');
    expect(saved.isDefault, isTrue);
    expect(saved.sourceSignature, 'sig-a');
  });

  testWidgets('playing to the end of the song stores no end', (tester) async {
    final fake = await _open(tester);
    await tester.tap(byKey('audio-edit-add'));
    await tester.pumpAndSettle();
    await tester.enterText(byKey('audio-edit-name'), 'Louder');
    await _save(tester);
    expect(fake.edits.live.single.endMs, isNull);
    expect(find.text('0:00.0 – end'), findsOneWidget);
  });

  testWidgets('removing asks first, then removes softly', (tester) async {
    final fake = FakeStudio();
    final edit = await _seed(fake, isDefault: true);
    await _open(tester, studio: fake);

    await scrollTo(tester, byKey('audio-edit-remove-${edit.id}'), _list);
    await tester.tap(byKey('audio-edit-remove-${edit.id}'));
    await tester.pumpAndSettle();
    expect(find.text('Remove this Audio Edit?'), findsOneWidget);
    await tester.tap(byKey('audio-edit-remove-confirm'));
    await tester.pumpAndSettle();
    expect(fake.edits.live, isEmpty);
    expect(fake.edits.rows.single.deletedAt, isNotNull);
    expect(fake.edits.rows.single.isDefault, isFalse);
    expect(byKey('audio-edits-empty'), findsOneWidget);
  });

  testWidgets('with a waveform, the default edit is drawn on it read-only; '
      'the editor sets the trim on it; previews carry fades and gain', (
    tester,
  ) async {
    final fake = FakeStudio(
      previewAvailable: true,
      waveforms: {
        testSong.id: StudioWaveformReady(testPeaks(), partial: false),
      },
    );
    await _seed(fake, isDefault: true);
    await _open(tester, studio: fake);

    final view = tester.widget<StudioWaveformView>(
      find.byType(StudioWaveformView),
    );
    expect(view.selection, const StudioSelection(1000, 181000));
    expect(view.fades!.fadeOutCurve, FadeCurve.equalPower);
    expect(view.onSelectionChanged, isNull);
    expect(view.semanticLabel, contains('showing the default edit, Radio cut'));

    await scrollTo(tester, byKey('studio-preview-button'), _list);
    await tester.tap(byKey('studio-preview-button'));
    await tester.pump();
    final played = fake.preview.played.single;
    expect(played.startMs, 1000);
    expect(played.endMs, 181000);
    expect(played.fadeOutMs, 3000);
    expect(played.fadeOutCurve, FadeCurve.equalPower);
    expect(played.gainDb, -1.5);

    await tester.drag(byKey(_list), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await scrollTo(tester, byKey('audio-edit-add'), _list);
    await tester.tap(byKey('audio-edit-add'));
    await tester.pumpAndSettle();
    await tester.enterText(byKey('audio-edit-name'), 'Second half');
    final canvas = tester.getRect(byKey('studio-waveform-canvas'));
    await tester.tapAt(
      Offset(canvas.left + canvas.width / 2, canvas.center.dy),
    );
    await tester.pump();
    await _save(tester);
    final added = fake.edits.live.firstWhere((e) => e.name == 'Second half');
    expect(added.startMs, closeTo(100000, 1000));
    expect(added.endMs, isNull);
  });

  test('summaries in text and in words', () {
    final edit = AudioEdit(
      id: 'e',
      songId: 's',
      name: 'n',
      startMs: 0,
      endMs: null,
      fadeInMs: 500,
      fadeOutMs: 0,
      fadeInCurve: FadeCurve.equalPower,
      fadeOutCurve: FadeCurve.linear,
      gainDb: 2,
      sourceSignature: null,
      isDefault: false,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    expect(
      audioEditSummary(edit),
      '0:00.0 – end · fade in 0.5 s (Equal power) · +2.0 dB',
    );
    expect(audioEditSpokenSummary(edit), contains('to the end of the song'));
    expect(audioEditSpokenSummary(edit), contains('2.0 decibels louder'));
    expect(formatGainDb(0), '0.0 dB');
    expect(spokenGainDb(-3), '3.0 decibels quieter');
  });

  for (final themeId in SonusThemeId.values) {
    for (final highContrast in [false, true]) {
      testWidgets('lays out in ${themeId.label}'
          '${highContrast ? ' (High contrast)' : ''} at 320 dp with 2x text', (
        tester,
      ) async {
        final fake = FakeStudio(
          waveforms: {
            testSong.id: StudioWaveformReady(testPeaks(), partial: false),
          },
        );
        final edit = await _seed(
          fake,
          name: 'An edit with a long name for a narrow screen',
          isDefault: true,
          signature: 'sig-old',
        );
        fake.songs.signatures[testSong.id] = {'sig-new'};
        await _open(
          tester,
          studio: fake,
          spec: SonusAppearanceSpec(
            themeId: themeId,
            highContrast: highContrast,
          ),
          textScale: 2,
          size: const Size(320, 640),
        );
        expect(tester.takeException(), isNull);
        await scrollTo(tester, byKey('audio-edit-remove-${edit.id}'), _list);
        expect(tester.takeException(), isNull);

        await tester.drag(byKey(_list), const Offset(0, 4000));
        await tester.pumpAndSettle();
        await scrollTo(tester, byKey('audio-edit-add'), _list);
        await tester.tap(byKey('audio-edit-add'));
        await tester.pumpAndSettle();
        await scrollTo(tester, byKey('studio-preview-unavailable'), _editor);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

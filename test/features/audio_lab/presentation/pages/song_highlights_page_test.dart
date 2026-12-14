// App Update 1.7 Audio Lab, S3: Song Highlights. Points and passages are
// created, named, annotated, listed, edited and removed (soft delete) for
// one song; one may be the preferred preview; the waveform marks them all.
// Previews never use the main player, and say so where unavailable. Every
// theme, normal and high contrast, fits 320 dp with 2x text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/audio_lab/application/studio_preview_player.dart';
import 'package:sonus_next/features/audio_lab/application/studio_waveform_source.dart';
import 'package:sonus_next/features/audio_lab/domain/song_mark.dart';
import 'package:sonus_next/features/audio_lab/domain/studio_repositories.dart';
import 'package:sonus_next/features/audio_lab/presentation/pages/song_highlights_page.dart';
import 'package:sonus_next/features/audio_lab/presentation/widgets/studio_waveform_view.dart';

import '../../support/studio_app.dart';
import '../../support/studio_fakes.dart';

const _list = 'song-highlights-list';
const _editor = 'song-highlight-editor-list';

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
      SongHighlightsPage(studio: fake.studio, songId: testSong.id),
      spec: spec,
      textScale: textScale,
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(byKey('song-highlight-save'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('starts empty, with the song, an honest waveform note and no '
      'preview control while previews are unavailable', (tester) async {
    await _open(tester);
    expect(find.text('Golden Hour'), findsOneWidget);
    expect(byKey('song-highlights-empty'), findsOneWidget);
    expect(
      find.textContaining('Sonus analyses a song while it plays'),
      findsOneWidget,
    );
    expect(
      find.text(UnavailableStudioPreviewPlayer.explanation),
      findsOneWidget,
    );
    expect(byKey('studio-preview-button'), findsNothing);
    expect(find.textContaining('Moment'), findsNothing);
  });

  testWidgets('adds a named, annotated passage and lists it', (tester) async {
    final fake = await _open(tester);
    await tester.tap(byKey('song-highlight-add'));
    await tester.pumpAndSettle();
    expect(find.text('New Song Highlight'), findsOneWidget);

    // Default: a 15 s passage from the start; move its start by 1 s.
    await tester.tap(find.bySemanticsLabel('Start: forward 1 second'));
    await tester.pump();
    await scrollTo(tester, byKey('song-highlight-title'), _editor);
    await tester.enterText(byKey('song-highlight-title'), ' The drop ');
    await tester.enterText(byKey('song-highlight-note'), 'Goosebumps');
    await _save(tester);

    final saved = fake.marks.live.single;
    expect(saved.songId, testSong.id);
    expect(saved.startMs, 1000);
    expect(saved.endMs, 15000);
    expect(saved.title, 'The drop');
    expect(saved.note, 'Goosebumps');
    expect(find.text('The drop'), findsOneWidget);
    expect(find.text('Passage · 0:01.0 – 0:15.0'), findsOneWidget);
    expect(find.text('Goosebumps'), findsOneWidget);
    expect(byKey('song-highlights-empty'), findsNothing);
  });

  testWidgets('a point has one time; untitled, it is named by its time', (
    tester,
  ) async {
    final fake = await _open(tester);
    await tester.tap(byKey('song-highlight-add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Point'));
    await tester.pumpAndSettle();
    expect(byKey('song-highlight-end'), findsNothing);
    expect(find.text('Time'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Time: forward 1 second'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Time: forward 1 second'));
    await tester.pump();
    await _save(tester);

    expect(fake.marks.live.single.endMs, isNull);
    expect(find.text('Point at 0:02.0'), findsOneWidget);
    expect(find.text('Point · 0:02.0'), findsOneWidget);
  });

  testWidgets('edits a highlight and makes it the preferred preview, which '
      'replaces the previous one', (tester) async {
    final fake = FakeStudio();
    await fake.marks.create(
      testSong.id,
      const SongMarkDraft(
        startMs: 1000,
        endMs: 9000,
        title: 'Intro',
        isPreferredPreview: true,
      ),
    );
    final chorus = await fake.marks.create(
      testSong.id,
      const SongMarkDraft(startMs: 60000, endMs: 75000, title: 'Chorus'),
    );
    await _open(tester, studio: fake);
    expect(find.text('Preferred preview'), findsOneWidget);

    await tester.tap(byKey('song-highlight-edit-${chorus.id}'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Song Highlight'), findsOneWidget);
    await scrollTo(tester, byKey('song-highlight-preferred'), _editor);
    await tester.tap(byKey('song-highlight-preferred'));
    await tester.pump();
    await _save(tester);

    final live = {for (final m in fake.marks.live) m.title: m};
    expect(live['Chorus']!.isPreferredPreview, isTrue);
    expect(live['Intro']!.isPreferredPreview, isFalse);
    expect(
      find.descendant(
        of: byKey('song-highlight-${chorus.id}'),
        matching: find.text('Preferred preview'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('removing asks first, then removes softly', (tester) async {
    final fake = FakeStudio();
    final mark = await fake.marks.create(
      testSong.id,
      const SongMarkDraft(startMs: 1000, endMs: 9000, title: 'Intro'),
    );
    await _open(tester, studio: fake);

    await tester.tap(byKey('song-highlight-remove-${mark.id}'));
    await tester.pumpAndSettle();
    expect(find.text('Remove this Song Highlight?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.marks.live, hasLength(1));

    await tester.tap(byKey('song-highlight-remove-${mark.id}'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('song-highlight-remove-confirm'));
    await tester.pumpAndSettle();
    expect(fake.marks.live, isEmpty);
    expect(fake.marks.rows.single.deletedAt, isNotNull);
    expect(find.text('Song Highlight removed.'), findsOneWidget);
    expect(byKey('song-highlights-empty'), findsOneWidget);
  });

  testWidgets("a highlight the repository refuses is explained, and the "
      'editor stays open', (tester) async {
    final fake = FakeStudio();
    fake.marks.failWith = const StudioValidationException([
      'The passage must end after it starts.',
    ]);
    await _open(tester, studio: fake);
    await tester.tap(byKey('song-highlight-add'));
    await tester.pumpAndSettle();
    await _save(tester);
    expect(fake.marks.live, isEmpty);
    expect(byKey('song-highlight-editor'), findsOneWidget);
    await scrollTo(
      tester,
      find.text('The passage must end after it starts.'),
      _editor,
    );
  });

  testWidgets('a failed save keeps the editor open and says so', (
    tester,
  ) async {
    final fake = FakeStudio();
    fake.marks.failWith = StateError('disk full');
    await _open(tester, studio: fake);
    await tester.tap(byKey('song-highlight-add'));
    await tester.pumpAndSettle();
    await _save(tester);
    expect(byKey('song-highlight-editor'), findsOneWidget);
    expect(find.text("The highlight couldn't be saved."), findsOneWidget);
  });

  testWidgets('leaving with unsaved changes asks first', (tester) async {
    await _open(tester);
    await tester.tap(byKey('song-highlight-add'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Start: forward 1 second'));
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(byKey('song-highlight-editor'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(byKey('studio-discard-confirm'));
    await tester.pumpAndSettle();
    expect(byKey('song-highlight-editor'), findsNothing);
    expect(byKey('song-highlights-page'), findsOneWidget);
  });

  testWidgets('with a waveform, highlights are marked on it and the editor '
      "sets times on it; previews go to the studio's own player", (
    tester,
  ) async {
    final fake = FakeStudio(
      previewAvailable: true,
      waveforms: {
        testSong.id: StudioWaveformReady(testPeaks(), partial: false),
      },
    );
    await fake.marks.create(
      testSong.id,
      const SongMarkDraft(startMs: 60000, endMs: 75000, title: 'Chorus'),
    );
    final handle = tester.ensureSemantics();
    await _open(tester, studio: fake);

    final view = tester.widget<StudioWaveformView>(
      find.byType(StudioWaveformView),
    );
    expect(view.markers.single.startMs, 60000);
    expect(view.onSelectionChanged, isNull);
    expect(
      view.semanticLabel,
      'Waveform of Golden Hour, 3 minutes 20 seconds long, with 1 Song '
      'Highlight',
    );

    await scrollTo(tester, byKey('studio-preview-button'), _list);
    await tester.tap(byKey('studio-preview-button'));
    await tester.pump();
    expect(fake.preview.played.single.startMs, 60000);
    expect(fake.preview.played.single.endMs, 75000);

    await tester.drag(
      find.byKey(const ValueKey<String>(_list)),
      const Offset(0, 2000),
    );
    await tester.pumpAndSettle();
    await tester.tap(byKey('song-highlight-add'));
    await tester.pumpAndSettle();
    final canvas = tester.getRect(byKey('studio-waveform-canvas'));
    // The end handle starts at 15 s of 200 s; tap at half way.
    await tester.tapAt(
      Offset(canvas.left + canvas.width / 2, canvas.center.dy),
    );
    await tester.pump();
    await _save(tester);
    final added = fake.marks.live.firstWhere((m) => m.title == null);
    expect(added.startMs, 0);
    expect(added.endMs, closeTo(100000, 1000));
    handle.dispose();
  });

  for (final themeId in SonusThemeId.values) {
    for (final highContrast in [false, true]) {
      testWidgets('lays out in ${themeId.label}'
          '${highContrast ? ' (High contrast)' : ''} at 320 dp with 2x text', (
        tester,
      ) async {
        final fake = FakeStudio(
          waveforms: {
            testSong.id: StudioWaveformReady(testPeaks(), partial: true),
          },
        );
        await fake.marks.create(
          testSong.id,
          const SongMarkDraft(
            startMs: 60000,
            endMs: 75000,
            title: 'Chorus with a rather long title for a narrow screen',
            note: 'A note that wraps across several lines at this size.',
            isPreferredPreview: true,
          ),
        );
        final spec = SonusAppearanceSpec(
          themeId: themeId,
          highContrast: highContrast,
        );
        await _open(
          tester,
          studio: fake,
          spec: spec,
          textScale: 2,
          size: const Size(320, 640),
        );
        expect(tester.takeException(), isNull);
        await scrollTo(
          tester,
          byKey('song-highlight-remove-${fake.marks.live.single.id}'),
          _list,
        );
        expect(tester.takeException(), isNull);

        await tester.drag(
          find.byKey(const ValueKey<String>(_list)),
          const Offset(0, 3000),
        );
        await tester.pumpAndSettle();
        await scrollTo(tester, byKey('song-highlight-add'), _list);
        await tester.tap(byKey('song-highlight-add'));
        await tester.pumpAndSettle();
        await scrollTo(tester, byKey('song-highlight-preferred'), _editor);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('with Reduce motion nothing animates', (tester) async {
    await _open(tester, spec: const SonusAppearanceSpec(reduceMotion: true));
    expect(tester.hasRunningAnimations, isFalse);
  });
}

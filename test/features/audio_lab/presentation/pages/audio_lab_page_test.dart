// App Update 1.7, N1: Audio Lab's workspace foundation. One clear heading,
// an honest introduction, and the upcoming tools (D2 names) marked as
// coming later, none of them a control; no automatic playback settings
// (those live in Settings → Audio & Playback, D1); every theme at 320 dp
// with 2x text, without overflow.
// S3/S4: Song Highlights and Audio Edits open from here (choose a song),
// replacing their "Coming later" cards; without a studio they say they
// cannot be opened and are not controls.
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/audio_lab/application/audio_lab_studio.dart';
import 'package:sonus_next/features/audio_lab/domain/song_mark.dart';
import 'package:sonus_next/features/audio_lab/presentation/pages/audio_lab_page.dart';

import '../../support/studio_fakes.dart';

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Widget _app({
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
  AudioLabStudio? studio,
}) => MaterialApp(
  theme: SonusThemeFactory.build(spec),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: AudioLabPage(studio: studio),
);

void main() {
  testWidgets('one heading, "Audio Lab", and an honest introduction', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final title = tester.getSemantics(find.text('Audio Lab'));
    expect(title.getSemanticsData().flagsCollection.isHeader, isTrue);
    expect(find.text('Audio Lab'), findsOneWidget);
    expect(
      find.textContaining('your audio files are never changed'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('lists the upcoming tools, each marked as coming later and '
      'none of them a control', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(384, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(AudioLabPage.upcomingTools.map((t) => t.title), [
      'Lyrics Studio',
      'Transitions',
    ]);
    for (final tool in AudioLabPage.upcomingTools) {
      final card = _key(tool.key);
      expect(card, findsOneWidget, reason: tool.title);
      expect(
        find.descendant(of: card, matching: find.text('Coming later')),
        findsOneWidget,
        reason: tool.title,
      );
      // Read as one item that says what it is and that it is coming later.
      final data = tester
          .getSemantics(
            find.descendant(of: card, matching: find.text(tool.title)),
          )
          .getSemanticsData();
      expect(data.label, contains(tool.title));
      expect(data.label, contains('Coming later'));
      expect(data.hasAction(SemanticsAction.tap), isFalse, reason: tool.title);
      expect(data.flagsCollection.isButton, isNot(Tristate.isTrue));
      for (final type in [InkWell, ButtonStyleButton, IconButton]) {
        expect(
          find.descendant(of: card, matching: find.byType(type)),
          findsNothing,
          reason: '${tool.title}: $type',
        );
      }
    }
    handle.dispose();
  });

  testWidgets('Song Highlights and Audio Edits open a song list from the '
      'studio', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(384, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fake = FakeStudio();
    await fake.marks.create(
      testSong.id,
      const SongMarkDraft(startMs: 1000, title: 'Intro'),
    );
    await tester.pumpWidget(_app(studio: fake.studio));
    await tester.pumpAndSettle();

    expect(AudioLabPage.availableTools.map((t) => t.$1.title), [
      'Song Highlights',
      'Audio Edits',
    ]);
    final card = _key('audio-lab-tool-song-highlights');
    expect(
      find.descendant(of: card, matching: find.text('Coming later')),
      findsNothing,
    );
    final data = tester
        .getSemantics(
          find.descendant(of: card, matching: find.text('Song Highlights')),
        )
        .getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(tester.getSize(card).height, greaterThanOrEqualTo(48));

    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(_key('studio-song-picker'), findsOneWidget);
    // Songs with highlights come first, with their count.
    expect(_key('studio-song-with-${testSong.id}'), findsOneWidget);
    expect(find.text('JVKE · 1 highlight'), findsWidgets);
    expect(_key('studio-song-with-${otherSong.id}'), findsNothing);
    expect(_key('studio-song-all-${otherSong.id}'), findsOneWidget);

    await tester.enterText(_key('studio-song-search'), 'orch');
    await tester.pump();
    expect(_key('studio-song-all-${testSong.id}'), findsNothing);
    expect(_key('studio-song-all-${otherSong.id}'), findsOneWidget);

    await tester.tap(_key('studio-song-all-${otherSong.id}'));
    await tester.pumpAndSettle();
    expect(_key('song-highlights-page'), findsOneWidget);
    expect(find.text('Apple Tree'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(_key('audio-lab-tool-audio-edits'));
    await tester.pumpAndSettle();
    await tester.tap(_key('studio-song-all-${testSong.id}'));
    await tester.pumpAndSettle();
    expect(_key('audio-edits-page'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('without a studio, the tools say they cannot be opened here '
      'and are not controls', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(384, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    for (final (tool, _) in AudioLabPage.availableTools) {
      final card = _key(tool.key);
      expect(
        find.descendant(of: card, matching: find.text("Can't be opened here.")),
        findsOneWidget,
      );
      final data = tester
          .getSemantics(
            find.descendant(of: card, matching: find.text(tool.title)),
          )
          .getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isFalse, reason: tool.title);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(_key('studio-song-picker'), findsNothing);
    }
    handle.dispose();
  });

  testWidgets('offers no playback settings and never says "Moments"; it '
      'points to Settings → Audio & Playback instead', (tester) async {
    await tester.binding.setSurfaceSize(const Size(384, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.byType(Switch), findsNothing);
    expect(find.byType(Slider), findsNothing);
    expect(find.textContaining('Moment'), findsNothing);
    for (final word in ['Fusion', 'Crossfade', 'Gapless', 'Equalizer']) {
      expect(find.textContaining(word), findsNothing, reason: word);
    }
    expect(
      find.text(
        'Automatic playback options are in Settings → Audio & '
        'Playback.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('with Reduce motion nothing animates', (tester) async {
    await tester.pumpWidget(
      _app(spec: const SonusAppearanceSpec(reduceMotion: true)),
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final themeId in SonusThemeId.values) {
    for (final highContrast in [false, true]) {
      testWidgets('lays out in ${themeId.label}'
          '${highContrast ? ' (High contrast)' : ''} at 320 dp with 2x text', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          _app(
            spec: SonusAppearanceSpec(
              themeId: themeId,
              highContrast: highContrast,
            ),
            textScale: 2,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Scrolled through, every part fits the width without overflow.
        final list = find.descendant(
          of: _key('audio-lab-list'),
          matching: find.byType(Scrollable),
        );
        for (final key in [
          for (final (tool, _) in AudioLabPage.availableTools) tool.key,
          for (final tool in AudioLabPage.upcomingTools) tool.key,
          'audio-lab-playback-pointer',
        ]) {
          await tester.scrollUntilVisible(_key(key), 200, scrollable: list);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: key);
          final rect = tester.getRect(_key(key));
          expect(rect.left, greaterThanOrEqualTo(0), reason: key);
          expect(rect.right, lessThanOrEqualTo(320), reason: key);
        }
      });
    }
  }
}

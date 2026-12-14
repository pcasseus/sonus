// App Update 1.7, N1: Audio Lab's workspace foundation. One clear heading,
// an honest introduction, and the upcoming tools (D2 names) marked as
// coming later, none of them a control; no automatic playback settings
// (those live in Settings → Audio & Playback, D1); every theme at 320 dp
// with 2x text, without overflow.
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/audio_lab/presentation/pages/audio_lab_page.dart';

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Widget _app({
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
}) => MaterialApp(
  theme: SonusThemeFactory.build(spec),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: const AudioLabPage(),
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
      find.textContaining('nothing here changes your music yet'),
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
      'Audio Edits',
      'Song Highlights',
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

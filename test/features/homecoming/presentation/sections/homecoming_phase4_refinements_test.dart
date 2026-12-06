// Phase 4: the Heavy Rotation play action (D-6), the "streams" momentum
// line, the sections' running head and deck, the Headlines break, and
// decoration giving way first at large text - at 320 dp and with large
// text, with no overflow.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/services/home_headlines_adapter.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/music_headlines_section.dart';

import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// A Heavy Rotation stream fact on screen, by its words (App Update 1.4:
/// the last two are drawn joined by a no-break space, "7 days").
Finder _fact(String words) => find.byWidgetPredicate(
  (widget) => widget is Text && widget.data?.replaceAll('\u00A0', ' ') == words,
  description: 'fact "$words"',
);

HeavyRotationSnapshot _leaderUnavailable() {
  final snapshot = rotationSnapshot();
  return HeavyRotationSnapshot(
    month: snapshot.month,
    status: snapshot.status,
    basis: snapshot.basis,
    entries: [
      for (final entry in snapshot.entries)
        HeavyRotationEntry(
          track: entry.track,
          rank: entry.rank,
          monthStreams: entry.monthStreams,
          recentStreams: entry.recentStreams,
          lastQualifiedAt: entry.lastQualifiedAt,
          isPlayable: entry.rank != 1,
        ),
    ],
    recentWindowStartUtc: snapshot.recentWindowStartUtc,
    recentWindowEndUtc: snapshot.recentWindowEndUtc,
  );
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  Future<RecordingActions> pumpHeavy(
    WidgetTester tester, {
    HeavyRotationSnapshot? snapshot,
    Size size = const Size(393, 852),
    double textScale = 1,
    String? issue = 'December 2026 issue',
  }) async {
    final actions = RecordingActions();
    await pumpSection(
      tester,
      HeavyRotationSection(
        number: 3,
        issue: issue,
        state: HomeSectionState.ready(snapshot ?? rotationSnapshot()),
        actions: actions,
      ),
      size: size,
      textScale: textScale,
    );
    return actions;
  }

  group('the featured song\'s play action (D-6)', () {
    testWidgets('a visible "Play {Song}" button plays it with the list as '
        'its queue', (tester) async {
      final semantics = tester.ensureSemantics();
      final actions = await pumpHeavy(tester);
      final play = find.byTooltip('Play Glass Hour');
      expect(play, findsOneWidget);
      expect(HomecomingSectionCopy.playSong('Glass Hour'), 'Play Glass Hour');
      // A full touch target, at the end of the facts' line, inside the lead
      // article.
      final target = tester.getSize(_key('homecoming-heavy-play'));
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));
      final panel = tester.getRect(_key('homecoming-heavy-feature'));
      final button = tester.getRect(_key('homecoming-heavy-play'));
      expect(panel.contains(button.center), isTrue);

      await tester.tap(play);
      await tester.pump();
      expect(actions.log, ['play song-rot-0 of 10']);

      // Its own button for screen readers, beside the song's sentence.
      final node = tester.getSemantics(_key('homecoming-heavy-play'));
      expect(node.tooltip, 'Play Glass Hour');
      expect(node.flagsCollection.isButton, isTrue);
      semantics.dispose();
    });

    testWidgets('tapping the panel still plays; a long press opens the '
        'actions', (tester) async {
      final actions = await pumpHeavy(tester);
      await tester.tap(_key('homecoming-heavy-1'));
      await tester.longPress(_key('homecoming-heavy-1'));
      await tester.pump();
      expect(actions.log, ['play song-rot-0 of 10', 'actions song-rot-0']);
    });

    testWidgets('an unavailable leader has no play button', (tester) async {
      await pumpHeavy(tester, snapshot: _leaderUnavailable());
      expect(_key('homecoming-heavy-play'), findsNothing);
      expect(find.byTooltip('Play Glass Hour'), findsNothing);
    });
  });

  group('the index (D-6)', () {
    testWidgets('one tap plays a smaller song; each shows a play glyph', (
      tester,
    ) async {
      final actions = await pumpHeavy(tester);
      for (var rank = 2; rank <= 10; rank++) {
        expect(_key('homecoming-heavy-glyph-$rank'), findsOneWidget);
      }
      await tester.tap(_key('homecoming-heavy-4'));
      await tester.pump();
      expect(actions.log, ['play song-rot-3 of 10']);
      // Upright index numerals, distinct from the charts' italic ranks.
      final numeral = tester.widget<Text>(find.text('04'));
      expect(numeral.style?.fontStyle, isNot(FontStyle.italic));
    });

    testWidgets('above 1.3x text the glyphs give way; the songs stay', (
      tester,
    ) async {
      await pumpHeavy(tester, textScale: 1.5);
      for (var rank = 2; rank <= 10; rank++) {
        expect(_key('homecoming-heavy-glyph-$rank'), findsNothing);
        expect(_key('homecoming-heavy-$rank'), findsOneWidget);
      }
      expect(find.byTooltip('Play Glass Hour'), findsOneWidget);
    });
  });

  group('the momentum line', () {
    testWidgets('says "streams" where it fits on one line (the one-column '
        'index at 320 dp, without artwork); beside the compact artwork '
        '(393 dp, App Update 1.4) the short form keeps the facts on one '
        'line', (tester) async {
      await pumpHeavy(tester, size: const Size(320, 693));
      expect(_fact('8 streams in the last 7 days'), findsOneWidget);
      expect(_fact('2 streams in the last 7 days'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await pumpHeavy(tester, size: const Size(393, 852));
      expect(_fact('8 in the last 7 days'), findsOneWidget);
      expect(_fact('2 in the last 7 days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the short form where it would not fit, and screen '
        'readers always hear "streams"', (tester) async {
      final semantics = tester.ensureSemantics();
      // 2.0x text at 320 dp.
      await pumpHeavy(tester, size: const Size(320, 693), textScale: 2);
      expect(_fact('8 in the last 7 days'), findsOneWidget);
      expect(
        find.semantics.byLabel(
          'Number 2, Saltwater Static by Ines Vale, 28 streams this month, 8 '
          'streams in the last 7 days',
        ),
        findsOne,
      );
      expect(
        HomecomingSectionCopy.lastSevenDaysStreams(1),
        '1 stream in the last 7 days',
      );
      semantics.dispose();
    });
  });

  group('the section frame', () {
    testWidgets('a running head names the issue; the deck is sentence case; '
        'the running head is decoration', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpHeavy(tester);
      expect(_key('homecoming-section-folio'), findsOneWidget);
      expect(find.text('SONUS'), findsOneWidget);
      expect(find.text('DECEMBER 2026 ISSUE'), findsOneWidget);
      expect(
        find.text('Your most-streamed songs, December so far'),
        findsOneWidget,
      );
      expect(find.semantics.byLabel('DECEMBER 2026 ISSUE'), findsNothing);
      // The section number is unchanged: italic, the theme's accent.
      final numerals = tester.widgetList<Text>(find.text('03')).toList();
      expect(numerals, hasLength(2), reason: 'section number, index 03');
      expect(
        numerals.where((t) => t.style?.fontStyle == FontStyle.italic),
        hasLength(1),
      );
      semantics.dispose();
    });

    testWidgets('no running head without an issue, or above 1.3x text', (
      tester,
    ) async {
      await pumpHeavy(tester, issue: null);
      expect(_key('homecoming-section-folio'), findsNothing);
      await pumpHeavy(tester, textScale: 1.5);
      expect(_key('homecoming-section-folio'), findsNothing);
      expect(find.text('Heavy Rotation'), findsOneWidget);
    });
  });

  testWidgets('Music Headlines: the lead story stands apart from the next '
      'ones', (tester) async {
    await pumpSection(
      tester,
      MusicHeadlinesSection(
        number: 4,
        state: HomeSectionState.ready(
          HomeHeadlinesAdapter.headlines(headlineStories(), limit: 4),
        ),
        actions: RecordingActions(),
        now: homeNow,
      ),
    );
    final headlines = HomeHeadlinesAdapter.headlines(
      headlineStories(),
      limit: 4,
    );
    final lead = tester.getRect(_key('homecoming-headline-${headlines[0].id}'));
    final rule = tester.getRect(_key('homecoming-headlines-break'));
    final second = tester.getRect(
      _key('homecoming-headline-${headlines[1].id}'),
    );
    final third = tester.getRect(
      _key('homecoming-headline-${headlines[2].id}'),
    );
    expect(rule.top, greaterThanOrEqualTo(lead.bottom));
    expect(second.top, greaterThanOrEqualTo(rule.bottom));
    // More space before the first supporting story than between the
    // supporting stories themselves.
    expect(second.top - lead.bottom, greaterThan(third.top - second.bottom));
  });

  group('every size and text scale lays out', () {
    for (final size in const [Size(320, 693), Size(393, 852)]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('Heavy Rotation at ${size.width.toInt()} dp, ${scale}x', (
          tester,
        ) async {
          await pumpHeavy(tester, size: size, textScale: scale);
          expect(tester.takeException(), isNull);
          expect(find.byTooltip('Play Glass Hour'), findsOneWidget);
        });
      }
    }
  });
}

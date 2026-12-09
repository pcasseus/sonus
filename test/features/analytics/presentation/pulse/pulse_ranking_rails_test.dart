// The Insights artwork rails (EXPR-1.5 acceptance items 15-17): Top
// artists, Top tracks and Top albums & EPs as horizontal rails with their
// numbers below the artwork; the metric menu, Top N, the inline detail and
// the ring link stay.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period_data.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_colors.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_hero.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_ranking_rails.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_rankings.dart';

import '../support/pulse_rails_fixtures.dart';

final PulsePeriod november = PulsePeriod.month(2026, 11);

class _Host extends StatefulWidget {
  const _Host({
    required this.kind,
    this.comparison = false,
    this.focusLog,
    this.actions = const PulseRankingActions(),
  });

  final PulseEntityKind kind;
  final bool comparison;
  final List<PulseItemFocus?>? focusLog;
  final PulseRankingActions actions;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final accent = PulseAccentController();
  PulseItemFocus? focus;

  @override
  void dispose() {
    accent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SonusTheme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: PulseRankingCard(
        kind: widget.kind,
        data: railsPeriodData(november),
        directory: RailsDirectory(
          cover: (_) => null,
          portrait: (_) => null,
        ).build(),
        palette: PulsePalette.resolve(
          colors: theme.colors,
          decoration: theme.decoration,
          highContrast: theme.decoration.highContrast,
        ),
        accent: accent,
        comparisonData: widget.comparison
            ? railsPeriodData(november.previous)
            : null,
        comparisonTitle: 'October 2026',
        focus: focus,
        onFocusChanged: (f) {
          widget.focusLog?.add(f);
          setState(() => focus = f);
        },
        actions: widget.actions,
        artworkPalette: SonusArtworkPalette(),
      ),
    );
  }
}

Future<void> pump(
  WidgetTester tester,
  Widget child, {
  SonusAppearanceSpec spec = const SonusAppearanceSpec(
    themeId: SonusThemeId.neonMixtape,
  ),
  Size size = const Size(384, 1400),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
        disableAnimations: spec.reduceMotion,
      ),
      child: MaterialApp(
        theme: SonusThemeFactory.build(spec),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder card(String kind, String id) =>
    find.byKey(ValueKey('pulse-row-$kind-$id'));

Finder rail(String kind) => find.byKey(ValueKey('pulse-rail-$kind'));

List<PulseRankedEntity> ranking(PulseEntityKind kind, PulseMeasure measure) =>
    railsPeriodData(november).ranking(kind, measure);

void main() {
  test('song and release counts come from the period, once per song and '
      'once per album id', () {
    final data = railsPeriodData(november);
    // Ada Lune: t1, t4 on Glass Horizon, t8 on Small Hours.
    expect(data.songCountOfArtist('a1'), 3);
    expect(data.releaseCountOfArtist('a1'), 2);
    // Overpass: t3 and t10 by Juno Park, t9 by Nova Ashby.
    expect(data.songCountOfRelease('r3'), 3);
    expect(data.songCountOfArtist('missing'), 0);
  });

  test('card widths fit about two and a half cards; large text widens '
      'them, never past most of the rail', () {
    for (final kind in PulseEntityKind.values) {
      for (final width in const [320.0, 344.0, 600.0]) {
        final normal = PulseRankingRail.cardWidth(kind, width);
        final large = PulseRankingRail.cardWidth(kind, width, textScale: 2);
        expect(large, greaterThan(normal), reason: '$kind $width');
        expect(large, lessThanOrEqualTo(normal * 1.5 + 0.001));
        expect(
          large,
          lessThanOrEqualTo((width - PulseRankingRail.inset * 2) * 0.8 + 0.001),
        );
      }
    }
  });

  testWidgets('Top artists: a horizontal rail of portraits, the numbers '
      'below the artwork', (tester) async {
    await pump(tester, const _Host(kind: PulseEntityKind.artist));
    final top = ranking(PulseEntityKind.artist, PulseMeasure.streams);
    expect(top.first.id, 'a1');

    // Five cards, left to right, all in one rail.
    final cards = [for (final e in top.take(5)) card('artist', e.id)];
    for (final c in cards) {
      expect(find.descendant(of: rail('artist'), matching: c), findsOneWidget);
    }
    expect(card('artist', top[5].id), findsNothing);
    final lefts = [for (final c in cards) tester.getTopLeft(c).dx];
    expect(lefts, orderedEquals([...lefts]..sort()));
    expect(
      tester.getTopLeft(cards[0]).dy,
      tester.getTopLeft(cards[1]).dy,
      reason: 'one row',
    );

    // Stats below a 3:4 portrait.
    final first = cards.first;
    final rect = tester.getRect(first);
    final portraitBottom = rect.top + rect.width * 4 / 3;
    final name = find.descendant(of: first, matching: find.text('Ada Lune'));
    expect(tester.getTopLeft(name).dy, greaterThanOrEqualTo(portraitBottom));
    final streams = top.first.metrics.streams;
    expect(
      find.descendant(of: first, matching: find.text('$streams streams')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: first, matching: find.text('3 songs · 2 releases')),
      findsOneWidget,
    );
    // No artwork: the artist's initials.
    expect(find.descendant(of: first, matching: find.text('AL')), findsOne);
    expect(find.descendant(of: first, matching: find.text('#1')), findsOne);
  });

  testWidgets('Top tracks: square covers with rank, title, artist and value', (
    tester,
  ) async {
    await pump(tester, const _Host(kind: PulseEntityKind.track));
    final top = ranking(PulseEntityKind.track, PulseMeasure.streams);
    final first = card('track', top.first.id);
    final rect = tester.getRect(first);
    final title = find.descendant(
      of: first,
      matching: find.text('Glass Horizon'),
    );
    expect(
      tester.getTopLeft(title).dy,
      greaterThanOrEqualTo(rect.top + rect.width),
    );
    expect(
      find.descendant(of: first, matching: find.text('Ada Lune')),
      findsOne,
    );
    expect(
      find.descendant(
        of: first,
        matching: find.text('${top.first.metrics.streams} streams'),
      ),
      findsOne,
    );
    expect(
      find.descendant(
        of: first,
        matching: find.byIcon(Icons.music_note_rounded),
      ),
      findsOne,
    );
  });

  testWidgets('Top albums & EPs: cover, rank, title, artist, value and songs '
      'heard', (tester) async {
    await pump(tester, const _Host(kind: PulseEntityKind.release));
    final top = ranking(PulseEntityKind.release, PulseMeasure.streams);
    final first = card('release', top.first.id);
    expect(find.descendant(of: first, matching: find.text('#1')), findsOne);
    expect(
      find.descendant(of: first, matching: find.text('Glass Horizon')),
      findsOne,
    );
    expect(
      find.descendant(of: first, matching: find.text('Ada Lune · Album')),
      findsOne,
    );
    expect(
      find.descendant(of: first, matching: find.text('2 songs')),
      findsOne,
    );
  });

  testWidgets('the metric menu re-ranks the rail and starts it at #1', (
    tester,
  ) async {
    await pump(tester, const _Host(kind: PulseEntityKind.track));
    final scroll = find.descendant(
      of: rail('track'),
      matching: find.byType(Scrollable),
    );
    await tester.drag(rail('track'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(scroll).position.pixels,
      greaterThan(0),
    );

    await tester.tap(find.byKey(const ValueKey('pulse-metric-track')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Minutes').last);
    await tester.pumpAndSettle();

    final byMinutes = ranking(PulseEntityKind.track, PulseMeasure.minutes);
    expect(
      tester.state<ScrollableState>(scroll).position.pixels,
      0,
      reason: 'a re-ranked rail starts at its first card',
    );
    final first = card('track', byMinutes.first.id);
    expect(
      find.descendant(
        of: first,
        matching: find.text(
          '${byMinutes.first.metrics.listened.inMinutes} min',
        ),
      ),
      findsOne,
    );
    expect(
      tester.getTopLeft(first).dx,
      lessThan(tester.getTopLeft(card('track', byMinutes[1].id)).dx),
    );
  });

  testWidgets('Top 10 adds cards to the rail and keeps its place', (
    tester,
  ) async {
    await pump(tester, const _Host(kind: PulseEntityKind.track));
    final all = ranking(PulseEntityKind.track, PulseMeasure.streams);
    expect(
      find.descendant(of: rail('track'), matching: find.byType(PulseRailCard)),
      findsNWidgets(5),
    );
    expect(find.byKey(const ValueKey('pulse-top-track-25')), findsNothing);
    await tester.drag(rail('track'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
      of: rail('track'),
      matching: find.byType(Scrollable),
    );
    final before = tester.state<ScrollableState>(scroll).position.pixels;

    await tester.tap(find.byKey(const ValueKey('pulse-top-track-10')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: rail('track'), matching: find.byType(PulseRailCard)),
      findsNWidgets(10),
    );
    expect(card('track', all[9].id), findsOneWidget);
    expect(card('track', all[10].id), findsNothing);
    expect(tester.state<ScrollableState>(scroll).position.pixels, before);

    await tester.tap(find.byKey(const ValueKey('pulse-top-track-5')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: rail('track'), matching: find.byType(PulseRailCard)),
      findsNWidgets(5),
    );
  });

  testWidgets('a tap opens the detail under the rail with the ring; a second '
      'tap closes it', (tester) async {
    final focusLog = <PulseItemFocus?>[];
    final played = <String>[];
    await pump(
      tester,
      _Host(
        kind: PulseEntityKind.track,
        focusLog: focusLog,
        actions: PulseRankingActions(
          playTracks: (start, tracks) => played.add(start.songId),
        ),
      ),
    );
    final top = ranking(PulseEntityKind.track, PulseMeasure.streams);
    final first = card('track', top.first.id);
    await tester.tap(first);
    await tester.pumpAndSettle();

    expect(focusLog.single?.id, top.first.id, reason: 'the ring highlights it');
    expect(find.text('In November 2026'), findsOneWidget);
    final detail = find.byKey(ValueKey('pulse-detail-${top.first.id}'));
    expect(
      tester.getTopLeft(detail).dy,
      greaterThan(tester.getBottomLeft(rail('track')).dy - 1),
    );
    final shape =
        tester
                .widget<Material>(
                  find
                      .ancestor(of: first, matching: find.byType(Material))
                      .first,
                )
                .shape!
            as RoundedRectangleBorder;
    expect(shape.side.width, 2, reason: 'the selection ring');

    // The track stays playable from its detail.
    final play = find.byKey(const ValueKey('pulse-detail-play'));
    await tester.ensureVisible(play);
    await tester.tap(play);
    expect(played, [top.first.id]);

    await tester.ensureVisible(first);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(focusLog.last, isNull);
    expect(find.text('In November 2026'), findsNothing);
  });

  testWidgets('each card is one button announcing rank, name and metric', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      const _Host(kind: PulseEntityKind.artist, comparison: true),
    );
    final top = ranking(PulseEntityKind.artist, PulseMeasure.streams);
    final label = RegExp(
      '^Rank 1, Ada Lune, ${top.first.metrics.streams} streams, 3 songs, '
      '2 releases, (up|down|new|same)',
    );
    expect(find.bySemanticsLabel(label), findsOneWidget);
    final node = tester.getSemantics(find.bySemanticsLabel(label));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isSelected.toString(), contains('isFalse'));

    await tester.tap(card('artist', 'a1'));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(find.bySemanticsLabel(label))
          .flagsCollection
          .isSelected
          .toString(),
      contains('isTrue'),
    );
    handle.dispose();
  });

  testWidgets('cards are at least 48 dp; tracks name their artist aloud', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, const _Host(kind: PulseEntityKind.track));
    for (final element in find.byType(PulseRailCard).evaluate()) {
      final size = (element.renderObject! as RenderBox).size;
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Rank 1, Glass Horizon, Ada Lune, \d+ streams$'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  for (final width in const [320.0, 360.0, 384.0]) {
    testWidgets('at 2x text and $width dp the rails grow taller, never clip', (
      tester,
    ) async {
      for (final kind in PulseEntityKind.values) {
        await pump(
          tester,
          KeyedSubtree(
            key: ValueKey('$kind-1'),
            child: _Host(kind: kind),
          ),
          size: Size(width, 2400),
        );
        final normal = tester.getSize(rail(kind.name)).height;
        await pump(
          tester,
          KeyedSubtree(
            key: ValueKey('$kind-2'),
            child: _Host(kind: kind),
          ),
          size: Size(width, 2400),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(rail(kind.name)).height, greaterThan(normal));
        // Every card's text sits inside its card.
        for (final c in find.byType(PulseRailCard).evaluate()) {
          final box = c.renderObject! as RenderBox;
          final cardRect = box.localToGlobal(Offset.zero) & box.size;
          for (final text
              in find
                  .descendant(
                    of: find.byWidget(c.widget),
                    matching: find.byType(Text),
                  )
                  .evaluate()) {
            final r = text.renderObject! as RenderBox;
            final rect = r.localToGlobal(Offset.zero) & r.size;
            expect(cardRect.contains(rect.topLeft), isTrue);
            expect(rect.bottom, lessThanOrEqualTo(cardRect.bottom + 0.01));
          }
        }
      }
    });
  }

  testWidgets('high contrast: outlined, opaque cards; Low effects and '
      'Decoration Off: no artwork fade', (tester) async {
    bool hasFade() => find
        .descendant(
          of: card('artist', 'a1'),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).gradient != null,
          ),
        )
        .evaluate()
        .isNotEmpty;

    await pump(tester, const _Host(kind: PulseEntityKind.artist));
    expect(hasFade(), isTrue, reason: 'standard decoration fades the portrait');

    for (final spec in const [
      SonusAppearanceSpec(themeId: SonusThemeId.neonMixtape, lowEffects: true),
      SonusAppearanceSpec(
        themeId: SonusThemeId.neonMixtape,
        decoration: SonusDecorationIntensity.off,
      ),
      SonusAppearanceSpec(
        themeId: SonusThemeId.neonMixtape,
        highContrast: true,
      ),
    ]) {
      await pump(
        tester,
        KeyedSubtree(
          key: ValueKey(spec.hashCode),
          child: const _Host(kind: PulseEntityKind.artist),
        ),
        spec: spec,
      );
      expect(hasFade(), isFalse, reason: '$spec');
    }

    final material = tester.widget<Material>(
      find
          .ancestor(of: card('artist', 'a1'), matching: find.byType(Material))
          .first,
    );
    final colors = SonusTheme.of(tester.element(card('artist', 'a1'))).colors;
    expect(material.color, colors.raisedSurface);
    expect(material.color!.a, 1, reason: 'opaque');
    final side = (material.shape! as RoundedRectangleBorder).side;
    expect(side.style, BorderStyle.solid);
    expect(side.color, colors.border);
  });

  testWidgets('rank movement against the comparison shows on the cards', (
    tester,
  ) async {
    await pump(
      tester,
      const _Host(kind: PulseEntityKind.track, comparison: true),
    );
    expect(
      find.descendant(
        of: rail('track'),
        matching: find.textContaining(RegExp(r'^(▲|▼|NEW|=)')),
      ),
      findsWidgets,
    );
  });
}

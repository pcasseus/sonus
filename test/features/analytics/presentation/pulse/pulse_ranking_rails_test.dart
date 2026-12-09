// The Insights artwork rails (EXPR-1.5 acceptance items 15-17), in the
// editorial presentation (EXPR-1.5-REFINEMENT, 2026-12-09): Top artists as
// circular portraits, Top tracks and Top albums & EPs as rounded-square
// covers, the rank on the artwork and the words beneath, no container. The
// metric menu, Top N, the inline detail and the ring link stay.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period_data.dart';
import 'package:sonus_next/features/analytics/application/services/pulse/pulse_entity_directory.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_colors.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_format.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_hero.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_ranking_rails.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_rankings.dart';

import '../../../../support/device_layout.dart';
import '../support/pulse_rails_fixtures.dart';

final PulsePeriod november = PulsePeriod.month(2026, 11);

/// The page gutter: the page lays the ranking out full width with this
/// inset, so the rail runs to the screen's edges.
const double gutter = 20;

class _Host extends StatefulWidget {
  const _Host({
    required this.kind,
    this.comparison = false,
    this.focusLog,
    this.actions = const PulseRankingActions(),
    this.directory,
  });

  final PulseEntityKind kind;
  final bool comparison;
  final List<PulseItemFocus?>? focusLog;
  final PulseRankingActions actions;
  final PulseEntityDirectory? directory;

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
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: PulseRankingCard(
        kind: widget.kind,
        data: railsPeriodData(november),
        directory:
            widget.directory ??
            RailsDirectory(cover: (_) => null, portrait: (_) => null).build(),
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
        edgeInset: gutter,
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
  bool realFonts = false,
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
        theme: realFonts
            ? withRealRoboto(SonusThemeFactory.build(spec))
            : SonusThemeFactory.build(spec),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder card(String kind, String id) =>
    find.byKey(ValueKey('pulse-row-$kind-$id'));

Finder rail(String kind) => find.byKey(ValueKey('pulse-rail-$kind'));

Finder artwork(Finder tile) => find.descendant(
  of: tile,
  matching: find.byKey(const ValueKey('pulse-tile-artwork')),
);

List<PulseRankedEntity> ranking(PulseEntityKind kind, PulseMeasure measure) =>
    railsPeriodData(november).ranking(kind, measure);

String whole(String text) => PulseRailTile.whole(text);

/// The outline drawn over a tile's artwork, if any.
ShapeBorder? outline(WidgetTester tester, Finder tile) {
  final boxes = find
      .descendant(
        of: tile,
        matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
        ),
      )
      .evaluate();
  if (boxes.isEmpty) return null;
  return ((boxes.single.widget as DecoratedBox).decoration as ShapeDecoration)
      .shape;
}

BorderSide sideOf(ShapeBorder shape) => switch (shape) {
  CircleBorder(:final side) => side,
  RoundedRectangleBorder(:final side) => side,
  _ => throw StateError('unexpected $shape'),
};

/// The words beneath a tile's artwork: its text paragraphs, not icons and
/// not the artwork's own (the rank, a placeholder's initials).
List<RenderParagraph> paragraphs(Finder tile) {
  Finder texts(Finder of) => find.descendant(
    of: find.descendant(of: of, matching: find.byType(Text)),
    matching: find.byType(RichText),
  );
  final onArtwork = {for (final e in texts(artwork(tile)).evaluate()) e};
  return [
    for (final e in texts(tile).evaluate())
      if (!onArtwork.contains(e)) e.renderObject! as RenderParagraph,
  ];
}

/// [p]'s text laid out again as [p] lays it out, to read its lines.
TextPainter painterFor(RenderParagraph p) => TextPainter(
  text: p.text,
  textAlign: p.textAlign,
  textDirection: p.textDirection,
  textScaler: p.textScaler,
  maxLines: p.maxLines,
  ellipsis: p.overflow == TextOverflow.ellipsis ? '…' : null,
  locale: p.locale,
  strutStyle: p.strutStyle,
  textWidthBasis: p.textWidthBasis,
  textHeightBehavior: p.textHeightBehavior,
)..layout(maxWidth: p.constraints.maxWidth);

/// How many lines [p] shows.
int lineCount(RenderParagraph p) {
  final painter = painterFor(p);
  final count = painter.computeLineMetrics().length;
  painter.dispose();
  return count;
}

/// Where each laid-out line of [p] starts, as text offsets.
List<int> lineStarts(RenderParagraph p) {
  final painter = painterFor(p);
  final length = p.text.toPlainText().length;
  final starts = {
    for (var o = 0; o < length; o++)
      painter.getLineBoundary(TextPosition(offset: o)).start,
  }.toList()..sort();
  painter.dispose();
  return starts;
}

/// A number never splits and never ends a line apart from its unit: every
/// line break falls on an ordinary space (never inside a word or a number,
/// never at a number's non-breaking space), and no line starts with a
/// separator.
void expectWholeFigures(RenderParagraph p, String reason) {
  final text = p.text.toPlainText();
  for (final s in lineStarts(p).where((s) => s > 0)) {
    final why = '$reason: "$text" breaks at $s';
    expect(text[s - 1], ' ', reason: why);
    expect(text.substring(s), isNot(startsWith('·')), reason: why);
  }
}

void main() {
  // The line-breaking checks use the real Roboto: the test font draws every
  // glyph as a square, far wider than on a phone.
  setUpAll(loadRealRoboto);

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

  test('about two and a half tiles at normal text; large text widens only '
      'the words, never the artwork, and the next artwork still shows', () {
    const gap = PulseRankingRail.gap;
    for (final kind in PulseEntityKind.values) {
      for (final width in const [320.0, 360.0, 384.0, 600.0]) {
        final art = PulseRankingRail.artworkSize(width, edgeInset: gutter);
        final reason = '$kind $width';
        expect(art, inInclusiveRange(140, 184), reason: reason);
        expect(
          PulseRankingRail.tileWidth(kind, width, edgeInset: gutter),
          art,
          reason: 'normal text: the tile is its artwork',
        );
        expect((width - gutter) / (art + gap), greaterThan(1.9));
        var previous = art;
        for (final scale in const [1.3, 2.0]) {
          final tile = PulseRankingRail.tileWidth(
            kind,
            width,
            textScale: scale,
            edgeInset: gutter,
          );
          expect(tile, greaterThan(previous), reason: '$reason $scale');
          // At least [minPeek] of the next artwork stays on screen; a
          // portrait is centred in its tile.
          final nextArt =
              gutter +
              tile +
              gap +
              (kind == PulseEntityKind.artist ? (tile - art) / 2 : 0);
          expect(
            width - nextArt,
            greaterThanOrEqualTo(PulseRankingRail.minPeek - 0.001),
            reason: '$reason $scale',
          );
          previous = tile;
        }
      }
    }
  });

  testWidgets('Top artists: a horizontal rail of circular portraits, the '
      'words beneath', (tester) async {
    await pump(tester, const _Host(kind: PulseEntityKind.artist));
    final top = ranking(PulseEntityKind.artist, PulseMeasure.streams);
    expect(top.first.id, 'a1');

    // Five tiles, left to right, all in one rail.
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
    expect(tester.getTopLeft(cards[0]).dx, gutter, reason: 'on the gutter');

    // A circular portrait, the rank on it, the words beneath.
    final first = cards.first;
    final art = tester.getRect(artwork(first));
    expect(art.width, art.height);
    final clip = tester.widget<ClipPath>(
      find.descendant(of: first, matching: find.byType(ClipPath)),
    );
    expect((clip.clipper! as ShapeBorderClipper).shape, isA<CircleBorder>());
    expect(
      art.contains(tester.getCenter(find.text('#1'))),
      isTrue,
      reason: 'the rank sits on the artwork',
    );
    final name = find.descendant(of: first, matching: find.text('Ada Lune'));
    expect(tester.getTopLeft(name).dy, greaterThanOrEqualTo(art.bottom));
    final e = top.first;
    expect(
      find.descendant(
        of: first,
        matching: find.text(whole('${e.metrics.streams} streams')),
      ),
      findsOneWidget,
    );
    // The listening time and the counts, on one supporting line.
    expect(
      find.descendant(
        of: first,
        matching: find.text(
          PulseRailTile.supportingLine(e.metrics, PulseMeasure.streams, const [
            '3 songs',
            '2 releases',
          ]),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: first,
        matching: find.textContaining(
          whole(PulseFormat.duration(e.metrics.listened)),
        ),
      ),
      findsOneWidget,
    );
    // No artwork: the artist's initials.
    expect(find.descendant(of: first, matching: find.text('AL')), findsOne);
  });

  testWidgets('Top tracks: rounded-square covers with the rank on them; '
      'title, artist and value beneath', (tester) async {
    await pump(tester, const _Host(kind: PulseEntityKind.track));
    final top = ranking(PulseEntityKind.track, PulseMeasure.streams);
    final first = card('track', top.first.id);
    final art = tester.getRect(artwork(first));
    expect(art.width, art.height);
    final clip = tester.widget<ClipPath>(
      find.descendant(of: first, matching: find.byType(ClipPath)),
    );
    expect(
      (clip.clipper! as ShapeBorderClipper).shape,
      isA<RoundedRectangleBorder>(),
    );
    expect(art.contains(tester.getCenter(find.text('#1'))), isTrue);
    final title = find.descendant(
      of: first,
      matching: find.text('Glass Horizon'),
    );
    expect(tester.getTopLeft(title).dy, greaterThanOrEqualTo(art.bottom));
    expect(
      find.descendant(of: first, matching: find.text('Ada Lune')),
      findsOne,
    );
    expect(
      find.descendant(
        of: first,
        matching: find.text(whole('${top.first.metrics.streams} streams')),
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
      find.descendant(
        of: first,
        matching: find.text(
          PulseRailTile.supportingLine(
            top.first.metrics,
            PulseMeasure.streams,
            const ['2 songs'],
          ),
        ),
      ),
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
      reason: 'a re-ranked rail starts at its first tile',
    );
    final first = card('track', byMinutes.first.id);
    expect(
      find.descendant(
        of: first,
        matching: find.text(
          whole('${byMinutes.first.metrics.listened.inMinutes} min'),
        ),
      ),
      findsOne,
    );
    // Ranked by minutes, the tile shows its streams beside.
    expect(
      find.descendant(
        of: first,
        matching: find.text(
          PulseRailTile.supportingLine(
            byMinutes.first.metrics,
            PulseMeasure.minutes,
            const [],
          ),
        ),
      ),
      findsOne,
    );
    expect(
      tester.getTopLeft(first).dx,
      lessThan(tester.getTopLeft(card('track', byMinutes[1].id)).dx),
    );
  });

  testWidgets('Top 10 adds tiles to the rail and keeps its place', (
    tester,
  ) async {
    await pump(tester, const _Host(kind: PulseEntityKind.track));
    final all = ranking(PulseEntityKind.track, PulseMeasure.streams);
    expect(
      find.descendant(of: rail('track'), matching: find.byType(PulseRailTile)),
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
      find.descendant(of: rail('track'), matching: find.byType(PulseRailTile)),
      findsNWidgets(10),
    );
    expect(card('track', all[9].id), findsOneWidget);
    expect(card('track', all[10].id), findsNothing);
    expect(tester.state<ScrollableState>(scroll).position.pixels, before);

    await tester.tap(find.byKey(const ValueKey('pulse-top-track-5')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: rail('track'), matching: find.byType(PulseRailTile)),
      findsNWidgets(5),
    );
  });

  testWidgets('a tap opens the detail under the rail with the ring on the '
      'artwork; a second tap closes it', (tester) async {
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
    // No container behind the section while nothing is open.
    final section = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('pulse-section-track')),
    );
    expect((section.decoration! as BoxDecoration).color, isNull);
    expect((section.decoration! as BoxDecoration).border, isNull);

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
    expect(
      sideOf(outline(tester, first)!).width,
      2.5,
      reason: 'the selection ring',
    );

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

  testWidgets('each tile is one button announcing rank, name and every '
      'figure shown', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      const _Host(kind: PulseEntityKind.artist, comparison: true),
    );
    final top = ranking(PulseEntityKind.artist, PulseMeasure.streams);
    final m = top.first.metrics;
    final label = RegExp(
      '^Rank 1, Ada Lune, ${m.streams} streams, '
      '${PulseFormat.grouped(m.listened.inMinutes)} minutes, 3 songs, '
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

  testWidgets('tiles are at least 48 dp; tracks name their artist aloud', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, const _Host(kind: PulseEntityKind.track));
    for (final element in find.byType(PulseRailTile).evaluate()) {
      final size = (element.renderObject! as RenderBox).size;
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Rank 1, Glass Horizon, Ada Lune, \d+ streams, \d+ minutes$'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  for (final width in const [320.0, 360.0, 384.0]) {
    testWidgets('at 2x text and $width dp the rails grow taller, never clip; '
        'the artwork keeps its size', (tester) async {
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
        final normalArt = tester
            .getSize(artwork(find.byType(PulseRailTile).first))
            .width;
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
        final first = find.byType(PulseRailTile).first;
        expect(tester.getSize(artwork(first)).width, normalArt);
        expect(
          tester.getSize(first).width,
          greaterThan(normalArt),
          reason: 'the words get the extra room',
        );
        // Every tile's text sits inside its tile.
        for (final c in find.byType(PulseRailTile).evaluate()) {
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
            expect(rect.right, lessThanOrEqualTo(cardRect.right + 0.01));
            expect(rect.bottom, lessThanOrEqualTo(cardRect.bottom + 0.01));
          }
        }
      }
    });
  }

  // EXPR-1.5-ACCEPTANCE-CLOSURE item 8, editorial: at 1x, 1.3x and 2x text
  // the first (active) tile shows its rank, title, artist, figures and
  // counts at the full text size, inside the rail's view; at least
  // [PulseRankingRail.minPeek] of the next tile shows. Titles clamp to two
  // lines (three from 1.3x), the artist line to one (two from 1.3x); the
  // figures are never clamped and never split.
  for (final scale in const [1.0, 1.3, 2.0]) {
    for (final width in const [320.0, 360.0, 384.0]) {
      testWidgets('text ${scale}x at $width dp: the first tile shows every '
          'line, unshrunk, and nothing overflows', (tester) async {
        for (final kind in PulseEntityKind.values) {
          await pump(
            tester,
            KeyedSubtree(
              key: ValueKey('$kind-$scale-$width'),
              child: _Host(kind: kind),
            ),
            size: Size(width, 2400),
            textScale: scale,
            realFonts: true,
          );
          expect(tester.takeException(), isNull, reason: '$kind');
          final view = Rect.fromLTWH(0, 0, width, 2400);
          final tiles = find.byType(PulseRailTile).evaluate().toList();
          expect(tiles, isNotEmpty);
          for (final (i, c) in tiles.indexed) {
            final widget = c.widget as PulseRailTile;
            final box = c.renderObject! as RenderBox;
            final tileRect = box.localToGlobal(Offset.zero) & box.size;
            final shown = <String>[];
            for (final p in paragraphs(find.byWidget(widget))) {
              final text = p.text.toPlainText();
              shown.add(text);
              final r = p.localToGlobal(Offset.zero) & p.size;
              final reason = '$kind "$text"';
              // Full size: the app's text scale, never a smaller one.
              expect(p.textScaler.scale(10), closeTo(scale * 10, 0.001));
              expect(r.left, greaterThanOrEqualTo(tileRect.left - 0.01));
              expect(r.right, lessThanOrEqualTo(tileRect.right + 0.01));
              expect(r.bottom, lessThanOrEqualTo(tileRect.bottom + 0.01));
              if (text == widget.info.title) {
                expect(p.maxLines, scale >= 1.3 ? 3 : 2, reason: reason);
                expect(p.overflow, TextOverflow.ellipsis, reason: reason);
              } else if (text == widget.info.subtitle) {
                expect(p.maxLines, scale >= 1.3 ? 2 : 1, reason: reason);
                expect(p.overflow, TextOverflow.ellipsis, reason: reason);
              } else {
                expect(p.maxLines, isNull, reason: reason);
                expect(p.didExceedMaxLines, isFalse, reason: reason);
                expectWholeFigures(p, reason);
              }
            }
            // The rank sits on the artwork.
            expect(
              find.descendant(
                of: artwork(find.byWidget(widget)),
                matching: find.text('#${widget.entry.rank}'),
              ),
              findsOneWidget,
            );
            expect(shown, contains(widget.info.title));
            expect(
              shown,
              contains(
                whole(
                  PulseRankingFormat.cardValue(
                    widget.entry.metrics,
                    widget.measure,
                  ),
                ),
              ),
            );
            if (kind != PulseEntityKind.artist &&
                widget.info.subtitle.isNotEmpty) {
              expect(shown, contains(widget.info.subtitle));
            }
            expect(
              shown,
              contains(
                PulseRailTile.supportingLine(
                  widget.entry.metrics,
                  widget.measure,
                  widget.counts,
                ),
              ),
            );
            if (i == 0) {
              // The active tile sits wholly on screen.
              expect(tileRect.left, greaterThanOrEqualTo(view.left));
              expect(tileRect.right, lessThanOrEqualTo(view.right));
            }
            if (i == 1) {
              // Part of the next artwork shows: a scroll affordance.
              expect(
                view.right -
                    tester.getTopLeft(artwork(find.byWidget(widget))).dx,
                greaterThanOrEqualTo(PulseRankingRail.minPeek - 0.01),
              );
            }
          }
        }
      });
    }
  }

  // Long real-style titles: two lines (three from 1.3x) and an ellipsis on
  // screen, the full title in the semantics label, and the figures whole.
  for (final scale in const [1.0, 1.3, 2.0]) {
    for (final width in const [320.0, 384.0]) {
      testWidgets('long titles at text ${scale}x, $width dp: clamped with an '
          'ellipsis, read in full', (tester) async {
        const titles = {
          't1': 'Overpass at Dawn (Extended Midnight Version)',
          't2':
              'Everything I Never Said on the Last Train Home Before the '
              'Summer Ended',
          'r1':
              'Glass Horizon (Deluxe Edition) [Ten Year Anniversary Remaster]',
          'a1': 'Ada Lune and the Extraordinarily Long Orchestra of Tomorrow',
        };
        const subtitles = {
          't1': 'Ada Lune Ft. Nova Ashby, Kai Reverie & The Velvet Hours',
          't2': 'Mira Solenne Ft. Juno Park & Kai Reverie',
        };
        expect(titles['t2']!.length, greaterThan(60));
        final directory = RailsDirectory(
          cover: (_) => null,
          portrait: (_) => null,
          titles: titles,
          subtitles: subtitles,
        ).build();
        final handle = tester.ensureSemantics();
        for (final kind in PulseEntityKind.values) {
          await pump(
            tester,
            KeyedSubtree(
              key: ValueKey('long-$kind-$scale-$width'),
              child: _Host(kind: kind, directory: directory),
            ),
            size: Size(width, 2400),
            textScale: scale,
            realFonts: true,
          );
          expect(tester.takeException(), isNull, reason: '$kind');
          for (final c in find.byType(PulseRailTile).evaluate()) {
            final widget = c.widget as PulseRailTile;
            final title = titles[widget.info.id];
            if (title == null) continue;
            final tile = find.byWidget(widget);
            final box = c.renderObject! as RenderBox;
            final tileRect = box.localToGlobal(Offset.zero) & box.size;
            final maxLines = scale >= 1.3 ? 3 : 2;
            for (final p in paragraphs(tile)) {
              final text = p.text.toPlainText();
              final r = p.localToGlobal(Offset.zero) & p.size;
              expect(r.right, lessThanOrEqualTo(tileRect.right + 0.01));
              expect(r.bottom, lessThanOrEqualTo(tileRect.bottom + 0.01));
              if (text == title) {
                expect(p.maxLines, maxLines);
                expect(p.overflow, TextOverflow.ellipsis);
                expect(lineCount(p), lessThanOrEqualTo(maxLines));
                if (p.didExceedMaxLines) {
                  expect(lineCount(p), maxLines);
                }
              } else if (text == widget.info.subtitle) {
                expect(p.maxLines, scale >= 1.3 ? 2 : 1);
                expect(p.overflow, TextOverflow.ellipsis);
              } else {
                expectWholeFigures(p, '$kind "$text"');
              }
            }
            // The full title (and artist line) is read out.
            final label = RegExp(
              '^Rank ${widget.entry.rank}, ${RegExp.escape(title)}, '
              '${widget.info.kind == PulseEntityKind.artist ? '' : '${RegExp.escape(widget.info.subtitle)}, '}'
              r'\d',
            );
            expect(find.bySemanticsLabel(label), findsOneWidget, reason: title);
          }
        }
        // The 60+ character title and the long track title are clamped on
        // screen at every scale at 320 dp.
        if (width == 320) {
          await pump(
            tester,
            KeyedSubtree(
              key: ValueKey('long-check-$scale'),
              child: _Host(kind: PulseEntityKind.track, directory: directory),
            ),
            size: Size(width, 2400),
            textScale: scale,
            realFonts: true,
          );
          final t2 = paragraphs(
            card('track', 't2'),
          ).firstWhere((p) => p.text.toPlainText() == titles['t2']);
          expect(t2.didExceedMaxLines, isTrue);
        }
        handle.dispose();
      });
    }
  }

  testWidgets('no container behind a tile in any mode; high contrast '
      'outlines the artwork and the rank', (tester) async {
    bool hasGradient() => find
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

    for (final spec in const [
      SonusAppearanceSpec(themeId: SonusThemeId.neonMixtape),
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
      expect(hasGradient(), isFalse, reason: '$spec');
      final material = tester.widget<Material>(
        find
            .ancestor(of: card('artist', 'a1'), matching: find.byType(Material))
            .first,
      );
      expect(material.color, Colors.transparent, reason: '$spec');
    }

    // High contrast (the last spec): a solid outline on the portrait and an
    // outlined rank.
    final colors = SonusTheme.of(tester.element(card('artist', 'a1'))).colors;
    final side = sideOf(outline(tester, card('artist', 'a1'))!);
    expect(side.style, BorderStyle.solid);
    expect(side.color, colors.border);
    final badge = tester.widget<DecoratedBox>(
      find
          .ancestor(of: find.text('#1'), matching: find.byType(DecoratedBox))
          .first,
    );
    final decoration = badge.decoration as BoxDecoration;
    expect(decoration.border, isNotNull);
    expect(decoration.boxShadow, isNull);
  });

  testWidgets('rank movement against the comparison shows on the tiles', (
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

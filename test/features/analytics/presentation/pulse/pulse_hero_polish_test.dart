// Sonus Pulse polish (EXPR-1.5 acceptance item 19): the selected day eases
// in with a soft glow and a marker (an arc over its month in the year
// view), a measure change cross-fades the total, and the year view's
// drill-down is a screen-reader action. Nothing loops; Reduce motion shows
// everything at once; Low effects, High contrast and Decoration Off draw
// no glow.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period_data.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_colors.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_hero.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_ring_layout.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_ring_painter.dart';

import '../support/pulse_rails_fixtures.dart';

const SonusAppearanceSpec standard = SonusAppearanceSpec(
  themeId: SonusThemeId.neonMixtape,
);

Widget hero({
  required PulsePeriod period,
  SonusAppearanceSpec spec = standard,
  PulseMeasure measure = PulseMeasure.minutes,
  ValueChanged<PulsePeriod>? onOpenMonth,
}) => MediaQuery(
  data: MediaQueryData(
    size: const Size(400, 800),
    disableAnimations: spec.reduceMotion,
    highContrast: spec.highContrast,
  ),
  child: MaterialApp(
    theme: SonusThemeFactory.build(spec),
    home: Scaffold(
      body: Builder(
        builder: (context) {
          final theme = SonusTheme.of(context);
          return Center(
            child: SizedBox(
              width: 320,
              child: PulseHero(
                key: const ValueKey('hero'),
                data: railsPeriodData(period),
                measure: measure,
                palette: PulsePalette.resolve(
                  colors: theme.colors,
                  decoration: theme.decoration,
                  highContrast: theme.decoration.highContrast,
                ),
                onOpenMonth: onOpenMonth,
              ),
            ),
          );
        },
      ),
    ),
  ),
);

final Finder ring = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is PulseRingPainter,
);

PulseRingPainter painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(ring).painter! as PulseRingPainter;

Future<void> tapDay(WidgetTester tester, PulsePeriod period, int index) async {
  final box = tester.getRect(ring);
  final g = PulseRingGeometry.of(period, box.size);
  await tester.tapAt(
    box.topLeft + g.point(g.angles[index], (g.innerRadius + g.outerRadius) / 2),
  );
}

/// Blurred strokes (the glow) the ring paints.
int glowStrokes(WidgetTester tester) {
  var count = 0;
  expect(
    ring,
    paints..everything((method, arguments) {
      for (final a in arguments) {
        if (a is Paint && a.maskFilter != null) count++;
      }
      return true;
    }),
  );
  return count;
}

/// Circles the ring paints centred within half a pixel of [at].
List<double> circlesAt(WidgetTester tester, Offset at) {
  final radii = <double>[];
  expect(
    ring,
    paints..everything((method, arguments) {
      if (method == #drawCircle &&
          arguments.first is Offset &&
          ((arguments.first as Offset) - at).distance < 0.5) {
        radii.add(arguments[1] as double);
      }
      return true;
    }),
  );
  return radii;
}

final PulsePeriod november = PulsePeriod.month(2026, 11);

void main() {
  testWidgets('a selected day eases in its glow and marker once, then '
      'stops', (tester) async {
    await tester.pumpWidget(hero(period: november));
    await tester.pumpAndSettle();
    expect(painter(tester).palette.allowGlow, isTrue);
    expect(glowStrokes(tester), 0, reason: 'nothing selected, no glow');

    await tapDay(tester, november, 11);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(painter(tester).selected, 11);
    final early = painter(tester).selectionProgress;
    expect(early, greaterThan(0));
    expect(early, lessThan(1), reason: 'it eases in');

    await tester.pumpAndSettle();
    expect(painter(tester).selectionProgress, 1);
    expect(tester.hasRunningAnimations, isFalse, reason: 'no loop');
    expect(glowStrokes(tester), greaterThan(0));
    expect(
      painter(tester).selectionGlowColor,
      painter(tester).palette.haloFor(PulseMeasure.minutes),
      reason: 'the glow takes the measure colour',
    );
    // The marker just beyond the day's spoke, inside the ring's margin.
    final box = tester.getRect(ring);
    final g = PulseRingGeometry.of(november, box.size);
    final marker = painter(tester).markerCentre(box.size)!;
    final distance = (marker - g.center).distance;
    final tip =
        g.innerRadius + painter(tester).spokes[11].fraction * g.maxLength;
    expect(distance, greaterThan(tip));
    expect(
      distance,
      lessThanOrEqualTo(g.outerRadius + PulseRingPainter.markerGap + 0.01),
    );
    expect(circlesAt(tester, marker), [closeTo(2.4, 0.001)]);
  });

  testWidgets('Reduce motion: the selection is simply there, no animation', (
    tester,
  ) async {
    await tester.pumpWidget(
      hero(
        period: november,
        spec: const SonusAppearanceSpec(
          themeId: SonusThemeId.neonMixtape,
          reduceMotion: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapDay(tester, november, 11);
    await tester.pump();
    expect(painter(tester).selected, 11);
    expect(painter(tester).selectionProgress, 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final (name, spec) in const [
    (
      'Low effects',
      SonusAppearanceSpec(themeId: SonusThemeId.neonMixtape, lowEffects: true),
    ),
    (
      'High contrast',
      SonusAppearanceSpec(
        themeId: SonusThemeId.neonMixtape,
        highContrast: true,
      ),
    ),
    (
      'Decoration Off',
      SonusAppearanceSpec(
        themeId: SonusThemeId.neonMixtape,
        decoration: SonusDecorationIntensity.off,
      ),
    ),
  ]) {
    testWidgets('$name: a selected day has no glow, the marker stays', (
      tester,
    ) async {
      await tester.pumpWidget(hero(period: november, spec: spec));
      await tester.pumpAndSettle();
      await tapDay(tester, november, 11);
      await tester.pumpAndSettle();
      expect(painter(tester).selected, 11);
      expect(painter(tester).palette.allowGlow, isFalse);
      expect(glowStrokes(tester), 0);
      final box = tester.getRect(ring);
      final marker = painter(tester).markerCentre(box.size)!;
      expect(circlesAt(tester, marker), hasLength(1));
    });
  }

  testWidgets('a measure change cross-fades the total; Reduce motion swaps '
      'it at once', (tester) async {
    Finder centre() => find.byKey(const ValueKey('pulse-centre-value'));

    await tester.pumpWidget(hero(period: november));
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      hero(period: november, measure: PulseMeasure.streams),
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(centre(), findsNWidgets(2), reason: 'old and new, cross-fading');
    final fades = find.ancestor(
      of: centre(),
      matching: find.byType(FadeTransition),
    );
    expect(fades, findsWidgets);
    await tester.pumpAndSettle();
    expect(centre(), findsOneWidget);
    expect(find.text('qualified streams'), findsOneWidget);

    const reduced = SonusAppearanceSpec(
      themeId: SonusThemeId.neonMixtape,
      reduceMotion: true,
    );
    await tester.pumpWidget(
      KeyedSubtree(
        key: const ValueKey('reduced'),
        child: hero(period: november, spec: reduced),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      KeyedSubtree(
        key: const ValueKey('reduced'),
        child: hero(
          period: november,
          spec: reduced,
          measure: PulseMeasure.streams,
        ),
      ),
    );
    await tester.pump();
    expect(centre(), findsOneWidget);
    expect(find.text('qualified streams'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('year view: an arc marks the selected day\'s month, and the '
      'screen reader can open it', (tester) async {
    final handle = tester.ensureSemantics();
    final opened = <PulsePeriod>[];
    final year = PulsePeriod.year(2026);
    await tester.pumpWidget(hero(period: year, onOpenMonth: opened.add));
    await tester.pumpAndSettle();
    final index = year.days.indexOf(DateTime(2026, 11, 12));
    await tapDay(tester, year, index);
    await tester.pumpAndSettle();
    expect(painter(tester).selected, index);
    expect(ring, paints..arc());
    // In the year view the dot rides the month arc, outside the ring.
    final box = tester.getRect(ring);
    final g = PulseRingGeometry.of(year, box.size);
    expect(
      (painter(tester).markerCentre(box.size)! - g.center).distance,
      closeTo(g.outerRadius + PulseRingPainter.markerGap, 0.01),
    );

    final node = tester.getSemantics(find.byKey(const ValueKey('hero')));
    final semantics = _withAction(node, 'Open November');
    expect(semantics, isNotNull, reason: 'a custom action names the month');
    const action = CustomSemanticsAction(label: 'Open November');
    semantics!.owner!.performAction(
      semantics.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(action),
    );
    expect(opened, [PulsePeriod.month(2026, 11)]);
    handle.dispose();
  });

  testWidgets('month view offers no Open action', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(hero(period: november, onOpenMonth: (_) {}));
    await tester.pumpAndSettle();
    await tapDay(tester, november, 11);
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.byKey(const ValueKey('hero')));
    expect(_withAction(node, 'Open November'), isNull);
    expect(_withAction(node, 'Show as list'), isNull);
    handle.dispose();
  });
}

/// The node at or under [node] with the custom action [label].
SemanticsNode? _withAction(SemanticsNode node, String label) {
  final id = CustomSemanticsAction.getIdentifier(
    CustomSemanticsAction(label: label),
  );
  if (node.getSemanticsData().customSemanticsActionIds?.contains(id) ?? false) {
    return node;
  }
  SemanticsNode? found;
  node.visitChildren((child) {
    found ??= _withAction(child, label);
    return found == null;
  });
  return found;
}

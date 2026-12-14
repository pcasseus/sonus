// App Update 1.7 Audio Lab, S2: the numeric alternative to the waveform's
// gestures. Step buttons of at least 48 dp, one adjustable control for a
// screen reader with the value in words, an exact value typed in, and
// limits that hold.
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/audio_lab/presentation/widgets/studio_stepper.dart';

import '../../support/studio_app.dart';

class _Host extends StatefulWidget {
  const _Host({this.initial = 5000, this.max});

  final int initial;
  final int? max;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late int value = widget.initial;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        StudioStepper.time(
          key: const ValueKey<String>('stepper'),
          label: 'Start',
          valueMs: value,
          maxMs: widget.max,
          onChanged: (next) => setState(() => value = next),
        ),
      ],
    ),
  );
}

void main() {
  testWidgets('shows the value and steps it by a tenth and by a second', (
    tester,
  ) async {
    await tester.pumpWidget(studioApp(const _Host()));
    expect(find.text('0:05.0'), findsOneWidget);

    await tester.tap(find.text('+1 s'));
    await tester.pump();
    expect(find.text('0:06.0'), findsOneWidget);
    await tester.tap(find.text('−0.1 s'));
    await tester.pump();
    expect(find.text('0:05.9'), findsOneWidget);
  });

  testWidgets('stays within its limits and disables the steps beyond them', (
    tester,
  ) async {
    await tester.pumpWidget(studioApp(const _Host(initial: 500, max: 1200)));
    await tester.tap(find.text('−1 s'));
    await tester.pump();
    expect(find.text('0:00.0'), findsOneWidget);
    final back = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('−1 s'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(back.onPressed, isNull);

    await tester.tap(find.text('+1 s'));
    await tester.pump();
    await tester.tap(find.text('+1 s'));
    await tester.pump();
    expect(find.text('0:01.2'), findsOneWidget);
  });

  testWidgets('every step button is at least 48 by 48 dp', (tester) async {
    await tester.pumpWidget(studioApp(const _Host()));
    for (final label in ['−1 s', '−0.1 s', '+0.1 s', '+1 s', 'Type']) {
      final size = tester.getSize(
        find
            .ancestor(
              of: find.text(label),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            )
            .first,
      );
      expect(size.width, greaterThanOrEqualTo(48), reason: label);
      expect(size.height, greaterThanOrEqualTo(48), reason: label);
    }
  });

  testWidgets('a screen reader hears one adjustable control with the value '
      'in words, and the steps say what they do', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(studioApp(const _Host()));

    final node = tester.getSemantics(
      find
          .descendant(
            of: byKey('stepper'),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.onIncrease != null,
            ),
          )
          .first,
    );
    final data = node.getSemanticsData();
    expect(data.label, 'Start');
    expect(data.value, '5 seconds');
    expect(data.increasedValue, '5.1 seconds');
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);

    tester.semantics.increase(
      find.semantics.byPredicate(
        (n) => n.id == node.id,
        describeMatch: (_) => 'the Start control',
      ),
    );
    await tester.pump();
    expect(find.text('0:05.1'), findsOneWidget);

    expect(find.bySemanticsLabel('Start: back 1 second'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Start: forward a tenth of a second'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('an exact value can be typed; an invalid one is explained and '
      'not applied', (tester) async {
    await tester.pumpWidget(studioApp(const _Host()));
    await tester.tap(find.text('Type'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'soon');
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('0:05.0'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '1:23.4');
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('1:23.4'), findsOneWidget);
  });

  testWidgets('fits 320 dp with 2x text', (tester) async {
    await useSurface(tester, const Size(320, 640));
    await tester.pumpWidget(studioApp(const _Host(), textScale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

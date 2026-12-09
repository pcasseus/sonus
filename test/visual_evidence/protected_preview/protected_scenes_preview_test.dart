// Renders the protected Home, Navigation and Artist Roster golden scenes
// with the app as it is now (EXPR-1.5-ACCEPTANCE-CLOSURE: Option A, seven
// destinations in one dock row, the shell's default), so they can be
// compared with the committed goldens BEFORE the owner approves
// re-recording them. It never writes or compares a golden: it only writes
// PNGs, and only with --dart-define=SONUS_EVIDENCE_OUT=<fresh folder>, as
// <suite>/<scene>.png, the goldens' own names.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

import '../../visual_baselines/home_baseline_test.dart' show homeParts;
import '../../visual_baselines/navigation_baseline_test.dart'
    show navigationParts, navigationScenarios;
import '../../visual_baselines/roster_baseline_test.dart' show rosterParts;
import '../../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Future<void> _shot(WidgetTester tester, String suite, String name) async {
  expect(tester.takeException(), isNull, reason: '$suite/$name');
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$suite/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  group('home', () {
    for (final scenario in standardScenarios) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(tester, scenario);
        await _shot(tester, 'home', scenario.name);
      });
    }
    for (final scenario in const [
      BaselineScenario('s26_scrolled_track'),
      BaselineScenario('s26_scrolled_no_track', withTrack: false),
    ]) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(tester, scenario);
        await tester.drag(
          byKey('home-top-artists-heading'),
          const Offset(0, -700),
        );
        await settleArtwork(tester);
        await _shot(tester, 'home', scenario.name);
      });
    }
  });

  group('navigation', () {
    for (final scenario in navigationScenarios) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(
          tester,
          scenario,
          destination: AppDestination.insights,
        );
        await _shot(tester, 'navigation', scenario.name);
      });
    }
  });

  group('roster', () {
    for (final scenario in standardScenarios) {
      testWidgets(scenario.name, (tester) async {
        await pumpBaselineApp(
          tester,
          scenario,
          destination: AppDestination.library,
        );
        await _shot(tester, 'roster', scenario.name);
      });
    }
  });

  // The pinned-geometry scenes, measured the way GeometryBaseline does,
  // written as <suite>/geometry_measured.json for a side-by-side with the
  // committed geometry.json (never written over it).
  for (final (suite, destination, parts, scenarios) in [
    ('home', AppDestination.home, homeParts, geometryScenarios()),
    (
      'navigation',
      AppDestination.insights,
      navigationParts,
      [
        ...geometryScenarios(),
        const BaselineScenario(
          '384x832_track_text_2.0',
          ratio: 2.8125,
          textScale: 2,
        ),
      ],
    ),
    ('roster', AppDestination.library, rosterParts, geometryScenarios()),
  ]) {
    final measured = <String, Map<String, List<double>?>>{};
    group('$suite geometry', () {
      tearDownAll(() {
        if (_out.isEmpty) return;
        File('$_out/$suite/geometry_measured.json')
          ..createSync(recursive: true)
          ..writeAsStringSync(
            '${const JsonEncoder.withIndent('  ').convert(measured)}\n',
          );
      });
      for (final scenario in scenarios) {
        testWidgets(scenario.name, (tester) async {
          await pumpBaselineApp(tester, scenario, destination: destination);
          expect(tester.takeException(), isNull);
          measured[scenario.name] = {
            for (final MapEntry(:key, :value) in parts().entries)
              key: value.evaluate().isEmpty
                  ? null
                  : [
                      for (final v in [
                        tester.getRect(value).left,
                        tester.getRect(value).top,
                        tester.getRect(value).width,
                        tester.getRect(value).height,
                      ])
                        double.parse(v.toStringAsFixed(2)),
                    ],
          };
        });
      }
    });
  }
}

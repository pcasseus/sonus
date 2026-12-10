// Render evidence for the header-strip fix (EXPR-1.5-REFINEMENT,
// owner-approved direction, 2026-12-09): each root destination's own
// background reaches up behind the floating controls (the Sonus disc,
// Search, Imports) to the screen's top edge, with no full-width strip of
// the shell's backdrop and no seam where the page begins.
//
// The real shell, dock, mini-player and seven real destinations
// (test/support/root_shell_harness.dart), at rest and scrolled. The Library
// roster features Madison Beer (as on the device) and then Cardi B, a light
// portrait. The owner's appearance: Y2K Replay, Editorial, Bold text, real
// faces (deviceFaithfulTheme); real covers from
// --dart-define=SONUS_EVIDENCE_ART=<folder> (local only).
//
// Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden. It asserts only that nothing throws or overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

import '../support/device_faithful_theme.dart';
import '../support/device_layout.dart';
import '../support/root_shell_harness.dart';
import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

/// (name, size, ratio, text scale, High contrast).
const List<(String, Size, double, double, bool)> _conditions = [
  ('s26_t10', s26UltraSize, s26UltraRatio, 1.0, false),
  ('s26_t20', s26UltraSize, s26UltraRatio, 2.0, false),
  ('s26_hc', s26UltraSize, s26UltraRatio, 1.0, true),
  ('w360_t10', Size(360, 780), 3.0, 1.0, false),
];

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(loadRealRoboto);

  for (final (scene, size, ratio, scale, highContrast) in _conditions) {
    testWidgets('header strip $scene', (tester) async {
      await pumpRootShell(
        tester,
        theme: deviceFaithfulTheme,
        size: size,
        ratio: ratio,
        textScale: scale,
        highContrast: highContrast,
      );
      for (final (i, destination) in rootShellOrder.indexed) {
        if (destination != AppDestination.home) {
          await goToRootDestination(tester, destination);
        }
        final page = find.byType(rootShellPageType(destination));
        final base = '${scene}__dest_${i + 1}_${destination.name}';
        await _shot(tester, '${base}_rest');
        final distance = rootShellScrolls[destination]!;
        if (await dragRootPage(tester, page, distance)) {
          await _shot(tester, '${base}_scrolled');
          await dragRootPage(tester, page, -distance - 400);
        }
        if (destination == AppDestination.library) {
          // Cardi B, a light portrait, featured instead.
          final tile = byKey('roster-tile-artist-1');
          await tester.ensureVisible(tile);
          await settleRootShell(tester);
          await tester.tap(tile);
          await settleRootShell(tester);
          await dragRootPage(tester, page, -800);
          await _shot(tester, '${base}_light_rest');
          if (await dragRootPage(tester, page, distance)) {
            await _shot(tester, '${base}_light_scrolled');
            await dragRootPage(tester, page, -distance - 400);
          }
        }
      }
    });
  }
}

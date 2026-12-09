// Render evidence for EXPR-1.5-FINAL-POLISH item 4: the dock and the
// mini-player across themes and accessibility settings, with the real
// playback host and a generated warm cover. Uses only the protected
// baselines' own pump (no shell options), so the same file renders the
// code before and after the change. Writes PNG crops of the dock only
// when --dart-define=SONUS_EVIDENCE_OUT=<folder> is given.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

void main() {
  final cases = <String, SonusAppearanceSpec>{
    for (final id in SonusThemeId.values)
      id.name: SonusAppearanceSpec(themeId: id),
    'high_contrast': const SonusAppearanceSpec(highContrast: true),
    'low_effects': const SonusAppearanceSpec(lowEffects: true),
  };
  for (final MapEntry(key: name, value: spec) in cases.entries) {
    testWidgets('dock and mini-player: $name', (tester) async {
      await pumpBaselineApp(
        tester,
        BaselineScenario(name, spec: spec),
        destination: AppDestination.insights,
      );
      expect(tester.takeException(), isNull);
      if (_out.isEmpty) return;
      final dock = byKey('playback-host-dock');
      final rect = tester.getRect(dock);
      final element = tester.element(find.byType(MaterialApp));
      await tester.runAsync(() async {
        final image = await captureImage(element);
        final ratio = tester.view.devicePixelRatio;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        final src = Rect.fromLTWH(
          rect.left * ratio,
          (rect.top - 40) * ratio,
          rect.width * ratio,
          (rect.height + 40) * ratio,
        );
        canvas.drawImageRect(image, src, Offset.zero & src.size, Paint());
        final cropped = await recorder.endRecording().toImage(
          src.width.round(),
          src.height.round(),
        );
        final bytes = await cropped.toByteData(format: ui.ImageByteFormat.png);
        File('$_out/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
        cropped.dispose();
      });
    });
  }
}

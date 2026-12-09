// Render evidence for the 2026-12-09 refinement "import-previous": Import
// Review's pager (Previous, "Song 1 of 354", Next) on the owner's
// appearance (Y2K Replay, Editorial typography, Bold text) in real faces,
// at the S26 Ultra, 360 and 320 wide, text 1.0, 1.3 and 2.0, and High
// contrast. The same file renders "before" and "after" (run it at either
// commit). Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>;
// never a golden; asserts only that nothing overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/import/presentation/pages/import_review_page.dart';

import '../features/import/support/import_review_navigation_fixture.dart';
import '../support/bundled_fonts.dart';
import '../support/device_layout.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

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
  setUpAll(() async {
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  const s26 = ('s26', s26UltraSize, s26UltraRatio);
  const narrow = ('360x780', Size(360, 780), 3.0);
  const smallest = ('320x700', Size(320, 700), 3.0);

  final scenarios = <(String, (String, Size, double), double, bool, bool)>[
    // (label, device, text scale, bold text, high contrast)
    ('1_device_case', s26, 1.0, true, false),
    ('2_bold_off', s26, 1.0, false, false),
    ('3_text1.3', s26, 1.3, true, false),
    ('4_text2', s26, 2.0, true, false),
    ('5_high_contrast', s26, 1.0, true, true),
    ('6_narrow', narrow, 1.0, true, false),
    ('7_narrow_text1.3', narrow, 1.3, true, false),
    ('8_narrow_text2', narrow, 2.0, true, false),
    ('9_320', smallest, 1.0, true, false),
    ('10_320_text2', smallest, 2.0, true, false),
    ('11_320_text2_bold_off', smallest, 2.0, false, false),
  ];

  for (final (label, (device, size, ratio), scale, bold, contrast)
      in scenarios) {
    testWidgets('Import Review pager, $label $device', (tester) async {
      setDevice(tester, size: size, ratio: ratio);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: deviceFaithfulTheme(
            deviceReviewSpec(boldText: bold, highContrast: contrast),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale), boldText: bold),
            child: child!,
          ),
          home: ImportReviewPage(
            service: manySongsReviewService(),
            userId: null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _shot(tester, '${label}__$device');
    });
  }
}

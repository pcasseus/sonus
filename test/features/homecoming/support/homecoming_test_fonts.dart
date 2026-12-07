// Real fonts for Homecoming cover layout tests and renders: Roboto (the app
// font), the bundled Fraunces, and Roboto Condensed standing in for
// Android's 'sans-serif-condensed'. With the default test font every glyph
// is a wide square, so text wraps far more than on a phone.
import 'dart:io';

import 'package:flutter/services.dart';

import '../../../visual_baselines/support/baseline_fonts.dart';

Future<void> loadHomecomingTestFonts() async {
  await loadBaselineFonts();
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final path in files) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await family('Fraunces', [
    'assets/fonts/fraunces/Fraunces-VF.ttf',
    'assets/fonts/fraunces/Fraunces-Italic-VF.ttf',
  ]);
  final root = Platform.environment['FLUTTER_ROOT'];
  final sdk = '$root/bin/cache/artifacts/material_fonts';
  if (root != null && File('$sdk/robotocondensed-bold.ttf').existsSync()) {
    await family('sans-serif-condensed', [
      '$sdk/robotocondensed-regular.ttf',
      '$sdk/robotocondensed-bold.ttf',
    ]);
  }
}

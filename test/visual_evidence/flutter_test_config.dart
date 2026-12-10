// Evidence renders only (EXPR-1.5-FINAL-POLISH): real Roboto, Material
// Icons, Fraunces and the bundled Sonus fonts, as the protected baselines
// and the Homecoming renders use. Nothing here is a golden.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import '../features/homecoming/support/homecoming_test_fonts.dart';
import '../support/bundled_fonts.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await loadHomecomingTestFonts();
  await loadBundledSonusFonts();
  await testMain();
}

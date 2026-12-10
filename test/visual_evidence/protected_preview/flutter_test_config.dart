// Protected-scene previews only (EXPR-1.5-ACCEPTANCE-CLOSURE): the same
// fonts as test/visual_baselines/ (real Roboto and Material Icons), so a
// preview differs from its committed golden only where the app does.
// Nothing here is a golden and nothing is compared.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import '../../visual_baselines/support/baseline_fonts.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await loadBaselineFonts();
  await testMain();
}

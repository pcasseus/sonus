// Runs analyse_rhythm.dart under `flutter test` (see its header).
import 'package:flutter_test/flutter_test.dart';

import 'analyse_rhythm.dart';

void main() {
  const pcm = String.fromEnvironment('PCM_DIR');
  const out = String.fromEnvironment('OUT_DIR');
  test(
    'analyse real recordings',
    () => analyseAll([pcm, out]),
    skip: pcm.isEmpty || out.isEmpty ? 'needs PCM_DIR and OUT_DIR' : false,
    timeout: const Timeout(Duration(minutes: 30)),
  );
}

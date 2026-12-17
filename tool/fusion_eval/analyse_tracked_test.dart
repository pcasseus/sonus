// Runs analyse_tracked.dart under `flutter test` (the app code needs
// Flutter): --dart-define PCM_DIR, TRACKED_DIR and OUT_DIR. Skipped without.
import 'package:flutter_test/flutter_test.dart';

import 'analyse_tracked.dart';

void main() {
  const pcm = String.fromEnvironment('PCM_DIR');
  const tracked = String.fromEnvironment('TRACKED_DIR');
  const out = String.fromEnvironment('OUT_DIR');
  test(
    'tracked rhythm on a corpus',
    () => analyseTracked(pcm, tracked, out),
    skip: pcm.isEmpty || tracked.isEmpty || out.isEmpty
        ? 'needs PCM_DIR, TRACKED_DIR and OUT_DIR'
        : false,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}

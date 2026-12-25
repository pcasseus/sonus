// Runs fusion_pairs.dart under `flutter test` (the app code needs Flutter):
//   flutter test tool/fusion_eval/fusion_pairs_test.dart
//     --dart-define=SONUS_RHYTHM_ANALYSIS=true
//     --dart-define=PCM_DIR=... --dart-define=LEVELS_DIR=...
//     --dart-define=TRACKED_DIR=... --dart-define=OUT_FILE=...
// Skipped without the paths.
import 'package:flutter_test/flutter_test.dart';

import 'fusion_pairs.dart';

void main() {
  const pcm = String.fromEnvironment('PCM_DIR');
  const levels = String.fromEnvironment('LEVELS_DIR');
  const tracked = String.fromEnvironment('TRACKED_DIR');
  const out = String.fromEnvironment('OUT_FILE');
  test(
    'Fusion plans on a real corpus',
    () => planPairs(
      pcmDir: pcm,
      levelsDir: levels,
      trackedDir: tracked,
      outFile: out,
    ),
    skip: pcm.isEmpty || levels.isEmpty || tracked.isEmpty || out.isEmpty
        ? 'needs PCM_DIR, LEVELS_DIR, TRACKED_DIR and OUT_FILE'
        : false,
    timeout: const Timeout(Duration(minutes: 30)),
  );
}

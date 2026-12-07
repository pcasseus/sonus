// App Update 1.5 Expression, Checkpoint B2 (decision B2-D1): the protected
// screenshots must stay PIXEL-IDENTICAL, not merely within the protected
// suite's tolerance (8/255 per channel, 0.2% of pixels).
//
// Runs the four protected baseline suites unchanged, against the same
// reference images, with Flutter's exact LocalFileComparator instead of
// the tolerant one: any changed pixel fails. Never updates a reference
// (do not run with --update-goldens).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../visual_baselines/home_baseline_test.dart' as home;
import '../../visual_baselines/navigation_baseline_test.dart' as navigation;
import '../../visual_baselines/now_playing_baseline_test.dart' as now_playing;
import '../../visual_baselines/roster_baseline_test.dart' as roster;
import '../../visual_baselines/support/baseline_fonts.dart';

void main() {
  if (autoUpdateGoldenFiles) {
    throw StateError('The strict check never updates protected references.');
  }
  setUpAll(() async {
    await loadBaselineFonts();
    // Same folder as the protected suites, so 'goldens/<screen>/…' resolves
    // to the same reference images; exact comparison.
    goldenFileComparator = LocalFileComparator(Uri.file(
        '${Directory.current.path}/test/visual_baselines/baseline_test.dart'));
  });
  group('strict: roster', roster.main);
  group('strict: home', home.main);
  group('strict: navigation', navigation.main);
  group('strict: now playing', now_playing.main);
}

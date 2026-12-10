// Profile Title Typography, parity evidence: the three heroes with no
// title style, rendered the same way on this branch and on 53492e2, so the
// two sets of PNGs can be compared pixel for pixel (the default style must
// draw exactly what Sonus drew before).
//
// Writes files only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden; asserts only that nothing throws or overflows.
import 'package:flutter_test/flutter_test.dart';

import '../support/device_layout.dart';
import 'refine_typography_scenes.dart';

void main() {
  setUpAll(loadRealRoboto);

  final conditions = [
    for (final condition in sceneConditions)
      if (condition.name != 's26_text1.3') condition,
  ];

  for (final condition in conditions) {
    for (final artist in [madisonBeer, tateMcRae]) {
      testWidgets('parity ${artist.name} ${condition.name}', (tester) async {
        await pumpArtistScene(tester, artist, condition);
        await captureScene(tester, '${artist.name}__${condition.name}');
      });
    }
    for (final release in [locketStandard, locketDeluxe, housewife]) {
      testWidgets('parity ${release.name} ${condition.name}', (tester) async {
        await pumpReleaseScene(tester, release, condition);
        await captureScene(tester, '${release.name}__${condition.name}');
      });
    }
    testWidgets('parity $songSceneName ${condition.name}', (tester) async {
      await pumpSongScene(tester, condition);
      await captureScene(tester, '${songSceneName}__${condition.name}');
    });
  }
}

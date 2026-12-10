// App Update 1.5 (B7 release hardening): Chart Administration changes on a
// signed-in device only once the cloud is confirmed to carry corrections.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sonus_next/features/sync/application/services/cloud_correction_readiness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a confirmed yes is remembered for offline use; a definite no '
      'forgets it', () async {
    var answer = true;
    var offline = false;
    final readiness = CloudCorrectionReadiness(() async {
      if (offline) throw StateError('offline');
      return answer;
    });

    offline = true;
    expect(await readiness.isReady(), isFalse, reason: 'never confirmed');

    offline = false;
    expect(await readiness.isReady(), isTrue);
    offline = true;
    expect(await readiness.isReady(), isTrue, reason: 'remembered');

    offline = false;
    answer = false;
    expect(await readiness.isReady(), isFalse);
    offline = true;
    expect(await readiness.isReady(), isFalse, reason: 'forgotten');
  });
}

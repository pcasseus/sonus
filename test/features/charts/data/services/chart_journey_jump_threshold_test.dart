// The Chart Journey's climb threshold (EXPR-1.5-ACCEPTANCE item 24,
// ACCEPTANCE-CLOSURE item 10): 5+, 10+ or 15+, 10+ by default, and a
// person's stored choice is kept.
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonus_next/features/charts/data/services/chart_journey_jump_threshold.dart';

void main() {
  const key = ChartJourneyJumpThreshold.key;

  Future<ChartJourneyJumpThreshold> loaded(Map<String, Object> stored) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData(stored);
    final threshold = ChartJourneyJumpThreshold(SharedPreferencesAsync());
    addTearDown(threshold.dispose);
    await threshold.load();
    return threshold;
  }

  test('the choices are 5, 10 and 15; 10 is the default', () async {
    expect(ChartJourneyJumpThreshold.choices, [5, 10, 15]);
    expect(ChartJourneyJumpThreshold.defaultValue, 10);
    expect(ChartJourneyJumpThreshold().value, 10);
    expect((await loaded({})).value, 10);
  });

  test(
    "a person's stored choice is kept, never reset to the default",
    () async {
      for (final stored in const [5, 15]) {
        expect((await loaded({key: stored})).value, stored);
      }
    },
  );

  test('an unknown stored value falls back to 10+', () async {
    expect((await loaded({key: 7})).value, 10);
  });

  test('a choice is saved for the next visit', () async {
    final threshold = await loaded({});
    await threshold.choose(15);
    expect(threshold.value, 15);
    expect(await SharedPreferencesAsync().getInt(key), 15);
    final next = ChartJourneyJumpThreshold(SharedPreferencesAsync());
    addTearDown(next.dispose);
    await next.load();
    expect(next.value, 15);
  });
}

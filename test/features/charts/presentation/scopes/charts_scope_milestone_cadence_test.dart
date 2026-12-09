// App Update 1.5 Expression, acceptance item 29: the open-ended song
// milestone cadence starts at a write-once instant, recorded on the first
// run of a build carrying it and never moved; the earlier write-once
// starts are never touched.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonus_next/features/charts/application/services/moment_rules_activation.dart';
import 'package:sonus_next/features/charts/data/services/shared_preferences_moment_rules_activation_store.dart';
import 'package:sonus_next/features/charts/presentation/scopes/charts_scope.dart';

class _Preferences implements SharedPreferencesAsync {
  _Preferences({this.failReads = false});

  final Map<String, String> values = {};
  final bool failReads;

  @override
  Future<String?> getString(String key) async {
    if (failReads) throw StateError('unreadable');
    return values[key];
  }

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _key = SharedPreferencesMomentRulesActivationStore.milestoneCadenceKey;

/// Starts earlier builds recorded; none may move.
final _earlier = {
  SharedPreferencesMomentRulesActivationStore.devicePolishKey:
      '2026-10-30T10:00:00.000Z',
  SharedPreferencesMomentRulesActivationStore.chronicleKey:
      '2026-11-02T10:00:00.000Z',
  SharedPreferencesMomentRulesActivationStore.dominanceKey:
      '2026-11-13T01:13:22.000Z',
  SharedPreferencesMomentRulesActivationStore.jointControlKey:
      '2026-11-13T08:05:50.843681Z',
  SharedPreferencesMomentRulesActivationStore.newReleaseDebutsKey:
      '2026-11-16T09:00:00.000Z',
};

void main() {
  test('its own key', () {
    expect(_key, 'charts.moments.milestone_cadence_1_5_from_utc');
  });

  test('recorded once on the first run, read back after a restart, never '
      'moved, earlier starts untouched', () async {
    final preferences = _Preferences()..values.addAll(_earlier);
    MomentRulesActivation build() => deviceMomentRulesActivation(
      SharedPreferencesMomentRulesActivationStore(preferences),
    );

    final first = await build().rules();
    final start = first.milestoneCadenceFromUtc;
    expect(start, isNotNull);
    expect(start!.isUtc, isTrue);
    final recorded = preferences.values[_key];
    expect(recorded, start.toIso8601String());

    final restarted = await build().rules();
    expect(restarted.milestoneCadenceFromUtc, start);
    expect(preferences.values[_key], recorded);
    for (final MapEntry(:key, :value) in _earlier.entries) {
      expect(preferences.values[key], value, reason: key);
    }
  });

  test('a stored start is kept as it was', () async {
    final preferences = _Preferences()
      ..values[_key] = '2026-12-08T12:00:00.000Z';
    final rules = await deviceMomentRulesActivation(
      SharedPreferencesMomentRulesActivationStore(preferences),
    ).rules();
    expect(rules.milestoneCadenceFromUtc, DateTime.utc(2026, 12, 8, 12));
  });

  test('unreadable: no start this run (the earlier cadence), nothing '
      'written', () async {
    final preferences = _Preferences(failReads: true);
    final activation = deviceMomentRulesActivation(
      SharedPreferencesMomentRulesActivationStore(preferences),
    );
    expect(await activation.milestoneCadenceFrom(), isNull);
    expect(preferences.values, isNot(contains(_key)));
  });

  test('a run that cannot keep the start records none, and a later call '
      'tries again', () async {
    final store = _DroppingStore();
    final activation = MomentRulesActivation(
      store: store,
      milestoneCadence: store,
      now: () => DateTime.utc(2026, 12, 8, 9),
    );
    expect(await activation.milestoneCadenceFrom(), isNull);
    store.drop = false;
    expect(
      await activation.milestoneCadenceFrom(),
      DateTime.utc(2026, 12, 8, 9),
    );
  });
}

class _DroppingStore
    implements MomentRulesActivationStore, MomentMilestoneCadenceStore {
  bool drop = true;
  String? start;

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String activatedAtUtc) async {}

  @override
  Future<String?> readCatalogStart(int version) async => null;

  @override
  Future<void> writeCatalogStart(int version, String fromUtc) async {}

  @override
  Future<String?> readMilestoneCadenceStart() async => start;

  @override
  Future<void> writeMilestoneCadenceStart(String fromUtc) async {
    if (!drop) start = fromUtc;
  }
}

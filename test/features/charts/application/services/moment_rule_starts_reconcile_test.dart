// Stage 2: a start found in the backed-up, synced copy (a restored backup
// or another device's first copy) is adopted only by the earlier-only rule
// (MomentRulesActivation.reconcileStarts), and the copy then holds this
// install's starts.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sonus_next/features/charts/application/services/moment_rule_starts.dart';
import 'package:sonus_next/features/charts/application/services/moment_rules_activation.dart';
import 'package:sonus_next/features/charts/data/services/shared_preferences_moment_rules_activation_store.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';

class _Preferences implements SharedPreferencesAsync {
  final Map<String, String> values = {};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Mirror implements MomentRuleStartMirror {
  final Map<String, String> rows = {};
  final List<DateTime> moments = [];
  bool fail = false;

  /// Applied just before a replace: a restore landing in between.
  void Function()? beforeReplace;

  @override
  Future<Map<String, String>> readAll() async {
    if (fail) throw StateError('database unavailable');
    return Map.of(rows);
  }

  @override
  Future<void> replace(String name, String fromUtc, {String? expected}) async {
    beforeReplace?.call();
    if (rows[name] == expected) rows[name] = fromUtc;
  }

  @override
  Future<bool> momentsBetween(DateTime from, DateTime to) async =>
      moments.any((at) => !at.isBefore(from) && at.isBefore(to));
}

const _cadence =
    SharedPreferencesMomentRulesActivationStore.milestoneCadenceKey;
const _records =
    SharedPreferencesMomentRulesActivationStore.milestoneRecordsKey;
const _chronicle = SharedPreferencesMomentRulesActivationStore.chronicleKey;
const _dominance = SharedPreferencesMomentRulesActivationStore.dominanceKey;
const _kept = SharedPreferencesMomentRulesActivationStore.wordingSnapshotsKey;

const _earlier = '2026-10-20T05:41:13.579Z';
const _later = '2026-12-12T09:30:00.000Z';
final _firstRun = DateTime.utc(2026, 12, 12, 9, 30);

void main() {
  late _Preferences preferences;
  late _Mirror mirror;

  MomentRulesActivation activation({
    DateTime? now,
    bool chronicle = true,
    bool approved = false,
  }) {
    final store = SharedPreferencesMomentRulesActivationStore(preferences);
    return MomentRulesActivation(
      store: store,
      approved: approved,
      chronicle: chronicle ? store : null,
      dominance: store,
      milestoneCadence: store,
      milestoneRecords: store,
      wordingSnapshots: store,
      startMirror: mirror,
      now: () => now ?? _firstRun,
    );
  }

  setUp(() {
    preferences = _Preferences();
    mirror = _Mirror();
  });

  test('a fresh install mirrors every start it records, but never the '
      'kept-words start', () async {
    await activation().rules();
    expect(mirror.rows, {
      MomentRuleStartNames.chronicle: _firstRun.toIso8601String(),
      MomentRuleStartNames.dominance: _firstRun.toIso8601String(),
      MomentRuleStartNames.milestoneCadence: _firstRun.toIso8601String(),
      MomentRuleStartNames.milestoneRecords: _firstRun.toIso8601String(),
    });
    expect(preferences.values[_kept], _firstRun.toIso8601String());
  });

  test('no start of its own yet: a wording start in the copy is adopted; a '
      'recording-only start never is', () async {
    mirror.rows.addAll({
      MomentRuleStartNames.milestoneCadence: _earlier,
      MomentRuleStartNames.milestoneRecords: _earlier,
      MomentRuleStartNames.dominance: _earlier,
    });
    final rules = await activation().rules();
    expect(rules.milestoneCadenceFromUtc, DateTime.parse(_earlier));
    expect(rules.milestoneRecordsFromUtc, _firstRun);
    expect(preferences.values[_cadence], _earlier);
    expect(preferences.values[_records], _firstRun.toIso8601String());
    expect(preferences.values[_dominance], _firstRun.toIso8601String());
    // The copy now holds this install's own starts.
    expect(mirror.rows[MomentRuleStartNames.milestoneCadence], _earlier);
    expect(
      mirror.rows[MomentRuleStartNames.milestoneRecords],
      _firstRun.toIso8601String(),
    );
  });

  test('an earlier start is adopted when this start was recorded while every '
      'story shown keeps its words, and the rules change at once', () async {
    final rules = activation();
    expect((await rules.rules()).milestoneCadenceFromUtc, _firstRun);
    // A restore (or the sync) leaves the first device's start in the copy.
    mirror.rows[MomentRuleStartNames.milestoneCadence] = _earlier;
    mirror.rows[MomentRuleStartNames.chronicle] = _earlier;
    mirror.moments.add(DateTime.utc(2026, 11, 1));
    final after = await rules.rules();
    expect(after.milestoneCadenceFromUtc, DateTime.parse(_earlier));
    expect(preferences.values[_chronicle], _earlier);
  });

  test('a start recorded before words were kept moves earlier only when no '
      'Moment here falls between the two', () async {
    preferences.values.addAll({_cadence: _later, _chronicle: _later});
    mirror.rows.addAll({
      MomentRuleStartNames.milestoneCadence: _earlier,
      MomentRuleStartNames.chronicle: _earlier,
    });
    // A Moment told here under the later start (it could read differently).
    mirror.moments.add(DateTime.utc(2026, 11, 1));
    // The kept-words start comes after this install's own starts.
    final rules = await activation(
      now: _firstRun.add(const Duration(days: 1)),
    ).rules();
    expect(rules.milestoneCadenceFromUtc, DateTime.parse(_later));
    expect(preferences.values[_chronicle], _later);
    // Refused: the copy is brought back to this install's start.
    expect(mirror.rows[MomentRuleStartNames.milestoneCadence], _later);

    // Without such a Moment, the earlier start is adopted.
    mirror.moments.clear();
    mirror.rows[MomentRuleStartNames.milestoneCadence] = _earlier;
    final adopted = await activation(
      now: _firstRun.add(const Duration(days: 2)),
    ).rules();
    expect(adopted.milestoneCadenceFromUtc, DateTime.parse(_earlier));
  });

  test('an install that already held Moments when it began keeping words '
      '(an update) never moves a start earlier past one of them, even a '
      'start recorded later', () async {
    mirror.moments.add(DateTime.utc(2026, 11, 1));
    final first = await activation().rules();
    expect(preferences.values[_kept], MomentWordingStartStore.notFresh);
    expect(first.milestoneCadenceFromUtc, _firstRun);

    // Another device's earlier cadence start arrives.
    mirror.rows[MomentRuleStartNames.milestoneCadence] = _earlier;
    final later = _firstRun.add(const Duration(days: 1));
    expect(
      (await activation(now: later).rules()).milestoneCadenceFromUtc,
      _firstRun,
    );
    expect(preferences.values[_kept], MomentWordingStartStore.notFresh);

    // No Moment between the two: adopted.
    mirror.moments.clear();
    mirror.rows[MomentRuleStartNames.milestoneCadence] = _earlier;
    expect(
      (await activation(now: later).rules()).milestoneCadenceFromUtc,
      DateTime.parse(_earlier),
    );
  });

  test('without the database copy, the kept-words start is not recorded '
      'yet', () async {
    final store = SharedPreferencesMomentRulesActivationStore(preferences);
    final rules = MomentRulesActivation(
      store: store,
      milestoneCadence: store,
      wordingSnapshots: store,
      now: () => _firstRun,
    );
    expect(await rules.wordingSnapshotsFrom(), isNull);
    expect(preferences.values.containsKey(_kept), isFalse);
    rules.attachStartMirror(mirror);
    expect(await rules.wordingSnapshotsFrom(), _firstRun);
  });

  test('a start never moves later', () async {
    preferences.values[_cadence] = _earlier;
    mirror.rows[MomentRuleStartNames.milestoneCadence] = _later;
    final rules = await activation().rules();
    expect(rules.milestoneCadenceFromUtc, DateTime.parse(_earlier));
    expect(mirror.rows[MomentRuleStartNames.milestoneCadence], _earlier);
  });

  test('a rule this build does not carry, and a newer catalog, are left in '
      'the copy and never adopted', () async {
    mirror.rows.addAll({
      MomentRuleStartNames.chronicle: _earlier,
      MomentRuleStartNames.refinedCatalog(
        ChartMomentRules.currentCatalogVersion + 1,
      ): _earlier,
    });
    await activation(chronicle: false).rules();
    expect(preferences.values.containsKey(_chronicle), isFalse);
    expect(mirror.rows[MomentRuleStartNames.chronicle], _earlier);
    expect(
      preferences.values.containsKey(
        SharedPreferencesMomentRulesActivationStore.catalogStartKey(
          ChartMomentRules.currentCatalogVersion + 1,
        ),
      ),
      isFalse,
    );
  });

  test(
    'an unreadable copy changes nothing and never fails the rules',
    () async {
      preferences.values[_cadence] = _later;
      mirror.rows[MomentRuleStartNames.milestoneCadence] = 'not an instant';
      expect(
        (await activation().rules()).milestoneCadenceFromUtc,
        DateTime.parse(_later),
      );
      mirror.fail = true;
      expect(
        (await activation().rules()).milestoneCadenceFromUtc,
        DateTime.parse(_later),
      );
    },
  );

  test('a restore landing between the read and the write is never '
      'overwritten', () async {
    preferences.values[_cadence] = _later;
    preferences.values[_kept] = _later;
    mirror.rows[MomentRuleStartNames.milestoneCadence] = _later;
    final rules = activation();
    await rules.rules();
    mirror.rows.remove(MomentRuleStartNames.milestoneRecords);
    mirror.beforeReplace = () {
      mirror.rows[MomentRuleStartNames.milestoneRecords] = _earlier;
    };
    await rules.reconcileStarts(adopt: false);
    expect(mirror.rows[MomentRuleStartNames.milestoneRecords], _earlier);
  });
}

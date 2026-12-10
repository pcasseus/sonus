// App Update 1.5 Expression, decision B2-D3: new installations start on
// Sonus Signal; every existing installation keeps its theme. Fresh
// installs, upgrades, restores and edge cases.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_type_roles.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/data/appearance_install_marker.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';
import 'package:sonus_next/features/settings/domain/models/appearance_preferences.dart';

/// One simulated device: the async SharedPreferences store (where the
/// appearance documents and the marker live), the legacy store, the
/// library database and the recovery status.
class _Device {
  final Map<String, String> async = {};
  final Set<String> legacy = {};
  bool database = false;
  DateTime? restoredAt;
  Object? failReads;
  Object? failWrites;
  Duration? slowEvidence;
  int markerWrites = 0;

  AppearanceInstallEvidence get evidence => AppearanceInstallEvidence(
    asyncPreferenceKeys: () async {
      if (slowEvidence != null) await Future<void>.delayed(slowEvidence!);
      if (failReads != null) throw failReads!;
      return async.keys.toSet();
    },
    legacyPreferenceKeys: () async => legacy,
    databaseExists: () async => database,
    lastRestoreAt: () async => restoredAt,
  );

  Future<String?> getString(String key) async => async[key];

  Future<void> setString(String key, String value) async {
    if (failWrites != null) throw failWrites!;
    if (key == AppearanceInstallClassifier.markerKey) markerWrites++;
    async[key] = value;
  }

  /// One app launch: the startup classification, then the appearance load.
  Future<(AppearanceInstallMarker?, AppearanceStoreSnapshot)> launch(
    DateTime now,
  ) async {
    final marker = await AppearanceInstallClassifier(
      evidence: evidence,
      getString: getString,
      setString: setString,
      now: () => now,
      timeout: const Duration(milliseconds: 200),
      log: (_, {level = 0}) {},
    ).ensure();
    return (marker, await store.load());
  }

  AppearancePreferencesStore get store => AppearancePreferencesStore.forTesting(
    getString: getString,
    setString: setString,
  );

  /// The whole document 1.4 wrote, for upgrade scenarios.
  void savedBy14(SonusThemeId theme) {
    async[AppearancePreferencesStore.preferencesKey] = jsonEncode({
      'version': 1,
      'theme': theme.storageKey,
      'typography': 'street_bold',
      'decoration': 'standard',
      'schedule': const AppearanceSchedule().toJson(),
      'highContrast': false,
      'reduceMotion': false,
      'boldText': false,
    });
  }
}

final _t0 = DateTime.utc(2026, 12, 8, 9);
final _t1 = DateTime.utc(2026, 12, 9, 9);
final _t2 = DateTime.utc(2026, 12, 10, 9);

void main() {
  group('a fresh installation', () {
    test('is classified fresh and starts on Sonus Signal', () async {
      final device = _Device();
      final (marker, snapshot) = await device.launch(_t0);

      expect(marker!.kind, AppearanceInstallKind.fresh);
      expect(marker.reason, AppearanceInstallReason.noEarlierData);
      expect(marker.decidedAt, _t0);
      expect(snapshot.preferences.theme, SonusThemeId.sonusSignal);
      expect(snapshot.issues, isEmpty);
      // Only the default moved: no preferences document is written.
      expect(
        device.async.containsKey(AppearancePreferencesStore.preferencesKey),
        isFalse,
      );
    });

    test('stays fresh across restarts once its own data exists', () async {
      final device = _Device();
      await device.launch(_t0);
      // The first session creates the library and other settings.
      device
        ..database = true
        ..legacy.add('pulse.lastSeen')
        ..async['playback.preferences'] = '{}';

      final (marker, snapshot) = await device.launch(_t1);

      expect(marker!.kind, AppearanceInstallKind.fresh);
      expect(marker.decidedAt, _t0);
      expect(device.markerWrites, 1);
      expect(snapshot.preferences.theme, SonusThemeId.sonusSignal);
    });

    test('keeps a theme the user chose, stored as a real choice', () async {
      final device = _Device();
      await device.launch(_t0);
      final controller = AppearanceController(store: device.store);
      await controller.load();
      expect(controller.spec.themeId, SonusThemeId.sonusSignal);

      await controller.selectTheme(SonusThemeId.kickflip);
      controller.dispose();

      final (_, snapshot) = await device.launch(_t1);
      expect(snapshot.preferences.theme, SonusThemeId.kickflip);
    });

    test('changing any other setting writes Sonus Signal as the choice, so '
        'it can never drift', () async {
      final device = _Device();
      await device.launch(_t0);
      final controller = AppearanceController(store: device.store);
      await controller.load();
      await controller.setBoldText(true);
      controller.dispose();

      final stored =
          jsonDecode(device.async[AppearancePreferencesStore.preferencesKey]!)
              as Map<String, Object?>;
      expect(stored['theme'], 'sonus_signal');
    });

    test('an unreadable stored theme falls back to its own default', () async {
      final device = _Device();
      await device.launch(_t0);
      device.async[AppearancePreferencesStore.preferencesKey] = jsonEncode({
        ...const AppearancePreferences().toJson(),
        'theme': 'not_a_theme',
      });

      final (_, snapshot) = await device.launch(_t1);
      expect(snapshot.preferences.theme, SonusThemeId.sonusSignal);
      expect(snapshot.issues, contains('preferences.theme'));
    });
  });

  group('an upgrade from 1.4 or earlier', () {
    test('with a chosen theme keeps it', () async {
      for (final theme in [
        SonusThemeId.concreteSpray,
        SonusThemeId.haze2017,
        SonusThemeId.monochrome,
      ]) {
        final device = _Device()
          ..savedBy14(theme)
          ..database = true;
        final (marker, snapshot) = await device.launch(_t0);

        expect(marker!.kind, AppearanceInstallKind.existing);
        expect(marker.reason, AppearanceInstallReason.appearancePreferences);
        expect(snapshot.preferences.theme, theme);
      }
    });

    test('with only device appearance settings is existing', () async {
      final device = _Device()
        ..async[AppearancePreferencesStore.deviceKey] = jsonEncode(
          const AppearanceDeviceSettings(lowEffects: true).toJson(),
        );
      final (marker, snapshot) = await device.launch(_t0);

      expect(marker!.reason, AppearanceInstallReason.appearancePreferences);
      expect(snapshot.preferences.theme, SonusThemeId.concreteSpray);
    });

    test('on the default theme, never having opened Appearance, stays on '
        'Concrete & Spray', () async {
      // No appearance document at all: evidence comes from other settings
      // (either SharedPreferences API) or the library database.
      final cases = <String, void Function(_Device)>{
        'async settings': (d) => d.async['playback.preferences'] = '{}',
        'legacy settings': (d) => d.legacy.add('moments.seen'),
        'database only': (d) => d.database = true,
      };
      for (final MapEntry(key: name, value: arrange) in cases.entries) {
        final device = _Device();
        arrange(device);
        final (marker, snapshot) = await device.launch(_t0);

        expect(marker!.kind, AppearanceInstallKind.existing, reason: name);
        expect(snapshot.preferences.theme, SonusThemeId.concreteSpray,
            reason: name);
        expect(
          device.async.containsKey(AppearancePreferencesStore.preferencesKey),
          isFalse,
          reason: name,
        );
      }
    });

    test('reports which evidence decided it, in order', () async {
      final device = _Device()
        ..async['playback.preferences'] = '{}'
        ..legacy.add('x')
        ..database = true
        ..restoredAt = _t0;
      expect((await device.launch(_t1)).$1!.reason,
          AppearanceInstallReason.settings);

      final dbOnly = _Device()
        ..database = true
        ..restoredAt = _t0;
      expect((await dbOnly.launch(_t1)).$1!.reason,
          AppearanceInstallReason.database);
    });

    test('an existing installation never becomes fresh', () async {
      final device = _Device()..database = true;
      await device.launch(_t0);
      // Even if every trace later disappeared from view.
      device.database = false;

      final (marker, snapshot) = await device.launch(_t1);
      expect(marker!.kind, AppearanceInstallKind.existing);
      expect(snapshot.preferences.theme, SonusThemeId.concreteSpray);
    });
  });

  group('restores', () {
    test('a device restored before its first 1.5 launch is existing',
        () async {
      final device = _Device()..restoredAt = _t0;
      final (marker, snapshot) = await device.launch(_t1);

      expect(marker!.kind, AppearanceInstallKind.existing);
      expect(marker.reason, AppearanceInstallReason.restored);
      expect(snapshot.preferences.theme, SonusThemeId.concreteSpray);
    });

    test('a fresh installation later restored from a backup becomes '
        'existing on the next launch', () async {
      final device = _Device();
      await device.launch(_t0);
      device
        ..database = true
        ..restoredAt = _t1;

      final (marker, snapshot) = await device.launch(_t2);

      expect(marker!.kind, AppearanceInstallKind.existing);
      expect(marker.reason, AppearanceInstallReason.restored);
      expect(marker.decidedAt, _t0, reason: 'history is kept');
      expect(marker.reclassifiedAt, _t2);
      expect(snapshot.preferences.theme, SonusThemeId.concreteSpray);
    });

    test('a theme chosen before the restore is kept', () async {
      final device = _Device();
      await device.launch(_t0);
      await device.store.savePreferences(
        const AppearancePreferences(theme: SonusThemeId.sonusSignal),
      );
      device.restoredAt = _t1;

      final (marker, snapshot) = await device.launch(_t2);
      expect(marker!.kind, AppearanceInstallKind.existing);
      expect(snapshot.preferences.theme, SonusThemeId.sonusSignal);
    });

    test('a restore older than the classification does not reclassify',
        () async {
      // The restore record predates the marker, e.g. a backup restored on
      // the previous installation and carried over by OS backup.
      final device = _Device();
      await device.launch(_t1);
      device.restoredAt = _t0;

      final (marker, _) = await device.launch(_t2);
      expect(marker!.kind, AppearanceInstallKind.fresh);
      expect(device.markerWrites, 1);
    });

    test('an OS backup that brings the marker back keeps its classification',
        () async {
      final old = _Device();
      await old.launch(_t0);
      final restored = _Device()
        ..async.addAll(old.async)
        ..database = true;

      final (marker, snapshot) = await restored.launch(_t1);
      expect(marker!.kind, AppearanceInstallKind.fresh);
      expect(snapshot.preferences.theme, SonusThemeId.sonusSignal);
    });
  });

  group('failures never guess', () {
    test('unreadable evidence writes nothing and keeps the historical '
        'default; the next launch classifies', () async {
      final device = _Device()..failReads = StateError('disk');
      final (marker, snapshot) = await device.launch(_t0);

      expect(marker, isNull);
      expect(device.async, isEmpty);
      expect(snapshot.preferences.theme, SonusThemeId.concreteSpray);

      device.failReads = null;
      final (second, secondSnapshot) = await device.launch(_t1);
      expect(second!.kind, AppearanceInstallKind.fresh);
      expect(secondSnapshot.preferences.theme, SonusThemeId.sonusSignal);
    });

    test('a slow device does not block startup', () async {
      final device = _Device()..slowEvidence = const Duration(seconds: 1);
      final (marker, snapshot) = await device.launch(_t0);

      expect(marker, isNull);
      expect(snapshot.preferences.theme, SonusThemeId.concreteSpray);
    });

    test('a failed marker write leaves the installation unclassified',
        () async {
      final device = _Device()..failWrites = StateError('full');
      final (marker, snapshot) = await device.launch(_t0);

      expect(marker, isNull);
      expect(snapshot.preferences.theme, SonusThemeId.concreteSpray);
    });

    test('an unreadable or newer marker is never overwritten and reads as '
        'existing', () async {
      for (final raw in [
        'not json',
        '[]',
        jsonEncode({'version': 2, 'kind': 'fresh'}),
        jsonEncode({'version': 1, 'kind': 'fresh'}),
        jsonEncode({
          'version': 1,
          'kind': 'sideways',
          'reason': 'no_earlier_data',
          'decidedAt': _t0.toIso8601String(),
        }),
      ]) {
        final device = _Device()
          ..async[AppearanceInstallClassifier.markerKey] = raw;
        final (marker, snapshot) = await device.launch(_t1);

        expect(marker!.kind, AppearanceInstallKind.existing, reason: raw);
        expect(device.async[AppearanceInstallClassifier.markerKey], raw);
        expect(snapshot.preferences.theme, SonusThemeId.concreteSpray,
            reason: raw);
      }
    });
  });

  group('the marker document', () {
    test('round-trips', () {
      final marker = AppearanceInstallMarker(
        kind: AppearanceInstallKind.existing,
        reason: AppearanceInstallReason.restored,
        decidedAt: _t0,
        reclassifiedAt: _t1,
      );
      expect(AppearanceInstallMarker.decode(marker.encode()), marker);
      expect(marker.toJson()['version'], 1);
    });

    test('maps kinds to default themes', () {
      AppearanceInstallMarker of(AppearanceInstallKind kind) =>
          AppearanceInstallMarker(
            kind: kind,
            reason: AppearanceInstallReason.noEarlierData,
            decidedAt: _t0,
          );
      expect(of(AppearanceInstallKind.fresh).defaultTheme,
          SonusThemeId.sonusSignal);
      expect(of(AppearanceInstallKind.existing).defaultTheme,
          SonusThemeId.concreteSpray);
    });
  });

  group('downgrade to 1.4', () {
    test('a document with no 1.5 choices is exactly what 1.4 wrote', () {
      final json = const AppearancePreferences(
        theme: SonusThemeId.haze2017,
      ).toJson();
      expect(json.keys.toSet(), {
        'version',
        'theme',
        'typography',
        'decoration',
        'schedule',
        'highContrast',
        'reduceMotion',
        'boldText',
      });
      expect(json['version'], 1);
    });

    test('1.5 choices stay version 1 and only add optional keys', () {
      final json = const AppearancePreferences(
        theme: SonusThemeId.sonusSignal,
        decorativeMotion: true,
        roleFonts: SonusTypeRoles(display: 'Fraunces'),
      ).toJson();
      expect(json['version'], 1);
      expect(json['decorativeMotion'], isTrue);
      expect(json['roleFonts'], {'display': 'Fraunces'});
      // 1.4 reads such a document field by field: an unknown theme key
      // falls back to Concrete & Spray and the rest is kept (its own
      // fromJson behaves like this one with the historical defaults).
      final issues = <String>[];
      final asRead = AppearancePreferences.fromJson({
        ...json,
        'theme': 'a_theme_this_version_does_not_know',
      }, issues);
      expect(asRead.theme, SonusThemeId.concreteSpray);
      expect(issues, ['preferences.theme']);
    });
  });
}

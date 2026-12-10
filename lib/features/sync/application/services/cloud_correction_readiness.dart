import 'package:shared_preferences/shared_preferences.dart';

/// Whether the cloud this app syncs with carries chart corrections (App
/// Update 1.5, B7 release hardening; server migration 20261208000001).
/// Provided by SyncScope; read by Chart Administration, which makes no
/// change on a signed-in device until this answers yes, so a correction
/// can never stay on one device while the account's other devices keep
/// their own totals.
///
/// A yes is remembered on this device (a server never loses the
/// capability once deployed), so corrections stay possible offline. A
/// definite no clears it. A failed probe (offline) answers what was
/// remembered.
class CloudCorrectionReadiness {
  CloudCorrectionReadiness(
    this._probe, {
    Future<SharedPreferences> Function()? preferences,
  }) : _preferences = preferences ?? SharedPreferences.getInstance;

  /// EXPR-1.5-FINAL (owner-approved integration 2026-12-10): the last
  /// answer about chart_corrections_v2. A new key, so a readiness cached
  /// against chart_corrections_v1 is never trusted.
  static const preferenceKey = 'sync.cloud_chart_corrections_v2';

  final Future<bool> Function() _probe;
  final Future<SharedPreferences> Function() _preferences;

  Future<bool> isReady() async {
    final preferences = await _preferences();
    final bool ready;
    try {
      ready = await _probe();
    } catch (_) {
      return preferences.getBool(preferenceKey) ?? false;
    }
    if (ready) {
      await preferences.setBool(preferenceKey, true);
    } else {
      await preferences.remove(preferenceKey);
    }
    return ready;
  }
}

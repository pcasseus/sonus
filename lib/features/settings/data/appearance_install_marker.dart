import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import '../../../core/database/app_database.dart';
import '../../../core/design/sonus_theme_id.dart';
import '../../recovery/application/services/recovery_status_store.dart';
import '../../recovery/application/services/recovery_sync_gate.dart';
import 'appearance_preferences_store.dart';

/// Whether this installation existed before App Update 1.5 decided its
/// default theme (decision B2-D3).
enum AppearanceInstallKind {
  /// Started on 1.5 or later with no earlier Sonus data: Sonus Signal.
  fresh('fresh'),

  /// Upgraded, restored, or carrying earlier Sonus data: the historical
  /// default (Concrete & Spray) unless the user chose a theme.
  existing('existing');

  const AppearanceInstallKind(this.storageKey);

  final String storageKey;

  static AppearanceInstallKind? fromStorageKey(Object? key) {
    for (final kind in values) {
      if (kind.storageKey == key) return kind;
    }
    return null;
  }
}

/// Why an installation was classified as it was. Stored for diagnosis.
enum AppearanceInstallReason {
  /// No earlier Sonus data of any kind.
  noEarlierData('no_earlier_data'),

  /// Appearance preferences were already stored.
  appearancePreferences('appearance_preferences'),

  /// Other Sonus settings were already stored.
  settings('settings'),

  /// The Sonus library database already existed.
  database('database'),

  /// A Sonus backup had been restored on this device.
  restored('restored');

  const AppearanceInstallReason(this.storageKey);

  final String storageKey;

  static AppearanceInstallReason? fromStorageKey(Object? key) {
    for (final reason in values) {
      if (reason.storageKey == key) return reason;
    }
    return null;
  }
}

/// The persisted classification, written once and then only ever moved
/// from fresh to existing (after a restore), never the other way.
@immutable
class AppearanceInstallMarker {
  AppearanceInstallMarker({
    required this.kind,
    required this.reason,
    required DateTime decidedAt,
    DateTime? reclassifiedAt,
  }) : decidedAt = decidedAt.toUtc(),
       reclassifiedAt = reclassifiedAt?.toUtc();

  static const int version = 1;

  final AppearanceInstallKind kind;
  final AppearanceInstallReason reason;

  /// When the installation was first classified.
  final DateTime decidedAt;

  /// When a fresh installation was moved to existing; null otherwise.
  final DateTime? reclassifiedAt;

  /// The theme an installation of this kind starts with while the user
  /// has not chosen one.
  SonusThemeId get defaultTheme => kind == AppearanceInstallKind.fresh
      ? SonusThemeId.newInstallTheme
      : SonusThemeId.defaultTheme;

  Map<String, Object?> toJson() => {
    'version': version,
    'kind': kind.storageKey,
    'reason': reason.storageKey,
    'decidedAt': decidedAt.toIso8601String(),
    if (reclassifiedAt != null)
      'reclassifiedAt': reclassifiedAt!.toIso8601String(),
  };

  /// Null when [raw] is missing, unreadable, from a newer version, or
  /// incomplete. A null marker is always treated as an existing
  /// installation, the safe reading for anyone who used Sonus before.
  static AppearanceInstallMarker? decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?> || json['version'] != version) {
        return null;
      }
      final kind = AppearanceInstallKind.fromStorageKey(json['kind']);
      final reason = AppearanceInstallReason.fromStorageKey(json['reason']);
      final decidedAt = json['decidedAt'] is String
          ? DateTime.tryParse(json['decidedAt']! as String)
          : null;
      if (kind == null || reason == null || decidedAt == null) return null;
      final rawReclassified = json['reclassifiedAt'];
      return AppearanceInstallMarker(
        kind: kind,
        reason: reason,
        decidedAt: decidedAt,
        reclassifiedAt: rawReclassified is String
            ? DateTime.tryParse(rawReclassified)
            : null,
      );
    } on FormatException {
      return null;
    }
  }

  String encode() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is AppearanceInstallMarker &&
      other.kind == kind &&
      other.reason == reason &&
      other.decidedAt == decidedAt &&
      other.reclassifiedAt == reclassifiedAt;

  @override
  int get hashCode => Object.hash(kind, reason, decidedAt, reclassifiedAt);

  @override
  String toString() => 'AppearanceInstallMarker(${toJson()})';
}

/// The evidence of earlier Sonus use on this device. Each probe is
/// independent, so tests can describe any device.
class AppearanceInstallEvidence {
  const AppearanceInstallEvidence({
    required this.asyncPreferenceKeys,
    required this.legacyPreferenceKeys,
    required this.databaseExists,
    required this.lastRestoreAt,
  });

  /// The real device: both SharedPreferences APIs Sonus uses (they keep
  /// separate stores on Android), the library database file and the
  /// recovery status written by an in-app restore.
  factory AppearanceInstallEvidence.platform() => AppearanceInstallEvidence(
    asyncPreferenceKeys: () => SharedPreferencesAsync().getKeys(),
    legacyPreferenceKeys: () async =>
        (await SharedPreferences.getInstance()).getKeys(),
    databaseExists: () async => File(
      path.join(await sqflite.getDatabasesPath(), AppDatabase.databaseName),
    ).exists(),
    lastRestoreAt: () async => (await RecoveryStatusStore(
      directory: applicationRecoveryDirectory,
    ).read()).lastRestore?.restoredAtUtc,
  );

  final Future<Set<String>> Function() asyncPreferenceKeys;
  final Future<Set<String>> Function() legacyPreferenceKeys;
  final Future<bool> Function() databaseExists;
  final Future<DateTime?> Function() lastRestoreAt;
}

/// Decides, once, whether this installation is new (decision B2-D3).
///
/// Runs at startup before anything creates Sonus data. When no marker is
/// stored it looks for earlier Sonus use, in order: appearance
/// preferences, any other Sonus setting (in either SharedPreferences
/// API), the library database, an in-app restore. Any of them makes the
/// installation existing; only a device with none is fresh. The result is
/// persisted, so later launches (when the database and settings exist on
/// every installation) never reclassify a fresh install as existing by
/// accident.
///
/// One move is allowed afterwards: a fresh installation on which a backup
/// is later restored becomes existing, because the restored library
/// belongs to someone who used Sonus before.
///
/// Failure never blocks startup and never writes a guess: with no marker
/// the installation is treated as existing for that launch and classified
/// again on the next.
class AppearanceInstallClassifier {
  AppearanceInstallClassifier({
    required this.evidence,
    required this._getString,
    required this._setString,
    DateTime Function()? now,
    this.timeout = const Duration(seconds: 3),
    void Function(String message, {int level})? log,
  }) : _now = now ?? DateTime.now,
       _log = log ?? _developerLog;

  factory AppearanceInstallClassifier.platform() {
    final preferences = SharedPreferencesAsync();
    return AppearanceInstallClassifier(
      evidence: AppearanceInstallEvidence.platform(),
      getString: preferences.getString,
      setString: preferences.setString,
    );
  }

  static const String markerKey = 'appearance.install';

  final AppearanceInstallEvidence evidence;
  final AppearanceGetString _getString;
  final AppearanceSetString _setString;
  final DateTime Function() _now;
  final Duration timeout;
  final void Function(String message, {int level}) _log;

  /// Returns the stored or newly decided marker; null if it could not be
  /// read or written (treated as existing).
  Future<AppearanceInstallMarker?> ensure() async {
    try {
      return await _ensure().timeout(timeout);
    } catch (error, stackTrace) {
      _log(
        'Install classification skipped; this launch keeps the historical '
        'default theme. error=${error.runtimeType}\n$stackTrace',
        level: 900,
      );
      return null;
    }
  }

  Future<AppearanceInstallMarker> _ensure() async {
    final raw = await _getString(markerKey);
    final stored = AppearanceInstallMarker.decode(raw);

    if (stored != null) {
      if (stored.kind == AppearanceInstallKind.fresh) {
        final restoredAt = await evidence.lastRestoreAt();
        if (restoredAt != null &&
            restoredAt.toUtc().isAfter(stored.decidedAt)) {
          final moved = AppearanceInstallMarker(
            kind: AppearanceInstallKind.existing,
            reason: AppearanceInstallReason.restored,
            decidedAt: stored.decidedAt,
            reclassifiedAt: _now(),
          );
          await _setString(markerKey, moved.encode());
          return moved;
        }
      }
      return stored;
    }

    if (raw != null) {
      // Unreadable or from a newer Sonus: never overwritten by a guess.
      // Existing is the safe reading (see AppearanceInstallMarker.decode).
      _log('Install marker unreadable; treated as existing.', level: 900);
      return AppearanceInstallMarker(
        kind: AppearanceInstallKind.existing,
        reason: AppearanceInstallReason.settings,
        decidedAt: _now(),
      );
    }

    final reason = await _evidenceOfEarlierUse();
    final marker = AppearanceInstallMarker(
      kind: reason == AppearanceInstallReason.noEarlierData
          ? AppearanceInstallKind.fresh
          : AppearanceInstallKind.existing,
      reason: reason,
      decidedAt: _now(),
    );
    await _setString(markerKey, marker.encode());
    return marker;
  }

  Future<AppearanceInstallReason> _evidenceOfEarlierUse() async {
    final asyncKeys = await evidence.asyncPreferenceKeys();
    if (asyncKeys.contains(AppearancePreferencesStore.preferencesKey) ||
        asyncKeys.contains(AppearancePreferencesStore.deviceKey)) {
      return AppearanceInstallReason.appearancePreferences;
    }
    if (asyncKeys.any((key) => key != markerKey)) {
      return AppearanceInstallReason.settings;
    }
    final legacyKeys = await evidence.legacyPreferenceKeys();
    if (legacyKeys.isNotEmpty) return AppearanceInstallReason.settings;
    if (await evidence.databaseExists())
      return AppearanceInstallReason.database;
    if (await evidence.lastRestoreAt() != null) {
      return AppearanceInstallReason.restored;
    }
    return AppearanceInstallReason.noEarlierData;
  }

  static void _developerLog(String message, {int level = 800}) {
    developer.log(message, name: 'sonus.appearance', level: level);
  }
}

// ignore_for_file: prefer_initializing_formals

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/continue_listening_dismissals.dart';

typedef DismissalGetString = Future<String?> Function(String key);
typedef DismissalSetString = Future<void> Function(String key, String value);

/// What was read, with anything that had to be ignored.
@immutable
class ContinueListeningDismissalSnapshot {
  const ContinueListeningDismissalSnapshot({
    required this.dismissals,
    required this.issues,
  });

  final ContinueListeningDismissals dismissals;

  /// Unreadable or unsupported stored content, ignored. Empty when the
  /// stored document was valid (or absent).
  final List<String> issues;
}

/// Device-local storage of what was taken out of Continue Listening, in
/// SharedPreferences (like the Home layout).
///
/// One versioned JSON document under [key]:
/// `{"version":1,"songs":{"<song id>":"<UTC ISO-8601>"},`
/// `"clearedAt":"<UTC ISO-8601>","clearedExcept":"<song id>"}`
/// (`clearedAt` and `clearedExcept` only after a clear). It holds no
/// listening data: nothing here touches SQLite, playback sessions,
/// qualified plays, charts, backups or sync.
class ContinueListeningDismissalStore {
  ContinueListeningDismissalStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences;

  @visibleForTesting
  ContinueListeningDismissalStore.forTesting({
    required DismissalGetString getString,
    required DismissalSetString setString,
  }) : _preferences = null,
       _getStringOverride = getString,
       _setStringOverride = setString;

  static const String key = 'home.continue_listening.dismissed';
  static const int version = 1;

  SharedPreferencesAsync? _preferences;
  DismissalGetString? _getStringOverride;
  DismissalSetString? _setStringOverride;

  // Created on first use, so constructing the store never touches the
  // platform plugin.
  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  Future<String?> _getString(String key) =>
      (_getStringOverride ?? _platform.getString)(key);

  Future<void> _setString(String key, String value) =>
      (_setStringOverride ?? _platform.setString)(key, value);

  /// Reads what was hidden. Absent, corrupt or unsupported content hides
  /// nothing (it is reported, never overwritten here); unreadable entries
  /// are skipped. Storage failures are thrown to the caller.
  Future<ContinueListeningDismissalSnapshot> load() async =>
      decode(await _getString(key));

  /// Writes [dismissals].
  Future<void> save(ContinueListeningDismissals dismissals) =>
      _setString(key, jsonEncode(encode(dismissals)));

  @visibleForTesting
  static Map<String, Object?> encode(ContinueListeningDismissals value) {
    final ids = value.songs.keys.toList()..sort();
    return {
      'version': version,
      'songs': {
        for (final id in ids) id: value.songs[id]!.toUtc().toIso8601String(),
      },
      if (value.clearedAt case final cleared?)
        'clearedAt': cleared.toUtc().toIso8601String(),
      if (value.clearedAt != null && value.clearedExcept != null)
        'clearedExcept': value.clearedExcept,
    };
  }

  @visibleForTesting
  static ContinueListeningDismissalSnapshot decode(String? stored) {
    if (stored == null) {
      return ContinueListeningDismissalSnapshot(
        dismissals: ContinueListeningDismissals.none,
        issues: const [],
      );
    }

    Object? json;
    try {
      json = jsonDecode(stored);
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?>) {
      return ContinueListeningDismissalSnapshot(
        dismissals: ContinueListeningDismissals.none,
        issues: const ['dismissals: unreadable'],
      );
    }

    final storedVersion = json['version'];
    if (storedVersion != version) {
      return ContinueListeningDismissalSnapshot(
        dismissals: ContinueListeningDismissals.none,
        issues: ['dismissals: unsupported version $storedVersion'],
      );
    }

    final issues = <String>[];
    DateTime? instant(Object? raw, String field) {
      if (raw is! String) {
        issues.add('$field: not a date');
        return null;
      }
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) issues.add('$field: not a date');
      return parsed?.toUtc();
    }

    final songs = <String, DateTime>{};
    final rawSongs = json['songs'];
    if (rawSongs is Map<String, Object?>) {
      for (final MapEntry(:key, :value) in rawSongs.entries) {
        if (key.isEmpty) {
          issues.add('songs: empty song id');
          continue;
        }
        final at = instant(value, 'songs.$key');
        if (at != null) songs[key] = at;
      }
    } else if (rawSongs != null) {
      issues.add('songs: not a map');
    }

    final rawCleared = json['clearedAt'];
    final clearedAt = rawCleared == null
        ? null
        : instant(rawCleared, 'clearedAt');
    final rawExcept = json['clearedExcept'];
    if (rawExcept != null && (rawExcept is! String || rawExcept.isEmpty)) {
      issues.add('clearedExcept: not a song id');
    }

    return ContinueListeningDismissalSnapshot(
      dismissals: ContinueListeningDismissals(
        songs: songs,
        clearedAt: clearedAt,
        clearedExcept: rawExcept is String && rawExcept.isNotEmpty
            ? rawExcept
            : null,
      ),
      issues: List.unmodifiable(issues),
    );
  }
}

/// Sonus 1.7 AutoLyrics AL5: whether the listener turned AutoLyrics on,
/// whether the existing library is included, and when AutoLyrics was first
/// turned on.
///
/// Off by default (owner decision O6: transcription runs only when
/// enabled). Device-local (SharedPreferences): never backed up or synced,
/// like the rest of AutoLyrics' state.
library;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef AutoLyricsGetBool = Future<bool?> Function(String key);
typedef AutoLyricsSetBool = Future<void> Function(String key, bool value);
typedef AutoLyricsReadString = Future<String?> Function(String key);
typedef AutoLyricsWriteString = Future<void> Function(String key, String value);

class AutoLyricsPreferences {
  AutoLyricsPreferences({this._preferences});

  /// [getString] and [setString] default to a map held in memory.
  @visibleForTesting
  AutoLyricsPreferences.forTesting({
    required AutoLyricsGetBool this._getBool,
    required AutoLyricsSetBool this._setBool,
    AutoLyricsReadString? getString,
    AutoLyricsWriteString? setString,
  }) : _preferences = null {
    final memory = <String, String>{};
    _getString = getString ?? (key) async => memory[key];
    _setString = setString ?? (key, value) async => memory[key] = value;
  }

  static const String enabledKey = 'autolyrics.enabled';

  /// Owner decision round 2 (2026-12-15, §8.3): whether songs that were
  /// already in the library are processed too. Off by default.
  static const String includeExistingKey = 'autolyrics.include_existing';

  /// When AutoLyrics was first turned on on this device (UTC ISO-8601).
  /// Songs whose library row was created at or before it are the
  /// "existing library". Written once and never moved.
  static const String existingCutoffKey = 'autolyrics.existing_library_cutoff';

  SharedPreferencesAsync? _preferences;
  AutoLyricsGetBool? _getBool;
  AutoLyricsSetBool? _setBool;
  AutoLyricsReadString? _getString;
  AutoLyricsWriteString? _setString;

  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  /// False until the listener turns AutoLyrics on.
  Future<bool> readEnabled() async =>
      await (_getBool ?? _platform.getBool)(enabledKey) ?? false;

  Future<void> writeEnabled(bool enabled) =>
      (_setBool ?? _platform.setBool)(enabledKey, enabled);

  /// False until the listener includes the existing library.
  Future<bool> readIncludeExisting() async =>
      await (_getBool ?? _platform.getBool)(includeExistingKey) ?? false;

  Future<void> writeIncludeExisting(bool include) =>
      (_setBool ?? _platform.setBool)(includeExistingKey, include);

  /// Null until AutoLyrics was first turned on.
  Future<String?> readExistingCutoff() =>
      (_getString ?? _platform.getString)(existingCutoffKey);

  Future<void> writeExistingCutoff(String stamp) =>
      (_setString ?? _platform.setString)(existingCutoffKey, stamp);
}

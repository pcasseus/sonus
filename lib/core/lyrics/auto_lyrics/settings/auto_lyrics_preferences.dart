/// Sonus 1.7 AutoLyrics AL5: whether the listener turned AutoLyrics on.
///
/// Off by default (owner decision O6: transcription runs only when
/// enabled). Device-local (SharedPreferences): never backed up or synced,
/// like the rest of AutoLyrics' state.
library;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef AutoLyricsGetBool = Future<bool?> Function(String key);
typedef AutoLyricsSetBool = Future<void> Function(String key, bool value);

class AutoLyricsPreferences {
  AutoLyricsPreferences({this._preferences});

  @visibleForTesting
  AutoLyricsPreferences.forTesting({
    required AutoLyricsGetBool this._getBool,
    required AutoLyricsSetBool this._setBool,
  }) : _preferences = null;

  static const String enabledKey = 'autolyrics.enabled';

  SharedPreferencesAsync? _preferences;
  AutoLyricsGetBool? _getBool;
  AutoLyricsSetBool? _setBool;

  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  /// False until the listener turns AutoLyrics on.
  Future<bool> readEnabled() async =>
      await (_getBool ?? _platform.getBool)(enabledKey) ?? false;

  Future<void> writeEnabled(bool enabled) =>
      (_setBool ?? _platform.setBool)(enabledKey, enabled);
}

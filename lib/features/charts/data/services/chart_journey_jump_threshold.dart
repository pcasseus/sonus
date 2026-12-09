import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How many positions a climb must gain to be marked in gold on a Chart
/// Journey (EXPR-1.5-ACCEPTANCE item 24): 5, 10 or 15; 10 by default.
///
/// Device-local display preference only: it changes no chart, peak or
/// Moment, and losing it falls back to the default.
class ChartJourneyJumpThreshold extends ChangeNotifier {
  ChartJourneyJumpThreshold([SharedPreferencesAsync? preferences])
    : _preferences = preferences;

  static const String key = 'charts.journey.jump_threshold';
  static const List<int> choices = [5, 10, 15];
  static const int defaultValue = 10;

  SharedPreferencesAsync? _preferences;
  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  int _value = defaultValue;
  bool _loaded = false;

  int get value => _value;

  /// Reads the stored choice once; unreadable or unknown keeps the default.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final stored = await _platform.getInt(key);
      if (stored != null && choices.contains(stored) && stored != _value) {
        _value = stored;
        notifyListeners();
      }
    } catch (error) {
      developer.log(
        'The Chart Journey jump threshold could not be read '
        '(${error.runtimeType}); using $defaultValue',
        name: 'sonus.charts',
        level: 800,
      );
    }
  }

  /// Chooses [value] (one of [choices]) and keeps it on this device.
  Future<void> choose(int value) async {
    if (!choices.contains(value) || value == _value) return;
    _value = value;
    notifyListeners();
    try {
      await _platform.setInt(key, value);
    } catch (error) {
      developer.log(
        'The Chart Journey jump threshold could not be saved '
        '(${error.runtimeType})',
        name: 'sonus.charts',
        level: 800,
      );
    }
  }
}

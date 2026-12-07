// App Update 1.5 Expression, B3 S5: favourite and recently used themes
// are optional version-1 keys. Absent, the document is exactly what 1.4
// and B2 write; unknown theme keys (from a newer Sonus) are kept, never
// dropped; malformed items are reported and dropped one by one.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/settings/domain/models/appearance_preferences.dart';

void main() {
  test('absent keys: nothing written, nothing reported', () {
    const preferences = AppearancePreferences();
    expect(preferences.toJson().containsKey('favouriteThemes'), isFalse);
    expect(preferences.toJson().containsKey('recentThemes'), isFalse);

    final issues = <String>[];
    final read = AppearancePreferences.fromJson(
      const AppearancePreferences().toJson(),
      issues,
    );
    expect(read, const AppearancePreferences());
    expect(issues, isEmpty);
  });

  test('favourites toggle in order and round-trip', () {
    final preferences = const AppearancePreferences()
        .toggledFavourite(SonusThemeId.voltage)
        .toggledFavourite(SonusThemeId.daylight);
    expect(preferences.favourites, [
      SonusThemeId.voltage,
      SonusThemeId.daylight,
    ]);
    expect(preferences.isFavourite(SonusThemeId.voltage), isTrue);
    expect(preferences.toggledFavourite(SonusThemeId.voltage).favourites, [
      SonusThemeId.daylight,
    ]);

    final issues = <String>[];
    final read = AppearancePreferences.fromJson(preferences.toJson(), issues);
    expect(read, preferences);
    expect(issues, isEmpty);
  });

  test('recents: newest first, no duplicates, at most twelve', () {
    var preferences = const AppearancePreferences();
    for (final id in SonusThemeId.values) {
      preferences = preferences.withRecent(id);
    }
    preferences = preferences.withRecent(SonusThemeId.voltage);
    expect(
      preferences.recentThemes,
      hasLength(AppearancePreferences.recentLimit),
    );
    expect(preferences.recents.first, SonusThemeId.voltage);
    expect(preferences.recentThemes.where((k) => k == 'voltage'), hasLength(1));
  });

  test('unknown theme keys are kept through a read and a save', () {
    final issues = <String>[];
    final read = AppearancePreferences.fromJson({
      ...const AppearancePreferences().toJson(),
      'favouriteThemes': ['voltage', 'future_theme_2027'],
      'recentThemes': ['future_theme_2027', 'dusk'],
    }, issues);
    expect(issues, isEmpty);
    // Shown: only what this version knows.
    expect(read.favourites, [SonusThemeId.voltage]);
    expect(read.recents, [SonusThemeId.dusk]);
    // Kept: written back as they were.
    final written = read.toggledFavourite(SonusThemeId.dusk).toJson();
    expect(written['favouriteThemes'], [
      'voltage',
      'future_theme_2027',
      'dusk',
    ]);
    expect(written['recentThemes'], ['future_theme_2027', 'dusk']);
  });

  test('malformed values are reported; the valid items are kept', () {
    final issues = <String>[];
    final read = AppearancePreferences.fromJson({
      ...const AppearancePreferences().toJson(),
      'favouriteThemes': ['voltage', 7, '', 'voltage', null],
      'recentThemes': 'dusk',
    }, issues);
    expect(read.favouriteThemes, ['voltage']);
    expect(read.recentThemes, isEmpty);
    expect(issues, contains('preferences.favouriteThemes.item'));
    expect(issues, contains('preferences.recentThemes'));
    // The rest of the document still reads normally.
    expect(read.theme, SonusThemeId.defaultTheme);
  });
}

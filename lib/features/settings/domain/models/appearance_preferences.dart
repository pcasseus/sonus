import '../../../../core/design/sonus_reactivity.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/design/sonus_theme_id.dart';
import '../../../../core/design/sonus_tokens.dart';
import '../../../../core/design/sonus_type_roles.dart';
import '../../../../core/design/sonus_typography.dart';

/// A wall-clock time of day in the device's local time zone.
@immutable
class AppearanceClockTime {
  const AppearanceClockTime(this.hour, this.minute)
    : assert(hour >= 0 && hour < 24),
      assert(minute >= 0 && minute < 60);

  final int hour;
  final int minute;

  int get minutesOfDay => hour * 60 + minute;

  /// Parses minutes after midnight; null when out of range.
  static AppearanceClockTime? fromMinutes(Object? value) {
    if (value is! int || value < 0 || value >= 24 * 60) {
      return null;
    }

    return AppearanceClockTime(value ~/ 60, value % 60);
  }

  @override
  bool operator ==(Object other) =>
      other is AppearanceClockTime &&
      other.hour == hour &&
      other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

/// Day and night themes with user-chosen transition times.
@immutable
class AppearanceSchedule {
  const AppearanceSchedule({
    this.enabled = false,
    this.dayTheme = SonusThemeId.daylight,
    this.nightTheme = SonusThemeId.concreteSpray,
    this.dayStartsAt = const AppearanceClockTime(7, 0),
    this.nightStartsAt = const AppearanceClockTime(19, 0),
    this.configured = false,
  });

  final bool enabled;
  final SonusThemeId dayTheme;
  final SonusThemeId nightTheme;
  final AppearanceClockTime dayStartsAt;

  /// May be earlier than [dayStartsAt]; the night window then ends the
  /// same morning.
  final AppearanceClockTime nightStartsAt;

  /// The user has turned scheduling on or edited it at least once (App
  /// Update 1.5). Until then the themes and times above are only defaults,
  /// and the first time scheduling is turned on both themes start from the
  /// active theme. Optional within version 1: absent reads as false.
  final bool configured;

  /// Whether the themes and times are still the untouched defaults.
  bool get hasDefaultValues {
    const defaults = AppearanceSchedule();
    return dayTheme == defaults.dayTheme &&
        nightTheme == defaults.nightTheme &&
        dayStartsAt == defaults.dayStartsAt &&
        nightStartsAt == defaults.nightStartsAt;
  }

  AppearanceSchedule copyWith({
    bool? enabled,
    SonusThemeId? dayTheme,
    SonusThemeId? nightTheme,
    AppearanceClockTime? dayStartsAt,
    AppearanceClockTime? nightStartsAt,
    bool? configured,
  }) {
    return AppearanceSchedule(
      enabled: enabled ?? this.enabled,
      dayTheme: dayTheme ?? this.dayTheme,
      nightTheme: nightTheme ?? this.nightTheme,
      dayStartsAt: dayStartsAt ?? this.dayStartsAt,
      nightStartsAt: nightStartsAt ?? this.nightStartsAt,
      configured: configured ?? this.configured,
    );
  }

  Map<String, Object> toJson() => {
    'enabled': enabled,
    'dayTheme': dayTheme.storageKey,
    'nightTheme': nightTheme.storageKey,
    'dayStartsAt': dayStartsAt.minutesOfDay,
    'nightStartsAt': nightStartsAt.minutesOfDay,
    if (configured) 'configured': true,
  };

  @override
  bool operator ==(Object other) =>
      other is AppearanceSchedule &&
      other.enabled == enabled &&
      other.dayTheme == dayTheme &&
      other.nightTheme == nightTheme &&
      other.dayStartsAt == dayStartsAt &&
      other.nightStartsAt == nightStartsAt &&
      other.configured == configured;

  @override
  int get hashCode => Object.hash(
    enabled,
    dayTheme,
    nightTheme,
    dayStartsAt,
    nightStartsAt,
    configured,
  );
}

/// The user's appearance choices.
///
/// Every field here is a portable user preference, intended to travel with
/// backups and cloud sync once that contract is approved. Device-specific
/// state lives in [AppearanceDeviceSettings], and the device's own
/// accessibility signals are never stored.
@immutable
class AppearancePreferences {
  const AppearancePreferences({
    this.theme = SonusThemeId.defaultTheme,
    this.typography = SonusTypographyPreset.defaultPreset,
    this.decoration = SonusDecorationIntensity.standard,
    this.schedule = const AppearanceSchedule(),
    this.highContrast = false,
    this.reduceMotion = false,
    this.reactivity,
    this.boldText = false,
    this.decorativeMotion = false,
    this.roleFonts = SonusTypeRoles.none,
    this.favouriteThemes = const [],
    this.recentThemes = const [],
  });

  /// How many recently used themes are remembered.
  static const int recentLimit = 12;

  /// Still 1: App Update 1.5 adds only optional fields, so 1.4 keeps
  /// reading these documents (it ignores keys it does not know).
  static const int version = 1;

  /// The manually selected theme, used while scheduling is off.
  final SonusThemeId theme;
  final SonusTypographyPreset typography;
  final SonusDecorationIntensity decoration;
  final AppearanceSchedule schedule;

  /// In-app accessibility choices. They add to, and never weaken, the
  /// device's own high-contrast and reduced-motion requests.
  final bool highContrast;
  final bool reduceMotion;

  /// The artwork reactivity the user chose (Themes 2.0 T1); null follows
  /// the theme's default. Optional within version 1: documents saved before
  /// it existed stay valid, with nothing to migrate.
  final SonusReactivityMode? reactivity;

  /// Heavier text weights in every theme. Typography only: colours,
  /// artwork backgrounds and effects are unchanged. Optional within
  /// version 1: documents saved before it existed read as off.
  final bool boldText;

  /// Opt-in decorative motion (App Update 1.5 Expression, TH-08). Optional
  /// within version 1: absent reads as off. Reduce motion and low effects
  /// still keep it off.
  final bool decorativeMotion;

  /// The user's global font per typography role (TY-02). Optional within
  /// version 1: absent means every role follows the theme.
  final SonusTypeRoles roleFonts;

  /// Favourite themes, as storage keys in the order they were added (B3
  /// S5). Optional within version 1: absent means none. Keys this version
  /// does not know (a theme from a newer Sonus) are kept, never dropped,
  /// and simply not shown.
  final List<String> favouriteThemes;

  /// Recently applied themes, newest first, as storage keys (B3 S5), at
  /// most [recentLimit]. Unknown keys are kept like [favouriteThemes].
  final List<String> recentThemes;

  /// The favourites this version can show, in order.
  List<SonusThemeId> get favourites => _known(favouriteThemes);

  /// The recently used themes this version can show, newest first.
  List<SonusThemeId> get recents => _known(recentThemes);

  bool isFavourite(SonusThemeId id) => favouriteThemes.contains(id.storageKey);

  /// [id] added to the favourites, or removed if it is one.
  AppearancePreferences toggledFavourite(SonusThemeId id) => copyWith(
    favouriteThemes: isFavourite(id)
        ? [
            for (final key in favouriteThemes)
              if (key != id.storageKey) key,
          ]
        : [...favouriteThemes, id.storageKey],
  );

  /// [id] moved to the front of the recently used themes.
  AppearancePreferences withRecent(SonusThemeId id) => copyWith(
    recentThemes: [
      id.storageKey,
      for (final key in recentThemes)
        if (key != id.storageKey) key,
    ].take(recentLimit).toList(),
  );

  static List<SonusThemeId> _known(List<String> keys) => [
    for (final key in keys) ?SonusThemeId.fromStorageKey(key),
  ];

  /// [followThemeReactivity] clears [reactivity] back to the theme default.
  AppearancePreferences copyWith({
    SonusThemeId? theme,
    SonusTypographyPreset? typography,
    SonusDecorationIntensity? decoration,
    AppearanceSchedule? schedule,
    bool? highContrast,
    bool? reduceMotion,
    SonusReactivityMode? reactivity,
    bool followThemeReactivity = false,
    bool? boldText,
    bool? decorativeMotion,
    SonusTypeRoles? roleFonts,
    List<String>? favouriteThemes,
    List<String>? recentThemes,
  }) {
    return AppearancePreferences(
      theme: theme ?? this.theme,
      typography: typography ?? this.typography,
      decoration: decoration ?? this.decoration,
      schedule: schedule ?? this.schedule,
      highContrast: highContrast ?? this.highContrast,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      reactivity: followThemeReactivity ? null : reactivity ?? this.reactivity,
      boldText: boldText ?? this.boldText,
      decorativeMotion: decorativeMotion ?? this.decorativeMotion,
      roleFonts: roleFonts ?? this.roleFonts,
      favouriteThemes: favouriteThemes ?? this.favouriteThemes,
      recentThemes: recentThemes ?? this.recentThemes,
    );
  }

  Map<String, Object> toJson() => {
    'version': version,
    'theme': theme.storageKey,
    'typography': typography.storageKey,
    'decoration': decoration.storageKey,
    'schedule': schedule.toJson(),
    'highContrast': highContrast,
    'reduceMotion': reduceMotion,
    if (reactivity != null) 'reactivity': reactivity!.storageKey,
    'boldText': boldText,
    // Written only when set, so a document with no 1.5 choices is exactly
    // what 1.4 wrote.
    if (decorativeMotion) 'decorativeMotion': true,
    if (!roleFonts.isEmpty) 'roleFonts': roleFonts.toJson(),
    if (favouriteThemes.isNotEmpty) 'favouriteThemes': favouriteThemes,
    if (recentThemes.isNotEmpty) 'recentThemes': recentThemes,
  };

  /// Reads [json] field by field. A missing or invalid field falls back to
  /// its default and is reported in [issues]; the rest are kept.
  ///
  /// [defaults] supplies the fallbacks; the store passes the installation's
  /// defaults (B2-D3), so an unreadable theme on a new installation falls
  /// back to its own default theme.
  static AppearancePreferences fromJson(
    Map<String, Object?> json,
    List<String> issues, {
    AppearancePreferences defaults = const AppearancePreferences(),
  }) {
    T field<T>(String name, T? parsed, T fallback) {
      if (parsed == null) {
        issues.add('preferences.$name');
        return fallback;
      }

      return parsed;
    }

    final rawSchedule = json['schedule'];
    final schedule = rawSchedule is Map<String, Object?>
        ? _scheduleFromJson(rawSchedule, issues)
        : field<AppearanceSchedule>('schedule', null, defaults.schedule);

    return AppearancePreferences(
      theme: field(
        'theme',
        SonusThemeId.fromStorageKey(json['theme']),
        defaults.theme,
      ),
      typography: field(
        'typography',
        SonusTypographyPreset.fromStorageKey(json['typography']),
        defaults.typography,
      ),
      decoration: field(
        'decoration',
        SonusDecorationIntensity.fromStorageKey(json['decoration']),
        defaults.decoration,
      ),
      schedule: schedule,
      highContrast: field(
        'highContrast',
        _bool(json['highContrast']),
        defaults.highContrast,
      ),
      reduceMotion: field(
        'reduceMotion',
        _bool(json['reduceMotion']),
        defaults.reduceMotion,
      ),
      reactivity: _reactivity(json, issues),
      boldText: _boldText(json, issues),
      decorativeMotion: _decorativeMotion(json, issues),
      roleFonts: _roleFonts(json, issues),
      favouriteThemes: _themeKeys(json, 'favouriteThemes', issues),
      recentThemes: _themeKeys(
        json,
        'recentThemes',
        issues,
      ).take(recentLimit).toList(),
    );
  }

  /// An optional list of theme storage keys: absent means none (not an
  /// issue). Items that are not non-empty strings are reported and
  /// dropped; every string is kept, known or not, without duplicates.
  static List<String> _themeKeys(
    Map<String, Object?> json,
    String name,
    List<String> issues,
  ) {
    if (!json.containsKey(name)) return const [];
    final raw = json[name];
    if (raw is! List<Object?>) {
      issues.add('preferences.$name');
      return const [];
    }
    final keys = <String>[];
    for (final item in raw) {
      if (item is! String || item.trim().isEmpty) {
        issues.add('preferences.$name.item');
        continue;
      }
      if (!keys.contains(item)) keys.add(item);
    }
    return List.unmodifiable(keys);
  }

  /// The optional decorative-motion field: absent means off (not an
  /// issue); present but not a boolean is reported and read as off.
  static bool _decorativeMotion(
    Map<String, Object?> json,
    List<String> issues,
  ) {
    if (!json.containsKey('decorativeMotion')) return false;
    final value = _bool(json['decorativeMotion']);
    if (value == null) issues.add('preferences.decorativeMotion');
    return value ?? false;
  }

  /// The optional role fonts: absent means none (not an issue). Unknown
  /// roles and non-text families are reported and dropped; the valid
  /// entries are kept.
  static SonusTypeRoles _roleFonts(
    Map<String, Object?> json,
    List<String> issues,
  ) {
    if (!json.containsKey('roleFonts')) return SonusTypeRoles.none;
    final raw = json['roleFonts'];
    if (raw is! Map<String, Object?>) {
      issues.add('preferences.roleFonts');
      return SonusTypeRoles.none;
    }
    var roles = SonusTypeRoles.none;
    for (final MapEntry(:key, :value) in raw.entries) {
      final role = SonusTypeRole.fromStorageKey(key);
      if (role == null || value is! String || value.trim().isEmpty) {
        issues.add('preferences.roleFonts.$key');
        continue;
      }
      roles = roles.withRole(role, value.trim());
    }
    return roles;
  }

  /// The optional bold-text field: absent means off (not an issue);
  /// present but not a boolean is reported and read as off.
  static bool _boldText(Map<String, Object?> json, List<String> issues) {
    if (!json.containsKey('boldText')) return false;
    final value = _bool(json['boldText']);
    if (value == null) issues.add('preferences.boldText');
    return value ?? false;
  }

  /// The optional reactivity field: absent means the theme's default (not
  /// an issue); present but unknown is reported and ignored.
  static SonusReactivityMode? _reactivity(
    Map<String, Object?> json,
    List<String> issues,
  ) {
    if (!json.containsKey('reactivity')) return null;
    final mode = SonusReactivityMode.fromStorageKey(json['reactivity']);
    if (mode == null) issues.add('preferences.reactivity');
    return mode;
  }

  static AppearanceSchedule _scheduleFromJson(
    Map<String, Object?> json,
    List<String> issues,
  ) {
    const defaults = AppearanceSchedule();
    final dayStartsAt = AppearanceClockTime.fromMinutes(json['dayStartsAt']);
    final nightStartsAt = AppearanceClockTime.fromMinutes(
      json['nightStartsAt'],
    );

    // Identical times leave no night window, so the times are unusable.
    if (dayStartsAt == null ||
        nightStartsAt == null ||
        dayStartsAt == nightStartsAt) {
      issues.add('preferences.schedule.times');
    }

    final timesValid =
        dayStartsAt != null &&
        nightStartsAt != null &&
        dayStartsAt != nightStartsAt;

    final enabled = _bool(json['enabled']);
    final dayTheme = SonusThemeId.fromStorageKey(json['dayTheme']);
    final nightTheme = SonusThemeId.fromStorageKey(json['nightTheme']);

    if (enabled == null) issues.add('preferences.schedule.enabled');
    if (dayTheme == null) issues.add('preferences.schedule.dayTheme');
    if (nightTheme == null) issues.add('preferences.schedule.nightTheme');

    var configured = false;
    if (json.containsKey('configured')) {
      final value = _bool(json['configured']);
      if (value == null) issues.add('preferences.schedule.configured');
      configured = value ?? false;
    }

    return AppearanceSchedule(
      enabled: timesValid && (enabled ?? defaults.enabled),
      dayTheme: dayTheme ?? defaults.dayTheme,
      nightTheme: nightTheme ?? defaults.nightTheme,
      dayStartsAt: timesValid ? dayStartsAt : defaults.dayStartsAt,
      nightStartsAt: timesValid ? nightStartsAt : defaults.nightStartsAt,
      configured: configured,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppearancePreferences &&
      other.theme == theme &&
      other.typography == typography &&
      other.decoration == decoration &&
      other.schedule == schedule &&
      other.highContrast == highContrast &&
      other.reduceMotion == reduceMotion &&
      other.reactivity == reactivity &&
      other.boldText == boldText &&
      other.decorativeMotion == decorativeMotion &&
      other.roleFonts == roleFonts &&
      listEquals(other.favouriteThemes, favouriteThemes) &&
      listEquals(other.recentThemes, recentThemes);

  @override
  int get hashCode => Object.hash(
    theme,
    typography,
    decoration,
    schedule,
    highContrast,
    reduceMotion,
    reactivity,
    boldText,
    decorativeMotion,
    roleFonts,
    Object.hashAll(favouriteThemes),
    Object.hashAll(recentThemes),
  );
}

/// A manual theme choice made while scheduling is on. It applies until the
/// next scheduled transition after [setAt].
@immutable
class AppearanceOverride {
  AppearanceOverride({required this.theme, required DateTime setAt})
    : setAt = setAt.toUtc();

  final SonusThemeId theme;
  final DateTime setAt;

  @override
  bool operator ==(Object other) =>
      other is AppearanceOverride &&
      other.theme == theme &&
      other.setAt == setAt;

  @override
  int get hashCode => Object.hash(theme, setAt);
}

/// Appearance state that belongs to this device only: performance choices
/// and the transient schedule override. Never backed up or synced.
@immutable
class AppearanceDeviceSettings {
  const AppearanceDeviceSettings({
    this.lowEffects = false,
    this.scheduleOverride,
  });

  static const int version = 1;

  final bool lowEffects;
  final AppearanceOverride? scheduleOverride;

  AppearanceDeviceSettings copyWith({
    bool? lowEffects,
    AppearanceOverride? Function()? scheduleOverride,
  }) {
    return AppearanceDeviceSettings(
      lowEffects: lowEffects ?? this.lowEffects,
      scheduleOverride: scheduleOverride == null
          ? this.scheduleOverride
          : scheduleOverride(),
    );
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'lowEffects': lowEffects,
    'override': scheduleOverride == null
        ? null
        : {
            'theme': scheduleOverride!.theme.storageKey,
            'setAt': scheduleOverride!.setAt.toIso8601String(),
          },
  };

  static AppearanceDeviceSettings fromJson(
    Map<String, Object?> json,
    List<String> issues,
  ) {
    final lowEffects = _bool(json['lowEffects']);
    if (lowEffects == null) issues.add('device.lowEffects');

    AppearanceOverride? scheduleOverride;
    final rawOverride = json['override'];

    if (rawOverride is Map<String, Object?>) {
      final theme = SonusThemeId.fromStorageKey(rawOverride['theme']);
      final rawSetAt = rawOverride['setAt'];
      final setAt = rawSetAt is String ? DateTime.tryParse(rawSetAt) : null;

      if (theme != null && setAt != null) {
        scheduleOverride = AppearanceOverride(theme: theme, setAt: setAt);
      } else {
        issues.add('device.override');
      }
    } else if (rawOverride != null) {
      issues.add('device.override');
    }

    return AppearanceDeviceSettings(
      lowEffects: lowEffects ?? false,
      scheduleOverride: scheduleOverride,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppearanceDeviceSettings &&
      other.lowEffects == lowEffects &&
      other.scheduleOverride == scheduleOverride;

  @override
  int get hashCode => Object.hash(lowEffects, scheduleOverride);
}

bool? _bool(Object? value) => value is bool ? value : null;

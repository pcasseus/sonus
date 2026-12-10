import '../../../../core/design/sonus_reactivity.dart';
import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme_factory.dart';
import '../../../../core/design/sonus_theme_id.dart';
import '../../../../core/design/sonus_tokens.dart';
import '../../../../core/design/sonus_type_roles.dart';
import '../../../../core/design/sonus_typography.dart';
import '../../data/appearance_preferences_store.dart';
import '../../domain/models/appearance_preferences.dart';
import '../services/appearance_schedule_resolver.dart';

typedef AppearanceClock = DateTime Function();
typedef AppearanceTimerFactory =
    Timer Function(Duration duration, void Function() callback);
typedef AppearanceLogger = void Function(String message, {int level});

/// Owns the appearance preferences, the active theme and its schedule.
///
/// Changes apply immediately and are then saved. A failed save keeps the
/// change for this session, is logged, and is reported through [saveError].
class AppearanceController extends ChangeNotifier {
  AppearanceController({
    required this._store,
    this._resolver = const AppearanceScheduleResolver(),
    AppearanceClock? now,
    AppearanceTimerFactory? createTimer,
    AppearanceLogger? log,
    this.maxRecheckInterval = const Duration(minutes: 1),
  }) : _now = now ?? DateTime.now,
       _createTimer = createTimer ?? Timer.new,
       _log = log ?? _developerLog {
    _resolved = _resolve();
  }

  /// Upper bound between schedule checks.
  ///
  /// The recheck timer runs on a monotonic clock, so it is aimed exactly at
  /// the next transition. A time-zone change or a manual clock change moves
  /// that transition without the timer noticing; the bound catches such a
  /// jump within this interval. Each check is a few date calculations.
  final Duration maxRecheckInterval;

  final AppearancePreferencesStore _store;
  final AppearanceScheduleResolver _resolver;
  final AppearanceClock _now;
  final AppearanceTimerFactory _createTimer;
  final AppearanceLogger _log;

  AppearancePreferences _preferences = const AppearancePreferences();
  AppearanceDeviceSettings _device = const AppearanceDeviceSettings();
  bool _systemHighContrast = false;
  bool _systemReduceMotion = false;
  bool _systemBoldText = false;
  bool _isLoaded = false;
  Object? _saveError;
  late ResolvedAppearance _resolved;
  Timer? _recheck;
  Future<void> _pendingSave = Future<void>.value();
  bool _disposed = false;

  AppearancePreferences get preferences => _preferences;
  AppearanceDeviceSettings get device => _device;
  ResolvedAppearance get resolved => _resolved;
  bool get isLoaded => _isLoaded;
  bool get systemHighContrast => _systemHighContrast;
  bool get systemReduceMotion => _systemReduceMotion;
  bool get systemBoldText => _systemBoldText;

  /// The most recent save failure, until a later save succeeds.
  Object? get saveError => _saveError;

  /// Completes when every save started so far has finished (or failed).
  Future<void> get pendingSave => _pendingSave;

  bool get overrideActive => _resolved.phase == AppearancePhase.override;

  SonusAppearanceSpec get spec => SonusAppearanceSpec(
    themeId: _resolved.theme,
    typography: _preferences.typography,
    decoration: _preferences.decoration,
    highContrast: _preferences.highContrast || _systemHighContrast,
    reduceMotion: _preferences.reduceMotion || _systemReduceMotion,
    lowEffects: _device.lowEffects,
    reactivity: _preferences.reactivity,
    boldText: _preferences.boldText || _systemBoldText,
    decorativeMotion: _preferences.decorativeMotion,
    roleFonts: _preferences.roleFonts,
  );

  ThemeData get theme => SonusThemeFactory.build(spec);

  /// A controller whose preferences are already loaded, for startup: the
  /// first themed frame is then the user's theme (or a new installation's)
  /// instead of the default for a frame or two. Waits at most [timeout];
  /// on a slow device it returns unloaded and finishes loading in the
  /// background, switching theme when it does, as before.
  static Future<AppearanceController> preload({
    required AppearancePreferencesStore store,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final controller = AppearanceController(store: store);
    await controller.load().timeout(timeout, onTimeout: () {});
    return controller;
  }

  /// The wall-clock time of [instant] in the zone the schedule uses, so
  /// displayed transition times always match the schedule.
  DateTime toLocalTime(DateTime instant) => _resolver.timeZone.toLocal(instant);

  /// Reads stored preferences. If storage cannot be read, Sonus continues
  /// with defaults; the failure is logged and nothing is overwritten.
  Future<void> load() async {
    try {
      final snapshot = await _store.load();

      if (snapshot.issues.isNotEmpty) {
        _log(
          'Appearance preferences partly unreadable; defaults used for: '
          '${snapshot.issues.join(', ')}',
          level: 900,
        );
      }

      _preferences = snapshot.preferences;
      _device = snapshot.device;
    } catch (error, stackTrace) {
      _log(
        'Appearance preferences could not be read; using defaults. '
        'error=${error.runtimeType}\n$stackTrace',
        level: 1000,
      );
    }

    if (_disposed) {
      return;
    }

    _isLoaded = true;
    refresh();
    notifyListeners();
  }

  /// Re-evaluates the schedule. Called on resume, by the recheck timer and
  /// after every change.
  void refresh() {
    if (_disposed) {
      return;
    }

    final previousSpec = spec;
    final previousResolved = _resolved;
    _resolved = _resolve();

    // An override whose window has passed is cleared from storage too.
    if (_device.scheduleOverride != null && !overrideActive) {
      _device = _device.copyWith(scheduleOverride: () => null);
      unawaited(_save(device: true));
    }

    _scheduleRecheck();

    // A new window can keep the same theme (day and night may match), but
    // Appearance Settings still shows the phase and next transition.
    if (spec != previousSpec || _resolved != previousResolved) {
      notifyListeners();
    }
  }

  /// Combines the device's accessibility signals, which are never stored.
  void updateSystemAccessibility({
    required bool highContrast,
    required bool reduceMotion,
    bool boldText = false,
  }) {
    if (highContrast == _systemHighContrast &&
        reduceMotion == _systemReduceMotion &&
        boldText == _systemBoldText) {
      return;
    }

    _systemHighContrast = highContrast;
    _systemReduceMotion = reduceMotion;
    _systemBoldText = boldText;
    notifyListeners();
  }

  /// Applies [theme]. With scheduling on, it overrides the schedule until
  /// the next transition; otherwise it becomes the manual theme.
  Future<void> selectTheme(SonusThemeId theme) {
    if (_preferences.schedule.enabled) {
      _device = _device.copyWith(
        scheduleOverride: () => AppearanceOverride(theme: theme, setAt: _now()),
      );
      return _apply(device: true);
    }

    _preferences = _preferences.copyWith(theme: theme);
    return _apply(preferences: true);
  }

  /// Applies a theme chosen in the gallery's preview together with its
  /// customisation, as one change and one save (B3 S5): Apply commits
  /// once; Cancel calls nothing, so nothing changes. The theme joins the
  /// recently used themes. With scheduling on, the theme overrides the
  /// schedule until the next transition, as [selectTheme] does.
  Future<void> applyThemeChoice({
    required SonusThemeId theme,
    required SonusTypeRoles roleFonts,
    required SonusDecorationIntensity decoration,
    required bool decorativeMotion,
  }) {
    _preferences = _preferences
        .copyWith(
          roleFonts: roleFonts,
          decoration: decoration,
          decorativeMotion: decorativeMotion,
        )
        .withRecent(theme);
    if (_preferences.schedule.enabled) {
      _device = _device.copyWith(
        scheduleOverride: () => AppearanceOverride(theme: theme, setAt: _now()),
      );
      return _apply(preferences: true, device: true);
    }
    _preferences = _preferences.copyWith(theme: theme);
    return _apply(preferences: true);
  }

  /// Adds [theme] to the favourites, or removes it.
  Future<void> toggleFavourite(SonusThemeId theme) {
    _preferences = _preferences.toggledFavourite(theme);
    return _apply(preferences: true);
  }

  /// Returns to the scheduled theme before the next transition.
  Future<void> clearOverride() {
    if (_device.scheduleOverride == null) {
      return Future<void>.value();
    }

    _device = _device.copyWith(scheduleOverride: () => null);
    return _apply(device: true);
  }

  Future<void> setTypography(SonusTypographyPreset value) {
    _preferences = _preferences.copyWith(typography: value);
    return _apply(preferences: true);
  }

  /// The artwork reactivity (Themes 2.0 T1); null returns to the theme's
  /// default. Accessibility still clamps it (see the decoration tokens).
  Future<void> setReactivity(SonusReactivityMode? value) {
    _preferences = _preferences.copyWith(
      reactivity: value,
      followThemeReactivity: value == null,
    );
    return _apply(preferences: true);
  }

  Future<void> setDecoration(SonusDecorationIntensity value) {
    _preferences = _preferences.copyWith(decoration: value);
    return _apply(preferences: true);
  }

  Future<void> setHighContrast(bool value) {
    _preferences = _preferences.copyWith(highContrast: value);
    return _apply(preferences: true);
  }

  /// Heavier text; typography only, so colours and effects are unchanged.
  Future<void> setBoldText(bool value) {
    _preferences = _preferences.copyWith(boldText: value);
    return _apply(preferences: true);
  }

  /// Opt-in decorative motion (TH-08). The theme factory still keeps it
  /// off under Reduce motion (in-app or device) and low effects.
  Future<void> setDecorativeMotion(bool value) {
    _preferences = _preferences.copyWith(decorativeMotion: value);
    return _apply(preferences: true);
  }

  /// The global font for [role] (TY-02); null returns the role to the
  /// theme's default.
  Future<void> setRoleFont(SonusTypeRole role, String? family) {
    _preferences = _preferences.copyWith(
      roleFonts: _preferences.roleFonts.withRole(role, family),
    );
    return _apply(preferences: true);
  }

  Future<void> setReduceMotion(bool value) {
    _preferences = _preferences.copyWith(reduceMotion: value);
    return _apply(preferences: true);
  }

  Future<void> setLowEffects(bool value) {
    _device = _device.copyWith(lowEffects: value);
    return _apply(device: true);
  }

  /// Any schedule change ends a running override.
  ///
  /// The first time scheduling is turned on, while the themes and times are
  /// still the untouched defaults, both day and night start from the
  /// active theme, so turning it on changes nothing until the user picks.
  /// A schedule the user has set up is never rewritten.
  Future<void> updateSchedule(AppearanceSchedule schedule) {
    if (schedule.dayStartsAt == schedule.nightStartsAt) {
      throw ArgumentError.value(
        schedule.nightStartsAt.minutesOfDay,
        'nightStartsAt',
        'Day and night must start at different times.',
      );
    }

    final previous = _preferences.schedule;
    var next = schedule;
    final firstEnable =
        !previous.configured &&
        !previous.enabled &&
        previous.hasDefaultValues &&
        next.enabled &&
        next.copyWith(enabled: false) == previous;
    if (firstEnable) {
      next = next.copyWith(
        dayTheme: _resolved.theme,
        nightTheme: _resolved.theme,
      );
    }
    next = next.copyWith(configured: true);

    _preferences = _preferences.copyWith(schedule: next);
    _device = _device.copyWith(scheduleOverride: () => null);
    return _apply(preferences: true, device: true);
  }

  Future<void> _apply({bool preferences = false, bool device = false}) {
    _resolved = _resolve();
    _scheduleRecheck();
    notifyListeners();
    return _save(preferences: preferences, device: device);
  }

  /// Saves in order, so the last change always wins.
  Future<void> _save({bool preferences = false, bool device = false}) {
    final preferencesSnapshot = _preferences;
    final deviceSnapshot = _device;

    final save = _pendingSave.then((_) async {
      try {
        if (preferences) {
          await _store.savePreferences(preferencesSnapshot);
        }
        if (device) {
          await _store.saveDevice(deviceSnapshot);
        }

        if (_saveError != null) {
          _saveError = null;
          if (!_disposed) notifyListeners();
        }
      } catch (error, stackTrace) {
        _log(
          'Appearance preferences could not be saved; the change applies '
          'until Sonus restarts. error=${error.runtimeType}\n$stackTrace',
          level: 1000,
        );
        _saveError = error;
        if (!_disposed) notifyListeners();
      }
    });

    _pendingSave = save;
    return save;
  }

  ResolvedAppearance _resolve() {
    return _resolver.resolve(
      preferences: _preferences,
      override: _device.scheduleOverride,
      now: _now(),
    );
  }

  void _scheduleRecheck() {
    _recheck?.cancel();
    _recheck = null;

    final next = _resolved.nextTransitionAt;

    if (_disposed || next == null) {
      return;
    }

    var delay = next.difference(_now().toUtc());

    if (delay > maxRecheckInterval) {
      delay = maxRecheckInterval;
    }

    // The resolver treats the transition instant itself as the start of the
    // new window, so the timer is aimed exactly at it. A timer that fires a
    // little early simply re-arms for the remainder.
    _recheck = _createTimer(delay.isNegative ? Duration.zero : delay, refresh);
  }

  @override
  void dispose() {
    _disposed = true;
    _recheck?.cancel();
    super.dispose();
  }

  static void _developerLog(String message, {int level = 800}) {
    developer.log(message, name: 'sonus.appearance', level: level);
  }
}

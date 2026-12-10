import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/design/sonus_theme_id.dart';
import '../controllers/appearance_controller.dart';

/// The launcher icon variants (App Update 1.5, owner direction
/// 2026-12-10): one per Sonus theme, each the Waveform S in the theme's
/// colours on its background, with the shared white mark as the themed
/// (monochrome) layer. Concrete & Spray is the Sonus brand icon, so its
/// theme, and anything without a variant of its own, shows the neutral
/// [defaultVariant], the icon Sonus has always had.
abstract final class LauncherIconVariants {
  /// The neutral Sonus icon (`LauncherIcon_default` in the manifest).
  static const String defaultVariant = 'default';

  /// Every variant, as the manifest's activity aliases name them
  /// (`LauncherIcon_<variant>`).
  static final List<String> all = List.unmodifiable([
    defaultVariant,
    for (final theme in SonusThemeId.values)
      if (theme != SonusThemeId.concreteSpray) theme.storageKey,
  ]);

  /// The variant for [theme]: its own, or the neutral icon for Concrete &
  /// Spray (the brand icon) and for no theme. Artwork colours
  /// (reactivity) tint the app over a theme; the icon follows the theme.
  static String forTheme(SonusThemeId? theme) =>
      theme == null || theme == SonusThemeId.concreteSpray
      ? defaultVariant
      : theme.storageKey;
}

/// Where the launcher icon is switched: Android's package manager, through
/// Sonus's `launcher_icon` channel.
abstract interface class LauncherIconPlatform {
  /// The variants whose launcher entry is on now.
  Future<List<String>> enabled();

  /// Shows [variant] as the only launcher entry. False when it already
  /// was, so nothing changed.
  Future<bool> apply(String variant);
}

class MethodChannelLauncherIconPlatform implements LauncherIconPlatform {
  const MethodChannelLauncherIconPlatform({
    this.channel = const MethodChannel(channelName),
  });

  static const String channelName = 'com.sonus.sonus_next/launcher_icon';

  final MethodChannel channel;

  @override
  Future<List<String>> enabled() async =>
      await channel.invokeListMethod<String>('enabled') ?? const [];

  @override
  Future<bool> apply(String variant) async =>
      await channel.invokeMethod<bool>('apply', {'variant': variant}) ?? false;
}

/// Keeps the launcher icon on the active theme's variant.
///
/// The icon changes only while Sonus is in the background (when the app
/// next leaves the screen), never while it is in use, and at most once per
/// change of theme: switching launcher entries makes the launcher redraw,
/// which can take a moment on One UI, so a theme tried several times in a
/// row costs one switch, to the last one. Nothing is retried in a loop: a
/// failed switch is tried again the next time Sonus goes to the
/// background. The choice is the package manager's own state, so it holds
/// across restarts and reboots without anything stored by Sonus.
class LauncherIconSync with WidgetsBindingObserver {
  LauncherIconSync({
    required this._appearance,
    required this._platform,
    this._binding,
  });

  final AppearanceController _appearance;
  final LauncherIconPlatform _platform;
  final WidgetsBinding? _binding;

  /// The variant the active theme calls for, once appearance is loaded.
  String? _wanted;

  /// The variant last seen on the launcher (null until known).
  String? _shown;

  Future<void>? _applying;
  bool _started = false;

  @visibleForTesting
  String? get wanted => _wanted;

  @visibleForTesting
  String? get shown => _shown;

  /// Starts following the theme.
  void start() {
    if (_started) return;
    _started = true;
    (_binding ?? WidgetsBinding.instance).addObserver(this);
    _appearance.addListener(_follow);
    _follow();
    unawaited(_readShown());
  }

  void stop() {
    if (!_started) return;
    _started = false;
    (_binding ?? WidgetsBinding.instance).removeObserver(this);
    _appearance.removeListener(_follow);
  }

  void _follow() {
    // Before the preferences are read the theme is only the default: the
    // icon waits for the user's own theme.
    if (!_appearance.isLoaded) return;
    _wanted = LauncherIconVariants.forTheme(_appearance.resolved.theme);
  }

  Future<void> _readShown() async {
    try {
      final enabled = await _platform.enabled();
      // One entry is the normal state; anything else is put right at the
      // next switch.
      _shown ??= enabled.length == 1 ? enabled.single : null;
    } on MissingPluginException {
      // Not Android, or no activity yet: nothing to read.
    } catch (error) {
      _log('Launcher icon state unreadable (${error.runtimeType})', 900);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only once Sonus is fully in the background: `hidden` is also passed
    // on the way back to the screen.
    if (state == AppLifecycleState.paused) {
      unawaited(applyNow());
    }
  }

  /// Switches the icon if the theme calls for another one. Called when
  /// Sonus goes to the background.
  @visibleForTesting
  Future<void> applyNow() {
    return _applying ??= _apply().whenComplete(() => _applying = null);
  }

  Future<void> _apply() async {
    final wanted = _wanted;
    if (wanted == null || wanted == _shown) return;
    try {
      await _platform.apply(wanted);
      _shown = wanted;
    } on MissingPluginException {
      // Not Android: no launcher icon to switch.
    } catch (error) {
      _log('Launcher icon not switched (${error.runtimeType})', 900);
    }
  }

  static void _log(String message, int level) =>
      developer.log(message, name: 'sonus.launcher_icon', level: level);
}

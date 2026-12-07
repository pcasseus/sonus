import 'package:flutter/foundation.dart';

import 'sonus_font_catalog.dart';

/// The four typography roles (App Update 1.5 Expression, TY-01).
enum SonusTypeRole {
  /// Hero titles, chart headings, big numbers.
  display('display'),

  /// Headlines and copy with voice.
  editorial('editorial'),

  /// Lists, controls, metadata. Always readable at small sizes.
  interface('interface'),

  /// Kickers, labels, badges.
  accent('accent');

  const SonusTypeRole(this.storageKey);

  final String storageKey;

  static SonusTypeRole? fromStorageKey(Object? key) {
    for (final role in values) {
      if (role.storageKey == key) return role;
    }
    return null;
  }
}

/// A font family per role; null means "no choice" (the next source in the
/// resolution order decides). Used for a theme's defaults and for the
/// user's global choices.
@immutable
class SonusTypeRoles {
  const SonusTypeRoles({
    this.display,
    this.editorial,
    this.interface,
    this.accent,
  });

  final String? display;
  final String? editorial;
  final String? interface;
  final String? accent;

  static const SonusTypeRoles none = SonusTypeRoles();

  bool get isEmpty =>
      display == null &&
      editorial == null &&
      interface == null &&
      accent == null;

  String? of(SonusTypeRole role) => switch (role) {
    SonusTypeRole.display => display,
    SonusTypeRole.editorial => editorial,
    SonusTypeRole.interface => interface,
    SonusTypeRole.accent => accent,
  };

  /// A copy with [role] set to [family] (null clears it).
  SonusTypeRoles withRole(SonusTypeRole role, String? family) => SonusTypeRoles(
    display: role == SonusTypeRole.display ? family : display,
    editorial: role == SonusTypeRole.editorial ? family : editorial,
    interface: role == SonusTypeRole.interface ? family : interface,
    accent: role == SonusTypeRole.accent ? family : accent,
  );

  /// Role storage keys to family names, choices only.
  Map<String, String> toJson() => {
    for (final role in SonusTypeRole.values)
      if (of(role) != null) role.storageKey: of(role)!,
  };

  @override
  bool operator ==(Object other) =>
      other is SonusTypeRoles &&
      other.display == display &&
      other.editorial == editorial &&
      other.interface == interface &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(display, editorial, interface, accent);

  @override
  String toString() => 'SonusTypeRoles(${toJson()})';
}

/// The font families this build can draw: the bundled families of the
/// Expression font catalog (B3 S2). The platform default (Roboto on
/// Android) is always the fallback and is represented by null. Nothing is
/// downloaded: a family the catalog keeps as data only is never drawn.
abstract final class SonusFontAvailability {
  static Set<String> get bundled => SonusFontCatalog.bundledFamilies;

  static bool isAvailable(String family) => bundled.contains(family);

  /// Whether [family] is bundled and suits [role] (Interface accepts
  /// text-safe families only, TY-08).
  static bool isAvailableFor(SonusTypeRole role, String family) {
    final entry = SonusFontCatalog.of(family);
    return entry != null && entry.isBundled && entry.suits(role);
  }
}

/// Resolves the effective family per role.
///
/// Order: an entity override (a future per-artist or per-album choice,
/// TY-02; nothing stores one yet), the user's global choice, the theme's
/// default, then the platform default (null). A family this build cannot
/// draw, or one unsuited to the role, is skipped, so a choice made for a
/// future font waits safely. Under Bold text or High contrast the
/// Interface role always uses the platform's readable default.
abstract final class SonusTypeRoleResolver {
  static SonusTypeRoles resolve({
    required SonusTypeRoles theme,
    required SonusTypeRoles user,
    SonusTypeRoles entity = SonusTypeRoles.none,
    bool boldText = false,
    bool highContrast = false,
  }) {
    String? pick(SonusTypeRole role) {
      if (role == SonusTypeRole.interface && (boldText || highContrast)) {
        return null;
      }
      for (final candidate in [
        entity.of(role),
        user.of(role),
        theme.of(role),
      ]) {
        if (candidate != null &&
            SonusFontAvailability.isAvailableFor(role, candidate)) {
          return candidate;
        }
      }
      return null;
    }

    return SonusTypeRoles(
      display: pick(SonusTypeRole.display),
      editorial: pick(SonusTypeRole.editorial),
      interface: pick(SonusTypeRole.interface),
      accent: pick(SonusTypeRole.accent),
    );
  }
}

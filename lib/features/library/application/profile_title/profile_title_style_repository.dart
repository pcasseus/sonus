import 'package:flutter/foundation.dart';

import '../../domain/profile_title/profile_title_style.dart';

/// What draws one title: the stored style that won the lookup, or the
/// default when none did.
@immutable
class ProfileTitleResolution {
  const ProfileTitleResolution(this.style, {this.from});

  /// The default title, from no stored style.
  static final ProfileTitleResolution sonusDefault = ProfileTitleResolution(
    ProfileTitleStyle.sonusDefault,
  );

  final ProfileTitleStyle style;

  /// The key whose style is drawn; null for the default.
  final ProfileTitleStyleKey? from;
}

/// The per-entity title styles, read synchronously while a profile builds.
///
/// An implementation keeps every style in memory (one small row per styled
/// entity) and notifies listeners after each change, so open profiles
/// redraw in the same session. A persistent implementation loads its rows
/// once and writes through; the in-memory one below keeps them for the
/// app session only.
abstract class ProfileTitleStyleRepository extends ChangeNotifier {
  /// The style stored for exactly [key], or null.
  ProfileTitleStyle? stored(ProfileTitleStyleKey key);

  /// Stores [style] for [key], replacing any earlier one. A default style
  /// is stored as given: for an edition it means "the default, not the
  /// release's style".
  Future<void> save(ProfileTitleStyleKey key, ProfileTitleStyle style);

  /// Removes the style stored for [key], if any: the title follows the
  /// next key in its lookup (a release's style for an edition) or the
  /// default.
  Future<void> remove(ProfileTitleStyleKey key);

  /// The style that draws [target]: the first of its lookup keys with a
  /// stored style (an edition, then its release), otherwise the default.
  ProfileTitleResolution resolve(ProfileTitleTarget target) {
    for (final key in target.lookupKeys) {
      final style = stored(key);
      if (style != null) return ProfileTitleResolution(style, from: key);
    }
    return ProfileTitleResolution.sonusDefault;
  }
}

/// Title styles for this app session only: nothing is written to the
/// database, preferences or files. The persistence layer will replace it
/// behind [ProfileTitleStyleRepository] once its schema is authorised.
class InMemoryProfileTitleStyleRepository extends ProfileTitleStyleRepository {
  InMemoryProfileTitleStyleRepository([
    Map<ProfileTitleStyleKey, ProfileTitleStyle> initial = const {},
  ]) : _styles = Map.of(initial);

  final Map<ProfileTitleStyleKey, ProfileTitleStyle> _styles;

  /// Every stored style, for inspection.
  Map<ProfileTitleStyleKey, ProfileTitleStyle> get styles =>
      Map.unmodifiable(_styles);

  @override
  ProfileTitleStyle? stored(ProfileTitleStyleKey key) => _styles[key];

  @override
  Future<void> save(ProfileTitleStyleKey key, ProfileTitleStyle style) async {
    if (_styles[key] == style) return;
    _styles[key] = style;
    notifyListeners();
  }

  @override
  Future<void> remove(ProfileTitleStyleKey key) async {
    if (_styles.remove(key) != null) notifyListeners();
  }
}

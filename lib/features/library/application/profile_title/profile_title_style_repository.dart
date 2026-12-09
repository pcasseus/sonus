import 'package:flutter/foundation.dart';

import '../../domain/profile_title/profile_title_style.dart';
import 'typography_asset_library.dart';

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

/// The per-entity title styles, read synchronously while a profile builds,
/// and the imported fonts and wordmarks they may draw with ([assets]).
///
/// An implementation keeps every style in memory (one small row per styled
/// entity) and notifies listeners after each change, and whenever an asset
/// is added, removed or becomes ready, so open profiles redraw.
abstract class ProfileTitleStyleRepository extends ChangeNotifier {
  ProfileTitleStyleRepository(this.assets) {
    assets.addListener(notifyListeners);
  }

  /// The imported fonts and wordmarks.
  final TypographyAssetLibrary assets;

  /// Every stored style.
  Map<ProfileTitleStyleKey, ProfileTitleStyle> get styles;

  /// The style stored for exactly [key], or null.
  ProfileTitleStyle? stored(ProfileTitleStyleKey key) => styles[key];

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

  /// The styled titles that draw with asset [id].
  List<ProfileTitleStyleKey> keysUsing(String id) => [
    for (final MapEntry(:key, :value) in styles.entries)
      if (value.assetIds.contains(id)) key,
  ];

  /// The names of the titles that draw with asset [id], for the Remove
  /// confirmation (the entities' current names where known).
  Future<List<String>> titlesUsing(String id) async => [
    for (final key in keysUsing(id)) key.toString(),
  ];

  /// Removes asset [id] at the listener's request: every style using it
  /// stops (an imported font gives way to the default face, a wordmark to
  /// the letters), then its row and file go.
  Future<void> removeAsset(String id) async {
    for (final key in keysUsing(id)) {
      final style = stored(key)!.withoutAsset(id);
      if (style.isDefault && key.kind != ProfileTitleEntityKind.albumEdition) {
        await remove(key);
      } else {
        await save(key, style);
      }
    }
    await assets.remove(id);
  }

  /// Starts reading the files of every asset a stored style uses, so the
  /// fonts in use are registered at start.
  void prepareAssetsInUse() {
    for (final style in styles.values) {
      for (final id in style.assetIds) {
        assets.prepare(id);
      }
    }
  }

  @override
  void dispose() {
    assets.removeListener(notifyListeners);
    super.dispose();
  }
}

/// Title styles for tests and previews: nothing is written to the
/// database, preferences or files.
class InMemoryProfileTitleStyleRepository extends ProfileTitleStyleRepository {
  InMemoryProfileTitleStyleRepository([
    Map<ProfileTitleStyleKey, ProfileTitleStyle> initial = const {},
    TypographyAssetLibrary? assets,
  ]) : _styles = Map.of(initial),
       super(
         assets ??
             TypographyAssetLibrary.inMemory(InMemoryTypographyAssetStore()),
       );

  final Map<ProfileTitleStyleKey, ProfileTitleStyle> _styles;

  @override
  Map<ProfileTitleStyleKey, ProfileTitleStyle> get styles =>
      Map.unmodifiable(_styles);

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

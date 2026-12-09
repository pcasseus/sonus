import 'package:flutter/foundation.dart';

/// Which face draws a profile title's letters.
enum ProfileTitleSource {
  /// The theme's Display face, as every profile has today.
  sonusDefault('default'),

  /// A bundled family of the Sonus font catalog, named by [ProfileTitleStyle.family].
  bundledFamily('bundled_family'),

  /// A TTF/OTF font the listener imported (and confirmed they may use),
  /// named by [ProfileTitleStyle.fontAssetId]. Drawn once it is loaded;
  /// until then, or when its file is missing, the default title is drawn.
  importedFont('imported_font');

  const ProfileTitleSource(this.storageName);

  /// The stable name in stored JSON.
  final String storageName;

  static ProfileTitleSource? fromStorage(Object? name) {
    for (final source in values) {
      if (source.storageName == name) return source;
    }
    return null;
  }
}

/// Where a title sits on its line; null in a style follows the surface.
enum ProfileTitleAlignment {
  start('start'),
  center('center'),
  end('end');

  const ProfileTitleAlignment(this.storageName);
  final String storageName;

  static ProfileTitleAlignment? fromStorage(Object? name) {
    for (final value in values) {
      if (value.storageName == name) return value;
    }
    return null;
  }
}

/// How a title's letters are cased on screen. The accessible name always
/// stays the stored, plain title.
enum ProfileTitleCase {
  /// Exactly as the title is stored.
  asTyped('as_typed'),
  upper('upper'),
  lower('lower'),

  /// The first letter of each word in capitals, the rest as stored (so
  /// "McRae" stays "McRae").
  title('title');

  const ProfileTitleCase(this.storageName);
  final String storageName;

  /// [text] in this case.
  String apply(String text) => switch (this) {
    ProfileTitleCase.asTyped => text,
    ProfileTitleCase.upper => text.toUpperCase(),
    ProfileTitleCase.lower => text.toLowerCase(),
    ProfileTitleCase.title => text.replaceAllMapped(
      RegExp(r'(^|\s)(\S)'),
      (match) => '${match[1]}${match[2]!.toUpperCase()}',
    ),
  };

  static ProfileTitleCase? fromStorage(Object? name) {
    for (final value in values) {
      if (value.storageName == name) return value;
    }
    return null;
  }
}

/// How one artist name, release title or song title is drawn on its
/// profile hero (and nowhere else). Every field left null follows the
/// surface's own default, so [ProfileTitleStyle.sonusDefault] draws the
/// title exactly as Sonus always has.
///
/// A style may also carry a PNG wordmark ([wordmarkAssetId]): it is drawn
/// instead of the letters only while the title is exactly the one it was
/// made for; otherwise the face ([source]) draws the title.
///
/// Values are bounded on construction, so a stored or decoded style can
/// never ask for a size, spacing or weight outside the editor's range.
@immutable
class ProfileTitleStyle {
  ProfileTitleStyle({
    this.source = ProfileTitleSource.sonusDefault,
    String? family,
    String? fontAssetId,
    String? wordmarkAssetId,
    double sizeScale = 1,
    this.weight,
    this.alignment,
    double? letterSpacing,
    this.letterCase,
    int? colorValue,
  }) : family = source == ProfileTitleSource.bundledFamily ? family : null,
       fontAssetId = source == ProfileTitleSource.importedFont
           ? fontAssetId
           : null,
       wordmarkAssetId = wordmarkAssetId == null || wordmarkAssetId.isEmpty
           ? null
           : wordmarkAssetId,
       sizeScale = _bounded(sizeScale, minSizeScale, maxSizeScale, 1),
       letterSpacing = letterSpacing == null
           ? null
           : _bounded(letterSpacing, minLetterSpacing, maxLetterSpacing, 0),
       colorValue = colorValue == null ? null : colorValue | 0xFF000000;

  /// No custom typography: the surface's default title.
  static final ProfileTitleStyle sonusDefault = ProfileTitleStyle();

  /// The size multiplier's range, relative to the surface's own title size.
  static const double minSizeScale = 0.8;
  static const double maxSizeScale = 1.3;

  /// Letter spacing range, as a share of the font size (em).
  static const double minLetterSpacing = -0.05;
  static const double maxLetterSpacing = 0.3;

  final ProfileTitleSource source;

  /// The bundled catalog family, for [ProfileTitleSource.bundledFamily].
  final String? family;

  /// The imported font, for [ProfileTitleSource.importedFont].
  final String? fontAssetId;

  /// A PNG wordmark drawn instead of the letters while the title matches
  /// the one it was made for; null for none.
  final String? wordmarkAssetId;

  /// The title size as a share of the surface's default size.
  final double sizeScale;

  /// A CSS-style weight (100 to 900); null keeps the surface's weight.
  /// Drawn at the nearest weight the family really has.
  final int? weight;

  final ProfileTitleAlignment? alignment;

  /// Extra space between letters as a share of the font size (em); null
  /// keeps the surface's spacing.
  final double? letterSpacing;

  /// Null follows the surface (the theme's display case on the profile
  /// heroes, as typed on Song Stats).
  final ProfileTitleCase? letterCase;

  /// An opaque ARGB colour; null uses the theme's title colour. Drawn only
  /// where it keeps [minimumContrast] against the ground, otherwise the
  /// theme's colour is used.
  final int? colorValue;

  /// The WCAG ratio a custom colour must keep against its ground.
  static const double minimumContrast = 4.5;

  /// Whether this style changes nothing: the surface's default title.
  bool get isDefault =>
      source == ProfileTitleSource.sonusDefault &&
      wordmarkAssetId == null &&
      sizeScale == 1 &&
      weight == null &&
      alignment == null &&
      letterSpacing == null &&
      letterCase == null &&
      colorValue == null;

  ProfileTitleStyle copyWith({
    ProfileTitleSource? source,
    ValueGetter<String?>? family,
    ValueGetter<String?>? fontAssetId,
    ValueGetter<String?>? wordmarkAssetId,
    double? sizeScale,
    ValueGetter<int?>? weight,
    ValueGetter<ProfileTitleAlignment?>? alignment,
    ValueGetter<double?>? letterSpacing,
    ValueGetter<ProfileTitleCase?>? letterCase,
    ValueGetter<int?>? colorValue,
  }) {
    return ProfileTitleStyle(
      source: source ?? this.source,
      family: family == null ? this.family : family(),
      fontAssetId: fontAssetId == null ? this.fontAssetId : fontAssetId(),
      wordmarkAssetId: wordmarkAssetId == null
          ? this.wordmarkAssetId
          : wordmarkAssetId(),
      sizeScale: sizeScale ?? this.sizeScale,
      weight: weight == null ? this.weight : weight(),
      alignment: alignment == null ? this.alignment : alignment(),
      letterSpacing: letterSpacing == null
          ? this.letterSpacing
          : letterSpacing(),
      letterCase: letterCase == null ? this.letterCase : letterCase(),
      colorValue: colorValue == null ? this.colorValue : colorValue(),
    );
  }

  /// The asset ids this style draws with (its imported font, its
  /// wordmark).
  Set<String> get assetIds => {?fontAssetId, ?wordmarkAssetId};

  /// This style without any use of asset [id]: an imported font gives way
  /// to the default face, a wordmark to the letters.
  ProfileTitleStyle withoutAsset(String id) => ProfileTitleStyle(
    source: fontAssetId == id ? ProfileTitleSource.sonusDefault : source,
    family: family,
    fontAssetId: fontAssetId == id ? null : fontAssetId,
    wordmarkAssetId: wordmarkAssetId == id ? null : wordmarkAssetId,
    sizeScale: sizeScale,
    weight: weight,
    alignment: alignment,
    letterSpacing: letterSpacing,
    letterCase: letterCase,
    colorValue: colorValue,
  );

  /// This style with its asset ids renamed by [ids] (a restore that found
  /// the same file already here under another id).
  ProfileTitleStyle withAssetIds(Map<String, String> ids) => copyWith(
    fontAssetId: () => ids[fontAssetId] ?? fontAssetId,
    wordmarkAssetId: () => ids[wordmarkAssetId] ?? wordmarkAssetId,
  );

  /// Version of [toJson]'s shape.
  static const int jsonVersion = 1;

  /// The stored form, for the persistence layer. Fields that follow the
  /// surface are left out.
  Map<String, Object?> toJson() => {
    'v': jsonVersion,
    'source': source.storageName,
    if (family != null) 'family': family,
    if (fontAssetId != null) 'fontAssetId': fontAssetId,
    if (wordmarkAssetId != null) 'wordmarkAssetId': wordmarkAssetId,
    if (sizeScale != 1) 'sizeScale': sizeScale,
    if (weight != null) 'weight': weight,
    if (alignment != null) 'alignment': alignment!.storageName,
    if (letterSpacing != null) 'letterSpacing': letterSpacing,
    if (letterCase != null) 'case': letterCase!.storageName,
    if (colorValue != null) 'color': colorValue,
  };

  /// Reads [json] leniently: an unknown or malformed field follows the
  /// surface, an unknown source (or a font source without its font) draws
  /// the default, out-of-range numbers are bounded, and nothing throws. A
  /// newer version's extra fields are ignored.
  static ProfileTitleStyle fromJson(Map<String, Object?> json) {
    final source =
        ProfileTitleSource.fromStorage(json['source']) ??
        ProfileTitleSource.sonusDefault;
    final family = json['family'];
    if (source == ProfileTitleSource.bundledFamily &&
        (family is! String || family.trim().isEmpty)) {
      return sonusDefault;
    }
    final fontAssetId = json['fontAssetId'];
    if (source == ProfileTitleSource.importedFont &&
        (fontAssetId is! String || fontAssetId.isEmpty)) {
      return sonusDefault;
    }
    final weight = json['weight'];
    final color = json['color'];
    final wordmark = json['wordmarkAssetId'];
    return ProfileTitleStyle(
      source: source,
      family: family is String ? family : null,
      fontAssetId: fontAssetId is String ? fontAssetId : null,
      wordmarkAssetId: wordmark is String ? wordmark : null,
      sizeScale: _number(json['sizeScale']) ?? 1,
      weight: weight is int && weight >= 100 && weight <= 900
          ? (weight / 100).round() * 100
          : null,
      alignment: ProfileTitleAlignment.fromStorage(json['alignment']),
      letterSpacing: _number(json['letterSpacing']),
      letterCase: ProfileTitleCase.fromStorage(json['case']),
      colorValue: color is int && color >= 0 && color <= 0xFFFFFFFF
          ? color
          : null,
    );
  }

  static double? _number(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  static double _bounded(double value, double min, double max, double nan) {
    if (value.isNaN) return nan;
    // Kept to two decimals, so a stored value reads back identical.
    final rounded = (value.clamp(min, max) * 100).roundToDouble() / 100;
    return rounded;
  }

  @override
  bool operator ==(Object other) =>
      other is ProfileTitleStyle &&
      other.source == source &&
      other.family == family &&
      other.fontAssetId == fontAssetId &&
      other.wordmarkAssetId == wordmarkAssetId &&
      other.sizeScale == sizeScale &&
      other.weight == weight &&
      other.alignment == alignment &&
      other.letterSpacing == letterSpacing &&
      other.letterCase == letterCase &&
      other.colorValue == colorValue;

  @override
  int get hashCode => Object.hash(
    source,
    family,
    fontAssetId,
    wordmarkAssetId,
    sizeScale,
    weight,
    alignment,
    letterSpacing,
    letterCase,
    colorValue,
  );

  @override
  String toString() => 'ProfileTitleStyle(${toJson()})';
}

/// The kinds of entity whose title can be styled, with their stable
/// storage names.
enum ProfileTitleEntityKind {
  artist('artist'),
  album('album'),
  albumEdition('album_edition'),
  song('song');

  const ProfileTitleEntityKind(this.storageName);
  final String storageName;

  static ProfileTitleEntityKind? fromStorage(Object? name) {
    for (final value in values) {
      if (value.storageName == name) return value;
    }
    return null;
  }
}

/// Where one stored style lives: an entity kind and its permanent id (ids
/// survive renames, so a style does too).
@immutable
class ProfileTitleStyleKey {
  const ProfileTitleStyleKey(this.kind, this.id);

  const ProfileTitleStyleKey.artist(String artistId)
    : this(ProfileTitleEntityKind.artist, artistId);
  const ProfileTitleStyleKey.album(String albumId)
    : this(ProfileTitleEntityKind.album, albumId);
  const ProfileTitleStyleKey.albumEdition(String editionId)
    : this(ProfileTitleEntityKind.albumEdition, editionId);
  const ProfileTitleStyleKey.song(String songId)
    : this(ProfileTitleEntityKind.song, songId);

  final ProfileTitleEntityKind kind;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is ProfileTitleStyleKey && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => '${kind.storageName}:$id';
}

/// The title a profile hero shows, and so which stored styles may draw it.
@immutable
sealed class ProfileTitleTarget {
  const ProfileTitleTarget();

  const factory ProfileTitleTarget.artist(String artistId) =
      ArtistProfileTitleTarget;
  const factory ProfileTitleTarget.release(
    String albumId, {
    String? editionId,
  }) = ReleaseProfileTitleTarget;
  const factory ProfileTitleTarget.song(String songId) = SongProfileTitleTarget;

  /// The stored styles that may draw this title, most specific first.
  List<ProfileTitleStyleKey> get lookupKeys;
}

final class ArtistProfileTitleTarget extends ProfileTitleTarget {
  const ArtistProfileTitleTarget(this.artistId);
  final String artistId;

  @override
  List<ProfileTitleStyleKey> get lookupKeys => [
    ProfileTitleStyleKey.artist(artistId),
  ];

  @override
  bool operator ==(Object other) =>
      other is ArtistProfileTitleTarget && other.artistId == artistId;

  @override
  int get hashCode => artistId.hashCode;
}

/// A release title, as shown for one of its editions: the edition's own
/// style first, then the release's.
final class ReleaseProfileTitleTarget extends ProfileTitleTarget {
  const ReleaseProfileTitleTarget(this.albumId, {this.editionId});
  final String albumId;
  final String? editionId;

  @override
  List<ProfileTitleStyleKey> get lookupKeys => [
    if (editionId case final edition?)
      ProfileTitleStyleKey.albumEdition(edition),
    ProfileTitleStyleKey.album(albumId),
  ];

  @override
  bool operator ==(Object other) =>
      other is ReleaseProfileTitleTarget &&
      other.albumId == albumId &&
      other.editionId == editionId;

  @override
  int get hashCode => Object.hash(albumId, editionId);
}

final class SongProfileTitleTarget extends ProfileTitleTarget {
  const SongProfileTitleTarget(this.songId);
  final String songId;

  @override
  List<ProfileTitleStyleKey> get lookupKeys => [
    ProfileTitleStyleKey.song(songId),
  ];

  @override
  bool operator ==(Object other) =>
      other is SongProfileTitleTarget && other.songId == songId;

  @override
  int get hashCode => songId.hashCode;
}

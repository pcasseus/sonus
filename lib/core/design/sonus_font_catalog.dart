import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'sonus_type_roles.dart';

part 'sonus_font_catalog_data.dart';

/// The broad shape of a family (from its Google Fonts category).
enum SonusFontCategory {
  serif('Serif'),
  sans('Sans'),
  display('Display'),
  mono('Mono'),
  handwritten('Handwritten');

  const SonusFontCategory(this.label);
  final String label;
}

/// Mood tags, for search and filtering in the font picker.
enum SonusFontAesthetic {
  editorial('Editorial'),
  luxury('Luxury'),
  cinematic('Cinematic'),
  bold('Bold'),
  condensed('Condensed'),
  retro('Retro'),
  y2k('Y2K'),
  futuristic('Futuristic'),
  geometric('Geometric'),
  handwritten('Handwritten'),
  script('Script'),
  playful('Playful'),
  minimalist('Minimalist'),
  experimental('Experimental');

  const SonusFontAesthetic(this.label);
  final String label;
}

/// How small a family may be set before it stops being readable (TY-08).
enum SonusFontReadability {
  /// Body text and interface sizes: the only class the Interface role
  /// accepts.
  text('Text-safe', 11),

  /// Headlines and titles from 18 sp.
  display('Display', 18),

  /// Short words at large sizes only.
  showpiece('Showpiece', 28);

  const SonusFontReadability(this.label, this.minimumSize);
  final String label;
  final double minimumSize;
}

enum SonusFontLicence {
  ofl11('SIL Open Font License 1.1'),
  apache2('Apache License 2.0');

  const SonusFontLicence(this.label);
  final String label;
}

/// Writing systems a family covers. Characters outside them fall back,
/// glyph by glyph, to the platform font.
enum SonusFontScript { latin, latinExtended, cyrillic, greek, vietnamese }

enum SonusFontDelivery {
  /// In the app: drawn offline, always available.
  bundled,

  /// Catalog data only (a later bundled addition or download pack). Never
  /// offered as a choice and never drawn; a stored choice of one waits.
  catalogOnly,
}

/// The weights a family's files really have, so styles never ask for a
/// weight the font would have to fake.
@immutable
class SonusFontWeights {
  /// A variable font with a weight axis from [min] to [max].
  const SonusFontWeights.variable(this.min, this.max) : fixed = const [];

  /// Static files, one per weight.
  const SonusFontWeights.fixed(this.fixed) : min = 0, max = 0;

  final int min;
  final int max;
  final List<int> fixed;

  bool get isVariable => fixed.isEmpty;

  /// The heaviest weight available.
  int get heaviest => isVariable ? max : fixed.last;

  /// [weight] moved to the nearest weight the family has.
  FontWeight clamp(FontWeight weight) {
    final value = weight.value;
    final int nearest;
    if (isVariable) {
      nearest = value.clamp(min, max);
    } else {
      nearest = fixed.reduce(
        (a, b) => (a - value).abs() <= (b - value).abs() ? a : b,
      );
    }
    return _weightOf(nearest);
  }

  static FontWeight _weightOf(int value) {
    final index = ((value / 100).round() - 1).clamp(0, 8);
    return FontWeight.values[index];
  }
}

/// One family of the curated Expression typography catalog (TY-03).
@immutable
class SonusFontFamily {
  const SonusFontFamily({
    required this.family,
    required this.category,
    required this.roles,
    required this.aesthetics,
    required this.readability,
    required this.weights,
    required this.scripts,
    required this.licence,
    required this.designer,
    required this.character,
    this.reservedNames = const [],
    this.licenceAsset,
    this.accessible = false,
    this.labelSizeAdjust = 1,
    this.delivery = SonusFontDelivery.bundled,
  });

  /// The family name, as registered in pubspec.yaml when bundled.
  final String family;
  final SonusFontCategory category;

  /// The roles the family was curated for.
  final Set<SonusTypeRole> roles;
  final Set<SonusFontAesthetic> aesthetics;
  final SonusFontReadability readability;
  final SonusFontWeights weights;
  final Set<SonusFontScript> scripts;
  final SonusFontLicence licence;

  /// OFL Reserved Font Names: a modified copy must not use them. Bundled
  /// files are unmodified (assets/fonts/SOURCES.md).
  final List<String> reservedNames;
  final String designer;
  final String character;

  /// The licence text in the app's assets (bundled families).
  final String? licenceAsset;

  /// Designed for legibility.
  final bool accessible;

  /// Condensed faces read small at label sizes: the Accent style scales
  /// them by this factor (B3 S1: Bebas Neue needs about +3 sp at 12 sp).
  final double labelSizeAdjust;
  final SonusFontDelivery delivery;

  bool get isBundled => delivery == SonusFontDelivery.bundled;

  /// Whether the family may fill [role]. Interface accepts text-safe
  /// families only (TY-08). Display also accepts any text-safe family.
  /// Editorial is drawn only at heading sizes (section headings and chart
  /// ranks, from about 22 sp), so it also accepts text-safe faces and
  /// display faces (readable from 18 sp), never showpiece faces. Accent
  /// takes the families curated for it.
  bool suits(SonusTypeRole role) => switch (role) {
    SonusTypeRole.interface =>
      readability == SonusFontReadability.text &&
          roles.contains(SonusTypeRole.interface),
    SonusTypeRole.display =>
      roles.contains(role) || readability == SonusFontReadability.text,
    SonusTypeRole.editorial =>
      roles.contains(role) || readability != SonusFontReadability.showpiece,
    SonusTypeRole.accent => roles.contains(role),
  };

  @override
  String toString() => 'SonusFontFamily($family)';
}

/// The 60-family catalog (TY-03): 32 bundled (Fraunces, from App Update
/// 1.4, and the 31 launch families), 28 kept as data for later packs. No
/// family is ever downloaded at run time.
abstract final class SonusFontCatalog {
  static const List<SonusFontFamily> all = _families;

  static final Map<String, SonusFontFamily> _byFamily = {
    for (final family in all) family.family: family,
  };

  /// The catalog entry for [family], or null for a family it does not hold
  /// (including the platform font, which has no entry).
  static SonusFontFamily? of(String family) => _byFamily[family];

  static final List<SonusFontFamily> bundled = [
    for (final family in all)
      if (family.isBundled) family,
  ];

  static final Set<String> bundledFamilies = {
    for (final family in bundled) family.family,
  };

  /// [style] with its weight moved to one its family really has, when the
  /// family is in the catalog; otherwise unchanged (the platform font and
  /// the historical presets keep exactly what they asked for).
  static TextStyle within(TextStyle style) {
    final family = style.fontFamily;
    final weights = family == null ? null : of(family)?.weights;
    if (weights == null) return style;
    return style.copyWith(
      fontWeight: weights.clamp(style.fontWeight ?? FontWeight.w400),
    );
  }

  /// The bundled families that may fill [role], in catalog order.
  static List<SonusFontFamily> choicesFor(SonusTypeRole role) => [
    for (final family in bundled)
      if (family.suits(role)) family,
  ];
}

import 'package:flutter/material.dart';

import 'sonus_theme_definition.dart';
import 'sonus_type_roles.dart';

/// The App Update 1.5 Expression token groups of the active theme:
/// family, surface, texture, lighting, atmosphere, resolved type roles and
/// the effective decorative motion. Screens read this instead of branching
/// on theme identity.
///
/// B2 adds the extension; no screen reads it yet, so nothing it holds can
/// change how an existing theme looks.
@immutable
class SonusThemeTreatment extends ThemeExtension<SonusThemeTreatment> {
  const SonusThemeTreatment({
    required this.family,
    required this.surface,
    required this.texture,
    required this.textureStrength,
    required this.lighting,
    required this.atmosphere,
    required this.typeRoles,
    required this.decorativeMotion,
    this.accentStyle = const TextStyle(),
    this.displayUppercase = false,
    this.expressive = false,
  });

  final SonusThemeFamily? family;
  final SonusSurfaceTreatment surface;
  final SonusTextureKind texture;

  /// 0 when no texture should show (decoration level, accessibility or
  /// low effects); otherwise the opacity to draw it at.
  final double textureStrength;

  /// [SonusLighting.none] when effects are limited.
  final SonusLighting lighting;

  final SonusAtmosphere? atmosphere;

  /// The family per role after the user's choices, availability and
  /// accessibility; null roles use the platform default.
  final SonusTypeRoles typeRoles;

  /// The motion to run: [SonusDecorativeMotion.none] unless the user opted
  /// in and neither Reduce motion nor low effects is on (TH-08).
  final SonusDecorativeMotion decorativeMotion;

  /// The Accent role's style: kickers, labels and badges (B3 S2). Accent's
  /// family (or Interface's when Accent has none), a label size scaled for
  /// condensed faces, and open tracking. Text drawn in it is written in
  /// capitals by the caller, never by the font alone.
  final TextStyle accentStyle;

  /// Display text (page titles, hero numbers) is set in capitals (B3-D6);
  /// screen readers still hear the original case ([SonusDisplayText]).
  final bool displayUppercase;

  /// Whether the theme declares an Expression treatment, so the backdrop,
  /// surfaces and texture are drawn by the Expression painters (B3 S3).
  /// False for themes still drawing their historical look.
  final bool expressive;

  static SonusThemeTreatment of(BuildContext context) =>
      Theme.of(context).extension<SonusThemeTreatment>()!;

  @override
  SonusThemeTreatment copyWith({
    SonusThemeFamily? family,
    SonusSurfaceTreatment? surface,
    SonusTextureKind? texture,
    double? textureStrength,
    SonusLighting? lighting,
    SonusAtmosphere? atmosphere,
    SonusTypeRoles? typeRoles,
    SonusDecorativeMotion? decorativeMotion,
    TextStyle? accentStyle,
    bool? displayUppercase,
    bool? expressive,
  }) {
    return SonusThemeTreatment(
      family: family ?? this.family,
      surface: surface ?? this.surface,
      texture: texture ?? this.texture,
      textureStrength: textureStrength ?? this.textureStrength,
      lighting: lighting ?? this.lighting,
      atmosphere: atmosphere ?? this.atmosphere,
      typeRoles: typeRoles ?? this.typeRoles,
      decorativeMotion: decorativeMotion ?? this.decorativeMotion,
      accentStyle: accentStyle ?? this.accentStyle,
      displayUppercase: displayUppercase ?? this.displayUppercase,
      expressive: expressive ?? this.expressive,
    );
  }

  /// Discrete tokens switch at the midpoint; only the strength blends.
  @override
  SonusThemeTreatment lerp(SonusThemeTreatment? other, double t) {
    if (other == null) return this;
    final near = t < 0.5 ? this : other;
    return near.copyWith(
      textureStrength:
          textureStrength + (other.textureStrength - textureStrength) * t,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SonusThemeTreatment &&
      other.family == family &&
      other.surface == surface &&
      other.texture == texture &&
      other.textureStrength == textureStrength &&
      other.lighting == lighting &&
      other.atmosphere == atmosphere &&
      other.typeRoles == typeRoles &&
      other.decorativeMotion == decorativeMotion &&
      other.accentStyle == accentStyle &&
      other.displayUppercase == displayUppercase &&
      other.expressive == expressive;

  @override
  int get hashCode => Object.hash(
    family,
    surface,
    texture,
    textureStrength,
    lighting,
    atmosphere,
    typeRoles,
    decorativeMotion,
    accentStyle,
    displayUppercase,
    expressive,
  );
}

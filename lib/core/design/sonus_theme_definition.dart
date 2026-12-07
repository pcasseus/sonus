import 'sonus_reactivity.dart';
import 'package:flutter/material.dart';

import 'sonus_theme_id.dart';
import 'sonus_type_roles.dart';

/// Raw colours of one theme. Screens never read these directly; the theme
/// factory maps them onto [ColorScheme] roles and semantic tokens.
@immutable
class SonusPalette {
  const SonusPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.raisedSurface,
    required this.neutral,
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.text,
    required this.secondaryText,
    required this.divider,
    required this.error,
    required this.chartUp,
    required this.chartDown,
  });

  final Brightness brightness;

  /// Page background.
  final Color background;

  /// Cards and grouped content.
  final Color surface;

  /// Raised elements such as the mini-player and selected tiles.
  final Color raisedSurface;

  /// Muted structural colour (e.g. Concrete & Spray's concrete gray). Used
  /// for inactive tracks and placeholders, never for text.
  final Color neutral;

  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color text;
  final Color secondaryText;
  final Color divider;
  final Color error;

  /// Chart movement colours. Always paired with an icon or label, so
  /// movement is never conveyed by colour alone.
  final Color chartUp;
  final Color chartDown;
}

/// The decorative vocabulary a theme draws with.
enum SonusMotif {
  /// Concrete & Spray: restrained spray marks with a short drip.
  spray,

  /// Kickflip: sticker edges and tape.
  sticker,

  /// After Hours: thin light trails.
  lightTrail,

  /// Y2K Replay: chrome-like gradient bars.
  chrome,

  /// Neon Mixtape: neon outlines.
  neon,

  /// 2017 Haze: soft atmospheric blur.
  haze,

  /// Monochrome: solid geometric blocks.
  geometric,

  /// Daylight: fine editorial rules.
  editorial,

  /// Evergreen: organic curves.
  organic,

  /// Sonus Signal: one clean signal stroke, no ornament.
  signal,
}

/// The gallery family a theme belongs to (App Update 1.5 Expression,
/// TH-01). Families organise themes; they never limit how many exist.
enum SonusThemeFamily {
  editorial('Editorial & Luxury'),
  electric('Electric & Pop'),
  atmospheric('Atmospheric & Cinematic'),
  minimal('Minimal & Modern'),
  retro('Retro & Experimental'),
  street('Street & Culture');

  const SonusThemeFamily(this.label);
  final String label;
}

/// How a theme's raised surfaces are made (Expression token group).
enum SonusSurfaceTreatment { flat, glass, paper, metal, satin, matte }

/// A theme's procedural surface texture (no image assets).
enum SonusTextureKind {
  none,
  grain,
  halftone,
  scanlines,
  paperFibre,
  grid,
  starfield,
  brushed,
  tapeStripes,
}

/// A theme's lighting over its backgrounds.
enum SonusLighting {
  none,
  topGlow,
  spotlight,
  vignette,
  neonBloom,
  sunset,
  rimLight,
}

/// Optional decorative motion. Opt-in, and always off under Reduce motion
/// and low-effects mode (TH-08).
enum SonusDecorativeMotion {
  none,
  highlightShimmer,
  beatPulse,
  atmosphereDrift,
}

/// Two colours a theme's background atmosphere is built from. Never used
/// on artwork-owned surfaces (TH-09).
@immutable
class SonusAtmosphere {
  const SonusAtmosphere({required this.primary, required this.secondary});

  final Color primary;
  final Color secondary;

  @override
  bool operator ==(Object other) =>
      other is SonusAtmosphere &&
      other.primary == primary &&
      other.secondary == secondary;

  @override
  int get hashCode => Object.hash(primary, secondary);
}

/// Playback progress treatments (Revision 9, section 11). Every style is a
/// visual treatment over the same linear seek contract; SN-48E renders them.
enum SonusProgressStyle {
  sprayWave,
  tapeStrip,
  frequencyBars,
  softWave,
  chromeLinear,
  minimalLinear,
}

/// Everything that makes one theme distinct. All themes share the same
/// screens; nothing here may change features, data or navigation.
@immutable
class SonusThemeDefinition {
  const SonusThemeDefinition({
    required this.id,
    required this.identity,
    required this.palette,
    required this.motif,
    required this.progressStyle,
    required this.cardRadius,
    required this.artworkRadius,
    required this.hasTexture,
    required this.motionCurve,
    this.reactivityDefault = SonusReactivityMode.ambient,
    this.controlRadius = 12,
    this.surfaceStyle = SonusSurfaceStyle.glass,
    this.family,
    this.surfaceTreatment,
    this.texture,
    this.lighting = SonusLighting.none,
    this.atmosphere,
    this.typeRoles = SonusTypeRoles.none,
    this.displayUppercase = false,
    this.decorativeMotion = SonusDecorativeMotion.none,
  });

  final SonusThemeId id;

  /// One line describing the theme, shown in Appearance Settings.
  final String identity;
  final SonusPalette palette;
  final SonusMotif motif;
  final SonusProgressStyle progressStyle;
  final double cardRadius;
  final double artworkRadius;

  /// Whether Standard and Expressive decoration add a faint surface texture.
  final bool hasTexture;

  /// The easing that gives the theme its motion character.
  final Curve motionCurve;

  /// How much artwork colours this theme by default (Themes 2.0 T1). Every
  /// theme is [SonusReactivityMode.ambient] today, which is how Sonus
  /// already behaves.
  final SonusReactivityMode reactivityDefault;

  /// Corner radius of buttons, chips and small controls (12 everywhere,
  /// as before; a theme's personality may change it later).
  final double controlRadius;

  /// How raised surfaces are drawn (glass everywhere, as before).
  final SonusSurfaceStyle surfaceStyle;

  // App Update 1.5 Expression token groups. Every default reproduces the
  // themes as they were before (B2-D0); screens read them through
  // SonusThemeTreatment.

  /// The gallery family; null only for themes not yet placed.
  final SonusThemeFamily? family;

  /// The surface treatment; null follows [surfaceStyle].
  final SonusSurfaceTreatment? surfaceTreatment;

  /// The texture kind; null follows [hasTexture] (the historical grain).
  final SonusTextureKind? texture;

  final SonusLighting lighting;
  final SonusAtmosphere? atmosphere;

  /// The theme's default font per role; [SonusTypeRoles.none] keeps the
  /// typography preset exactly as before.
  final SonusTypeRoles typeRoles;

  /// Display text in capitals (B3-D6); the original case stays the
  /// accessible label.
  final bool displayUppercase;

  /// The decorative motion the theme offers when the user opts in.
  final SonusDecorativeMotion decorativeMotion;

  SonusSurfaceTreatment get effectiveSurface =>
      surfaceTreatment ??
      (surfaceStyle == SonusSurfaceStyle.glass
          ? SonusSurfaceTreatment.glass
          : SonusSurfaceTreatment.flat);

  /// Whether this theme declares an Expression treatment (an explicit
  /// surface treatment). Such themes are drawn by the Expression painters;
  /// the others keep their historical look (B3 S3).
  bool get isExpressive => surfaceTreatment != null;

  SonusTextureKind get effectiveTexture =>
      texture ?? (hasTexture ? SonusTextureKind.grain : SonusTextureKind.none);
}

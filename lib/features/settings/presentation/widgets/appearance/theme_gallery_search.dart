import '../../../../../core/design/sonus_theme_catalog.dart';
import '../../../../../core/design/sonus_theme_definition.dart';
import '../../../../../core/design/sonus_theme_id.dart';

/// Words people use for a theme's look, for gallery search (B3 S5).
abstract final class SonusThemeWords {
  static String surface(SonusSurfaceTreatment value) => switch (value) {
    SonusSurfaceTreatment.flat => 'Flat',
    SonusSurfaceTreatment.glass => 'Glass',
    SonusSurfaceTreatment.paper => 'Paper',
    SonusSurfaceTreatment.metal => 'Metal',
    SonusSurfaceTreatment.satin => 'Satin',
    SonusSurfaceTreatment.matte => 'Matte',
  };

  static String? texture(SonusTextureKind value) => switch (value) {
    SonusTextureKind.none => null,
    SonusTextureKind.grain => 'Grain',
    SonusTextureKind.halftone => 'Halftone',
    SonusTextureKind.scanlines => 'Scanlines',
    SonusTextureKind.paperFibre => 'Paper fibre',
    SonusTextureKind.grid => 'Grid',
    SonusTextureKind.starfield => 'Starfield',
    SonusTextureKind.brushed => 'Brushed metal',
    SonusTextureKind.tapeStripes => 'Tape stripes',
  };

  static String? lighting(SonusLighting value) => switch (value) {
    SonusLighting.none => null,
    SonusLighting.topGlow => 'Top glow',
    SonusLighting.spotlight => 'Spotlight',
    SonusLighting.vignette => 'Vignette',
    SonusLighting.neonBloom => 'Neon bloom',
    SonusLighting.sunset => 'Sunset',
    SonusLighting.rimLight => 'Rim light',
  };

  static String decoration(SonusMotif value) => switch (value) {
    SonusMotif.spray => 'Spray paint',
    SonusMotif.sticker => 'Stickers',
    SonusMotif.lightTrail => 'Light trails',
    SonusMotif.chrome => 'Chrome',
    SonusMotif.neon => 'Neon',
    SonusMotif.haze => 'Haze',
    SonusMotif.geometric => 'Geometric',
    SonusMotif.editorial => 'Editorial rules',
    SonusMotif.organic => 'Organic',
    SonusMotif.signal => 'Signal stroke',
  };

  /// The look words of [definition], in display order.
  static List<String> lookOf(SonusThemeDefinition definition) => [
    surface(definition.effectiveSurface),
    ?texture(definition.effectiveTexture),
    ?lighting(definition.lighting),
    decoration(definition.motif),
    if (definition.decorativeMotion != SonusDecorativeMotion.none) 'Motion',
    if (definition.palette.brightness.name == 'light') 'Light',
  ];
}

/// One theme that matches a gallery search, and why.
class SonusThemeMatch {
  const SonusThemeMatch(this.id, this.reason);

  final SonusThemeId id;

  /// Why it matched, shown under the tile ("Family: Electric & Pop"); null
  /// when the name itself matched, which needs no explanation.
  final String? reason;
}

/// Searches the themes by name, family, mood words (the identity line),
/// look (surface, texture, lighting, decoration) and fonts.
abstract final class SonusThemeSearch {
  static List<SonusThemeMatch> search(
    String query, {
    SonusThemeFamily? family,
    List<SonusThemeId> themes = SonusThemeId.values,
  }) {
    final q = query.trim().toLowerCase();
    final out = <SonusThemeMatch>[];
    for (final id in themes) {
      final definition = SonusThemeCatalog.of(id);
      if (family != null && definition.family != family) continue;
      if (q.isEmpty) {
        out.add(SonusThemeMatch(id, null));
        continue;
      }
      final reason = _reason(q, id, definition);
      if (reason != null) {
        out.add(SonusThemeMatch(id, reason == _byName ? null : reason));
      }
    }
    return out;
  }

  static const _byName = '';

  /// Why [id] matches [q]: [_byName] for its name, null for no match.
  static String? _reason(
    String q,
    SonusThemeId id,
    SonusThemeDefinition definition,
  ) {
    bool has(String text) => text.toLowerCase().contains(q);
    if (has(id.label)) return _byName;
    final familyLabel = definition.family?.label;
    if (familyLabel != null && has(familyLabel)) {
      return 'Family: $familyLabel';
    }
    for (final word in definition.identity.split(RegExp(r'[\s,.:;]+'))) {
      if (word.length > 2 && has(word)) return 'Mood: $word';
    }
    for (final look in SonusThemeWords.lookOf(definition)) {
      if (has(look)) return 'Look: $look';
    }
    final roles = definition.typeRoles;
    for (final face in [
      roles.display,
      roles.editorial,
      roles.interface,
      roles.accent,
    ].nonNulls) {
      if (has(face)) return 'Font: $face';
    }
    return null;
  }
}

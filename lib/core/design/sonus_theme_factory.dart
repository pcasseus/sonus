import 'package:flutter/material.dart';

import 'sonus_contrast.dart';
import 'sonus_font_catalog.dart';
import 'sonus_reactivity.dart';
import 'sonus_theme_catalog.dart';
import 'sonus_theme_definition.dart';
import 'sonus_theme_id.dart';
import 'sonus_theme_treatment.dart';
import 'sonus_tokens.dart';
import 'sonus_type_roles.dart';
import 'sonus_typography.dart';
import 'widgets/sonus_theme_backdrop.dart';

/// The fully resolved inputs of one rendered theme.
///
/// [highContrast] and [reduceMotion] are effective values: the user's
/// in-app choices already combined with the device's accessibility signals.
@immutable
class SonusAppearanceSpec {
  const SonusAppearanceSpec({
    this.themeId = SonusThemeId.defaultTheme,
    this.typography = SonusTypographyPreset.defaultPreset,
    this.decoration = SonusDecorationIntensity.standard,
    this.highContrast = false,
    this.reduceMotion = false,
    this.lowEffects = false,
    this.reactivity,
    this.boldText = false,
    this.decorativeMotion = false,
    this.roleFonts = SonusTypeRoles.none,
  });

  final SonusThemeId themeId;
  final SonusTypographyPreset typography;
  final SonusDecorationIntensity decoration;
  final bool highContrast;
  final bool reduceMotion;
  final bool lowEffects;

  /// The artwork reactivity the user chose (Themes 2.0 T1); null follows
  /// the theme's default. Clamped by accessibility in the tokens.
  final SonusReactivityMode? reactivity;

  /// Heavier text weights (the user's Bold text or the device's bold
  /// text). Typography only: never changes colours or decoration.
  final bool boldText;

  /// The user opted in to the theme's decorative motion (App Update 1.5,
  /// TH-08). Still off under Reduce motion and low effects.
  final bool decorativeMotion;

  /// The user's global font per role (TY-02); empty keeps theme defaults.
  final SonusTypeRoles roleFonts;

  /// The gallery's preview stages a theme with its customisation (B3 S5).
  SonusAppearanceSpec copyWith({
    SonusThemeId? themeId,
    SonusDecorationIntensity? decoration,
    bool? decorativeMotion,
    SonusTypeRoles? roleFonts,
  }) {
    return SonusAppearanceSpec(
      themeId: themeId ?? this.themeId,
      typography: typography,
      decoration: decoration ?? this.decoration,
      highContrast: highContrast,
      reduceMotion: reduceMotion,
      lowEffects: lowEffects,
      reactivity: reactivity,
      boldText: boldText,
      decorativeMotion: decorativeMotion ?? this.decorativeMotion,
      roleFonts: roleFonts ?? this.roleFonts,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SonusAppearanceSpec &&
        other.themeId == themeId &&
        other.typography == typography &&
        other.decoration == decoration &&
        other.highContrast == highContrast &&
        other.reduceMotion == reduceMotion &&
        other.lowEffects == lowEffects &&
        other.reactivity == reactivity &&
        other.boldText == boldText &&
        other.decorativeMotion == decorativeMotion &&
        other.roleFonts == roleFonts;
  }

  @override
  int get hashCode => Object.hash(
    themeId,
    typography,
    decoration,
    highContrast,
    reduceMotion,
    lowEffects,
    reactivity,
    boldText,
    decorativeMotion,
    roleFonts,
  );
}

/// Builds Material [ThemeData] plus Sonus extensions from a spec.
///
/// This is the only place theme definitions are interpreted, so screens
/// never branch on theme names.
abstract final class SonusThemeFactory {
  // The input domain is finite (a few hundred specs), so the cache is
  // naturally bounded.
  static final Map<SonusAppearanceSpec, ThemeData> _cache = {};

  static ThemeData build(SonusAppearanceSpec spec) {
    return _cache.putIfAbsent(spec, () => _build(spec));
  }

  static ThemeData _build(SonusAppearanceSpec spec) =>
      buildDefinition(SonusThemeCatalog.of(spec.themeId), spec);

  /// The theme for [definition] under [spec] (uncached). Tests use it to
  /// keep checking engine behaviour for definitions the catalog no longer
  /// holds, such as a theme without type roles or expressive treatment.
  @visibleForTesting
  static ThemeData buildDefinition(
    SonusThemeDefinition definition,
    SonusAppearanceSpec spec,
  ) {
    final colors = colorsFor(definition, highContrast: spec.highContrast);
    final scheme = _colorScheme(definition.palette, colors);

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: definition.palette.brightness,
    );

    final presetTextTheme = SonusTypography.apply(
      base.textTheme,
      spec.typography,
      colors.textPrimary,
    );
    final emboldened = spec.boldText
        ? SonusTypography.embolden(presetTextTheme)
        : presetTextTheme;
    final typeRoles = SonusTypeRoleResolver.resolve(
      theme: definition.typeRoles,
      user: spec.roleFonts,
      boldText: spec.boldText,
      highContrast: spec.highContrast,
    );
    final textTheme = _applyTypeRoles(emboldened, typeRoles);

    // Tab labels and two Sonus styles set their own weights; Bold text
    // raises them by the same step so the hierarchy holds.
    FontWeight weight(FontWeight value) =>
        spec.boldText ? SonusTypography.bolder(value) : value;

    var sonusText = SonusTextStyles.fromTextTheme(
      _applyTypeRoles(emboldened, typeRoles, materialWeights: false),
    );
    if (spec.boldText) {
      sonusText = sonusText.copyWith(
        sectionHeading: sonusText.sectionHeading.copyWith(
          fontWeight: weight(FontWeight.w700),
        ),
        chartRank: sonusText.chartRank.copyWith(
          fontWeight: weight(FontWeight.w800),
        ),
      );
    }
    if (!typeRoles.isEmpty) {
      // Catalog families never fake a weight they do not have.
      TextStyle clamp(TextStyle style) {
        final family = style.fontFamily;
        final weights = family == null
            ? null
            : SonusFontCatalog.of(family)?.weights;
        return weights == null
            ? style
            : style.copyWith(
                fontWeight: weights.clamp(style.fontWeight ?? FontWeight.w400),
              );
      }

      sonusText = sonusText.copyWith(
        pageTitle: clamp(sonusText.pageTitle),
        sectionHeading: clamp(sonusText.sectionHeading),
        featuredStat: clamp(sonusText.featuredStat),
        chartRank: clamp(sonusText.chartRank),
        numeric: clamp(sonusText.numeric),
      );
    }

    final metrics = SonusMetrics(
      cardRadius: definition.cardRadius,
      artworkRadius: definition.artworkRadius,
      controlRadius: definition.controlRadius,
    );

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(definition.cardRadius),
    );

    return base.copyWith(
      textTheme: textTheme,
      // Expression themes draw their backdrop behind transparent pages,
      // one per route (SonusBackdropPageTransitionsBuilder).
      scaffoldBackgroundColor: definition.isExpressive
          ? Colors.transparent
          : colors.background,
      canvasColor: colors.background,
      dividerColor: colors.divider,
      focusColor: colors.focus.withValues(alpha: 0.24),
      splashFactory: spec.reduceMotion || spec.lowEffects
          ? InkRipple.splashFactory
          : base.splashFactory,
      pageTransitionsTheme: _pageTransitions(
        base.pageTransitionsTheme,
        reduceMotion: spec.reduceMotion,
        backdrop: definition.isExpressive,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: definition.isExpressive
            ? Colors.transparent
            : colors.background,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: colors.textPrimary,
        unselectedLabelColor: colors.textSecondary,
        labelStyle: textTheme.titleSmall?.copyWith(
          fontWeight: weight(FontWeight.w800),
        ),
        unselectedLabelStyle: textTheme.titleSmall?.copyWith(
          fontWeight: weight(FontWeight.w500),
        ),
        indicatorColor: colors.accentPrimary,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: colors.accentPrimary, width: 3),
          borderRadius: BorderRadius.circular(2),
        ),
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: colors.divider,
        tabAlignment: TabAlignment.start,
        // Keyboard focus gets a stronger wash than touch feedback so the
        // focused destination stays visible in every theme.
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? colors.focus.withValues(alpha: 0.24)
              : colors.selection,
        ),
        splashBorderRadius: BorderRadius.circular(metrics.controlRadius),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: cardShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.raisedSurface,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: colors.divider),
      listTileTheme: ListTileThemeData(iconColor: colors.textSecondary),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.progressActive,
        linearTrackColor: colors.progressInactive,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.progressActive,
        inactiveTrackColor: colors.progressInactive,
        thumbColor: colors.progressActive,
      ),
      extensions: [
        colors,
        sonusText,
        metrics,
        decorationFor(definition, spec),
        SonusMotion(reduced: spec.reduceMotion, curve: definition.motionCurve),
        treatmentFor(definition, spec, typeRoles, textTheme: textTheme),
      ],
    );
  }

  /// The font family of each role applied over the preset's text theme:
  /// Display to display and large headline styles, Editorial to the small
  /// headline and large title, Interface to every other text style. Roles
  /// without a family leave their styles exactly as the preset made them,
  /// so the historical themes (no roles) are unchanged.
  ///
  /// A style that leaves its weight unset takes Material's default weight
  /// for that style (medium for titles and labels) before it is clamped:
  /// the clamped weight is written into the style, and an explicit regular
  /// would otherwise override Material's medium when the theme merges its
  /// type geometry, so buttons, tabs and labels would lose a step of
  /// weight. With [materialWeights] false an unset weight counts as
  /// regular, for styles used without that geometry.
  static TextTheme _applyTypeRoles(
    TextTheme theme,
    SonusTypeRoles roles, {
    bool materialWeights = true,
  }) {
    if (roles.isEmpty) return theme;
    final geometry = materialWeights
        ? Typography.material2021().englishLike
        : null;
    // The family, with the style's weight moved to one the family really
    // has, so no weight is synthesized (a single-weight display face stays
    // at its own weight).
    TextStyle? family(TextStyle? style, String? name, TextStyle? material) {
      if (name == null || style == null) return style;
      final weights = SonusFontCatalog.of(name)?.weights;
      final weight =
          style.fontWeight ?? material?.fontWeight ?? FontWeight.w400;
      return style.copyWith(
        fontFamily: name,
        fontWeight: weights?.clamp(weight),
      );
    }

    final display = roles.display;
    final editorial = roles.editorial;
    final interface = roles.interface;
    return theme.copyWith(
      displayLarge: family(theme.displayLarge, display, geometry?.displayLarge),
      displayMedium: family(
        theme.displayMedium,
        display,
        geometry?.displayMedium,
      ),
      displaySmall: family(theme.displaySmall, display, geometry?.displaySmall),
      headlineLarge: family(
        theme.headlineLarge,
        display,
        geometry?.headlineLarge,
      ),
      headlineMedium: family(
        theme.headlineMedium,
        display,
        geometry?.headlineMedium,
      ),
      headlineSmall: family(
        theme.headlineSmall,
        editorial,
        geometry?.headlineSmall,
      ),
      titleLarge: family(theme.titleLarge, editorial, geometry?.titleLarge),
      titleMedium: family(theme.titleMedium, interface, geometry?.titleMedium),
      titleSmall: family(theme.titleSmall, interface, geometry?.titleSmall),
      bodyLarge: family(theme.bodyLarge, interface, geometry?.bodyLarge),
      bodyMedium: family(theme.bodyMedium, interface, geometry?.bodyMedium),
      bodySmall: family(theme.bodySmall, interface, geometry?.bodySmall),
      labelLarge: family(theme.labelLarge, interface, geometry?.labelLarge),
      labelMedium: family(theme.labelMedium, interface, geometry?.labelMedium),
      labelSmall: family(theme.labelSmall, interface, geometry?.labelSmall),
    );
  }

  /// The Expression token groups of [definition] under [spec].
  static SonusThemeTreatment treatmentFor(
    SonusThemeDefinition definition,
    SonusAppearanceSpec spec,
    SonusTypeRoles typeRoles, {
    TextTheme? textTheme,
  }) {
    final decoration = decorationFor(definition, spec);
    final texture = definition.effectiveTexture;
    final limited = spec.lowEffects;
    final expressive = definition.isExpressive;
    // No atmosphere under High contrast, low effects or Decoration off;
    // High contrast also makes surfaces solid.
    final calm =
        spec.highContrast ||
        limited ||
        decoration.intensity == SonusDecorationIntensity.off;
    return SonusThemeTreatment(
      family: definition.family,
      surface: expressive && spec.highContrast
          ? SonusSurfaceTreatment.flat
          : definition.effectiveSurface,
      texture: texture,
      textureStrength:
          texture == SonusTextureKind.none || !decoration.showTexture
          ? 0
          : decoration.textureOpacity,
      lighting: limited || !decoration.allowGlow
          ? SonusLighting.none
          : definition.lighting,
      atmosphere: calm ? null : definition.atmosphere,
      typeRoles: typeRoles,
      decorativeMotion: spec.decorativeMotion && !spec.reduceMotion && !limited
          ? definition.decorativeMotion
          : SonusDecorativeMotion.none,
      accentStyle: accentStyleFor(
        textTheme,
        typeRoles,
        boldText: spec.boldText,
      ),
      displayUppercase: definition.displayUppercase,
      expressive: expressive,
    );
  }

  /// The Accent style: label-sized, Accent's family (Interface's when it
  /// has none), its weight clamped to what the family has, condensed faces
  /// scaled up to read at the same size (B3 S1 finding).
  static TextStyle accentStyleFor(
    TextTheme? textTheme,
    SonusTypeRoles roles, {
    bool boldText = false,
  }) {
    final base = textTheme?.labelMedium ?? const TextStyle(fontSize: 12);
    final family = roles.accent ?? roles.interface;
    final entry = family == null ? null : SonusFontCatalog.of(family);
    final weight = boldText ? FontWeight.w800 : FontWeight.w700;
    return base.copyWith(
      fontFamily: family ?? base.fontFamily,
      fontWeight: entry?.weights.clamp(weight) ?? weight,
      fontSize: (base.fontSize ?? 12) * (entry?.labelSizeAdjust ?? 1),
      letterSpacing: entry != null && entry.labelSizeAdjust > 1 ? 0.8 : 1.0,
    );
  }

  /// Semantic colours of [definition], optionally in high contrast.
  static SonusColors colorsFor(
    SonusThemeDefinition definition, {
    required bool highContrast,
  }) {
    final palette = definition.palette;

    final textSecondary = highContrast
        ? Color.lerp(palette.secondaryText, palette.text, 0.6)!
        : palette.secondaryText;

    final onPrimary = _onAccent(palette.primary, palette);
    final onSecondary = _onAccent(palette.secondary, palette);
    final placeholder = Color.lerp(
      palette.raisedSurface,
      palette.neutral,
      0.3,
    )!;

    return SonusColors(
      background: palette.background,
      surface: palette.surface,
      raisedSurface: palette.raisedSurface,
      textPrimary: palette.text,
      textSecondary: textSecondary,
      border: highContrast ? textSecondary : _border(palette),
      divider: highContrast
          ? Color.lerp(palette.divider, palette.secondaryText, 0.5)!
          : palette.divider,
      accentPrimary: palette.primary,
      onAccentPrimary: onPrimary,
      accentSecondary: palette.secondary,
      onAccentSecondary: onSecondary,
      accentTertiary: palette.tertiary,
      selection: palette.primary.withValues(alpha: 0.18),
      focus: highContrast ? palette.text : palette.primary,
      chartUp: palette.chartUp,
      chartDown: palette.chartDown,
      chartNew: palette.secondary,
      chartReentry: palette.primary,
      chartSteady: textSecondary,
      artworkPlaceholder: placeholder,
      onArtworkPlaceholder: textSecondary,
      artworkFrame: highContrast ? textSecondary : palette.divider,
      onArtworkScrim: Colors.white,
      playbackControl: palette.primary,
      onPlaybackControl: onPrimary,
      progressActive: palette.primary,
      progressInactive: Color.lerp(
        palette.raisedSurface,
        palette.neutral,
        0.6,
      )!,
      decorationPrimary: palette.secondary,
      decorationSecondary: palette.primary,
    );
  }

  /// Decoration after the low-effects and high-contrast limits.
  static SonusDecorationTokens decorationFor(
    SonusThemeDefinition definition,
    SonusAppearanceSpec spec,
  ) {
    var intensity = spec.decoration;
    final limited = spec.lowEffects || spec.highContrast;

    if (limited && intensity.index > SonusDecorationIntensity.subtle.index) {
      intensity = SonusDecorationIntensity.subtle;
    }

    final atLeastStandard =
        intensity.index >= SonusDecorationIntensity.standard.index;

    return SonusDecorationTokens(
      intensity: intensity,
      motif: definition.motif,
      markOpacity: switch (intensity) {
        SonusDecorationIntensity.off => 0,
        SonusDecorationIntensity.subtle => spec.highContrast ? 1 : 0.5,
        SonusDecorationIntensity.standard => 0.85,
        SonusDecorationIntensity.expressive => 1,
      },
      showTexture: definition.hasTexture && atLeastStandard && !limited,
      textureOpacity: intensity == SonusDecorationIntensity.expressive
          ? 0.06
          : 0.035,
      allowGlow: atLeastStandard && !limited,
      allowGradients: intensity != SonusDecorationIntensity.off && !limited,
      progressStyle: definition.progressStyle,
      highContrast: spec.highContrast,
      lowEffects: spec.lowEffects,
      reactivity: SonusReactivityMode.clamp(
        spec.reactivity ?? definition.reactivityDefault,
        allowGradients: intensity != SonusDecorationIntensity.off && !limited,
      ),
    );
  }

  static ColorScheme _colorScheme(SonusPalette palette, SonusColors colors) {
    final dark = palette.brightness == Brightness.dark;

    Color container(Color accent) =>
        Color.lerp(accent, palette.raisedSurface, 0.78)!;

    return ColorScheme(
      brightness: palette.brightness,
      primary: palette.primary,
      onPrimary: colors.onAccentPrimary,
      primaryContainer: container(palette.primary),
      onPrimaryContainer: palette.text,
      secondary: palette.secondary,
      onSecondary: colors.onAccentSecondary,
      secondaryContainer: container(palette.secondary),
      onSecondaryContainer: palette.text,
      tertiary: palette.tertiary,
      onTertiary: _onAccent(palette.tertiary, palette),
      tertiaryContainer: container(palette.tertiary),
      onTertiaryContainer: palette.text,
      error: palette.error,
      onError: _onAccent(palette.error, palette),
      errorContainer: container(palette.error),
      onErrorContainer: palette.text,
      surface: palette.background,
      onSurface: palette.text,
      surfaceDim: Color.lerp(
        palette.background,
        dark ? Colors.black : palette.neutral,
        0.2,
      ),
      surfaceBright: palette.raisedSurface,
      surfaceContainerLowest: dark
          ? Color.lerp(palette.background, Colors.black, 0.25)
          : palette.surface,
      surfaceContainerLow: Color.lerp(palette.background, palette.surface, 0.5),
      surfaceContainer: palette.surface,
      surfaceContainerHigh: palette.raisedSurface,
      surfaceContainerHighest: colors.artworkPlaceholder,
      onSurfaceVariant: colors.textSecondary,
      outline: colors.border,
      outlineVariant: colors.divider,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: palette.text,
      onInverseSurface: palette.background,
      inversePrimary: Color.lerp(palette.primary, palette.background, 0.4),
      surfaceTint: Colors.transparent,
    );
  }

  /// The palette extreme with the better contrast on [accent].
  static Color _onAccent(Color accent, SonusPalette palette) {
    final darkText = palette.brightness == Brightness.dark
        ? palette.background
        : palette.text;
    final lightText = palette.brightness == Brightness.dark
        ? palette.text
        : palette.surface;

    return SonusContrast.ratio(accent, darkText) >=
            SonusContrast.ratio(accent, lightText)
        ? darkText
        : lightText;
  }

  /// The closest colour to the theme's neutral that still reaches 3:1
  /// against every surface, as WCAG requires for control borders.
  static Color _border(SonusPalette palette) {
    for (var step = 0; step <= 10; step++) {
      final candidate = Color.lerp(
        palette.neutral,
        palette.secondaryText,
        step / 10,
      )!;

      final surfaces = [
        palette.background,
        palette.surface,
        palette.raisedSurface,
      ];

      if (surfaces.every((s) => SonusContrast.ratio(candidate, s) >= 3)) {
        return candidate;
      }
    }

    return palette.secondaryText;
  }
}

/// Shows the next route immediately, for reduced motion.
/// Page transitions: instant under Reduce motion, and for Expression themes
/// each page wrapped in its backdrop. The historical themes keep exactly
/// the transitions they had.
PageTransitionsTheme _pageTransitions(
  PageTransitionsTheme base, {
  required bool reduceMotion,
  required bool backdrop,
}) {
  const platforms = TargetPlatform.values;
  if (!backdrop) {
    return reduceMotion
        ? const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: _InstantPageTransitionsBuilder(),
              TargetPlatform.iOS: _InstantPageTransitionsBuilder(),
              TargetPlatform.windows: _InstantPageTransitionsBuilder(),
              TargetPlatform.macOS: _InstantPageTransitionsBuilder(),
              TargetPlatform.linux: _InstantPageTransitionsBuilder(),
              TargetPlatform.fuchsia: _InstantPageTransitionsBuilder(),
            },
          )
        : base;
  }
  return PageTransitionsTheme(
    builders: {
      for (final platform in platforms)
        platform: SonusBackdropPageTransitionsBuilder(
          reduceMotion
              ? const _InstantPageTransitionsBuilder()
              : base.builders[platform] ?? const ZoomPageTransitionsBuilder(),
        ),
    },
  );
}

class _InstantPageTransitionsBuilder extends PageTransitionsBuilder {
  const _InstantPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

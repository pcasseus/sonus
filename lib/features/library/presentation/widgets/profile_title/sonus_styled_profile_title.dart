// Custom title typography on the three profile heroes, and nowhere else:
// the Artist Profile name, the Album/Release Profile title and the Song
// Stats title. Every other surface (Now Playing, lists, Homecoming, the
// collapsed album toolbar, Studio headings) keeps plain typography.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../../core/design/sonus_contrast.dart';
import '../../../../../core/design/sonus_font_catalog.dart';
import '../../../../../core/design/sonus_font_coverage.dart';
import '../../../../../core/design/sonus_greyscale_theme.dart';
import '../../../../../core/design/sonus_theme.dart';
import '../../../../../core/design/widgets/profile/sonus_immersive_profile.dart';
import '../../../../../core/design/widgets/sonus_display_text.dart';
import '../../../../../core/design/widgets/sonus_word_fit_text.dart';
import '../../../application/profile_title/profile_title_style_repository.dart';
import '../../../application/profile_title/typography_asset_library.dart';
import '../../../domain/profile_title/profile_title_style.dart';
import '../../../domain/profile_title/typography_asset.dart';

/// The three heroes a title style can draw.
enum ProfileTitleSurface {
  /// The Artist Profile's name ([SonusProfileTitle], theme display case).
  artistHero(maxScaledSize: 72, followsThemeCase: true),

  /// The Album/Release Profile's title ([SonusProfileTitle]).
  releaseHero(maxScaledSize: 72, followsThemeCase: true),

  /// The Song Stats title: a plain [Text] in a narrow column beside the
  /// artwork, as typed. A custom style is capped lower than the heroes.
  songHero(maxScaledSize: 44, followsThemeCase: false);

  const ProfileTitleSurface({
    required this.maxScaledSize,
    required this.followsThemeCase,
  });

  /// The largest a custom title may grow with text scaling.
  final double maxScaledSize;

  /// Whether the title is shown in the theme's display case by default.
  final bool followsThemeCase;

  /// The tallest a wordmark may be drawn at a style's normal size: two
  /// lines of the surface's own title (so a wordmark never towers over the
  /// hero it replaces). A style's size scales it (0.8 to 1.3).
  static double wordmarkMaxHeight(TextStyle base) =>
      (base.fontSize ?? 32) * (base.height ?? 1.2) * 2;

  /// The surface's own title style (before any custom style), shared by
  /// the hero and the editor's preview so both draw the same thing.
  TextStyle baseStyle(BuildContext context, {List<Shadow>? shadows}) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    switch (this) {
      case ProfileTitleSurface.artistHero:
        return (theme.textTheme.displayMedium ?? const TextStyle()).copyWith(
          color: colors.textPrimary,
          height: 1.02,
          shadows: shadows,
        );
      case ProfileTitleSurface.releaseHero:
        final headline = theme.textTheme.headlineLarge ?? const TextStyle();
        return headline.copyWith(
          color: colors.textPrimary,
          height: 1.04,
          fontSize: (headline.fontSize ?? 32) * 1.12,
        );
      case ProfileTitleSurface.songHero:
        return (theme.textTheme.titleLarge ?? const TextStyle()).copyWith(
          color: colors.textPrimary,
          fontWeight: FontWeight.w900,
        );
    }
  }
}

/// The app's title styles, or null where none are provided (tests and
/// screens outside the library; registered as the nullable type). With [listen], the caller rebuilds when a
/// style changes.
ProfileTitleStyleRepository? profileTitleStylesOf(
  BuildContext context, {
  bool listen = true,
}) {
  return Provider.of<ProfileTitleStyleRepository?>(context, listen: listen);
}

/// Draws the titles below it with [style] instead of their stored one:
/// the Title style editor's live preview, before anything is saved.
class ProfileTitleStylePreview extends InheritedWidget {
  const ProfileTitleStylePreview({
    super.key,
    required this.style,
    required this.highContrast,
    this.assets,
    required super.child,
  });

  final ProfileTitleStyle style;

  /// Whether the preview draws as High contrast does: the editor's own
  /// preview mode rather than the device setting, so its other modes show
  /// the style while High contrast is on.
  final bool highContrast;

  /// The imported fonts and wordmarks the previewed style may use.
  final TypographyAssetLibrary? assets;

  static ProfileTitleStylePreview? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileTitleStylePreview>();

  @override
  bool updateShouldNotify(ProfileTitleStylePreview oldWidget) =>
      oldWidget.style != style ||
      oldWidget.highContrast != highContrast ||
      oldWidget.assets != assets;
}

/// Why a custom style is drawn as the default title.
enum ProfileTitleFallback {
  /// Nothing: the custom style is drawn (or the style is the default).
  none,

  /// High contrast is on: the default title, always.
  highContrast,

  /// Large text with a showpiece face (readable only at large sizes and
  /// short words).
  largeText,

  /// The face cannot draw every character of the title.
  missingCharacters,

  /// The imported font's file is missing, damaged or failed to load, or
  /// the family is not bundled.
  unavailable,

  /// The imported font is still being read: drawn as the default for the
  /// moment, with no note.
  loading,
}

/// Why a style's wordmark is not drawn (its letters are drawn instead).
enum ProfileTitleWordmarkIssue {
  /// The title is no longer the one the wordmark was made for.
  outdated,

  /// Its file is missing or damaged.
  unavailable,

  /// High contrast is on: always the plain default title.
  highContrast,

  /// Large text: a picture cannot grow with the text, so the letters do.
  largeText,
}

/// How a title is actually drawn under the current conditions.
@immutable
class ProfileTitleRendering {
  const ProfileTitleRendering({
    required this.style,
    this.fallback = ProfileTitleFallback.none,
    this.colourFallback = false,
    this.wordmark,
    this.wordmarkBytes,
    this.wordmarkIssue,
    this.importedFamily,
  });

  /// The style drawn; [ProfileTitleStyle.isDefault] when the default title
  /// is drawn (and no wordmark is).
  final ProfileTitleStyle style;
  final ProfileTitleFallback fallback;

  /// The custom colour is below 4.5:1 on the ground, so the theme's title
  /// colour is used instead (everything else is kept).
  final bool colourFallback;

  /// The wordmark drawn instead of the letters, with its PNG bytes.
  final TypographyAsset? wordmark;
  final Uint8List? wordmarkBytes;

  /// Why the style's wordmark is not drawn, if it has one.
  final ProfileTitleWordmarkIssue? wordmarkIssue;

  /// The family an imported font is registered under, when it draws.
  final String? importedFamily;

  bool get drawsWordmark => wordmark != null && wordmarkBytes != null;

  bool get isDefault => !drawsWordmark && style.isDefault;

  /// Text scale from which a showpiece face (or a wordmark) gives way.
  static const double largeTextScale = 1.6;

  /// Decides how [style] draws [text]:
  /// - High contrast: the whole default title (never a wordmark).
  /// - A wordmark: drawn only while [text] is exactly the title it was
  ///   made for, its file is ready, and the text scale is under
  ///   [largeTextScale]; otherwise the style's face draws the letters
  ///   ([wordmarkIssue] says why).
  /// - Text scale of [largeTextScale] or more with a showpiece face: the
  ///   whole default title (text-safe, display and imported faces keep
  ///   their face, with word fitting and the size cap).
  /// - A face that cannot draw every character, or that is not drawable
  ///   (an imported font whose file is missing or did not load): the whole
  ///   default title, never a mix of faces.
  /// - A custom colour under 4.5:1 against any of [grounds]: the theme's
  ///   colour, keeping the rest of the style.
  static ProfileTitleRendering of(
    ProfileTitleStyle style, {
    required String text,
    required bool highContrast,
    required double textScale,
    required List<Color> grounds,
    TypographyAssetLibrary? assets,
  }) {
    if (style.isDefault) return ProfileTitleRendering(style: style);

    ProfileTitleWordmarkIssue? issue;
    final markId = style.wordmarkAssetId;
    if (markId != null) {
      final mark = assets?.asset(markId);
      if (mark == null || !mark.isWordmark) {
        issue = ProfileTitleWordmarkIssue.unavailable;
      } else if (mark.titleSnapshot != text) {
        issue = ProfileTitleWordmarkIssue.outdated;
      } else if (highContrast) {
        issue = ProfileTitleWordmarkIssue.highContrast;
      } else if (textScale >= largeTextScale) {
        issue = ProfileTitleWordmarkIssue.largeText;
      } else {
        switch (assets!.status(markId)) {
          case TypographyAssetStatus.ready:
            return ProfileTitleRendering(
              style: style,
              wordmark: mark,
              wordmarkBytes: assets.wordmarkBytes(markId),
            );
          case TypographyAssetStatus.unavailable:
            issue = ProfileTitleWordmarkIssue.unavailable;
          case TypographyAssetStatus.loading:
            break;
        }
      }
    }

    // The letters: the style's face, without its wordmark.
    final face = markId == null ? style : style.withoutAsset(markId);
    ProfileTitleRendering fallBack(ProfileTitleFallback reason) =>
        ProfileTitleRendering(
          style: ProfileTitleStyle.sonusDefault,
          fallback: reason,
          wordmarkIssue: issue,
        );
    if (face.isDefault) {
      return ProfileTitleRendering(style: face, wordmarkIssue: issue);
    }
    if (highContrast) return fallBack(ProfileTitleFallback.highContrast);
    String? importedFamily;
    switch (face.source) {
      case ProfileTitleSource.sonusDefault:
        break;
      case ProfileTitleSource.bundledFamily:
        final family = SonusFontCatalog.of(face.family ?? '');
        if (family == null || !family.isBundled) {
          return fallBack(ProfileTitleFallback.unavailable);
        }
        if (textScale >= largeTextScale &&
            family.readability == SonusFontReadability.showpiece) {
          return fallBack(ProfileTitleFallback.largeText);
        }
        if (!SonusFontCoverage.covers(family.family, text)) {
          return fallBack(ProfileTitleFallback.missingCharacters);
        }
      case ProfileTitleSource.importedFont:
        final id = face.fontAssetId!;
        final asset = assets?.asset(id);
        if (assets == null || asset == null || !asset.isFont) {
          return fallBack(ProfileTitleFallback.unavailable);
        }
        switch (assets.status(id)) {
          case TypographyAssetStatus.unavailable:
            return fallBack(ProfileTitleFallback.unavailable);
          case TypographyAssetStatus.loading:
            return fallBack(ProfileTitleFallback.loading);
          case TypographyAssetStatus.ready:
            break;
        }
        if (!assets.fontInfo(id)!.covers(text)) {
          return fallBack(ProfileTitleFallback.missingCharacters);
        }
        importedFamily = assets.fontFamily(id);
    }
    final colour = face.colorValue;
    if (colour != null && !colourReadable(Color(colour), grounds)) {
      return ProfileTitleRendering(
        style: face.copyWith(colorValue: () => null),
        colourFallback: true,
        wordmarkIssue: issue,
        importedFamily: importedFamily,
      );
    }
    return ProfileTitleRendering(
      style: face,
      wordmarkIssue: issue,
      importedFamily: importedFamily,
    );
  }

  /// Whether [colour] keeps [ProfileTitleStyle.minimumContrast] against
  /// every one of [grounds].
  static bool colourReadable(Color colour, List<Color> grounds) =>
      lowestContrast(colour, grounds) >= ProfileTitleStyle.minimumContrast;

  /// [colour]'s lowest contrast against [grounds] (21 with none).
  static double lowestContrast(Color colour, List<Color> grounds) {
    var lowest = 21.0;
    for (final ground in grounds) {
      lowest = math.min(
        lowest,
        SonusContrast.ratio(colour.withValues(alpha: 1), ground),
      );
    }
    return lowest;
  }
}

/// The Song Stats hero card's colours behind its title: the ends of its
/// artwork-tinted gradient, or the plain surface where the card draws none
/// (no gradients allowed, or a greyscale theme).
List<Color> songHeroGrounds(SonusThemeData tokens, Color? artworkAccent) {
  final colors = tokens.colors;
  if (!tokens.decoration.allowGradients ||
      sonusThemeIsGreyscale(colors.accentPrimary)) {
    return [colors.surface];
  }
  final accent = artworkAccent ?? colors.accentPrimary;
  return [
    Color.alphaBlend(accent.withValues(alpha: 0.34), colors.surface),
    Color.alphaBlend(
      colors.accentSecondary.withValues(alpha: 0.12),
      colors.surface,
    ),
  ];
}

/// The weights [family] really has, as CSS values, for the weight control:
/// a variable family's whole axis in steps of 100, a static family's
/// files. The platform face (null) offers 400 to 900.
List<int> profileTitleWeights(String? family) {
  final weights = family == null ? null : SonusFontCatalog.of(family)?.weights;
  if (weights == null) return const [400, 500, 600, 700, 800, 900];
  if (!weights.isVariable) return List.unmodifiable(weights.fixed);
  final low = (weights.min / 100).ceil() * 100;
  return [for (var w = low; w <= weights.max; w += 100) w];
}

/// A profile hero's title with the entity's own title style (Profile Title
/// Typography), used only by the Artist Profile, the Album/Release Profile
/// and Song Stats.
///
/// With no style, or whenever the style falls back
/// ([ProfileTitleRendering.of]), it builds exactly the surface's default
/// title, so nothing changes for anyone who never sets one. Screen readers
/// always hear the plain stored [text], once, as a heading.
class SonusStyledProfileTitle extends StatelessWidget {
  const SonusStyledProfileTitle(
    this.text, {
    super.key,
    required this.target,
    required this.surface,
    required this.style,
    required this.grounds,
    this.textKey,
    this.textAlign,
    this.maxLines = 3,
  });

  /// The plain title, as stored: what screen readers hear.
  final String text;

  /// Whose style draws it; null draws the default (a song only known from
  /// its history, for example).
  final ProfileTitleTarget? target;
  final ProfileTitleSurface surface;

  /// The surface's default title style ([ProfileTitleSurface.baseStyle]).
  final TextStyle style;

  /// The colours behind the title, which a custom colour must keep 4.5:1
  /// against.
  final List<Color> grounds;
  final Key? textKey;
  final TextAlign? textAlign;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final rendering = renderingOf(context);
    if (rendering.drawsWordmark) return _wordmark(context, rendering);
    if (rendering.isDefault) return _default();
    return _custom(context, rendering);
  }

  /// How the title draws here, with the current style and conditions.
  ProfileTitleRendering renderingOf(BuildContext context) {
    final target = this.target;
    final preview = ProfileTitleStylePreview.maybeOf(context);
    final styles = preview == null || preview.assets == null
        ? profileTitleStylesOf(context)
        : null;
    final chosen =
        preview?.style ??
        (target == null ? null : styles?.resolve(target).style) ??
        ProfileTitleStyle.sonusDefault;
    return ProfileTitleRendering.of(
      chosen,
      text: text,
      highContrast:
          preview?.highContrast ??
          SonusTheme.of(context).decoration.highContrast,
      textScale: MediaQuery.textScalerOf(context).scale(1),
      grounds: grounds,
      assets: preview?.assets ?? styles?.assets,
    );
  }

  /// The wordmark, fitted to the hero's width and at most
  /// [ProfileTitleSurface.wordmarkMaxHeight] (times the style's size)
  /// tall, keeping its proportions, placed by the style's alignment or the
  /// surface's. The picture is hidden from screen readers, which hear the
  /// plain title once, as a heading.
  Widget _wordmark(BuildContext context, ProfileTitleRendering rendering) {
    final mark = rendering.wordmark!;
    final custom = rendering.style;
    final maxHeight =
        ProfileTitleSurface.wordmarkMaxHeight(style) * custom.sizeScale;
    final alignment = switch (custom.alignment ??
        switch (textAlign) {
          TextAlign.center => ProfileTitleAlignment.center,
          TextAlign.end || TextAlign.right => ProfileTitleAlignment.end,
          _ => ProfileTitleAlignment.start,
        }) {
      ProfileTitleAlignment.start => AlignmentDirectional.centerStart,
      ProfileTitleAlignment.center => AlignmentDirectional.center,
      ProfileTitleAlignment.end => AlignmentDirectional.centerEnd,
    };
    return Semantics(
      header: true,
      label: text,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : maxHeight * mark.aspectRatio;
          var width = maxWidth;
          var height = width / mark.aspectRatio;
          if (height > maxHeight) {
            height = maxHeight;
            width = height * mark.aspectRatio;
          }
          return Align(
            alignment: alignment,
            heightFactor: 1,
            child: SizedBox(
              key: textKey,
              width: width,
              height: height,
              child: Image.memory(
                rendering.wordmarkBytes!,
                key: const ValueKey<String>('profile-title-wordmark'),
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              ),
            ),
          );
        },
      ),
    );
  }

  /// The title exactly as the surface drew it before title styles.
  Widget _default() {
    switch (surface) {
      case ProfileTitleSurface.artistHero:
      case ProfileTitleSurface.releaseHero:
        return SonusProfileTitle(
          text,
          textKey: textKey,
          textAlign: textAlign,
          maxLines: maxLines,
          style: style,
        );
      case ProfileTitleSurface.songHero:
        return Semantics(
          header: true,
          label: text,
          excludeSemantics: true,
          child: Text(
            text,
            key: textKey,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        );
    }
  }

  Widget _custom(BuildContext context, ProfileTitleRendering rendering) {
    final custom = rendering.style;
    final drawn = customTextStyle(
      style,
      custom,
      importedFamily: rendering.importedFamily,
    );
    final size = drawn.fontSize ?? 32;
    final upper =
        surface.followsThemeCase && SonusDisplayText.uppercaseOf(context);
    final letterCase =
        custom.letterCase ??
        (upper ? ProfileTitleCase.upper : ProfileTitleCase.asTyped);
    return Semantics(
      header: true,
      label: text,
      excludeSemantics: true,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: math.max(1, surface.maxScaledSize / size),
        child: SonusWordFitText(
          letterCase.apply(text),
          key: const ValueKey<String>('profile-title-custom'),
          textKey: textKey,
          style: drawn,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: switch (custom.alignment) {
            null => textAlign,
            ProfileTitleAlignment.start => TextAlign.start,
            ProfileTitleAlignment.center => TextAlign.center,
            ProfileTitleAlignment.end => TextAlign.end,
          },
        ),
      ),
    );
  }

  /// [base] with [custom] applied: the family (a bundled one, or the
  /// registered [importedFamily] of an imported font), a size bounded by
  /// the family's readable minimum, a real weight, spacing and colour
  /// (already checked for contrast by [ProfileTitleRendering.of]).
  static TextStyle customTextStyle(
    TextStyle base,
    ProfileTitleStyle custom, {
    String? importedFamily,
  }) {
    final family = custom.source == ProfileTitleSource.bundledFamily
        ? SonusFontCatalog.of(custom.family ?? '')
        : null;
    var size = (base.fontSize ?? 32) * custom.sizeScale;
    if (family != null) {
      size = math.max(size, family.readability.minimumSize);
    }
    final weight = custom.weight;
    final colour = custom.colorValue;
    final spacing = custom.letterSpacing;
    final drawn = SonusFontCatalog.within(
      base.copyWith(
        fontFamily: family?.family ?? importedFamily,
        fontSize: size,
        fontWeight: weight == null
            ? null
            : FontWeight.values[(weight ~/ 100 - 1).clamp(0, 8)],
        letterSpacing: spacing == null ? null : spacing * size,
        color: colour == null ? null : Color(colour),
      ),
    );
    // A variable family draws the weight on its axis, so the chosen weight
    // is the one seen (never a synthesised bold).
    final face = SonusFontCatalog.of(drawn.fontFamily ?? '');
    if (face == null || !face.weights.isVariable) return drawn;
    return drawn.copyWith(
      fontVariations: [
        ui.FontVariation(
          'wght',
          (drawn.fontWeight ?? FontWeight.w400).value.toDouble(),
        ),
      ],
    );
  }
}

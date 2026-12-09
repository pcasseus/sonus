import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../artwork/sonus_artwork_tint.dart';
import '../../sonus_artwork_palette.dart';
import '../../sonus_contrast.dart';
import '../../sonus_theme.dart';
import '../../sonus_tokens.dart';
import '../sonus_artwork_colors_request.dart';

/// The colours of the mini-player inside the floating dock
/// (EXPR-1.5-ACCEPTANCE-CLOSURE, owner decision on per-song colour).
///
/// The dock stays one surface. The mini-player's part of it takes a
/// restrained tint of the artwork's selected colour, strongest at the top
/// and fading into the dock's own colour where the navigation row begins,
/// so the two stay connected with no seam. Play or pause and the progress
/// line take the artwork's accent. The navigation row is never tinted.
///
/// Safeguards:
/// - Title, artist and the Previous and Next icons keep the theme's
///   contrast on the tint (at least 4.5:1, or never less than the theme
///   gives on the plain dock): the tint is weakened until they do.
/// - The artwork accent is used only when it keeps at least 3:1 against
///   both the tinted and the plain dock; otherwise the theme's playback
///   colour (Play or pause) and progress colour stay.
/// - High contrast and Decoration Off: no tint, theme colours.
/// - Low effects: the tint is flat (no gradient), at the same strength.
/// - No artwork, or artwork without colour (greyscale): theme colours.
@immutable
class SonusMiniPlayerColors {
  const SonusMiniPlayerColors({
    required this.ground,
    required this.tint,
    required this.strength,
    required this.flat,
    required this.playAccent,
    required this.progress,
  });

  /// [colors] and [decoration]'s plain dock, with no artwork.
  factory SonusMiniPlayerColors.theme(SonusThemeData tokens) {
    final ground = dockGround(tokens);
    return SonusMiniPlayerColors(
      ground: ground,
      tint: ground,
      strength: 0,
      flat: !tokens.decoration.allowGradients,
      playAccent: tokens.colors.playbackControl,
      progress: tokens.colors.progressActive,
    );
  }

  /// The colours for [artwork] in the theme [tokens].
  factory SonusMiniPlayerColors.resolve(
    SonusThemeData tokens, {
    SonusArtworkColors? artwork,
  }) {
    final plain = SonusMiniPlayerColors.theme(tokens);
    final decoration = tokens.decoration;
    if (artwork == null ||
        decoration.highContrast ||
        decoration.intensity == SonusDecorationIntensity.off) {
      return plain;
    }
    final colors = tokens.colors;
    final ground = plain.ground;
    final strength = SonusArtworkTint.strongestReadable(
      strengthFor(decoration.intensity),
      (strength) {
        final tinted = SonusArtworkTint.tint(ground, artwork, strength);
        return SonusArtworkTint.keepsThemeContrast(
              colors.textPrimary,
              ground,
              tinted,
            ) &&
            SonusArtworkTint.keepsThemeContrast(
              colors.textSecondary,
              ground,
              tinted,
            );
      },
    );
    final tint = SonusArtworkTint.tint(ground, artwork, strength);
    final accent = SonusArtworkTint.distinctAccent(artwork.accent, [
      ground,
      tint,
    ], fallback: colors.playbackControl);
    final artworkAccent = accent == artwork.accent;
    return SonusMiniPlayerColors(
      ground: ground,
      tint: tint,
      strength: strength,
      flat: plain.flat,
      playAccent: accent,
      progress: artworkAccent ? accent : colors.progressActive,
    );
  }

  /// The dock's fill behind the mini-player, as `SonusDockSurface` paints
  /// it: the raised surface, slightly translucent over the page colour, or
  /// opaque for High contrast and Low effects.
  static Color dockGround(SonusThemeData tokens) {
    final colors = tokens.colors;
    final decoration = tokens.decoration;
    return decoration.highContrast || decoration.lowEffects
        ? colors.raisedSurface
        : Color.alphaBlend(
            colors.raisedSurface.withValues(alpha: 0.94),
            colors.background,
          );
  }

  /// How far the mini-player moves toward the artwork's colour at each
  /// Decoration level, before the readability checks.
  static double strengthFor(SonusDecorationIntensity intensity) =>
      switch (intensity) {
        SonusDecorationIntensity.off => 0,
        SonusDecorationIntensity.subtle => 0.14,
        SonusDecorationIntensity.standard => 0.24,
        SonusDecorationIntensity.expressive => 0.32,
      };

  /// The plain dock colour behind the mini-player.
  final Color ground;

  /// The mini-player's tinted colour where the tint is strongest (equal to
  /// [ground] without a tint).
  final Color tint;

  /// How far [tint] moved from [ground] toward the artwork, 0 to 1.
  final double strength;

  /// Whether the tint is drawn flat (Low effects) rather than fading into
  /// the navigation row.
  final bool flat;

  /// Play or pause.
  final Color playAccent;

  /// The progress line.
  final Color progress;

  bool get isTinted => strength > 0;

  static SonusMiniPlayerColors lerp(
    SonusMiniPlayerColors a,
    SonusMiniPlayerColors b,
    double t,
  ) => SonusMiniPlayerColors(
    ground: Color.lerp(a.ground, b.ground, t)!,
    tint: Color.lerp(a.tint, b.tint, t)!,
    strength: a.strength + (b.strength - a.strength) * t,
    flat: t < 0.5 ? a.flat : b.flat,
    playAccent: Color.lerp(a.playAccent, b.playAccent, t)!,
    progress: Color.lerp(a.progress, b.progress, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is SonusMiniPlayerColors &&
      other.ground == ground &&
      other.tint == tint &&
      other.strength == strength &&
      other.flat == flat &&
      other.playAccent == playAccent &&
      other.progress == progress;

  @override
  int get hashCode =>
      Object.hash(ground, tint, strength, flat, playAccent, progress);

  /// Contrast of [foreground] on the strongest part of the tint.
  double contrastOnTint(Color foreground) =>
      SonusContrast.ratio(foreground, tint);
}

class SonusMiniPlayerColorsTween extends Tween<SonusMiniPlayerColors> {
  SonusMiniPlayerColorsTween({super.end});

  @override
  SonusMiniPlayerColors lerp(double t) =>
      SonusMiniPlayerColors.lerp(begin!, end!, t);
}

/// Builds with the mini-player's colours for [artworkPath]: the theme's at
/// once, the artwork's once extracted, eased in as the artwork atmosphere
/// is. A new track keeps the previous colours until its own arrive, so
/// nothing flickers.
class SonusMiniPlayerColorsBuilder extends StatefulWidget {
  const SonusMiniPlayerColorsBuilder({
    super.key,
    required this.artworkPath,
    required this.builder,
    this.palette,
  });

  final String? artworkPath;

  /// Where artwork colours come from; the app-wide cache by default.
  final SonusArtworkPalette? palette;

  final Widget Function(BuildContext context, SonusMiniPlayerColors colors)
  builder;

  @override
  State<SonusMiniPlayerColorsBuilder> createState() =>
      _SonusMiniPlayerColorsBuilderState();
}

class _SonusMiniPlayerColorsBuilderState
    extends State<SonusMiniPlayerColorsBuilder>
    with SonusArtworkColorsRequest<SonusMiniPlayerColorsBuilder> {
  @override
  SonusArtworkPalette? get artworkPalette => widget.palette;

  @override
  ValueListenable<String?>? artworkPathListenableOf(
    SonusMiniPlayerColorsBuilder widget,
  ) => null;

  @override
  String? artworkPathOf(SonusMiniPlayerColorsBuilder widget) =>
      widget.artworkPath;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    requestArtworkColors(Theme.of(context).brightness);
    // No artwork at all: the theme's colours (a track without artwork does
    // not keep the previous track's colours).
    final artwork = currentArtworkPath == null || currentArtworkPath!.isEmpty
        ? null
        : artworkColors;
    final target = SonusMiniPlayerColors.resolve(tokens, artwork: artwork);
    return TweenAnimationBuilder<SonusMiniPlayerColors>(
      tween: SonusMiniPlayerColorsTween(end: target),
      duration: tokens.motion.medium,
      curve: tokens.motion.curve,
      builder: (context, colors, _) => widget.builder(context, colors),
    );
  }
}

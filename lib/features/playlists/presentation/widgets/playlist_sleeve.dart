import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_artwork_palette.dart';
import '../../../../core/design/sonus_contrast.dart';
import '../../../../core/design/sonus_theme.dart';
import '../../domain/presentation/playlist_sleeve_style.dart';

/// A playlist as a record (App Update 1.6): a sleeve with an album-art
/// collage of the playlist's own songs, and a vinyl disc slid part-way out.
///
/// It is decoration: the playlist's name and counts are read beside it, so
/// screen readers skip it. Every cover is decoded at the size it is shown.
class PlaylistSleeve extends StatelessWidget {
  const PlaylistSleeve({
    super.key,
    required this.artworkPaths,
    required this.size,
    this.style = PlaylistSleeveStyle.standard,
    this.typeLabel,
    this.living = false,
  });

  /// Distinct album covers, in order (a chosen cover first); up to four
  /// are used.
  final List<String> artworkPaths;

  /// The sleeve's height (and width): the disc adds [PlaylistSleeveStyle.reveal]
  /// of it to the right.
  final double size;
  final PlaylistSleeveStyle style;

  /// A short word on the sleeve ("LIVING", "SONUS"), when the style shows it.
  final String? typeLabel;

  /// A Living Playlist's sleeve carries a small live mark.
  final bool living;

  /// The full width for [size] and [style].
  static double widthFor(double size, PlaylistSleeveStyle style) =>
      size * (1 + style.reveal);

  @override
  Widget build(BuildContext context) {
    final paths = artworkPaths.take(4).toList();
    return ExcludeSemantics(
      child: SizedBox(
        width: widthFor(size, style),
        height: size,
        child: FutureBuilder<SonusArtworkColors?>(
          future: _needsPalette
              ? SonusArtworkPalette.shared.colorsFor(
                  paths.firstOrNull,
                  brightness: Theme.of(context).brightness,
                )
              : null,
          builder: (context, palette) {
            final look = _SleeveLook.of(context, style, palette.data);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: size * style.reveal,
                  top: size * 0.04,
                  width: size * 0.92,
                  height: size * 0.92,
                  child: CustomPaint(
                    painter: _DiscPainter(
                      disc: look.disc,
                      label: look.label,
                      groove: look.groove,
                      clear: style.disc == SleeveDisc.clear,
                    ),
                    child:
                        style.label == SleeveLabel.artwork && paths.isNotEmpty
                        ? Center(
                            child: ClipOval(
                              child: _Cover(
                                path: paths.first,
                                size: size * 0.92 * 0.34,
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  width: size,
                  height: size,
                  child: _Sleeve(
                    paths: paths,
                    size: size,
                    style: style,
                    look: look,
                    typeLabel: style.showTypeLabel ? typeLabel : null,
                    living: living,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  bool get _needsPalette =>
      style.finish == SleeveFinish.artwork ||
      style.disc == SleeveDisc.artwork ||
      style.label == SleeveLabel.artwork;
}

/// The colours a style resolves to in the current theme.
class _SleeveLook {
  const _SleeveLook({
    required this.frame,
    required this.overlay,
    required this.disc,
    required this.label,
    required this.groove,
    required this.ink,
    required this.inkGround,
  });

  final Color frame;
  final Gradient? overlay;
  final Color disc;
  final Color label;
  final Color groove;

  /// The type label's text and its ground, chosen to read 4.5:1.
  final Color ink;
  final Color inkGround;

  static _SleeveLook of(
    BuildContext context,
    PlaylistSleeveStyle style,
    SonusArtworkColors? artwork,
  ) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final gradients = tokens.decoration.allowGradients;
    final art = artwork?.accent ?? colors.accentPrimary;
    final (Color frame, Gradient? overlay) = switch (style.finish) {
      SleeveFinish.theme => (colors.border, null),
      SleeveFinish.artwork => (art, null),
      SleeveFinish.editorial => (colors.textPrimary, null),
      SleeveFinish.cinematic => (
        Colors.black,
        gradients
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xB3000000)],
              )
            : null,
      ),
      SleeveFinish.airy => (
        colors.surface,
        gradients
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.28),
                  Colors.white.withValues(alpha: 0),
                ],
              )
            : null,
      ),
      SleeveFinish.dreamscape => (
        colors.decorationSecondary,
        gradients
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.decorationPrimary.withValues(alpha: 0.35),
                  colors.decorationSecondary.withValues(alpha: 0.35),
                ],
              )
            : null,
      ),
      SleeveFinish.retro => (
        const Color(0xFFB5652B),
        gradients
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFFF2C46D).withValues(alpha: 0.22),
                  const Color(0xFFB5652B).withValues(alpha: 0.22),
                ],
              )
            : null,
      ),
    };
    final disc = switch (style.disc) {
      SleeveDisc.classic => const Color(0xFF111114),
      SleeveDisc.theme => colors.accentPrimary,
      SleeveDisc.artwork => art,
      SleeveDisc.crimson => const Color(0xFF8E1B2C),
      SleeveDisc.ocean => const Color(0xFF14527A),
      SleeveDisc.gold => const Color(0xFFB08A2E),
      SleeveDisc.clear => colors.textPrimary.withValues(alpha: 0.18),
    };
    final label = switch (style.label) {
      SleeveLabel.accent => colors.accentPrimary,
      SleeveLabel.artwork => art,
      SleeveLabel.paper => const Color(0xFFF3EBDD),
      SleeveLabel.minimal => Color.lerp(disc, Colors.white, 0.18)!,
    };
    final groove = disc.computeLuminance() > 0.4
        ? Colors.black.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.10);
    final inkGround = colors.surface.withValues(alpha: 0.92);
    final ink = SonusContrast.ratio(colors.textPrimary, colors.surface) >= 4.5
        ? colors.textPrimary
        : colors.onArtworkScrim;
    return _SleeveLook(
      frame: frame,
      overlay: overlay,
      disc: disc,
      label: label,
      groove: groove,
      ink: ink,
      inkGround: inkGround,
    );
  }
}

class _Sleeve extends StatelessWidget {
  const _Sleeve({
    required this.paths,
    required this.size,
    required this.style,
    required this.look,
    required this.typeLabel,
    required this.living,
  });

  final List<String> paths;
  final double size;
  final PlaylistSleeveStyle style;
  final _SleeveLook look;
  final String? typeLabel;
  final bool living;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final radius = BorderRadius.circular(math.max(4, size * 0.05));
    final label = typeLabel;
    final labelStyle = _labelStyle(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: look.frame,
          width: style.finish == SleeveFinish.editorial ? 2 : 1,
        ),
        boxShadow: tokens.decoration.allowGradients
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: size * 0.08,
                  offset: Offset(0, size * 0.03),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _Collage(paths: paths, size: size, collage: style.collage),
            if (look.overlay case final overlay?)
              DecoratedBox(decoration: BoxDecoration(gradient: overlay)),
            if (label != null && size >= 72)
              Positioned(
                left: size * 0.06,
                bottom: size * 0.06,
                right: size * 0.06,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: size * 0.04,
                      vertical: size * 0.015,
                    ),
                    color: look.inkGround,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: labelStyle.copyWith(
                        color: look.ink,
                        fontSize: math.max(8, size * 0.075),
                      ),
                    ),
                  ),
                ),
              ),
            if (living && size >= 48)
              Positioned(
                top: size * 0.06,
                right: size * 0.06,
                child: Container(
                  padding: EdgeInsets.all(size * 0.025),
                  decoration: BoxDecoration(
                    color: look.inkGround,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: math.max(10, size * 0.1),
                    color: look.ink,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  TextStyle _labelStyle(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final base = text.labelSmall ?? const TextStyle();
    return switch (style.typography) {
      SleeveTypography.theme => base.copyWith(fontWeight: FontWeight.w800),
      SleeveTypography.editorial => base.copyWith(
        fontWeight: FontWeight.w500,
        letterSpacing: 2,
      ),
      SleeveTypography.bold => base.copyWith(
        fontWeight: FontWeight.w900,
        letterSpacing: 0.4,
      ),
      SleeveTypography.classic => base.copyWith(
        fontFamily: 'serif',
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w600,
      ),
    };
  }
}

/// The sleeve's front: the playlist's covers in the chosen arrangement,
/// falling back to fewer tiles (or a generated cover) when it has fewer.
class _Collage extends StatelessWidget {
  const _Collage({
    required this.paths,
    required this.size,
    required this.collage,
  });

  final List<String> paths;
  final double size;
  final SleeveCollage collage;

  @override
  Widget build(BuildContext context) {
    if (paths.isEmpty) return const _GeneratedFront();
    final half = size / 2;
    if (paths.length == 1 || collage == SleeveCollage.single) {
      return _Cover(path: paths.first, size: size);
    }
    if (collage == SleeveCollage.stack) {
      final step = size * 0.08;
      final tile = size - step * (paths.length - 1).clamp(0, 3);
      return ColoredBox(
        color: SonusTheme.of(context).colors.raisedSurface,
        child: Stack(
          children: [
            for (final (i, path) in paths.indexed.toList().reversed)
              Positioned(
                left: step * i,
                top: step * i,
                width: tile,
                height: tile,
                child: _Cover(path: path, size: tile),
              ),
          ],
        ),
      );
    }
    if (paths.length == 2) {
      return Row(
        children: [
          for (final path in paths)
            Expanded(
              child: _Cover(path: path, size: size),
            ),
        ],
      );
    }
    if (paths.length == 3 || collage == SleeveCollage.mosaic) {
      return Row(
        children: [
          SizedBox(
            width: half * 1.2,
            child: _Cover(path: paths[0], size: size),
          ),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: _Cover(path: paths[1], size: half),
                ),
                Expanded(
                  child: _Cover(path: paths[2], size: half),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        for (final row in [paths.sublist(0, 2), paths.sublist(2, 4)])
          Expanded(
            child: Row(
              children: [
                for (final path in row)
                  Expanded(
                    child: _Cover(path: path, size: half),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.path, required this.size});

  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: math.max(1, (size * dpr).round()),
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const _GeneratedFront(),
    );
  }
}

class _GeneratedFront extends StatelessWidget {
  const _GeneratedFront();

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final gradient = tokens.decoration.allowGradients;
    final ground = gradient ? colors.decorationPrimary : colors.raisedSurface;
    final iconColor =
        SonusContrast.ratio(colors.textPrimary, ground) >=
            SonusContrast.ratio(colors.onArtworkScrim, ground)
        ? colors.textPrimary
        : colors.onArtworkScrim;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gradient ? null : colors.raisedSurface,
        gradient: gradient
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.decorationPrimary, colors.decorationSecondary],
              )
            : null,
      ),
      child: LayoutBuilder(
        builder: (context, c) => Center(
          child: Icon(
            Icons.queue_music_rounded,
            size: c.biggest.shortestSide * 0.42,
            color: iconColor,
          ),
        ),
      ),
    );
  }
}

class _DiscPainter extends CustomPainter {
  const _DiscPainter({
    required this.disc,
    required this.label,
    required this.groove,
    required this.clear,
  });

  final Color disc;
  final Color label;
  final Color groove;
  final bool clear;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(center, r, Paint()..color = disc);
    if (clear) {
      canvas.drawCircle(
        center,
        r - 0.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = groove.withValues(alpha: 0.6),
      );
    }
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, r * 0.006)
      ..color = groove;
    for (var f = 0.42; f < 0.97; f += 0.07) {
      canvas.drawCircle(center, r * f, groovePaint);
    }
    canvas.drawCircle(center, r * 0.34, Paint()..color = label);
    canvas.drawCircle(
      center,
      math.max(1.5, r * 0.035),
      Paint()..color = disc.withValues(alpha: 1),
    );
  }

  @override
  bool shouldRepaint(_DiscPainter old) =>
      old.disc != disc ||
      old.label != label ||
      old.groove != groove ||
      old.clear != clear;
}

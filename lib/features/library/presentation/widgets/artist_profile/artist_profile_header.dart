import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_atmosphere_colors.dart';
import '../../../../../core/design/sonus_profile_colors.dart';
import '../../../../../core/design/sonus_theme.dart';
import '../../../application/models/library_artist.dart';
import '../../../domain/profile_title/profile_title_style.dart';
import '../profile_title/sonus_styled_profile_title.dart';

/// The immersive artist hero (App Update 1.5 Expression, B5): the header
/// photo full-bleed under the status bar and toolbar, at the shape the
/// Artist Studio crop frames it (4:3), fading into the artwork's
/// atmosphere, with the artist's name large over the fade.
///
/// Without a header photo the portrait fills the hero, so the artist stays
/// recognisable (spec 9.4); with neither, the name stands over the page's
/// atmosphere (from release artwork when there is some). Only the page
/// shows these images: nothing about the saved artwork changes.
///
/// No statistics, rank or portrait circle (spec 9.1): the listening data
/// stays stored and shown elsewhere.
class ArtistProfileHeader extends StatelessWidget {
  const ArtistProfileHeader({
    super.key,
    required this.artist,
    required this.bannerPath,
    required this.portraitPath,
    required this.atmosphere,
    this.profile,
    this.summary,
    this.trailing,
  });

  final LibraryArtist artist;
  final String? bannerPath;
  final String? portraitPath;
  final SonusAtmosphereColors atmosphere;

  /// The page's full profile colours: when given, the photo melts into the
  /// lit page and the name glows where allowed.
  final SonusProfileColors? profile;

  /// A short line under the name, such as a contributor's projects. The
  /// main artist hero has none (SN-50 B-Q1).
  final String? summary;

  /// Shown under the name and summary, such as the page's compact
  /// playback controls.
  final Widget? trailing;

  /// The banner's shape, as the banner crop editor frames it.
  static const double bannerAspectRatio = 4 / 3;

  /// How far the name rises into the photo's fade.
  static const double nameOverlap = 64;

  /// The photo's height: the banner's shape at this width, but never more
  /// than about half the screen, so the catalog starts on the first screen.
  static double imageHeightFor(BuildContext context, double width) {
    final screen = MediaQuery.sizeOf(context).height;
    final cap = screen <= 0 ? 440.0 : (screen * 0.5).clamp(240.0, 480.0);
    return (width / bannerAspectRatio).clamp(220.0, cap);
  }

  /// The hero's height above the name when there is no photo: room for
  /// the status bar and toolbar, and open space over the atmosphere.
  static double _typographicHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + kToolbarHeight + 96;

  /// The photo shown: the header photo, else the portrait.
  static String? heroImagePath(String? bannerPath, String? portraitPath) {
    for (final path in [bannerPath, portraitPath]) {
      final trimmed = path?.trim();
      if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  /// How far the page scrolls before the name has gone under the toolbar.
  static double collapseOffset(
    BuildContext context, {
    required double width,
    required bool hasBanner,
  }) {
    final imageHeight = hasBanner
        ? imageHeightFor(context, width)
        : _typographicHeight(context);
    return math.max(
      0,
      imageHeight - MediaQuery.paddingOf(context).top - kToolbarHeight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final image = heroImagePath(bannerPath, portraitPath);
    final banner = bannerPath?.trim();
    final isBanner = banner != null && banner.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final imageHeight = image != null
            ? imageHeightFor(context, width)
            : _typographicHeight(context);
        final overlap = image != null
            ? math.min(nameOverlap, imageHeight * 0.22)
            : 0.0;

        // Over the lit page the photo fades itself out, so it melts into
        // the artwork's atmosphere with no band; where the page is plain
        // it fades into the page colour.
        final immersive = profile?.isTinted ?? false;
        final photo = image == null
            ? null
            : _Photo(
                imageKey: ValueKey<String>(
                  isBanner
                      ? 'artist-profile-banner-${artist.artistId}'
                      : 'artist-profile-hero-portrait-${artist.artistId}',
                ),
                path: image,
                width: width,
                // A portrait is framed on the face: its upper part.
                alignment: isBanner
                    ? Alignment.topCenter
                    : const Alignment(0, -0.35),
              );

        return Stack(
          key: const ValueKey<String>('artist-profile-hero'),
          children: [
            SizedBox(
              height: imageHeight,
              width: double.infinity,
              child: photo == null
                  ? (immersive
                        ? const SizedBox.expand(
                            key: ValueKey<String>(
                              'artist-profile-banner-fallback',
                            ),
                          )
                        : _AtmosphereBackdrop(atmosphere: atmosphere))
                  : immersive
                  ? ShaderMask(
                      key: const ValueKey<String>('artist-profile-banner-fade'),
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFFFFFFFF),
                          Color(0xFFFFFFFF),
                          Color(0x00FFFFFF),
                        ],
                        stops: [0, 0.62, 1],
                      ).createShader(bounds),
                      child: photo,
                    )
                  : photo,
            ),
            if (photo != null)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imageHeight,
                child: IgnorePointer(
                  child: _Fades(
                    atmosphere: atmosphere,
                    topInset: MediaQuery.paddingOf(context).top,
                    scrimOnly: immersive,
                  ),
                ),
              ),
            // A soft local ground under the name only, so it reads over any
            // photo without darkening the whole picture.
            if (immersive && photo != null)
              Positioned(
                key: const ValueKey<String>('artist-profile-identity-scrim'),
                left: 0,
                right: 0,
                top: imageHeight - overlap - 48,
                height: overlap + 120,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          atmosphere.background.withValues(alpha: 0),
                          atmosphere.background.withValues(alpha: 0.38),
                          atmosphere.background.withValues(alpha: 0.38),
                          atmosphere.background.withValues(alpha: 0),
                        ],
                        stops: const [0, 0.4, 0.7, 1],
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                imageHeight - overlap,
                gutter,
                0,
              ),
              child: _Identity(
                artist: artist,
                atmosphere: atmosphere,
                summary: summary,
                profile: profile,
                trailing: trailing,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({
    required this.imageKey,
    required this.path,
    required this.width,
    required this.alignment,
  });

  final Key imageKey;
  final String path;
  final double width;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context)).round();

    return Image.file(
      File(path),
      key: imageKey,
      fit: BoxFit.cover,
      alignment: alignment,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stackTrace) =>
          const SizedBox.expand(key: ValueKey('artist-profile-banner-error')),
    );
  }
}

/// The hero without any photo on a plain page: a soft wash of the accent,
/// or the page colour where gradients are off (B-Q21).
class _AtmosphereBackdrop extends StatelessWidget {
  const _AtmosphereBackdrop({required this.atmosphere});

  final SonusAtmosphereColors atmosphere;

  @override
  Widget build(BuildContext context) {
    if (!SonusTheme.of(context).decoration.allowGradients) {
      return ColoredBox(
        key: const ValueKey<String>('artist-profile-banner-fallback'),
        color: atmosphere.background,
      );
    }

    return DecoratedBox(
      key: const ValueKey<String>('artist-profile-banner-fallback'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              atmosphere.accent.withValues(alpha: 0.28),
              atmosphere.surface,
            ),
            atmosphere.background,
          ],
        ),
      ),
    );
  }
}

/// A light scrim under the status bar and toolbar, and (over a plain page)
/// the fade from the photo into the page colour.
class _Fades extends StatelessWidget {
  const _Fades({
    required this.atmosphere,
    required this.topInset,
    this.scrimOnly = false,
  });

  final SonusAtmosphereColors atmosphere;
  final double topInset;

  /// Only the scrim under the bars: the photo fades itself.
  final bool scrimOnly;

  @override
  Widget build(BuildContext context) {
    final background = scrimOnly
        ? atmosphere.background.withValues(alpha: 0)
        : atmosphere.background;

    return LayoutBuilder(
      builder: (context, constraints) {
        final total = constraints.maxHeight <= 0 ? 1.0 : constraints.maxHeight;
        final scrimEnd = ((topInset + kToolbarHeight) / total).clamp(0.0, 0.4);

        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, scrimEnd, 0.5, 1],
              colors: [
                Colors.black.withValues(alpha: 0.34),
                Colors.black.withValues(alpha: 0),
                background.withValues(alpha: 0),
                background,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Identity extends StatelessWidget {
  const _Identity({
    required this.artist,
    required this.atmosphere,
    required this.summary,
    required this.profile,
    required this.trailing,
  });

  final LibraryArtist artist;
  final SonusAtmosphereColors atmosphere;
  final String? summary;
  final SonusProfileColors? profile;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final profile = this.profile;
    const shadow = [ui.Shadow(blurRadius: 14, color: Color(0x66000000))];
    // The name glows in the artwork's light where glow is allowed.
    final nameShadows = profile != null && profile.hasGlow
        ? [...shadow, ui.Shadow(blurRadius: 28, color: profile.glow)]
        : shadow;
    final pageGround = profile?.background ?? atmosphere.background;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SonusStyledProfileTitle(
          artist.name,
          target: ProfileTitleTarget.artist(artist.artistId),
          surface: ProfileTitleSurface.artistHero,
          textKey: ValueKey<String>('artist-profile-name-${artist.artistId}'),
          style: ProfileTitleSurface.artistHero.baseStyle(
            context,
            shadows: nameShadows,
          ),
          // The name stands where the photo has faded into the page.
          grounds: [pageGround, atmosphere.surface],
        ),
        if (summary case final summary?) ...[
          const SizedBox(height: 6),
          Text(
            summary,
            key: const ValueKey<String>('artist-profile-summary'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
        if (trailing case final trailing?) ...[
          const SizedBox(height: 14),
          trailing,
        ],
      ],
    );
  }
}

/// One or two initials for an artist without a portrait.
String artistInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();

  if (parts.isEmpty) {
    return '?';
  }

  if (parts.length == 1) {
    return parts.first.substring(0, 1).toUpperCase();
  }

  return '${parts.first.substring(0, 1)}'
          '${parts.last.substring(0, 1)}'
      .toUpperCase();
}

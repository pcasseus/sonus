// Album Profile V2 (App Update 1.5 Expression, acceptance item 11): the
// page's ground and its toolbar chrome. Album-local: the shared profile
// chrome (sonus_immersive_profile.dart) is also part of the protected Now
// Playing screen, and the Artist Profile keeps its own.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_profile_colors.dart';
import '../../../../../core/design/sonus_theme.dart';
import 'album_artwork_stage.dart';

/// The ground behind the whole Album Profile, still while the content
/// scrolls: the cover's colour from top to bottom where the page is
/// tinted ([SonusProfileColors.background] into
/// [SonusProfileColors.backgroundDeep]), the theme's flat colour
/// otherwise. No light pools: the artwork itself (the stage's derived
/// layer) carries the top of the page, so nothing reads as a separate
/// coloured box around it.
class AlbumProfileBackdrop extends StatelessWidget {
  const AlbumProfileBackdrop({
    super.key,
    required this.profile,
    required this.child,
  });

  final SonusProfileColors profile;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: DecoratedBox(
            key: const ValueKey<String>('album-profile-background'),
            decoration: BoxDecoration(
              color: profile.isTinted ? null : profile.background,
              gradient: profile.isTinted
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [profile.background, profile.backgroundDeep],
                      stops: const [0.2, 1],
                    )
                  : null,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        child,
      ],
    );
  }
}

/// A toolbar control (back, release actions) on a small round ground, so
/// it reads over the artwork. Once the toolbar has filled in ([collapsed])
/// the ground fades away where effects are allowed, leaving the plain
/// control on the bar; under High contrast it stays solid with a border,
/// and under Low effects solid. At least 48 dp, from its button.
class AlbumToolbarDisc extends StatelessWidget {
  const AlbumToolbarDisc({
    super.key,
    required this.background,
    required this.collapsed,
    required this.child,
    this.light,
  });

  /// The page's ground colour, which the disc is a translucent circle of.
  final Color background;
  final ValueListenable<bool> collapsed;
  final Widget child;

  /// The cover's light, once measured: the disc is just opaque enough for
  /// its icon to keep 3:1 over the cover's top (never less than [alpha]).
  final ValueListenable<AlbumArtworkLight?>? light;

  /// The disc's least opacity over the artwork.
  static const double alpha = 0.46;

  static final ValueNotifier<AlbumArtworkLight?> _unmeasured =
      ValueNotifier<AlbumArtworkLight?>(null);

  /// The disc's opacity for an icon in [icon] over [light].
  static double alphaFor(
    Color background,
    Color icon,
    AlbumArtworkLight? light,
  ) => math.max(
    alpha,
    albumScrimAlpha(
      ground: background,
      texts: [icon],
      tone: AlbumToneMap.identity,
      artwork: light?.topExtremes,
      minimum: 3,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final decoration = tokens.decoration;
    final solid = decoration.highContrast || decoration.lowEffects;
    final measured = light ?? _unmeasured;
    // Glass over the artwork where effects are allowed: the cover blurred
    // through a translucent disc of the page colour, with a faint rim.
    final glass = decoration.allowGradients && !solid;
    final rim = tokens.colors.textPrimary.withValues(alpha: 0.18);
    return Center(
      child: ListenableBuilder(
        listenable: Listenable.merge([collapsed, measured]),
        builder: (context, child) {
          final disc = AnimatedContainer(
            duration: tokens.motion.reduced
                ? Duration.zero
                : const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: background.withValues(
                alpha: solid
                    ? 1
                    : collapsed.value
                    ? 0
                    : alphaFor(
                        background,
                        tokens.colors.textPrimary,
                        measured.value,
                      ),
              ),
              border: decoration.highContrast
                  ? Border.all(color: tokens.colors.border)
                  : glass && !collapsed.value
                  ? Border.all(color: rim, width: 0.6)
                  : null,
            ),
            child: child,
          );
          if (!glass || collapsed.value) return disc;
          return ClipOval(
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: disc,
            ),
          );
        },
        child: child,
      ),
    );
  }
}

/// The release's title in the toolbar, compact and on one line, shown
/// once the hero's title has scrolled away ([collapsed]); invisible
/// before. Not read by screen readers: the hero's title is the page's
/// heading, and is read once.
class AlbumToolbarTitle extends StatelessWidget {
  const AlbumToolbarTitle({
    super.key,
    required this.title,
    required this.collapsed,
  });

  final String title;
  final ValueListenable<bool> collapsed;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final style = Theme.of(context).textTheme.titleMedium?.copyWith(
      color: tokens.colors.textPrimary,
      fontWeight: FontWeight.w700,
    );
    final reduced = tokens.motion.reduced;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: ValueListenableBuilder<bool>(
          valueListenable: collapsed,
          builder: (context, collapsed, _) => TweenAnimationBuilder<double>(
            tween: Tween<double>(end: collapsed ? 1 : 0),
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Opacity(
              key: const ValueKey<String>('album-profile-toolbar-title'),
              opacity: t,
              child: Transform.translate(
                // Rises into place; still under Reduce motion.
                offset: Offset(0, reduced ? 0 : (1 - t) * 6),
                child: child,
              ),
            ),
            child: MediaQuery.withClampedTextScaling(
              // One line in a 56 dp bar, also with large text.
              maxScaleFactor: 1.6,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: style,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The toolbar's fill once the hero's title has gone under it
/// ([visible]): frosted (a blur under a near-opaque page colour, opaque
/// enough that the title and controls keep 4.5:1 over anything passing
/// beneath) where effects are allowed, solid with a bottom border under
/// High contrast, solid under Low effects and Decoration Off. Nothing is
/// drawn while the hero is in view.
class AlbumToolbarFill extends StatelessWidget {
  const AlbumToolbarFill({
    super.key,
    required this.profile,
    required this.visible,
  });

  final SonusProfileColors profile;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final decoration = tokens.decoration;
    final ground = profile.background.withValues(alpha: 1);
    final frosted = decoration.allowGradients;
    final alpha = frosted
        ? math.max(
            0.9,
            albumScrimAlpha(
              ground: ground,
              texts: [profile.textPrimary],
              tone: AlbumToneMap.identity,
            ),
          )
        : 1.0;
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: visible ? 1 : 0),
        duration: tokens.motion.reduced
            ? Duration.zero
            : const Duration(milliseconds: 180),
        builder: (context, t, _) {
          if (t == 0) return const SizedBox.shrink();
          final fill = DecoratedBox(
            decoration: BoxDecoration(
              color: ground.withValues(alpha: alpha * t),
              // The page's own colour, with no line: the toolbar reads as
              // the top of the page the tracks scroll under. High contrast
              // keeps a solid edge.
              border: decoration.highContrast
                  ? Border(
                      bottom: BorderSide(
                        color: tokens.colors.border,
                        width: 1.5,
                      ),
                    )
                  : null,
            ),
            child: const SizedBox.expand(),
          );
          return KeyedSubtree(
            key: const ValueKey<String>('album-profile-toolbar-fill'),
            child: frosted
                ? ClipRect(
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: 18 * t,
                        sigmaY: 18 * t,
                      ),
                      child: fill,
                    ),
                  )
                : fill,
          );
        },
      ),
    );
  }
}

/// A soft shade behind the status bar while the artwork is under it
/// (Album Profile V2): the page colour taken towards the icons' opposite
/// ([shadeOf]), just dense enough at the top for the system icons to keep
/// 3:1 over this cover's top ([AlbumArtworkLight.topExtremes]), fading to
/// nothing at the toolbar's lower edge. A dark cover needs none; a
/// near-white one gets a deep shade. Nothing where effects are off (the
/// page is flat there) or once the toolbar has filled in.
class AlbumStatusProtection extends StatelessWidget {
  const AlbumStatusProtection({
    super.key,
    required this.ground,
    required this.icon,
    required this.statusBar,
    required this.light,
  });

  final Color ground;

  /// The colour of the status bar's icons and the toolbar's controls.
  final Color icon;

  /// The status bar's height.
  final double statusBar;
  final AlbumArtworkLight? light;

  /// How far below the status bar the shade fades out.
  static const double fadeBelow = 24;

  /// [ground] halfway to black under light icons, halfway to white under
  /// dark ones: a shade of the page that always sets the icons off, also
  /// where the page's own colour is lighter than the cover.
  static Color shadeOf(Color ground, Color icon) {
    final towards = icon.computeLuminance() > 0.5
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
    return Color.lerp(ground.withValues(alpha: 1), towards, 0.5)!;
  }

  @override
  Widget build(BuildContext context) {
    if (!SonusTheme.of(context).decoration.allowGradients) {
      return const SizedBox.shrink();
    }
    final solid = shadeOf(ground, icon);
    final alpha = albumScrimAlpha(
      ground: solid,
      texts: [icon],
      tone: AlbumToneMap.identity,
      artwork: light?.topExtremes,
      minimum: 3,
    );
    if (alpha == 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final status = height <= 0
              ? 0.0
              : (statusBar / height).clamp(0.0, 1.0);
          // Gone a little below the status bar: the toolbar's controls
          // carry their own glass, so the cover stays bright under them.
          final end = height <= 0
              ? 1.0
              : ((statusBar + fadeBelow) / height).clamp(status, 1.0);
          return DecoratedBox(
            key: const ValueKey<String>('album-profile-status-protection'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  solid.withValues(alpha: alpha),
                  solid.withValues(alpha: alpha * 0.85),
                  solid.withValues(alpha: 0),
                ],
                stops: [0, status, end],
              ),
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

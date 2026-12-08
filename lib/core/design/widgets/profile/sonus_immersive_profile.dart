// Shared parts of the immersive Artist and Album Profiles (App Update 1.5
// Expression, B5): the artwork bleed, the minimal navigation chrome, the
// hero title and the interpunct metadata line.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../sonus_font_catalog.dart';
import '../../sonus_profile_effects.dart';
import '../../sonus_theme.dart';
import '../sonus_artwork_environment.dart';
import '../sonus_display_text.dart';
import '../sonus_word_fit_text.dart';

/// The artwork running out of the hero and down into the page: decoded
/// small, softly blurred and tone-mapped like the page's environment
/// ([SonusArtworkEnvironment]) so text stays readable over it, and faded
/// to nothing at its lower edge so there is no band or seam.
///
/// Fills its parent. Draws nothing without artwork or where the profile
/// draws no backdrop (Decoration Off and Low effects); High contrast draws
/// it restrained (darker, less colour). Never read by screen readers.
class SonusArtworkBleed extends StatelessWidget {
  const SonusArtworkBleed({
    super.key,
    required this.artworkPath,
    this.vivid = false,
  });

  final String? artworkPath;

  /// Keeps more of the artwork's colour and light (Now Playing); never
  /// under High contrast, which stays restrained.
  final bool vivid;

  /// Decoded this wide: enough for soft shapes, never the full image.
  static const int decodeWidth = 96;
  static const double blurSigma = 22;

  @override
  Widget build(BuildContext context) {
    final path = artworkPath?.trim();
    final mode = sonusProfileBackdropMode(SonusTheme.of(context).decoration);
    if (path == null || path.isEmpty || mode == SonusProfileBackdropMode.none) {
      return const SizedBox.shrink();
    }
    final restrained = mode == SonusProfileBackdropMode.restrained;
    return ExcludeSemantics(
      child: RepaintBoundary(
        // The blur spreads past its box; clipped, so nothing shows below
        // the faded edge.
        child: ClipRect(
          child: ShaderMask(
            key: const ValueKey<String>('sonus-artwork-bleed'),
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFFFFF), Color(0xCCFFFFFF), Color(0x00FFFFFF)],
              stops: [0, 0.5, 1],
            ).createShader(rect),
            child: ColorFiltered(
              colorFilter: vivid && !restrained
                  ? SonusArtworkEnvironment.vividToneMap()
                  : SonusArtworkEnvironment.toneMap(restrained: restrained),
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                  tileMode: TileMode.mirror,
                ),
                child: Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: decodeWidth,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A profile toolbar control (back, actions) on a small round scrim, so it
/// reads over any artwork without a bar behind it (spec 11.5). Opaque under
/// High contrast and Low effects.
class SonusProfileNavScrim extends StatelessWidget {
  const SonusProfileNavScrim({
    super.key,
    required this.background,
    required this.child,
  });

  /// The page's ground colour, which the scrim is a translucent disc of.
  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final decoration = SonusTheme.of(context).decoration;
    final solid = decoration.highContrast || decoration.lowEffects;
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: background.withValues(alpha: solid ? 1 : 0.46),
          border: decoration.highContrast
              ? Border.all(color: SonusTheme.of(context).colors.border)
              : null,
        ),
        child: child,
      ),
    );
  }
}

/// The back control of a profile, on its scrim; null when there is no
/// route to go back to.
Widget? sonusProfileBackButton(BuildContext context, Color background) {
  final route = ModalRoute.of(context);
  if (route == null || !route.impliesAppBarDismissal) return null;
  return SonusProfileNavScrim(
    key: const ValueKey<String>('sonus-profile-back'),
    background: background,
    child: const BackButton(),
  );
}

/// A soft scrim behind the status bar and the toolbar controls, so system
/// icons and the controls stay legible over the artwork and over content
/// scrolling under them. No bar and no title (spec 11.5). Where gradients
/// are not allowed (Decoration Off, High contrast, Low effects) the page
/// colour fills the toolbar once content has scrolled under it.
class SonusProfileTopScrim extends StatelessWidget {
  const SonusProfileTopScrim({
    super.key,
    required this.background,
    this.scrolledUnder = false,
  });

  final Color background;

  /// Whether content has scrolled under the toolbar.
  final bool scrolledUnder;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    if (!tokens.decoration.allowGradients) {
      return AnimatedOpacity(
        key: const ValueKey<String>('sonus-profile-top-scrim'),
        opacity: scrolledUnder ? 1 : 0,
        duration: tokens.motion.reduced
            ? Duration.zero
            : const Duration(milliseconds: 160),
        child: ColoredBox(color: background, child: const SizedBox.expand()),
      );
    }
    return IgnorePointer(
      child: AnimatedContainer(
        key: const ValueKey<String>('sonus-profile-top-scrim'),
        duration: tokens.motion.reduced
            ? Duration.zero
            : const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          // Over the hero, a light veil; once content scrolls under the
          // controls, a deeper one that only fades out at its lower edge,
          // so passing text never runs through the controls.
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: scrolledUnder
                ? [
                    background.withValues(alpha: 0.94),
                    background.withValues(alpha: 0.86),
                    background.withValues(alpha: 0),
                  ]
                : [
                    background.withValues(alpha: 0.42),
                    background.withValues(alpha: 0.2),
                    background.withValues(alpha: 0),
                  ],
            stops: const [0, 0.72, 1],
          ),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// A profile's name or title in the theme's Display role and display case
/// (B3), as large as the hero allows: it wraps between words, shrinks only
/// a single word too wide for the line, and is read once, in its original
/// case, as the page's heading.
///
/// Text scaling applies, up to [maxScaledSize]: display text is already
/// large, and an uncapped 2x would push the page below the first screen.
class SonusProfileTitle extends StatelessWidget {
  const SonusProfileTitle(
    this.text, {
    super.key,
    required this.style,
    this.textKey,
    this.textAlign,
    this.maxLines = 3,
    this.maxScaledSize = 72,
  });

  final String text;
  final TextStyle style;
  final Key? textKey;
  final TextAlign? textAlign;
  final int maxLines;
  final double maxScaledSize;

  @override
  Widget build(BuildContext context) {
    final upper = SonusDisplayText.uppercaseOf(context);
    final size = style.fontSize ?? 32;
    return Semantics(
      header: true,
      label: text,
      excludeSemantics: true,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: math.max(1, maxScaledSize / size),
        child: SonusWordFitText(
          upper ? text.toUpperCase() : text,
          textKey: textKey,
          style: SonusFontCatalog.within(style),
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
        ),
      ),
    );
  }
}

/// Metadata items separated by interpuncts ("Standard · 11 tracks ·
/// 33 min"). Lines wrap between items, never inside a short item and never
/// before a dot; empty items are left out, and nothing is drawn when none
/// remain. Read as one phrase with the items separated by commas.
class SonusProfileMetaLine extends StatelessWidget {
  const SonusProfileMetaLine(
    this.items, {
    super.key,
    required this.style,
    this.alignment = WrapAlignment.start,
  });

  final List<String?> items;
  final TextStyle? style;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final item in items)
        if (item != null && item.trim().isNotEmpty) item.trim(),
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    final style = this.style?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      container: true,
      label: shown.join(', '),
      excludeSemantics: true,
      child: Wrap(
        alignment: alignment,
        runSpacing: 2,
        children: [
          for (final (index, item) in shown.indexed)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(item, style: style)),
                if (index < shown.length - 1) Text('  ·  ', style: style),
              ],
            ),
        ],
      ),
    );
  }
}

/// Artwork shown at its own shape (square, portrait or wide) within
/// [maxWidth] x [maxHeight], so no cover is forced into one composition
/// (spec 11.1). Its saved crop is the file itself and is shown as is.
///
/// Until the picture's shape is known, and on errors, it is square. Very
/// tall or very wide pictures are framed at [minAspect] or [maxAspect].
class SonusShapedArtwork extends StatefulWidget {
  const SonusShapedArtwork({
    super.key,
    required this.path,
    required this.maxWidth,
    required this.maxHeight,
    required this.fallback,
    this.imageKey,
    this.borderRadius = 12,
    this.shadows,
    this.border,
    this.minAspect = 0.66,
    this.maxAspect = 1.78,
  });

  final String? path;
  final double maxWidth;
  final double maxHeight;
  final Widget fallback;
  final Key? imageKey;
  final double borderRadius;
  final List<BoxShadow>? shadows;
  final BoxBorder? border;
  final double minAspect;
  final double maxAspect;

  @override
  State<SonusShapedArtwork> createState() => _SonusShapedArtworkState();
}

class _SonusShapedArtworkState extends State<SonusShapedArtwork> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: (error, stackTrace) {},
  );
  double _aspect = 1;
  ImageProvider? _provider;

  ImageProvider? _providerFor(BuildContext context) {
    final path = widget.path?.trim();
    if (path == null || path.isEmpty) return null;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    // Decoded at its display width (in 64 px steps, so small layout
    // changes reuse the decoded picture), never at full resolution.
    final width = ((widget.maxWidth * ratio / 64).floor() * 64).clamp(64, 2048);
    return ResizeImage(FileImage(File(path)), width: width);
  }

  void _onImage(ImageInfo info, bool synchronous) {
    final image = info.image;
    final aspect = (image.width / image.height).clamp(
      widget.minAspect,
      widget.maxAspect,
    );
    info.dispose();
    if (!mounted || (aspect - _aspect).abs() < 0.001) return;
    setState(() => _aspect = aspect);
  }

  void _resolve() {
    final provider = _providerFor(context);
    if (provider == _provider) return;
    _provider = provider;
    _stream?.removeListener(_listener);
    _stream = provider?.resolve(createLocalImageConfiguration(context));
    _stream?.addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(SonusShapedArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.maxWidth != widget.maxWidth) {
      _resolve();
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    final aspect = provider == null ? 1.0 : _aspect;
    final width = math.min(widget.maxWidth, widget.maxHeight * aspect);
    final height = width / aspect;
    final radius = BorderRadius.circular(widget.borderRadius);
    return AnimatedContainer(
      duration: SonusTheme.of(context).motion.reduced
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: widget.shadows,
        border: widget.border,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: provider == null
            ? widget.fallback
            : Image(
                key: widget.imageKey,
                image: provider,
                fit: BoxFit.cover,
                width: width,
                height: height,
                // Keeps the previous edition's cover until the next one is
                // ready, so switching editions never flashes empty.
                gaplessPlayback: true,
                errorBuilder: (context, error, stackTrace) => widget.fallback,
              ),
      ),
    );
  }
}

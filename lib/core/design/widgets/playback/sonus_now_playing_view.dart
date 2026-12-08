import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../sonus_artwork_palette.dart';
import '../../sonus_atmosphere_colors.dart';
import '../../sonus_theme.dart';
import '../profile/sonus_immersive_profile.dart';
import '../sonus_artwork_frame.dart';
import '../sonus_artwork_atmosphere_builder.dart';
import '../sonus_word_fit_text.dart';
import 'sonus_playback_controls.dart';
import 'sonus_playback_progress.dart';

/// The Sonus Now Playing layout: an artwork-owned environment (App Update
/// 1.5 Expression, B6). A soft, tone-mapped extension of the cover fills
/// the upper screen behind the status bar and fades into the artwork's
/// atmosphere; the cover itself sits at its own shape (square, portrait or
/// wide) above the title and artist, the theme's progress treatment, the
/// playback controls, and Queue and Lyrics on light glass.
///
/// Low effects and Decoration Off draw no extension (no blur); High
/// contrast draws it restrained and gives the glass a solid ground.
///
/// Presentation only. The player page supplies the values and callbacks;
/// nothing here talks to the playback engine, so integrating it is a small
/// mapping in the player feature.
class SonusNowPlayingView extends StatelessWidget {
  const SonusNowPlayingView({
    super.key,
    required this.title,
    required this.artist,
    required this.position,
    required this.duration,
    required this.isPlaying,
    this.album,
    this.artworkPath,
    this.artworkPalette,
    this.isLoading = false,
    this.shuffleEnabled = false,
    this.repeat = SonusRepeatDisplay.off,
    this.onSeek,
    this.onPlayPause,
    this.onPrevious,
    this.onNext,
    this.onToggleShuffle,
    this.onCycleRepeat,
    this.onOpenQueue,
    this.onOpenLyrics,
    this.onOpenArtist,
    this.notice,
    this.keyPrefix,
  });

  final String title;
  final String artist;
  final String? album;
  final String? artworkPath;
  final SonusArtworkPalette? artworkPalette;

  final Duration position;
  final Duration? duration;
  final bool isPlaying;
  final bool isLoading;
  final bool shuffleEnabled;
  final SonusRepeatDisplay repeat;

  final ValueChanged<Duration>? onSeek;
  final VoidCallback? onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onToggleShuffle;
  final VoidCallback? onCycleRepeat;
  final VoidCallback? onOpenQueue;
  final VoidCallback? onOpenLyrics;

  /// Makes the artist line a link, when the player can open the profile.
  final VoidCallback? onOpenArtist;

  /// For example a playback error, shown directly under the song so it is
  /// seen without scrolling.
  final Widget? notice;

  /// Keys the parts `<prefix>-artwork`, `-title`, `-artist`, `-album`,
  /// `-seek`, `-elapsed`, `-queue`, `-lyrics` and the controls (see
  /// [SonusPlaybackControls.keyPrefix]). Without it the view uses its own
  /// `sonus-now-playing-*` keys.
  final String? keyPrefix;

  ValueKey<String> _key(String name) =>
      ValueKey<String>('${keyPrefix ?? 'sonus-now-playing'}-$name');

  /// Width from which artwork sits beside the controls (landscape, tablets).
  static const double wideLayoutWidth = 720;

  /// The smallest artwork in the narrow layout. Below this the page
  /// scrolls instead of shrinking the artwork further.
  static const double minNarrowArtworkSize = 120;

  static const double _artworkGap = 24;

  @override
  Widget build(BuildContext context) {
    return SonusArtworkAtmosphereBuilder(
      artworkPath: artworkPath,
      palette: artworkPalette,
      builder: (context, atmosphere) => DecoratedBox(
        key: const ValueKey<String>('sonus-now-playing-view'),
        decoration: BoxDecoration(
          gradient: atmosphere.isTinted
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [atmosphere.surface, atmosphere.background],
                )
              : null,
          color: atmosphere.isTinted ? null : atmosphere.background,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            fit: StackFit.expand,
            children: [
              // The cover's extension, behind the status bar and the
              // controls above it: decoded small, blurred once, still while
              // playback moves (its own layer).
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: constraints.maxHeight * 0.74,
                child: SonusArtworkBleed(
                  key: const ValueKey<String>('sonus-now-playing-backdrop'),
                  artworkPath: artworkPath,
                  vivid: true,
                ),
              ),
              // Keeps the status bar and the toolbar controls legible over
              // a bright extension.
              if (atmosphere.isTinted)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: MediaQuery.paddingOf(context).top + 96,
                  child: const IgnorePointer(
                    child: DecoratedBox(
                      key: ValueKey<String>('sonus-now-playing-top-scrim'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x52000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  ),
                ),
              _layout(context, constraints, atmosphere),
            ],
          ),
        ),
      ),
    );
  }

  Widget _layout(
    BuildContext context,
    BoxConstraints constraints,
    SonusAtmosphereColors atmosphere,
  ) {
    final gutter = SonusTheme.of(context).metrics.pageGutter;
    final wide = constraints.maxWidth >= wideLayoutWidth;
    // System bars, or an app bar drawn over the atmosphere.
    final insets = MediaQuery.paddingOf(context);

    if (wide) {
      final artSize =
          (constraints.maxHeight - gutter * 2 - insets.top - insets.bottom)
              .clamp(160.0, constraints.maxWidth * 0.42);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          gutter + insets.left,
          gutter + insets.top,
          gutter + insets.right,
          gutter + insets.bottom,
        ),
        child: Row(
          children: [
            _Artwork(
              artworkKey: _key('artwork'),
              path: artworkPath,
              size: artSize,
              atmosphere: atmosphere,
            ),
            SizedBox(width: gutter * 2),
            Expanded(
              child: SingleChildScrollView(
                child: _details(context, atmosphere),
              ),
            ),
          ],
        ),
      );
    }

    // The artwork's preferred size. [_ArtworkOverDetails] shrinks it
    // (never below [minNarrowArtworkSize]) when the details below it
    // would otherwise push the page a few pixels past the screen.
    final preferredArtSize = [
      constraints.maxWidth - gutter * 2,
      (constraints.maxHeight - insets.top) * 0.46,
      420.0,
    ].reduce((a, b) => a < b ? a : b).clamp(minNarrowArtworkSize, 420.0);
    final topPadding = 12 + insets.top;
    final bottomPadding = 24 + insets.bottom;

    // Scrolls only when the content cannot fit at the smallest
    // artwork size (large text, short screens). Content fades out as
    // it scrolls under the app bar, instead of meeting a solid slab
    // there.
    return _TopFade(
      key: _key('top-fade'),
      fadeStart: insets.top,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(gutter, topPadding, gutter, bottomPadding),
        child: _ArtworkOverDetails(
          preferredArtworkSize: preferredArtSize,
          minArtworkSize: minNarrowArtworkSize,
          availableHeight: constraints.maxHeight - topPadding - bottomPadding,
          gap: _artworkGap,
          artwork: LayoutBuilder(
            builder: (context, artworkConstraints) => _Artwork(
              artworkKey: _key('artwork'),
              path: artworkPath,
              size: artworkConstraints.maxWidth,
              atmosphere: atmosphere,
            ),
          ),
          details: _details(context, atmosphere),
        ),
      ),
    );
  }

  Widget _details(BuildContext context, SonusAtmosphereColors atmosphere) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final notice = this.notice;
    final album = this.album;
    final onOpenArtist = this.onOpenArtist;

    final artistText = Text(
      artist,
      key: _key('artist'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleMedium?.copyWith(
        color: onOpenArtist == null ? colors.textSecondary : atmosphere.accent,
        fontWeight: FontWeight.w600,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          // A long single word shrinks to fit instead of breaking.
          child: SonusWordFitText(
            title,
            textKey: _key('title'),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w900,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: onOpenArtist == null
              ? artistText
              : InkWell(
                  onTap: onOpenArtist,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: 1,
                      child: artistText,
                    ),
                  ),
                ),
        ),
        if (album != null && album.trim().isNotEmpty)
          Text(
            album,
            key: _key('album'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        if (notice != null) ...[const SizedBox(height: 12), notice],
        const SizedBox(height: 18),
        SonusPlaybackProgress(
          key: _key('seek'),
          elapsedKey: _key('elapsed'),
          position: position,
          duration: duration,
          onSeek: onSeek,
          accentColor: atmosphere.isTinted ? atmosphere.accent : null,
        ),
        const SizedBox(height: 12),
        SonusPlaybackControls(
          isPlaying: isPlaying,
          isLoading: isLoading,
          shuffleEnabled: shuffleEnabled,
          repeat: repeat,
          onPlayPause: onPlayPause,
          onPrevious: onPrevious,
          onNext: onNext,
          onToggleShuffle: onToggleShuffle,
          onCycleRepeat: onCycleRepeat,
          accentColor: atmosphere.isTinted ? atmosphere.accent : null,
          onAccentColor: atmosphere.isTinted ? atmosphere.onAccent : null,
          keyPrefix: keyPrefix,
        ),
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            _GlassAction(
              buttonKey: _key('queue'),
              onPressed: onOpenQueue,
              icon: Icons.queue_music_rounded,
              label: 'Queue',
              atmosphere: atmosphere,
            ),
            _GlassAction(
              buttonKey: _key('lyrics'),
              onPressed: onOpenLyrics,
              icon: Icons.lyrics_outlined,
              label: 'Lyrics',
              atmosphere: atmosphere,
            ),
          ],
        ),
      ],
    );
  }
}

/// The cover at its own shape within a [size] square (the layout's slot),
/// with a soft depth under it where glow is allowed. Keyed on the visible
/// picture, so its rect is the cover's own.
class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.artworkKey,
    required this.path,
    required this.size,
    required this.atmosphere,
  });

  final Key artworkKey;
  final String? path;
  final double size;
  final SonusAtmosphereColors atmosphere;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final depth = atmosphere.isTinted && tokens.decoration.allowGlow;
    final fallback = ColoredBox(
      color: tokens.colors.artworkPlaceholder,
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: size * 0.4,
          color: tokens.colors.onArtworkPlaceholder,
        ),
      ),
    );
    final path = this.path?.trim();

    // A wide cover sits at the foot of its square, against the song's
    // details; the space goes above it, under the toolbar.
    return Align(
      alignment: Alignment.bottomCenter,
      child: path == null || path.isEmpty
          ? SonusArtworkFrame(key: artworkKey, size: size, child: fallback)
          : SonusShapedArtwork(
              key: artworkKey,
              path: path,
              maxWidth: size,
              maxHeight: size,
              fallback: fallback,
              borderRadius: tokens.metrics.artworkRadius,
              border: tokens.decoration.highContrast
                  ? Border.all(color: tokens.colors.border)
                  : null,
              shadows: depth
                  ? const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 44,
                        offset: Offset(0, 20),
                      ),
                    ]
                  : null,
            ),
    );
  }
}

/// Queue or Lyrics on light glass: a translucent, rounded capsule of the
/// artwork's surface with a faint rim, no box or heavy outline (spec 12.2).
/// Solid with a border under High contrast; plain where effects are low.
class _GlassAction extends StatelessWidget {
  const _GlassAction({
    required this.buttonKey,
    required this.onPressed,
    required this.icon,
    required this.label,
    required this.atmosphere,
  });

  final Key buttonKey;
  final VoidCallback? onPressed;
  final IconData icon;
  final String label;
  final SonusAtmosphereColors atmosphere;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final decoration = tokens.decoration;
    final solid = decoration.highContrast || !atmosphere.isTinted;
    final fill = solid
        ? colors.surface
        : atmosphere.surface.withValues(
            alpha: decoration.lowEffects ? 0.72 : 0.42,
          );
    final rim = decoration.highContrast
        ? colors.border
        : colors.textPrimary.withValues(alpha: solid ? 0.14 : 0.1);

    return TextButton.icon(
      key: buttonKey,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: colors.textPrimary,
        backgroundColor: fill,
        minimumSize: const Size(112, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: StadiumBorder(side: BorderSide(color: rim)),
      ),
      icon: Icon(icon, size: 20),
      label: Text(label),
    );
  }
}

/// Fades content out as it scrolls up past [fadeStart] (the app bar's lower
/// edge), so it dissolves under a transparent app bar. Nothing is faded at
/// rest, because the content starts below that edge.
class _TopFade extends StatelessWidget {
  const _TopFade({super.key, required this.fadeStart, required this.child});

  final double fadeStart;
  final Widget child;

  static const double _fadeLength = 28;

  @override
  Widget build(BuildContext context) {
    if (fadeStart <= 0) return child;

    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        final height = bounds.height <= 0 ? 1.0 : bounds.height;
        // Fully faded a little above the bar's edge, fully shown from the
        // edge down, so content at rest (which starts below it) is never
        // touched.
        final end = (fadeStart / height).clamp(0.0, 1.0);
        final start = ((fadeStart - _fadeLength) / height).clamp(0.0, end);
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, start, end, 1],
          colors: const [
            Color(0x00000000),
            Color(0x00000000),
            Color(0xFF000000),
            Color(0xFF000000),
          ],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

/// The narrow layout's artwork above its details. The details are laid out
/// first; the artwork then takes [preferredArtworkSize], or less when the
/// whole column would otherwise be taller than [availableHeight], but never
/// less than [minArtworkSize] (from there the page scrolls instead). So the
/// page only scrolls when the content truly cannot fit, never by a few
/// pixels because the artwork ignored what sits below it.
class _ArtworkOverDetails extends MultiChildRenderObjectWidget {
  _ArtworkOverDetails({
    required this.preferredArtworkSize,
    required this.minArtworkSize,
    required this.availableHeight,
    required this.gap,
    required Widget artwork,
    required Widget details,
  }) : super(children: [artwork, details]);

  final double preferredArtworkSize;
  final double minArtworkSize;
  final double availableHeight;
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderArtworkOverDetails(
        preferredArtworkSize: preferredArtworkSize,
        minArtworkSize: minArtworkSize,
        availableHeight: availableHeight,
        gap: gap,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderArtworkOverDetails renderObject,
  ) {
    renderObject
      ..preferredArtworkSize = preferredArtworkSize
      ..minArtworkSize = minArtworkSize
      ..availableHeight = availableHeight
      ..gap = gap;
  }
}

class _ArtworkOverDetailsParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderArtworkOverDetails extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ArtworkOverDetailsParentData>,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          _ArtworkOverDetailsParentData
        > {
  _RenderArtworkOverDetails({
    required this._preferredArtworkSize,
    required this._minArtworkSize,
    required this._availableHeight,
    required this._gap,
  });

  double _preferredArtworkSize;
  set preferredArtworkSize(double value) {
    if (value == _preferredArtworkSize) return;
    _preferredArtworkSize = value;
    markNeedsLayout();
  }

  double _minArtworkSize;
  set minArtworkSize(double value) {
    if (value == _minArtworkSize) return;
    _minArtworkSize = value;
    markNeedsLayout();
  }

  double _availableHeight;
  set availableHeight(double value) {
    if (value == _availableHeight) return;
    _availableHeight = value;
    markNeedsLayout();
  }

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  /// The artwork size chosen in the last layout, for tests.
  @visibleForTesting
  double get artworkSize => firstChild?.size.width ?? 0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ArtworkOverDetailsParentData) {
      child.parentData = _ArtworkOverDetailsParentData();
    }
  }

  @override
  void performLayout() {
    final artwork = firstChild!;
    final details = childAfter(artwork)!;
    final width = constraints.maxWidth;

    details.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    final detailsHeight = details.size.height;

    final room = _availableHeight - _gap - detailsHeight;
    final preferred = _preferredArtworkSize < width
        ? _preferredArtworkSize
        : width;
    final artSize = (room < preferred ? room : preferred).clamp(
      _minArtworkSize < width ? _minArtworkSize : width,
      preferred < _minArtworkSize ? _minArtworkSize : preferred,
    );

    artwork.layout(BoxConstraints.tight(Size.square(artSize)));

    (artwork.parentData! as _ArtworkOverDetailsParentData).offset = Offset(
      (width - artSize) / 2,
      0,
    );
    (details.parentData! as _ArtworkOverDetailsParentData).offset = Offset(
      (width - details.size.width) / 2,
      artSize + _gap,
    );

    size = constraints.constrain(Size(width, artSize + _gap + detailsHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../sonus_artwork_palette.dart';
import '../../sonus_atmosphere_colors.dart';
import '../../sonus_contrast.dart';
import '../../sonus_profile_effects.dart';
import '../../sonus_theme.dart';
import '../profile/sonus_immersive_profile.dart';
import '../sonus_artwork_environment.dart';
import '../sonus_artwork_frame.dart';
import '../sonus_artwork_atmosphere_builder.dart';
import '../sonus_word_fit_text.dart';
import 'sonus_playback_controls.dart';
import 'sonus_playback_progress.dart';

/// The Sonus Now Playing layout (App Update 1.5 Expression; V2 from the
/// acceptance review, item 12). The artwork is the environment: the cover,
/// at its own shape and never distorted, sits within a soft extension of
/// itself (its edges mirrored outward, blurred and tone-mapped) that runs
/// behind the status bar and fades, without an edge or band, into the
/// artwork's atmosphere under the controls. Below the cover sit the title
/// and artist, the theme's progress treatment, the transport row (the
/// visual anchor) and compact Queue and Lyrics controls.
///
/// The extension's opacity where text sits over it is limited so that the
/// title, artist and times keep at least 4.5:1 against the brightest (or,
/// on light themes, darkest) colour it could show, whatever the cover.
///
/// High contrast, Low effects and Decoration Off draw no extension and no
/// blur: the page is the flat theme ground, and High contrast borders the
/// cover and the Queue and Lyrics controls.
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
    this.showLyrics = true,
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

  /// Whether the Lyrics control is shown at all. The player hides it when
  /// it knows the song has no lyrics; Queue keeps its place either way.
  final bool showLyrics;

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

  /// The least contrast the title, artist, album and times keep over the
  /// artwork extension (WCAG AA for text).
  static const double minTextContrast = 4.5;

  static const double _artworkGap = 20;

  @override
  Widget build(BuildContext context) {
    return SonusArtworkAtmosphereBuilder(
      artworkPath: artworkPath,
      palette: artworkPalette,
      builder: (context, atmosphere) {
        final tokens = SonusTheme.of(context);
        final path = artworkPath?.trim();
        // No extension (and so no blur) under High contrast, Low effects
        // or Decoration Off: the flat ground stays.
        final environment =
            path != null &&
            path.isNotEmpty &&
            sonusProfileBackdropMode(tokens.decoration) ==
                SonusProfileBackdropMode.full;
        final textOpacity = environment
            ? NowPlayingEnvironmentContrast.safeOpacity(
                texts: [
                  tokens.colors.textPrimary,
                  tokens.colors.textSecondary,
                  if (onOpenArtist != null) atmosphere.accent,
                ],
                grounds: [atmosphere.surface, atmosphere.background],
                minContrast: minTextContrast,
              )
            : 0.0;

        return DecoratedBox(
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
                _layout(
                  context,
                  constraints,
                  atmosphere,
                  environment ? path : null,
                  textOpacity,
                ),
                // Keeps the status bar legible over a bright extension.
                if (environment)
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
                            colors: [Color(0x47000000), Color(0x00000000)],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _layout(
    BuildContext context,
    BoxConstraints constraints,
    SonusAtmosphereColors atmosphere,
    String? environmentPath,
    double textOpacity,
  ) {
    final gutter = SonusTheme.of(context).metrics.pageGutter;
    final wide = constraints.maxWidth >= wideLayoutWidth;
    // System bars, or an app bar drawn over the atmosphere.
    final insets = MediaQuery.paddingOf(context);

    if (wide) {
      final padding = EdgeInsets.fromLTRB(
        gutter + insets.left,
        gutter + insets.top,
        gutter + insets.right,
        gutter + insets.bottom,
      );
      final artSize = (constraints.maxHeight - padding.vertical).clamp(
        160.0,
        constraints.maxWidth * 0.42,
      );
      final slot = Rect.fromLTWH(
        padding.left,
        padding.top + (constraints.maxHeight - padding.vertical - artSize) / 2,
        artSize,
        artSize,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          if (environmentPath != null)
            NowPlayingEnvironment(
              key: _key('environment'),
              artworkPath: environmentPath,
              textOpacity: textOpacity,
              geometry: _FixedGeometry(
                NowPlayingEnvironmentGeometry(
                  slot: slot,
                  contentStart: slot.right + gutter * 2,
                  axis: Axis.horizontal,
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(left: padding.left, right: padding.right),
            child: Row(
              children: [
                Padding(
                  padding: EdgeInsets.only(
                    top: padding.top,
                    bottom: padding.bottom,
                  ),
                  child: _Artwork(
                    artworkKey: _key('artwork'),
                    path: artworkPath,
                    size: artSize,
                    atmosphere: atmosphere,
                  ),
                ),
                SizedBox(width: gutter * 2),
                // Scrolls the full height of the screen, so a landscape
                // phone's details pass under the toolbar instead of being
                // cut off at an edge in the middle of the screen.
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      top: padding.top,
                      bottom: padding.bottom,
                    ),
                    child: _details(context, atmosphere),
                  ),
                ),
              ],
            ),
          ),
        ],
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
    final topPadding = 8 + insets.top;
    final bottomPadding = 16 + insets.bottom;

    return _NarrowLayout(
      topFadeKey: _key('top-fade'),
      environmentKey: _key('environment'),
      environmentPath: environmentPath,
      textOpacity: textOpacity,
      fadeStart: insets.top,
      padding: EdgeInsets.fromLTRB(gutter, topPadding, gutter, bottomPadding),
      preferredArtworkSize: preferredArtSize,
      availableHeight: constraints.maxHeight - topPadding - bottomPadding,
      artwork: LayoutBuilder(
        builder: (context, artworkConstraints) => _Artwork(
          artworkKey: _key('artwork'),
          path: artworkPath,
          size: artworkConstraints.maxWidth,
          atmosphere: atmosphere,
        ),
      ),
      details: _details(context, atmosphere),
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
        const SizedBox(height: 4),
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
        // The bar's 48dp touch area already holds air above and below the
        // line, so the gaps around it are small.
        const SizedBox(height: 8),
        SonusPlaybackProgress(
          key: _key('seek'),
          elapsedKey: _key('elapsed'),
          position: position,
          duration: duration,
          onSeek: onSeek,
          accentColor: atmosphere.isTinted ? atmosphere.accent : null,
        ),
        const SizedBox(height: 8),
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
        const SizedBox(height: 6),
        // Lyrics under shuffle, Queue under repeat: quiet, compact and
        // out of the transport's way. Queue keeps its place whether or not
        // the song has lyrics.
        Wrap(
          alignment: showLyrics
              ? WrapAlignment.spaceBetween
              : WrapAlignment.end,
          runSpacing: 4,
          children: [
            if (showLyrics)
              _CompactAction(
                buttonKey: _key('lyrics'),
                onPressed: onOpenLyrics,
                icon: Icons.lyrics_outlined,
                label: 'Lyrics',
              ),
            _CompactAction(
              buttonKey: _key('queue'),
              onPressed: onOpenQueue,
              icon: Icons.queue_music_rounded,
              label: 'Queue',
            ),
          ],
        ),
      ],
    );
  }
}

/// The narrow (portrait) layout: the artwork over the details in a page
/// that scrolls only when they cannot fit, with the artwork extension
/// painted behind both and scrolling with them.
class _NarrowLayout extends StatefulWidget {
  const _NarrowLayout({
    required this.topFadeKey,
    required this.environmentKey,
    required this.environmentPath,
    required this.textOpacity,
    required this.fadeStart,
    required this.padding,
    required this.preferredArtworkSize,
    required this.availableHeight,
    required this.artwork,
    required this.details,
  });

  final Key topFadeKey;
  final Key environmentKey;

  /// The cover to extend, or null for none.
  final String? environmentPath;
  final double textOpacity;
  final double fadeStart;
  final EdgeInsets padding;
  final double preferredArtworkSize;
  final double availableHeight;
  final Widget artwork;
  final Widget details;

  @override
  State<_NarrowLayout> createState() => _NarrowLayoutState();
}

class _NarrowLayoutState extends State<_NarrowLayout> {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<NowPlayingEnvironmentGeometry?> _geometry =
      ValueNotifier<NowPlayingEnvironmentGeometry?>(null);

  @override
  void dispose() {
    _scroll.dispose();
    _geometry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.environmentPath;
    // Content fades out as it scrolls under the app bar, instead of
    // meeting a solid slab there.
    return _TopFade(
      key: widget.topFadeKey,
      fadeStart: widget.fadeStart,
      scroll: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        padding: widget.padding,
        child: _ArtworkOverDetails(
          preferredArtworkSize: widget.preferredArtworkSize,
          minArtworkSize: SonusNowPlayingView.minNarrowArtworkSize,
          availableHeight: widget.availableHeight,
          gap: SonusNowPlayingView._artworkGap,
          bleed: EdgeInsets.only(
            left: widget.padding.left,
            top: widget.padding.top,
            right: widget.padding.right,
          ),
          geometry: _geometry,
          environment: path == null
              ? const SizedBox.shrink()
              : NowPlayingEnvironment(
                  key: widget.environmentKey,
                  artworkPath: path,
                  textOpacity: widget.textOpacity,
                  geometry: _geometry,
                ),
          artwork: widget.artwork,
          details: widget.details,
        ),
      ),
    );
  }
}

/// Where the cover's slot and the content (the song's details) sit within
/// the artwork extension, in its own coordinates.
@immutable
class NowPlayingEnvironmentGeometry {
  const NowPlayingEnvironmentGeometry({
    required this.slot,
    required this.contentStart,
    this.axis = Axis.vertical,
  });

  /// The square the cover is fitted into (at the foot, centred).
  final Rect slot;

  /// Where text begins along [axis]: from here the extension is no more
  /// opaque than text allows.
  final double contentStart;

  /// Vertical in portrait (fading down into the controls), horizontal
  /// beside the details in the wide layout.
  final Axis axis;

  @override
  bool operator ==(Object other) =>
      other is NowPlayingEnvironmentGeometry &&
      other.slot == slot &&
      other.contentStart == contentStart &&
      other.axis == axis;

  @override
  int get hashCode => Object.hash(slot, contentStart, axis);
}

class _FixedGeometry
    implements ValueListenable<NowPlayingEnvironmentGeometry?> {
  const _FixedGeometry(this.value);

  @override
  final NowPlayingEnvironmentGeometry? value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  bool operator ==(Object other) =>
      other is _FixedGeometry && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// The tone map of the artwork extension: most of the cover's colour, its
/// light compressed into a darker range so the cover stands out from its
/// own extension (the B6 Now Playing values).
abstract final class NowPlayingEnvironmentContrast {
  static const double chroma = 0.9;
  static const double slope = 0.5;
  static const double lift = 0.04;

  static ColorFilter toneMap() => SonusArtworkEnvironment.toneMapWith(
    chroma: chroma,
    slope: slope,
    lift: lift,
  );

  /// The extension's colour for [r], [g], [b] (0 to 1), as [toneMap] maps
  /// it, before clamping.
  static (double, double, double) _mapped(double r, double g, double b) {
    const a = chroma;
    const k = slope - chroma;
    final luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return (
      a * r + k * luma + lift,
      a * g + k * luma + lift,
      a * b + k * luma + lift,
    );
  }

  /// [colour] as the extension shows it (clamped), for tests.
  @visibleForTesting
  static Color mappedColour(Color colour) {
    final (r, g, b) = _mapped(colour.r, colour.g, colour.b);
    return Color.from(
      alpha: 1,
      red: r.clamp(0.0, 1.0),
      green: g.clamp(0.0, 1.0),
      blue: b.clamp(0.0, 1.0),
    );
  }

  /// The colours that bound what the extension can show, whatever the
  /// cover: every corner of the colour cube as mapped (the brightest
  /// blend of any picture is no brighter than the brightest of these),
  /// and the darkest value each channel can reach.
  static final List<Color> extremes = () {
    final corners = <(double, double, double)>[
      for (final r in const [0.0, 1.0])
        for (final g in const [0.0, 1.0])
          for (final b in const [0.0, 1.0]) _mapped(r, g, b),
    ];
    double clamp(double v) => v.clamp(0.0, 1.0);
    Color colour(double r, double g, double b) =>
        Color.from(alpha: 1, red: clamp(r), green: clamp(g), blue: clamp(b));
    final darkest = colour(
      corners.map((c) => c.$1).reduce(math.min),
      corners.map((c) => c.$2).reduce(math.min),
      corners.map((c) => c.$3).reduce(math.min),
    );
    return [for (final (r, g, b) in corners) colour(r, g, b), darkest];
  }();

  /// The highest opacity at which the extension, over any of [grounds],
  /// keeps every colour of [texts] at [minContrast] or more, for any
  /// cover. Zero when even the bare ground falls short.
  static double safeOpacity({
    required List<Color> texts,
    required List<Color> grounds,
    double minContrast = SonusNowPlayingView.minTextContrast,
  }) {
    bool readable(double opacity) {
      for (final ground in grounds) {
        for (final extreme in extremes) {
          final blend = Color.lerp(ground, extreme, opacity)!;
          for (final text in texts) {
            final solid = Color.alphaBlend(text, blend);
            if (SonusContrast.ratio(solid, blend) < minContrast) return false;
          }
        }
      }
      return true;
    }

    if (!readable(0)) return 0;
    if (readable(1)) return 1;
    var low = 0.0;
    var high = 1.0;
    for (var i = 0; i < 14; i++) {
      final mid = (low + high) / 2;
      if (readable(mid)) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return low;
  }
}

/// The artwork extension: the cover decoded small, its edges mirrored
/// outward from where the cover sits, blurred once, tone-mapped, and faded
/// from opaque behind the status bar to at most [textOpacity] where the
/// song's details begin, then (in portrait) to nothing. Painted in its own
/// layer, so playback ticks never repaint it.
class NowPlayingEnvironment extends StatefulWidget {
  const NowPlayingEnvironment({
    super.key,
    required this.artworkPath,
    required this.textOpacity,
    required this.geometry,
  });

  final String artworkPath;

  /// The most opacity text may sit over (see
  /// [NowPlayingEnvironmentContrast.safeOpacity]).
  final double textOpacity;

  final ValueListenable<NowPlayingEnvironmentGeometry?> geometry;

  /// Decoded this wide: enough for soft colour, never the full image.
  static const int decodeWidth = 96;
  static const double blurSigma = 26;

  @override
  State<NowPlayingEnvironment> createState() => _NowPlayingEnvironmentState();
}

class _NowPlayingEnvironmentState extends State<NowPlayingEnvironment> {
  ImageStream? _stream;
  ImageInfo? _image;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: (error, stackTrace) => _setImage(null),
  );

  void _onImage(ImageInfo info, bool synchronous) => _setImage(info);

  void _setImage(ImageInfo? info) {
    if (!mounted) {
      info?.dispose();
      return;
    }
    setState(() {
      _image?.dispose();
      _image = info;
    });
  }

  void _resolve() {
    _stream?.removeListener(_listener);
    _stream = ResizeImage(
      FileImage(File(widget.artworkPath)),
      width: NowPlayingEnvironment.decodeWidth,
    ).resolve(createLocalImageConfiguration(context));
    _stream!.addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _resolve();
  }

  @override
  void didUpdateWidget(NowPlayingEnvironment oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The previous cover's extension stays until the next one is ready.
    if (oldWidget.artworkPath != widget.artworkPath) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _EnvironmentPainter(
              image: _image?.image,
              geometry: widget.geometry,
              textOpacity: widget.textOpacity,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _EnvironmentPainter extends CustomPainter {
  _EnvironmentPainter({
    required this.image,
    required this.geometry,
    required this.textOpacity,
  }) : super(repaint: geometry);

  final ui.Image? image;
  final ValueListenable<NowPlayingEnvironmentGeometry?> geometry;
  final double textOpacity;

  static const double _minAspect = 0.66;
  static const double _maxAspect = 1.78;

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    final geometry = this.geometry.value;
    if (image == null || geometry == null || size.isEmpty) return;
    final bounds = Offset.zero & size;

    // Where the cover is drawn: at its own shape, at the foot of its slot,
    // as the layout's cover is.
    final aspect = (image.width / image.height).clamp(_minAspect, _maxAspect);
    final slot = geometry.slot;
    final coverWidth = math.min(slot.width, slot.height * aspect);
    final coverHeight = coverWidth / aspect;
    final cover = Rect.fromLTWH(
      slot.center.dx - coverWidth / 2,
      slot.bottom - coverHeight,
      coverWidth,
      coverHeight,
    );
    final scale = math.max(
      cover.width / image.width,
      cover.height / image.height,
    );
    final transform = Float64List.fromList([
      scale, 0, 0, 0, //
      0, scale, 0, 0, //
      0, 0, 1, 0, //
      cover.center.dx - image.width * scale / 2,
      cover.center.dy - image.height * scale / 2,
      0,
      1,
    ]);

    canvas.save();
    canvas.clipRect(bounds);
    canvas.saveLayer(bounds, Paint());
    // The blur reaches past its edges; drawn larger so the screen edges
    // stay as full as the middle.
    final spread = bounds.inflate(NowPlayingEnvironment.blurSigma * 3);
    canvas.saveLayer(
      spread,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: NowPlayingEnvironment.blurSigma,
          sigmaY: NowPlayingEnvironment.blurSigma,
          tileMode: TileMode.mirror,
        ),
    );
    canvas.drawRect(
      spread,
      Paint()
        ..shader = ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          transform,
          filterQuality: FilterQuality.medium,
        )
        ..colorFilter = NowPlayingEnvironmentContrast.toneMap(),
    );
    canvas.restore();
    // Past the bounds, so no partly covered edge row escapes the fade.
    canvas.drawRect(
      bounds.inflate(2),
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _fade(size, geometry).createShader(bounds),
    );
    canvas.restore();
    canvas.restore();
  }

  /// Opaque to the cover's middle, easing down to [textOpacity] where the
  /// details begin, then (in portrait) easing out to nothing. Eased with
  /// many stops, so no edge or band shows anywhere.
  LinearGradient _fade(Size size, NowPlayingEnvironmentGeometry geometry) {
    final vertical = geometry.axis == Axis.vertical;
    final extent = vertical ? size.height : size.width;
    final slot = geometry.slot;
    final content = geometry.contentStart.clamp(1.0, extent);
    final hold = (vertical ? slot.top + slot.height * 0.35 : slot.center.dx)
        .clamp(0.0, content - 1);
    final stops = <double>[0, hold / extent];
    final alphas = <double>[1, 1];
    double smooth(double t) => t * t * (3 - 2 * t);
    const steps = 8;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      stops.add((hold + (content - hold) * t) / extent);
      alphas.add(1 - (1 - textOpacity) * smooth(t));
    }
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      stops.add((content + (extent - content) * t) / extent);
      alphas.add(vertical ? textOpacity * (1 - smooth(t)) : textOpacity);
    }
    return LinearGradient(
      begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
      end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
      stops: [for (final s in stops) s.clamp(0.0, 1.0)],
      colors: [
        for (final a in alphas)
          Color.from(alpha: a.clamp(0.0, 1.0), red: 1, green: 1, blue: 1),
      ],
    );
  }

  @override
  bool shouldRepaint(_EnvironmentPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.geometry != geometry ||
      oldDelegate.textOpacity != textOpacity;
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

/// Queue or Lyrics: a compact, quiet icon-and-label control in the
/// secondary text colour, with no fill, so it never competes with the
/// transport. Still a 48dp target. Under High contrast it is opaque and
/// bordered.
class _CompactAction extends StatelessWidget {
  const _CompactAction({
    required this.buttonKey,
    required this.onPressed,
    required this.icon,
    required this.label,
  });

  final Key buttonKey;
  final VoidCallback? onPressed;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final highContrast = tokens.decoration.highContrast;

    return TextButton.icon(
      key: buttonKey,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: highContrast
            ? colors.textPrimary
            : colors.textSecondary,
        backgroundColor: highContrast ? colors.surface : null,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        tapTargetSize: MaterialTapTargetSize.padded,
        textStyle: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        shape: StadiumBorder(
          side: highContrast
              ? BorderSide(color: colors.border)
              : BorderSide.none,
        ),
      ),
      icon: Icon(icon, size: 20),
      label: Text(label),
    );
  }
}

/// Fades content out as it scrolls up past [fadeStart] (the app bar's lower
/// edge), so it dissolves under a transparent app bar. Nothing is faded at
/// rest: the content starts below that edge, and the artwork extension
/// behind the status bar is left whole until the page actually scrolls.
class _TopFade extends StatelessWidget {
  const _TopFade({
    super.key,
    required this.fadeStart,
    required this.scroll,
    required this.child,
  });

  final double fadeStart;
  final ScrollController scroll;
  final Widget child;

  static const double _fadeLength = 28;

  @override
  Widget build(BuildContext context) {
    if (fadeStart <= 0) return child;

    return AnimatedBuilder(
      animation: scroll,
      child: child,
      builder: (context, child) {
        final offset = scroll.hasClients && scroll.positions.length == 1
            ? scroll.offset
            : 0.0;
        // Eases in over the first few dp of scrolling.
        final strength = (offset / _fadeLength).clamp(0.0, 1.0);
        final hidden = Color.from(
          alpha: 1 - strength,
          red: 0,
          green: 0,
          blue: 0,
        );
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final height = bounds.height <= 0 ? 1.0 : bounds.height;
            // Fully faded a little above the bar's edge, fully shown from
            // the edge down.
            final end = (fadeStart / height).clamp(0.0, 1.0);
            final start = ((fadeStart - _fadeLength) / height).clamp(0.0, end);
            return LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, start, end, 1],
              colors: [
                hidden,
                hidden,
                const Color(0xFF000000),
                const Color(0xFF000000),
              ],
            ).createShader(bounds);
          },
          child: child,
        );
      },
    );
  }
}

/// The narrow layout's artwork above its details. The details are laid out
/// first; the artwork then takes [preferredArtworkSize], or less when the
/// whole column would otherwise be taller than [availableHeight], but never
/// less than [minArtworkSize] (from there the page scrolls instead). So the
/// page only scrolls when the content truly cannot fit, never by a few
/// pixels because the artwork ignored what sits below it. Room left over
/// is shared above the artwork and below the details, so tall screens do
/// not collect it all under the controls.
///
/// The [environment] (the artwork extension) is painted first, reaching
/// [bleed] past the column to the screen's edges and top, down past the
/// start of the details; its layout is published to [geometry].
class _ArtworkOverDetails extends MultiChildRenderObjectWidget {
  _ArtworkOverDetails({
    required this.preferredArtworkSize,
    required this.minArtworkSize,
    required this.availableHeight,
    required this.gap,
    required this.bleed,
    required this.geometry,
    required Widget environment,
    required Widget artwork,
    required Widget details,
  }) : super(children: [environment, artwork, details]);

  final double preferredArtworkSize;
  final double minArtworkSize;
  final double availableHeight;
  final double gap;
  final EdgeInsets bleed;
  final ValueNotifier<NowPlayingEnvironmentGeometry?> geometry;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderArtworkOverDetails(
        preferredArtworkSize: preferredArtworkSize,
        minArtworkSize: minArtworkSize,
        availableHeight: availableHeight,
        gap: gap,
        bleed: bleed,
        geometry: geometry,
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
      ..gap = gap
      ..bleed = bleed
      ..geometry = geometry;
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
    required this._bleed,
    required this._geometry,
  });

  /// The share of left-over room placed above the artwork.
  static const double _roomAbove = 0.5;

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

  EdgeInsets _bleed;
  set bleed(EdgeInsets value) {
    if (value == _bleed) return;
    _bleed = value;
    markNeedsLayout();
  }

  ValueNotifier<NowPlayingEnvironmentGeometry?> _geometry;
  set geometry(ValueNotifier<NowPlayingEnvironmentGeometry?> value) {
    if (value == _geometry) return;
    _geometry = value;
    markNeedsLayout();
  }

  /// The artwork size chosen in the last layout, for tests.
  @visibleForTesting
  double get artworkSize => childAfter(firstChild!)?.size.width ?? 0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ArtworkOverDetailsParentData) {
      child.parentData = _ArtworkOverDetailsParentData();
    }
  }

  @override
  void performLayout() {
    final environment = firstChild!;
    final artwork = childAfter(environment)!;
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

    final total = artSize + _gap + detailsHeight;
    final spare = math.max(0.0, _availableHeight - total);
    final top = spare * _roomAbove;

    (artwork.parentData! as _ArtworkOverDetailsParentData).offset = Offset(
      (width - artSize) / 2,
      top,
    );
    (details.parentData! as _ArtworkOverDetailsParentData).offset = Offset(
      (width - details.size.width) / 2,
      top + artSize + _gap,
    );

    // The extension: from the screen's top and edges down past the start
    // of the details, by half of them (within limits).
    final contentStart = _bleed.top + top + artSize + _gap;
    final tail = (detailsHeight * 0.5).clamp(96.0, 200.0);
    environment.layout(
      BoxConstraints.tight(
        Size(width + _bleed.horizontal, contentStart + tail),
      ),
    );
    (environment.parentData! as _ArtworkOverDetailsParentData).offset = Offset(
      -_bleed.left,
      -_bleed.top,
    );
    _geometry.value = NowPlayingEnvironmentGeometry(
      slot: Rect.fromLTWH(
        _bleed.left + (width - artSize) / 2,
        _bleed.top + top,
        artSize,
        artSize,
      ),
      contentStart: contentStart,
    );

    size = constraints.constrain(Size(width, total + spare));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  // The extension is decoration: never hit.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final environment = firstChild!;
    var child = lastChild;
    while (child != null && child != environment) {
      final parentData = child.parentData! as _ArtworkOverDetailsParentData;
      final target = child;
      final hit = result.addWithPaintOffset(
        offset: parentData.offset,
        position: position,
        hitTest: (result, transformed) =>
            target.hitTest(result, position: transformed),
      );
      if (hit) return true;
      child = parentData.previousSibling;
    }
    return false;
  }
}

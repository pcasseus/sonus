import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../artwork/sonus_artwork_tint.dart';
import '../../sonus_artwork_palette.dart';
import '../../sonus_atmosphere_colors.dart';
import '../../sonus_contrast.dart';
import '../../sonus_profile_effects.dart';
import '../../sonus_theme.dart';
import '../../sonus_tokens.dart';
import '../profile/sonus_immersive_profile.dart';
import '../sonus_artwork_environment.dart';
import '../sonus_artwork_frame.dart';
import '../sonus_artwork_atmosphere_builder.dart';
import '../sonus_artwork_colors_request.dart';
import '../sonus_word_fit_text.dart';
import 'sonus_playback_controls.dart';
import 'sonus_playback_progress.dart';

/// The Sonus Now Playing layout (App Update 1.5 Expression; V2 from the
/// acceptance review, item 12; the artwork as the screen from the closure
/// review).
///
/// On a phone the artwork is the screen itself: it runs from the top edge
/// (behind the status bar) across the full width, at its own shape, with
/// no card, corner or border, and meets, with only a thin feather at its
/// foot, a soft, blurred continuation of its own colours that fills the
/// rest of the screen. Nothing of the picture is cropped top or foot or
/// dissolved: square covers take the full width from the top (growing by
/// a few percent of their sides on tall screens); tall ones are whole at a
/// bounded height, narrowing over their continuation; wide ones the full
/// width at their own shape with the continuation above and below. Any
/// picture whose top holds lettering starts below Close and More. The title
/// and artist sit just below the picture's foot; the progress, the
/// transport (with a glass play button) and quiet Queue and Lyrics
/// controls are spread over the continuation.
///
/// An adaptive scrim, only below the picture where text and controls
/// sit, keeps the title,
/// artist, album and times at [minTextContrast] or more against what is
/// actually behind them (from [artworkTones], or for any cover when they
/// are unknown), so dark covers get little or none and the picture itself
/// is never washed over.
///
/// Low effects and Decoration Off draw the continuation as a static
/// gradient of the cover's edge colours, with no blur. High contrast does
/// the same under a solid ground for text and controls. Without artwork,
/// and on wide screens, the cover sits in its frame as before.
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
    this.artworkTones,
    this.placementHint,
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

  /// What the player read from the cover (its shape and brightness), so
  /// the layout fits the picture before it is decoded here and the scrim
  /// is no stronger than this cover needs. Null: the shape is learnt from
  /// the decoded picture and the scrim assumes the brightest cover.
  final SonusNowPlayingArtworkTones? artworkTones;

  /// While [artworkTones] are unknown: the tones of the cover shown before
  /// this one. If the two are the same shape the picture keeps that cover's
  /// placement (below Close and More or behind the status bar) until this
  /// one is read, rather than assuming the safe placement and moving once
  /// it is; for another shape it starts in the safe placement. Never used
  /// for the scrim.
  final SonusNowPlayingArtworkTones? placementHint;

  /// How long the picture takes to settle into its placement when a
  /// cover's tones arrive while it is shown.
  static const Duration placementMotion = Duration(milliseconds: 280);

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

  /// The blur (sigma, dp) of the artwork's continuation on a phone.
  static const double stageBlurSigma = 36;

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
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= wideLayoutWidth;
              final hasArtwork = path != null && path.isNotEmpty;
              // The status bar sits over the artwork: over the stage on
              // a phone in every mode, over the extension on wide screens.
              final topScrim = wide ? environment : hasArtwork;
              final strongTopScrim = tokens.decoration.highContrast;
              return Stack(
                fit: StackFit.expand,
                children: [
                  _layout(
                    context,
                    constraints,
                    atmosphere,
                    environment ? path : null,
                    textOpacity,
                  ),
                  // Keeps the status bar legible over a bright picture.
                  if (topScrim)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      // On a phone it ends where the toolbar does, so a
                      // picture placed below Close and More is never dimmed.
                      height:
                          MediaQuery.paddingOf(context).top + (wide ? 96 : 0),
                      child: IgnorePointer(
                        child: DecoratedBox(
                          key: const ValueKey<String>(
                            'sonus-now-playing-top-scrim',
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                strongTopScrim
                                    ? const Color(0x99000000)
                                    : const Color(0x52000000),
                                const Color(0x00000000),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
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

    final path = artworkPath?.trim();
    if (path != null && path.isNotEmpty) {
      return _ImmersiveStage(
        view: this,
        path: path,
        atmosphere: atmosphere,
        insets: insets,
        gutter: gutter + 6,
        viewportHeight: constraints.maxHeight,
      );
    }

    // No artwork: the placeholder in its frame, over the details.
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
    final accent = atmosphere.isTinted ? atmosphere.accent : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titleBlock(context, linkColour: atmosphere.accent),
        // The bar's 48dp touch area already holds air above and below the
        // line, so the gaps around it are small.
        const SizedBox(height: 8),
        _progress(accent: accent),
        const SizedBox(height: 8),
        _controls(
          accent: accent,
          onAccent: atmosphere.isTinted ? atmosphere.onAccent : null,
        ),
        const SizedBox(height: 6),
        _actions(),
      ],
    );
  }

  /// The title, artist, album and any notice.
  Widget _titleBlock(BuildContext context, {required Color linkColour}) {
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
        color: onOpenArtist == null ? colors.textSecondary : linkColour,
        fontWeight: FontWeight.w600,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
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
      ],
    );
  }

  Widget _progress({Color? accent}) => SonusPlaybackProgress(
    key: _key('seek'),
    elapsedKey: _key('elapsed'),
    position: position,
    duration: duration,
    onSeek: onSeek,
    accentColor: accent,
  );

  Widget _controls({
    Color? accent,
    Color? onAccent,
    Color? playButtonColor,
    Color? onPlayButtonColor,
    BorderSide? playButtonBorder,
  }) => SonusPlaybackControls(
    isPlaying: isPlaying,
    isLoading: isLoading,
    shuffleEnabled: shuffleEnabled,
    repeat: repeat,
    onPlayPause: onPlayPause,
    onPrevious: onPrevious,
    onNext: onNext,
    onToggleShuffle: onToggleShuffle,
    onCycleRepeat: onCycleRepeat,
    accentColor: accent,
    onAccentColor: onAccent,
    playButtonColor: playButtonColor,
    onPlayButtonColor: onPlayButtonColor,
    playButtonBorder: playButtonBorder,
    keyPrefix: keyPrefix,
  );

  /// Lyrics under shuffle, Queue under repeat: quiet, compact and out of
  /// the transport's way. Queue keeps its place whether or not the song
  /// has lyrics.
  Widget _actions() => Wrap(
    alignment: showLyrics ? WrapAlignment.spaceBetween : WrapAlignment.end,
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
  );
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

/// What the player read from a cover for Now Playing's stage: the
/// picture's own shape, the brightest colour its soft continuation (the
/// picture blurred, its edges extended and reflected) shows in each of
/// equal bands down the picture, and the average colours along its top
/// and foot. Sampled
/// by the player feature; data only here.
@immutable
class SonusNowPlayingArtworkTones {
  const SonusNowPlayingArtworkTones({
    required this.aspect,
    required this.brightest,
    required this.top,
    required this.foot,
    this.detail = const [],
  });

  /// Width over height of the original picture.
  final double aspect;

  /// One entry per band, from the top of the picture to its foot. The
  /// continuation below the picture is its reflection, so it shows the
  /// same bands in reverse.
  final List<Color> brightest;

  /// The average colour along the picture's top edge.
  final Color top;

  /// The average colour along the picture's foot.
  final Color foot;

  /// How much detail (lettering, hard edges) each band down the picture
  /// holds: the mean step in brightness between neighbouring pixels in
  /// its busiest row. Empty when unknown.
  final List<double> detail;

  /// Detail above this is content (lettering, a subject's edge) that must
  /// not be dissolved or hidden.
  static const double contentDetail = 0.08;

  /// Whether the picture holds content between [from] and [to] (fractions
  /// of its height). Unknown counts as content.
  bool hasContent(double from, double to) {
    if (detail.isEmpty) return true;
    final last = detail.length;
    final first = (from * last).floor().clamp(0, last - 1);
    final end = (to * last).ceil().clamp(first + 1, last);
    for (var i = first; i < end; i++) {
      if (detail[i] > contentDetail) return true;
    }
    return false;
  }

  /// The brightest colour of the continuation from [fraction] of the
  /// picture's height (0 top, 1 foot) to its foot.
  Color brightestFrom(double fraction) {
    if (brightest.isEmpty) return const Color(0xFFFFFFFF);
    final last = brightest.length - 1;
    final from = (fraction * last).floor().clamp(0, last);
    var best = brightest[from];
    for (var i = from + 1; i <= last; i++) {
      if (brightest[i].computeLuminance() > best.computeLuminance()) {
        best = brightest[i];
      }
    }
    return best;
  }

  @override
  bool operator ==(Object other) =>
      other is SonusNowPlayingArtworkTones &&
      other.aspect == aspect &&
      listEquals(other.brightest, brightest) &&
      other.top == top &&
      other.foot == foot &&
      listEquals(other.detail, detail);

  @override
  int get hashCode => Object.hash(
    aspect,
    Object.hashAll(brightest),
    top,
    foot,
    Object.hashAll(detail),
  );
}

/// The colours of the stage's text and controls, and the scrim that keeps
/// them readable over the artwork's continuation.
abstract final class NowPlayingStageContrast {
  /// The title, and every icon.
  static const Color text = Color(0xFFFFFFFF);

  /// The artist, album and times.
  static const Color secondaryText = Color(0xD9FFFFFF);

  /// The play button: translucent glass with a light rim.
  static const Color glass = Color(0x2EFFFFFF);
  static const Color glassRim = Color(0x66FFFFFF);

  static const Color inactiveTrack = Color(0x4DFFFFFF);

  /// Icons and the progress keep at least this against their ground.
  static const double minIconContrast = 3;

  /// Extra contrast asked for when the continuation's brightness is an
  /// estimate (the sampled blur) rather than exact.
  static const double estimateMargin = 0.5;

  /// Extra contrast asked for when the colour behind the text is exact,
  /// for rounding to 8-bit colour on screen.
  static const double roundingMargin = 0.2;

  static const Color _black = Color(0xFF000000);

  /// [brightest] under a black scrim of [scrim] opacity.
  static Color ground(Color brightest, double scrim) =>
      Color.lerp(brightest.withValues(alpha: 1), _black, scrim)!;

  /// Whether text and controls read on [ground] at [minText] (icons and
  /// the glass button at [minIconContrast]).
  static bool readable(
    Color ground, {
    double minText = SonusNowPlayingView.minTextContrast,
  }) {
    for (final colour in const [text, secondaryText]) {
      final solid = Color.alphaBlend(colour, ground);
      if (SonusContrast.ratio(solid, ground) < minText) return false;
    }
    final glassGround = Color.alphaBlend(glass, ground);
    return SonusContrast.ratio(text, glassGround) >= minIconContrast;
  }

  /// The least black scrim over [brightest] at which text keeps
  /// [minText]: zero for dark covers.
  static double scrimFor(
    Color brightest, {
    double minText = SonusNowPlayingView.minTextContrast,
  }) {
    if (readable(ground(brightest, 0), minText: minText)) return 0;
    var low = 0.0;
    var high = 1.0;
    for (var i = 0; i < 16; i++) {
      final mid = (low + high) / 2;
      if (readable(ground(brightest, mid), minText: minText)) {
        high = mid;
      } else {
        low = mid;
      }
    }
    return high;
  }

  /// The brightest ground text is ever left on: white at its scrim.
  static final Color brightestGround = ground(text, scrimFor(text));

  /// [accent], lightened as far as needed to keep [minIconContrast]
  /// against the brightest ground the stage leaves (and so against every
  /// darker one).
  static Color legibleAccent(Color accent) {
    final opaque = accent.withValues(alpha: 1);
    final groundLuminance = brightestGround.computeLuminance();
    for (var step = 0; step <= 20; step++) {
      final candidate = Color.lerp(opaque, text, step / 20)!;
      if (candidate.computeLuminance() > groundLuminance &&
          SonusContrast.ratio(candidate, brightestGround) >= minIconContrast) {
        return candidate;
      }
    }
    return text;
  }

  /// High contrast's solid ground for text: [colour] darkened until white
  /// text keeps at least 12:1.
  static Color solidGround(Color colour) {
    for (var step = 0; step <= 20; step++) {
      final candidate = ground(colour, step / 20);
      if (SonusContrast.ratio(text, candidate) >= 12) return candidate;
    }
    return _black;
  }
}

/// Where the picture, its dissolve and the scrim sit on the stage, in the
/// stage's own coordinates.
@immutable
class NowPlayingStageGeometry {
  const NowPlayingStageGeometry({
    required this.picture,
    required this.visible,
    required this.fadeStart,
    required this.fadeEnd,
    required this.topFade,
    required this.textTop,
    required this.scrimStart,
    required this.scrim,
  });

  /// The whole picture as drawn (taller than [visible] when cropped).
  final Rect picture;

  /// The part of the picture shown.
  final Rect visible;

  /// The picture dissolves from [fadeStart] to nothing at [fadeEnd].
  final double fadeStart;
  final double fadeEnd;

  /// When the picture starts below the top (wide covers), it fades in
  /// over this length.
  final double topFade;

  /// Where the title begins: the scrim is at [scrim] from here down.
  final double textTop;
  final double scrimStart;
  final double scrim;

  /// Part way from [a] to [b] as the picture moves into a new placement.
  /// The scrim stays at the stronger of the two until it arrives, so text
  /// never dips below its contrast on the way.
  static NowPlayingStageGeometry lerp(
    NowPlayingStageGeometry a,
    NowPlayingStageGeometry b,
    double t,
  ) {
    if (t >= 1) return b;
    double at(double x, double y) => x + (y - x) * t;
    return NowPlayingStageGeometry(
      picture: Rect.lerp(a.picture, b.picture, t)!,
      visible: Rect.lerp(a.visible, b.visible, t)!,
      fadeStart: at(a.fadeStart, b.fadeStart),
      fadeEnd: at(a.fadeEnd, b.fadeEnd),
      topFade: at(a.topFade, b.topFade),
      textTop: at(a.textTop, b.textTop),
      scrimStart: at(a.scrimStart, b.scrimStart),
      scrim: math.max(a.scrim, b.scrim),
    );
  }

  /// [b]'s picture with a scrim covering both [a]'s and [b]'s text, at the
  /// stronger: while one placement crossfades into the other.
  static NowPlayingStageGeometry cover(
    NowPlayingStageGeometry a,
    NowPlayingStageGeometry b,
  ) => NowPlayingStageGeometry(
    picture: b.picture,
    visible: b.visible,
    fadeStart: b.fadeStart,
    fadeEnd: b.fadeEnd,
    topFade: b.topFade,
    textTop: math.min(a.textTop, b.textTop),
    scrimStart: math.min(a.scrimStart, b.scrimStart),
    scrim: math.max(a.scrim, b.scrim),
  );

  @override
  bool operator ==(Object other) =>
      other is NowPlayingStageGeometry &&
      other.picture == picture &&
      other.visible == visible &&
      other.fadeStart == fadeStart &&
      other.fadeEnd == fadeEnd &&
      other.topFade == topFade &&
      other.textTop == textTop &&
      other.scrimStart == scrimStart &&
      other.scrim == scrim;

  @override
  int get hashCode => Object.hash(
    picture,
    visible,
    fadeStart,
    fadeEnd,
    topFade,
    textTop,
    scrimStart,
    scrim,
  );
}

/// How the stage draws the artwork's continuation.
enum NowPlayingStageMode {
  /// Blurred continuation of the picture (the full environment).
  soft,

  /// Low effects or Decoration Off: a static gradient of the picture's
  /// edge colours, no blur.
  flat,

  /// High contrast: the flat continuation under a solid ground for text.
  solid,
}

/// The stage mode the current appearance allows.
NowPlayingStageMode nowPlayingStageMode(SonusDecorationTokens decoration) {
  if (decoration.highContrast) return NowPlayingStageMode.solid;
  return sonusProfileBackdropMode(decoration) == SonusProfileBackdropMode.full
      ? NowPlayingStageMode.soft
      : NowPlayingStageMode.flat;
}

/// The phone layout with artwork: the picture as the screen, its
/// continuation, the scrim, and the song's details over them, in a page
/// that scrolls only when they cannot fit.
class _ImmersiveStage extends StatefulWidget {
  const _ImmersiveStage({
    required this.view,
    required this.path,
    required this.atmosphere,
    required this.insets,
    required this.gutter,
    required this.viewportHeight,
  });

  final SonusNowPlayingView view;
  final String path;
  final SonusAtmosphereColors atmosphere;
  final EdgeInsets insets;
  final double gutter;
  final double viewportHeight;

  /// The continuation is decoded this wide: enough for soft colour.
  static const int fieldDecodeWidth = 96;

  @override
  State<_ImmersiveStage> createState() => _ImmersiveStageState();
}

class _ImmersiveStageState extends State<_ImmersiveStage>
    with
        SonusArtworkColorsRequest<_ImmersiveStage>,
        SingleTickerProviderStateMixin<_ImmersiveStage> {
  final ScrollController _scroll = ScrollController();

  /// Moves the picture into a new placement for the same cover (its tones
  /// or shape arriving while it is shown): eased, or a crossfade when
  /// motion is reduced or effects are low. Settled (1) otherwise.
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: SonusNowPlayingView.placementMotion,
    value: 1,
  );
  late final CurvedAnimation _eased = CurvedAnimation(
    parent: _motion,
    curve: Curves.easeInOutCubic,
  );
  int _transition = 0;
  bool _crossfade = false;

  /// What the last build laid the picture out from, to tell a new
  /// placement for the same cover (animated) from a new cover (at once).
  (String, double, SonusNowPlayingArtworkTones?)? _placedFrom;
  final ValueNotifier<NowPlayingStageGeometry?> _geometry =
      ValueNotifier<NowPlayingStageGeometry?>(null);

  ImageStream? _stream;
  ImageInfo? _image;

  /// The cover [_image] is of: the previous cover's stays (for its
  /// continuation) until the next is decoded, but only its own counts
  /// for the shape.
  String? _imagePath;
  String? _resolving;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) => _setImage(info),
    onError: (error, stackTrace) => _setImage(null),
  );

  @override
  SonusArtworkPalette? get artworkPalette => widget.view.artworkPalette;

  @override
  ValueListenable<String?>? artworkPathListenableOf(_ImmersiveStage widget) =>
      null;

  @override
  String? artworkPathOf(_ImmersiveStage widget) => widget.path;

  void _setImage(ImageInfo? info) {
    if (!mounted) {
      info?.dispose();
      return;
    }
    setState(() {
      _image?.dispose();
      _image = info;
      _imagePath = info == null ? null : _resolving;
    });
  }

  void _resolve() {
    _resolving = widget.path;
    _stream?.removeListener(_listener);
    _stream = ResizeImage(
      FileImage(File(widget.path)),
      width: _ImmersiveStage.fieldDecodeWidth,
    ).resolve(createLocalImageConfiguration(context));
    _stream!.addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _resolve();
  }

  @override
  void didUpdateWidget(_ImmersiveStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The previous cover's continuation stays until the next is ready.
    if (oldWidget.path != widget.path) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    _scroll.dispose();
    _geometry.dispose();
    _eased.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final theme = Theme.of(context);
    final tokens = SonusTheme.of(context);
    final mode = nowPlayingStageMode(tokens.decoration);
    final solid = mode == NowPlayingStageMode.solid;
    // The artwork's own colour, as the mini-player picks it (a distinctive
    // colour over a near-neutral lead); white for monochrome covers.
    requestArtworkColors(Brightness.dark);
    final accent = solid
        ? NowPlayingStageContrast.text
        : NowPlayingStageContrast.legibleAccent(
            artworkColors?.accent ?? NowPlayingStageContrast.text,
          );
    final image = _image?.image;
    final tones = view.artworkTones;
    final hint = view.placementHint;
    final ownImage = _imagePath == widget.path ? image : null;
    final aspect =
        tones?.aspect ??
        (ownImage == null
            ? (hint?.aspect ?? 1.0)
            : ownImage.width / math.max(1, ownImage.height));
    // Until this cover is read, a cover of the same shape before it lends
    // its placement (while this one's shape is not known either, it is
    // taken to be that cover's, the likeliest); a cover known to be
    // another shape starts in the safe placement.
    final placement =
        tones ??
        (hint != null &&
                RenderNowPlayingStage.shapeOf(hint.aspect) ==
                    RenderNowPlayingStage.shapeOf(aspect)
            ? hint
            : null);
    final placedFrom = (widget.path, aspect, placement);
    final previous = _placedFrom;
    _placedFrom = placedFrom;
    if (previous != null && previous != placedFrom) {
      if (previous.$1 == widget.path) {
        // The same cover, newly read: move into its placement.
        _transition++;
        _crossfade =
            tokens.motion.reduced ||
            tokens.decoration.lowEffects ||
            MediaQuery.disableAnimationsOf(context);
        _motion.forward(from: 0);
      } else if (_motion.isAnimating) {
        // A new cover is placed at once.
        _motion.value = 1;
      }
    }
    final fallback = widget.atmosphere.background;

    final colors = tokens.colors.copyWith(
      textPrimary: NowPlayingStageContrast.text,
      textSecondary: solid
          ? NowPlayingStageContrast.text
          : NowPlayingStageContrast.secondaryText,
      progressActive: accent,
      progressInactive: NowPlayingStageContrast.inactiveTrack,
      focus: NowPlayingStageContrast.text,
      surface: solid ? const Color(0xFF000000) : tokens.colors.surface,
      border: solid ? NowPlayingStageContrast.text : tokens.colors.border,
    );
    final stageTheme = theme.copyWith(
      extensions: [
        for (final extension in theme.extensions.values)
          if (extension is! SonusColors) extension,
        colors,
      ],
    );
    final width = MediaQuery.sizeOf(context).width;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    // Decoded at its display width (in 64 px steps), never in full.
    final decodeWidth = ((width * ratio / 64).ceil() * 64).clamp(64, 2048);

    return _TopFade(
      key: view._key('top-fade'),
      fadeStart: widget.insets.top,
      scroll: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        child: Theme(
          data: stageTheme,
          child: Builder(
            builder: (context) => _Stage(
              aspect: aspect,
              tones: tones,
              placementTones: placement,
              motion: _eased,
              transition: _transition,
              crossfade: _crossfade,
              mode: mode,
              fallbackGround: fallback,
              insets: widget.insets,
              gutter: widget.gutter,
              viewportHeight: widget.viewportHeight,
              geometry: _geometry,
              field: IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: view._key('environment'),
                      painter: _StageFieldPainter(
                        image: image,
                        geometry: _geometry,
                        mode: mode,
                        tones: tones,
                        fallback: fallback,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
              picture: IgnorePointer(
                child: ExcludeSemantics(
                  child: Image(
                    key: view._key('artwork'),
                    image: ResizeImage(
                      FileImage(File(widget.path)),
                      width: decodeWidth,
                    ),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.expand(),
                  ),
                ),
              ),
              title: view._titleBlock(context, linkColour: accent),
              progress: RepaintBoundary(child: view._progress(accent: accent)),
              controls: view._controls(
                accent: accent,
                onAccent: SonusArtworkTint.onColour(accent),
                playButtonColor: solid
                    ? NowPlayingStageContrast.text
                    : NowPlayingStageContrast.glass,
                onPlayButtonColor: solid
                    ? const Color(0xFF000000)
                    : NowPlayingStageContrast.text,
                playButtonBorder: solid
                    ? null
                    : const BorderSide(color: NowPlayingStageContrast.glassRim),
              ),
              actions: view._actions(),
            ),
          ),
        ),
      ),
    );
  }
}

/// The artwork's continuation behind the whole stage. In
/// [NowPlayingStageMode.soft], the picture drawn where the stage draws it,
/// its sides extended and its reflection (stretched) above and below it,
/// blurred once: so the colour at every edge of the picture continues
/// without a seam, and the continuation carries the picture's own colours
/// rather than one streaked row. Otherwise a static gradient of its top and
/// foot colours. Painted in its own layer,
/// so playback ticks never repaint it.
class _StageFieldPainter extends CustomPainter {
  _StageFieldPainter({
    required this.image,
    required this.geometry,
    required this.mode,
    required this.tones,
    required this.fallback,
  }) : super(repaint: geometry);

  final ui.Image? image;
  final ValueListenable<NowPlayingStageGeometry?> geometry;
  final NowPlayingStageMode mode;
  final SonusNowPlayingArtworkTones? tones;
  final Color fallback;

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = this.geometry.value;
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final image = this.image;
    final foot = tones?.foot ?? fallback;

    if (mode != NowPlayingStageMode.soft || image == null || geometry == null) {
      final top = tones?.top ?? foot;
      final visible = geometry?.visible;
      final gradient = visible == null
          ? LinearGradient(colors: [foot, foot])
          : LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [
                0,
                (visible.top / size.height).clamp(0.0, 1.0),
                (visible.bottom / size.height).clamp(0.0, 1.0),
                1,
              ],
              colors: [top, top, foot, foot],
            );
      canvas.drawRect(bounds, Paint()..shader = gradient.createShader(bounds));
      return;
    }

    final picture = geometry.picture;
    final sx = picture.width / image.width;
    final sy = picture.height / image.height;
    const stretch = RenderNowPlayingStage.reflectionStretch;
    Paint shader(double scaleY, double translateY) =>
        Paint()
          ..shader = ImageShader(
            image,
            TileMode.clamp,
            TileMode.clamp,
            Float64List.fromList([
              sx, 0, 0, 0, //
              0, scaleY, 0, 0, //
              0, 0, 1, 0, //
              picture.left, translateY, 0, 1,
            ]),
            filterQuality: FilterQuality.medium,
          );
    canvas.save();
    canvas.clipRect(bounds);
    // The blur reaches past its edges; drawn larger so the screen edges
    // stay as full as the middle.
    final spread = bounds.inflate(SonusNowPlayingView.stageBlurSigma * 3);
    canvas.saveLayer(
      spread,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: SonusNowPlayingView.stageBlurSigma,
          sigmaY: SonusNowPlayingView.stageBlurSigma,
          tileMode: TileMode.mirror,
        ),
    );
    // The picture where it is drawn, its sides extended...
    canvas.drawRect(
      Rect.fromLTRB(spread.left, picture.top, spread.right, picture.bottom),
      shader(sy, picture.top),
    );
    // ...and reflected, stretched, below and above it: the continuation
    // carries the picture's own colours, with no edge where they meet.
    canvas.drawRect(
      Rect.fromLTRB(spread.left, picture.bottom, spread.right, spread.bottom),
      shader(-sy * stretch, picture.bottom + picture.height * stretch),
    );
    canvas.drawRect(
      Rect.fromLTRB(spread.left, spread.top, spread.right, picture.top),
      shader(-sy * stretch, picture.top),
    );
    // Farther from the picture the reflection settles toward the colour
    // of its edge, so no feature of the picture stands out far from it.
    final settle = tones;
    if (settle != null) {
      final reach = picture.height * settleReach;
      final below = Rect.fromLTRB(
        spread.left,
        picture.bottom,
        spread.right,
        math.max(spread.bottom, picture.bottom + 1),
      );
      canvas.drawRect(
        below,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, (reach / below.height).clamp(0.0, 1.0)],
            colors: [
              settle.foot.withValues(alpha: 0),
              settle.foot.withValues(alpha: settleOpacity),
            ],
          ).createShader(below),
      );
      final above = Rect.fromLTRB(
        spread.left,
        math.min(spread.top, picture.top - 1),
        spread.right,
        picture.top,
      );
      canvas.drawRect(
        above,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            stops: [0, (reach / above.height).clamp(0.0, 1.0)],
            colors: [
              settle.top.withValues(alpha: 0),
              settle.top.withValues(alpha: settleOpacity),
            ],
          ).createShader(above),
      );
    }
    canvas.restore();
    canvas.restore();
  }

  /// The reflection settles to [settleOpacity] of the edge colour over this
  /// many picture heights.
  static const double settleReach = 1.2;
  static const double settleOpacity = 0.55;

  @override
  bool shouldRepaint(_StageFieldPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.geometry != geometry ||
      oldDelegate.mode != mode ||
      oldDelegate.tones != tones ||
      oldDelegate.fallback != fallback;
}

/// Lays out the stage: the picture at the top at its own shape, the song's
/// details below where it dissolves, the room left over spread between
/// the controls; paints the continuation, the dissolving picture, the
/// scrim and then the details.
class _Stage extends MultiChildRenderObjectWidget {
  _Stage({
    required this.aspect,
    required this.tones,
    required this.placementTones,
    required this.motion,
    required this.transition,
    required this.crossfade,
    required this.mode,
    required this.fallbackGround,
    required this.insets,
    required this.gutter,
    required this.viewportHeight,
    required this.geometry,
    required Widget field,
    required Widget picture,
    required Widget title,
    required Widget progress,
    required Widget controls,
    required Widget actions,
  }) : super(children: [field, picture, title, progress, controls, actions]);

  final double aspect;
  final SonusNowPlayingArtworkTones? tones;
  final SonusNowPlayingArtworkTones? placementTones;
  final Animation<double> motion;
  final int transition;
  final bool crossfade;
  final NowPlayingStageMode mode;
  final Color fallbackGround;
  final EdgeInsets insets;
  final double gutter;
  final double viewportHeight;
  final ValueNotifier<NowPlayingStageGeometry?> geometry;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderNowPlayingStage(
        aspect: aspect,
        tones: tones,
        placementTones: placementTones,
        motion: motion,
        transitionId: transition,
        crossfade: crossfade,
        mode: mode,
        fallbackGround: fallbackGround,
        insets: insets,
        gutter: gutter,
        viewportHeight: viewportHeight,
        geometry: geometry,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderNowPlayingStage renderObject,
  ) {
    renderObject
      ..aspect = aspect
      ..tones = tones
      ..placementTones = placementTones
      ..motion = motion
      ..crossfade = crossfade
      ..transitionId = transition
      ..mode = mode
      ..fallbackGround = fallbackGround
      ..insets = insets
      ..gutter = gutter
      ..viewportHeight = viewportHeight
      ..geometry = geometry;
  }
}

class _StageParentData extends ContainerBoxParentData<RenderBox> {}

/// Where the stage puts everything: the picture's geometry, the details'
/// offsets and its height.
class _StagePlacement {
  const _StagePlacement({
    required this.geometry,
    required this.offsets,
    required this.width,
    required this.height,
  });

  final NowPlayingStageGeometry geometry;
  final List<Offset> offsets;
  final double width;
  final double height;

  static _StagePlacement lerp(_StagePlacement a, _StagePlacement b, double t) =>
      _StagePlacement(
        geometry: NowPlayingStageGeometry.lerp(a.geometry, b.geometry, t),
        offsets: [
          for (var i = 0; i < b.offsets.length; i++)
            Offset.lerp(a.offsets[i], b.offsets[i], t)!,
        ],
        width: b.width,
        height: math.max(a.height, b.height),
      );
}

/// The render object of Now Playing's stage (public for tests only).
class RenderNowPlayingStage extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StageParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StageParentData> {
  RenderNowPlayingStage({
    required this._aspect,
    required this._tones,
    required this._placementTones,
    required this._motion,
    required int transitionId,
    required this._crossfade,
    required this._mode,
    required this._fallbackGround,
    required this._insets,
    required this._gutter,
    required this._viewportHeight,
    required this._geometry,
  }) : _transition = transitionId;

  /// Pictures at least this wide (width over height) keep their own shape
  /// with the continuation above and below.
  static const double wideAspect = 1.2;

  /// Pictures narrower than this (width over height) are tall.
  static const double squareAspect = 0.85;

  /// The shape class of a picture: 0 tall, 1 square, 2 wide.
  static int shapeOf(double aspect) => aspect >= wideAspect
      ? 2
      : aspect < squareAspect
      ? 0
      : 1;

  /// The continuation between a square or tall picture's foot and the
  /// title: the longer transition happens here, below the picture.
  static const double transition = 40;
  static const double minTransition = 16;

  /// The feather at a picture's edge: soft where the edge is plain, the
  /// thinnest where it holds content. Never more than 8% of the picture.
  static const double softFeather = 0.07;
  static const double thinFeather = 0.01;

  /// The most of a square picture's sides cropped when it grows into a
  /// tall screen's spare room.
  static const double maxGrowthCrop = 0.04;

  /// How much the continuation's reflection of the picture is stretched,
  /// so it reaches far with the picture's own colours.
  static const double reflectionStretch = 2;

  /// For tests: paints only the continuation, picture and scrim, so the
  /// ground behind the text can be measured.
  @visibleForTesting
  static bool debugPaintGroundOnly = false;

  double _aspect;
  set aspect(double value) {
    if (value == _aspect) return;
    _aspect = value;
    markNeedsLayout();
  }

  SonusNowPlayingArtworkTones? _tones;
  set tones(SonusNowPlayingArtworkTones? value) {
    if (value == _tones) return;
    _tones = value;
    markNeedsLayout();
  }

  /// What the placement (below Close and More or not) is read from: the
  /// tones, or while they are unknown a same-shaped cover's before it.
  SonusNowPlayingArtworkTones? _placementTones;
  set placementTones(SonusNowPlayingArtworkTones? value) {
    if (value == _placementTones) return;
    _placementTones = value;
    markNeedsLayout();
  }

  /// Progress (eased, 0 to 1) of a move into a new placement.
  Animation<double> _motion;
  set motion(Animation<double> value) {
    if (value == _motion) return;
    if (attached) _motion.removeListener(markNeedsLayout);
    _motion = value;
    if (attached) _motion.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  /// Bumped when a move begins: the placement shown then is where it
  /// moves from.
  int _transition;
  set transitionId(int value) {
    if (value == _transition) return;
    _transition = value;
    _from = _shown;
    markNeedsLayout();
  }

  /// Crossfade (reduced motion, low effects) rather than slide.
  bool _crossfade;
  set crossfade(bool value) {
    if (value == _crossfade) return;
    _crossfade = value;
    markNeedsLayout();
  }

  _StagePlacement? _shown;
  _StagePlacement? _from;

  /// Whether a move into a new placement is under way, for tests.
  @visibleForTesting
  bool get moving => _from != null;

  /// Whether the current move is a crossfade, for tests.
  @visibleForTesting
  bool get crossfading => _from != null && _crossfade;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _motion.removeListener(markNeedsLayout);
    super.detach();
  }

  NowPlayingStageMode _mode;
  set mode(NowPlayingStageMode value) {
    if (value == _mode) return;
    _mode = value;
    markNeedsLayout();
  }

  Color _fallbackGround;
  set fallbackGround(Color value) {
    if (value == _fallbackGround) return;
    _fallbackGround = value;
    markNeedsLayout();
  }

  EdgeInsets _insets;
  set insets(EdgeInsets value) {
    if (value == _insets) return;
    _insets = value;
    markNeedsLayout();
  }

  double _gutter;
  set gutter(double value) {
    if (value == _gutter) return;
    _gutter = value;
    markNeedsLayout();
  }

  double _viewportHeight;
  set viewportHeight(double value) {
    if (value == _viewportHeight) return;
    _viewportHeight = value;
    markNeedsLayout();
  }

  ValueNotifier<NowPlayingStageGeometry?> _geometry;
  set geometry(ValueNotifier<NowPlayingStageGeometry?> value) {
    if (value == _geometry) return;
    _geometry = value;
    markNeedsLayout();
  }

  final LayerHandle<ShaderMaskLayer> _verticalMask =
      LayerHandle<ShaderMaskLayer>();
  final LayerHandle<ShaderMaskLayer> _sideMask = LayerHandle<ShaderMaskLayer>();
  // A crossfade's outgoing picture and both halves' opacity.
  final LayerHandle<ShaderMaskLayer> _fromVerticalMask =
      LayerHandle<ShaderMaskLayer>();
  final LayerHandle<ShaderMaskLayer> _fromSideMask =
      LayerHandle<ShaderMaskLayer>();
  final LayerHandle<TransformLayer> _fromTransform =
      LayerHandle<TransformLayer>();
  final List<LayerHandle<OpacityLayer>> _fades = List.generate(
    4,
    (_) => LayerHandle<OpacityLayer>(),
  );

  NowPlayingStageGeometry? _laidOut;
  Color _scrimColour = const Color(0xFF000000);

  /// The stage's layout, for tests.
  @visibleForTesting
  NowPlayingStageGeometry? get laidOut => _laidOut;

  /// How the continuation is drawn, for tests.
  @visibleForTesting
  NowPlayingStageMode get mode => _mode;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StageParentData) {
      child.parentData = _StageParentData();
    }
  }

  @override
  void dispose() {
    _verticalMask.layer = null;
    _sideMask.layer = null;
    _clearFadeLayers();
    super.dispose();
  }

  void _clearFadeLayers() {
    _fromVerticalMask.layer = null;
    _fromSideMask.layer = null;
    _fromTransform.layer = null;
    for (final fade in _fades) {
      fade.layer = null;
    }
  }

  List<RenderBox> get _children {
    final list = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      list.add(child);
      child = childAfter(child);
    }
    return list;
  }

  static void _place(RenderBox child, Offset offset) =>
      (child.parentData! as _StageParentData).offset = offset;

  @override
  void performLayout() {
    final [field, picture, title, progress, controls, actions] = _children;
    final width = constraints.maxWidth;
    final inner = math.max(0.0, width - _gutter * 2);
    final column = BoxConstraints.tightFor(width: inner);
    title.layout(column, parentUsesSize: true);
    progress.layout(column, parentUsesSize: true);
    controls.layout(column, parentUsesSize: true);
    actions.layout(column, parentUsesSize: true);

    // The least space between the parts; room left over is shared out.
    final gaps = [10.0, 2.0, 8.0, _insets.bottom + 8];
    final details =
        title.size.height +
        progress.size.height +
        controls.size.height +
        actions.size.height +
        gaps[0] +
        gaps[1] +
        gaps[2];
    // The lowest the title may start with everything still on screen.
    final room = _viewportHeight - gaps[3] - details;

    final aspect = _aspect.clamp(0.45, 2.4);
    final natural = width / aspect;
    final tones = _tones;
    // Content at an edge (lettering, a subject) is never dissolved: the
    // feather there is the thinnest; unknown pictures count as content.
    double feather(double length, {required bool content}) =>
        content ? math.max(2.0, length * thinFeather) : length * softFeather;
    Rect visible;
    Rect drawn;
    double textTop;
    double fadeStart;
    double fadeEnd;
    var topFade = 0.0;
    if (aspect >= wideAspect) {
      // A wide picture at its own shape, with its continuation above
      // (behind the status bar) and below it.
      var stageBottom = math.max(
        math.min(room, math.max(width, _insets.top + natural + 40)),
        natural + 16,
      );
      // A top that holds content starts below Close and More.
      final topContent =
          _placementTones?.hasContent(
            0,
            math.min(1.0, _insets.top / natural),
          ) ??
          true;
      final free = stageBottom - natural;
      final top = topContent ? math.max(free * 0.62, _insets.top) : free * 0.62;
      stageBottom = math.max(stageBottom, top + natural + 16);
      visible = Rect.fromLTWH(0, top, width, natural);
      drawn = visible;
      topFade = visible.top > 0.5
          ? feather(natural, content: tones?.hasContent(0, 0.08) ?? true)
          : 0;
      fadeEnd = visible.bottom;
      fadeStart =
          fadeEnd -
          feather(natural, content: tones?.hasContent(0.92, 1) ?? true);
      textTop = stageBottom;
    } else {
      // Square and tall pictures whole: never cropped top or foot. Tall
      // ones are bounded so the details fit (narrowing, with soft sides,
      // over their continuation). A picture whose top holds content
      // (lettering, a crown) starts below Close and More so they never hide
      // it, narrowing a little if the details need the room; a plain top
      // (sky, gradient) stays full bleed behind the status bar.
      final tall = aspect < squareAspect;
      final guess = math.max(1.0, math.min(natural, room - minTransition));
      final top =
          _placementTones?.hasContent(0, math.min(1.0, _insets.top / guess)) ??
              true
          ? _insets.top
          : 0.0;
      final maxVisible = room - minTransition - top;
      final minVisible = math.min(natural, math.max(width * 0.62, 200.0));
      final visibleHeight = natural <= maxVisible
          ? natural
          : math.max(maxVisible, minVisible);
      final visibleWidth = math.min(width, visibleHeight * aspect);
      visible = Rect.fromLTWH(
        (width - visibleWidth) / 2,
        top,
        visibleWidth,
        visibleHeight,
      );
      drawn = visible;
      // A square picture on a tall screen grows into the spare room by a
      // few percent of its sides at most.
      final spare =
          _viewportHeight - gaps[3] - (visible.bottom + transition + details);
      if (!tall && spare > 0 && visibleWidth >= width - 0.01) {
        final grown = math.min(
          visibleHeight + spare * 0.5,
          natural / (1 - maxGrowthCrop),
        );
        if (grown > visibleHeight) {
          visible = Rect.fromLTWH(0, top, width, grown);
          drawn = Rect.fromCenter(
            center: visible.center,
            width: grown * aspect,
            height: grown,
          );
        }
      }
      // The longer transition is the continuation below the foot: as
      // long as the room allows, down to its least.
      textTop = math.max(
        visible.bottom +
            (room - visible.bottom).clamp(minTransition, transition),
        _insets.top + 8,
      );
      // Lowered below the controls, its top meets the continuation in
      // the thinnest feather (it holds content).
      topFade = top > 0.5 ? feather(visible.height, content: true) : 0;
      fadeEnd = visible.bottom;
      fadeStart =
          fadeEnd -
          feather(
            visible.height,
            content: tones?.hasContent(1 - softFeather, 1) ?? true,
          );
    }

    // Room left over goes between the parts (most around the transport),
    // each within a limit; any more lowers the details.
    final spare = _viewportHeight - gaps[3] - (textTop + details);
    if (spare > 0) {
      const weights = [0.18, 0.34, 0.3, 0.18];
      const limits = [24.0, 40.0, 40.0, 24.0];
      var used = 0.0;
      for (var i = 0; i < gaps.length; i++) {
        final extra = math.min(spare * weights[i], limits[i]);
        gaps[i] += extra;
        used += extra;
      }
      textTop += spare - used;
    }

    var y = textTop;
    final left = (width - inner) / 2;
    final offsets = <Offset>[];
    for (final (index, child) in [title, progress, controls, actions].indexed) {
      offsets.add(Offset(left, y));
      y += child.size.height + gaps[index];
    }
    // Taller than the screen only when the details truly do not fit (not
    // by a rounding error).
    final height = y > _viewportHeight + 0.01 ? y : _viewportHeight;

    // The scrim: no stronger than what is behind the text needs.
    final double scrim;
    switch (_mode) {
      case NowPlayingStageMode.solid:
        _scrimColour = NowPlayingStageContrast.solidGround(
          tones?.foot ?? _fallbackGround,
        );
        scrim = 1;
      case NowPlayingStageMode.flat:
        _scrimColour = const Color(0xFF000000);
        // Exact (the gradient is the edge colours), with a little room
        // for rounding to the screen's 8-bit colour.
        scrim = NowPlayingStageContrast.scrimFor(
          tones == null ? _fallbackGround : _brighter(tones.top, tones.foot),
          minText:
              SonusNowPlayingView.minTextContrast +
              NowPlayingStageContrast.roundingMargin,
        );
      case NowPlayingStageMode.soft:
        _scrimColour = const Color(0xFF000000);
        scrim = tones == null
            ? NowPlayingStageContrast.scrimFor(
                NowPlayingStageContrast.text,
                minText:
                    SonusNowPlayingView.minTextContrast +
                    NowPlayingStageContrast.roundingMargin,
              )
            : NowPlayingStageContrast.scrimFor(
                // From the title down: the picture's reflection below its
                // foot, as far up the picture as it reaches.
                _brighter(
                  tones.brightestFrom(
                    math.min(
                      (textTop - drawn.top) / drawn.height,
                      1 -
                          (height - drawn.bottom) /
                              (reflectionStretch * drawn.height),
                    ),
                  ),
                  // The reflection settles toward the foot colour.
                  tones.foot,
                ),
                minText:
                    SonusNowPlayingView.minTextContrast +
                    NowPlayingStageContrast.estimateMargin,
              );
    }

    final target = _StagePlacement(
      geometry: NowPlayingStageGeometry(
        picture: drawn,
        visible: visible,
        fadeStart: fadeStart,
        fadeEnd: fadeEnd,
        topFade: topFade,
        textTop: textTop,
        // Strictly below the picture's foot.
        scrimStart: math.max(visible.bottom, textTop - 72),
        scrim: scrim,
      ),
      offsets: offsets,
      width: width,
      height: height,
    );

    // A move into a new placement: slid (eased) or, when motion is reduced
    // or effects are low, laid out at once and crossfaded when painted.
    final from = _from;
    final t = _motion.value;
    if (from == null || t >= 1 || (from.width - width).abs() > 0.5) {
      _from = null;
    }
    final shown = _from == null || _crossfade
        ? target
        : _StagePlacement.lerp(from!, target, t);
    _shown = shown;

    for (final (i, child) in [title, progress, controls, actions].indexed) {
      _place(child, shown.offsets[i]);
    }
    field.layout(BoxConstraints.tight(Size(width, shown.height)));
    _place(field, Offset.zero);
    picture.layout(BoxConstraints.tight(shown.geometry.visible.size));
    _place(picture, shown.geometry.visible.topLeft);

    _laidOut = shown.geometry;
    _geometry.value = shown.geometry;

    size = constraints.constrain(Size(width, shown.height));
  }

  /// A colour at least as bright as [a], [b] and any blend of them.
  static Color _brighter(Color a, Color b) => Color.from(
    alpha: 1,
    red: math.max(a.r, b.r),
    green: math.max(a.g, b.g),
    blue: math.max(a.b, b.b),
  );

  /// The picture's opacity down its own box: fading in over
  /// [NowPlayingStageGeometry.topFade] and dissolving, eased, from
  /// [NowPlayingStageGeometry.fadeStart] to nothing at its fade end.
  Shader _verticalShader(NowPlayingStageGeometry g, Size size) {
    final top = g.visible.top;
    double at(double y) => ((y - top) / size.height).clamp(0.0, 1.0);
    final stops = <double>[0];
    final alphas = <double>[g.topFade > 0 ? 0 : 1];
    if (g.topFade > 0) {
      stops.add(at(top + g.topFade));
      alphas.add(1);
    }
    double smooth(double t) => t * t * (3 - 2 * t);
    const steps = 8;
    final start = math.max(g.fadeStart, top + g.topFade);
    stops.add(at(start));
    alphas.add(1);
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      stops.add(at(start + (g.fadeEnd - start) * t));
      alphas.add(1 - smooth(t));
    }
    stops.add(1);
    alphas.add(0);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: stops,
      colors: [
        for (final a in alphas) Color.from(alpha: a, red: 1, green: 1, blue: 1),
      ],
    ).createShader(Offset.zero & size);
  }

  /// Soft side edges for a picture narrower than the screen.
  Shader _sideShader(Size size) {
    // At most 3% of each side, so little of the picture is softened.
    final edge = (math.min(10.0, size.width * 0.03) / size.width).clamp(
      0.0,
      0.5,
    );
    return LinearGradient(
      stops: [0, edge, 1 - edge, 1],
      colors: const [
        Color(0x00FFFFFF),
        Color(0xFFFFFFFF),
        Color(0xFFFFFFFF),
        Color(0x00FFFFFF),
      ],
    ).createShader(Offset.zero & size);
  }

  void _paintScrim(Canvas canvas, Offset offset, NowPlayingStageGeometry g) {
    if (g.scrim <= 0) return;
    final rect = Rect.fromLTRB(
      offset.dx,
      offset.dy + g.scrimStart,
      offset.dx + size.width,
      offset.dy + size.height,
    );
    if (rect.height <= 0) return;
    final solid = _mode == NowPlayingStageMode.solid;
    // A solid ground is whole a little above the title.
    final full = solid ? g.textTop - 12 : g.textTop;
    double smooth(double t) => t * t * (3 - 2 * t);
    const steps = 8;
    final span = math.max(1.0, full - g.scrimStart);
    final stops = <double>[];
    final colours = <Color>[];
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      stops.add(((span * t) / rect.height).clamp(0.0, 1.0));
      colours.add(_scrimColour.withValues(alpha: g.scrim * smooth(t)));
    }
    stops.add(1);
    colours.add(_scrimColour.withValues(alpha: g.scrim));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: stops,
          colors: colours,
        ).createShader(rect),
    );
  }

  /// Paints [picture] (laid out for the shown placement) masked by [g],
  /// stretched into [rect] when that differs from where it was laid out.
  void _paintPicture(
    PaintingContext context,
    Offset offset,
    RenderBox picture,
    NowPlayingStageGeometry g,
    LayerHandle<ShaderMaskLayer> verticalMask,
    LayerHandle<ShaderMaskLayer> sideMask, {
    LayerHandle<TransformLayer>? transform,
  }) {
    final rect = g.visible;
    final maskRect = rect.shift(offset);
    void paintPicture(PaintingContext context, Offset _) {
      if (transform == null) {
        context.paintChild(picture, maskRect.topLeft);
        return;
      }
      transform.layer = context.pushTransform(
        true,
        maskRect.topLeft,
        Matrix4.diagonal3Values(
          rect.width / math.max(1, picture.size.width),
          rect.height / math.max(1, picture.size.height),
          1,
        ),
        (context, o) => context.paintChild(picture, o),
        oldLayer: transform.layer,
      );
    }

    final narrowed = rect.width < size.width - 0.5;
    final vertical = verticalMask.layer ??= ShaderMaskLayer();
    vertical
      ..shader = _verticalShader(g, rect.size)
      ..maskRect = maskRect
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(vertical, (context, o) {
      if (!narrowed) {
        paintPicture(context, o);
        return;
      }
      final side = sideMask.layer ??= ShaderMaskLayer();
      side
        ..shader = _sideShader(rect.size)
        ..maskRect = maskRect
        ..blendMode = BlendMode.dstIn;
      context.pushLayer(side, paintPicture, o);
    }, offset);
    if (!narrowed) sideMask.layer = null;
  }

  void _paintDetails(
    PaintingContext context,
    Offset offset,
    List<RenderBox> details,
    List<Offset> at,
  ) {
    for (var i = 0; i < details.length; i++) {
      context.paintChild(details[i], offset + at[i]);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final [field, picture, ...details] = _children;
    final g = _laidOut;
    final shown = _shown;
    context.paintChild(field, offset);
    final from = _from;
    final fading = from != null && _crossfade && g != null && shown != null;
    if (!fading) {
      _clearFadeLayers();
      if (g != null) {
        _paintPicture(context, offset, picture, g, _verticalMask, _sideMask);
        _paintScrim(context.canvas, offset, g);
      }
      if (debugPaintGroundOnly) return;
      for (final child in details) {
        context.paintChild(
          child,
          offset + (child.parentData! as _StageParentData).offset,
        );
      }
      return;
    }

    // A crossfade: the outgoing placement fades out as the new one fades
    // in, nothing slides. The picture dissolves from one into the other;
    // the text and controls fade out, then in, so they are never shown
    // twice. The scrim covers both, at the stronger.
    final t = _motion.value.clamp(0.0, 1.0);
    final out = ((1 - t) * 255).round();
    final into = (t * 255).round();
    final detailsOut = ((1 - 2 * t).clamp(0.0, 1.0) * 255).round();
    final detailsIn = ((2 * t - 1).clamp(0.0, 1.0) * 255).round();
    _fades[0].layer = context.pushOpacity(
      offset,
      out,
      (context, o) => _paintPicture(
        context,
        o,
        picture,
        from.geometry,
        _fromVerticalMask,
        _fromSideMask,
        transform: _fromTransform,
      ),
      oldLayer: _fades[0].layer,
    );
    _fades[1].layer = context.pushOpacity(
      offset,
      into,
      (context, o) =>
          _paintPicture(context, o, picture, g, _verticalMask, _sideMask),
      oldLayer: _fades[1].layer,
    );
    _paintScrim(
      context.canvas,
      offset,
      NowPlayingStageGeometry.cover(from.geometry, g),
    );
    if (debugPaintGroundOnly) return;
    _fades[2].layer = context.pushOpacity(
      offset,
      detailsOut,
      (context, o) => _paintDetails(context, o, details, from.offsets),
      oldLayer: _fades[2].layer,
    );
    _fades[3].layer = context.pushOpacity(
      offset,
      detailsIn,
      (context, o) => _paintDetails(context, o, details, shown.offsets),
      oldLayer: _fades[3].layer,
    );
  }

  // The continuation and the picture are decoration: never hit.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final children = _children;
    for (final child in children.reversed.take(children.length - 2)) {
      final parentData = child.parentData! as _StageParentData;
      final hit = result.addWithPaintOffset(
        offset: parentData.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}

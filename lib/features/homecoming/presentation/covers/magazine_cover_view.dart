import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../editorial/magazine_cover_copy.dart';
import '../typography/homecoming_typography.dart';
import 'cover_artwork_analysis.dart';

/// Template accents from the approved concept board.
abstract final class MagazineCoverColors {
  static const Color artist = Color(0xFFFF4FC8);
  static const Color song = Color(0xFF3EF0F0);
  static const Color album = Color(0xFFE9B949);

  /// The dark field behind text and around artwork.
  static const Color ink = Color(0xFF0B0B0F);

  static Color accentFor(MagazineCoverKind kind) => switch (kind) {
    MagazineCoverKind.artist => artist,
    MagazineCoverKind.song => song,
    MagazineCoverKind.album || MagazineCoverKind.library => album,
    MagazineCoverKind.welcome => song,
  };
}

/// How the Song cover draws its artwork (App Update 1.4, after the user's
/// direction 2026-12-05: never a floating tile inside the cover).
enum SongComposition {
  /// The artwork fills the cover as the Artist's photo does, scaled just
  /// enough to fill it: a little of its sides is cropped (centred, or
  /// around its measured focus), never its top or its subject.
  fullBleedCrop,

  /// The whole artwork at the cover's full width, never cropped, its top
  /// (and any bottom) edge dissolving into the blur of itself that fills
  /// the rest of the cover.
  extendedCanvas,

  /// Per artwork: [fullBleedCrop] when its framing is confidently measured
  /// and the crop keeps its focus well inside the cover and above the
  /// text; otherwise the safe, uncropped [extendedCanvas].
  adaptive,
}

/// The layout a cover chose, for tests and the review renders.
@immutable
class MagazineCoverLayout {
  const MagazineCoverLayout({
    required this.stacked,
    required this.nameSize,
    required this.nameLines,
    required this.nameEllipsized,
    required this.nameInFraunces,
    required this.masthead,
    required this.leftSideLine,
    required this.rightSideLine,
  });

  /// Artwork above, text on a solid field below (large text, short covers,
  /// and the Album composition).
  final bool stacked;
  final double nameSize;
  final int nameLines;
  final bool nameEllipsized;
  final bool nameInFraunces;
  final MastheadTreatment masthead;
  final bool leftSideLine;
  final bool rightSideLine;

  @override
  String toString() =>
      '${stacked ? 'stacked' : 'full-bleed'}; name '
      '${nameSize.toStringAsFixed(0)}pt/$nameLines line(s)'
      '${nameEllipsized ? ' ELLIPSIZED' : ''}'
      '${nameInFraunces ? '' : ' (fallback font)'}; masthead ${masthead.name}; '
      'side lines ${leftSideLine ? 'L' : '-'}${rightSideLine ? 'R' : '-'}';
}

/// One magazine cover (App Update 1.4 Homecoming, Phase 2). Three distinct
/// ranked compositions after the approved concept board:
/// - Artist: portrait-led and dramatic, artwork full bleed with a vignette;
/// - Song: immersive and title-led, the whole artwork against the cover's
///   right edge, its top a third of the way into the masthead, framed by a
///   halo of itself over a blur that fills the cover, its figures in a
///   column beside it and its headline under the byline (cover revision S8,
///   2026-12-05);
/// - Album: atmospheric and premium, the release artwork whole and uncropped
///   above a field taken from its own colours;
/// plus the Library and Welcome fallbacks.
///
/// Artwork is shown as it is: only scrims are laid over it. Facts are never
/// cut: the cover switches to its stacked layout, which scrolls, before any
/// text would be clipped.
class MagazineCoverView extends StatefulWidget {
  const MagazineCoverView({
    super.key,
    required this.copy,
    this.artworkPath,
    this.bottomReserve = 0,
    this.onAction,
    this.semanticPosition,
    this.semanticCount,
    this.semanticHint,
    this.semanticActions = const {},
    this.insights,
    this.onLayout,
    this.onOpen,
    this.openHint,
  });

  final MagazineCoverCopy copy;
  final String? artworkPath;

  /// Space kept free at the bottom for the pager's indicator and control.
  final double bottomReserve;

  /// Runs the cover's [MagazineCoverCopy.action]. Without it no button is
  /// shown.
  final VoidCallback? onAction;

  /// The cover's place in the issue, spoken in its summary.
  final int? semanticPosition;
  final int? semanticCount;
  final String? semanticHint;
  final Map<CustomSemanticsAction, VoidCallback> semanticActions;

  final CoverArtworkInsights? insights;

  /// Reports the chosen layout (tests and review renders).
  final ValueChanged<MagazineCoverLayout>? onLayout;

  /// Opens the cover's subject (Phase 3: the artist, the song's stats or
  /// the release). Without it a tap does nothing.
  final VoidCallback? onOpen;

  /// What opening does, for screen readers ("Opens Mira Solenne").
  final String? openHint;

  /// Name steps per composition (L1: a 30 pt step and three lines on narrow
  /// screens before a name would ever be shortened).
  static const List<double> artistSteps = [62, 54, 46, 40, 34, 30];
  static const List<double> songSteps = [66, 58, 50, 42, 36, 30, 26];
  static const List<double> releaseSteps = [60, 52, 46, 40, 34, 30];

  /// The smallest step a Song title takes to give its artwork room; only
  /// the stacked rule (facts on screen) goes smaller.
  static const double songArtworkLedMinStep = 36;

  /// The Song's composition in production.
  static const SongComposition songComposition = SongComposition.adaptive;

  /// Overrides [songComposition] (the review lab and tests).
  @visibleForTesting
  static SongComposition? debugSongComposition;

  /// The smallest step a Song title takes so its text leaves the upper
  /// [songTextTop] of the cover to the artwork.
  static const double songCompactMinStep = 30;

  /// The Song's text starts no higher than this share of the visible cover
  /// (above the pager's controls) where its title can give up size, as
  /// the Artist's leaves its photo's upper half clear.
  static const double songTextTop = 0.5;

  /// Where the SONUS letters' ink ends, as a share of the masthead's box
  /// from its top (measured on the device geometry: 0.885).
  static const double mastheadInkBottom = 0.89;

  /// Unmeasured artwork: the masthead's letters stand on at most this share
  /// of the picture's top (hair or sky, above a subject's eyes).
  static const double fallbackInkShare = 0.2;

  /// Measured artwork: the letters stay at least this share of the picture
  /// above its subject's focus, however quiet its top.
  static const double focusClearance = 0.12;

  /// The most a full-bleed Song artwork is enlarged past the cover's
  /// width (so at most about 8 % of each side is cropped).
  static const double songMaxCropScale = 1.2;

  /// Unmeasured, the whole-artwork Song canvas sits no lower than this:
  /// the letters still stand on this share of its top, so it meets the
  /// masthead as the Artist's photo does.
  static const double canvasLeastInkShare = 0.08;

  /// How far a full-bleed Song crop moves from centred towards the
  /// measured focus (a share of the way).
  static const double focusBias = 0.5;

  /// The most of a picture's height measured quiet artwork may set under
  /// the masthead's letters.
  static const double maxQuietShare = 0.45;

  /// Above this text scale the name stops growing and the cover stacks
  /// (L2).
  static const double largeTextScale = 1.3;

  /// The masthead's width as a share of the text column (device review
  /// 2026-12-05: was the full width less 12 dp a side).
  static const double mastheadScale = 0.86;

  /// Where an artist photo's eyes usually sit, as a share of its height
  /// (device review 2026-12-05: about 0.17 on the real photo). A portrait
  /// is placed so this line falls just below the masthead.
  static const double portraitEyeLine = 0.18;

  /// The family rule for the Song's and the Album's square artwork
  /// (2026-12-05): it starts this share of the masthead's height below the
  /// masthead's top, so the letters' lower part overlaps only about the
  /// picture's top sixth, above a subject's eyes, and the issue line never
  /// lies on it.
  static const double familySquareTopShare = 0.35;

  /// The space between a square artwork and the figure column beside it
  /// (Song and Album), at unit 1.
  static const double familyColumnGap = 14;

  /// The soft dark keyline under the solid masthead letters over artwork
  /// (Song and Album), in the 200 pt masthead's own units (about 4 dp a
  /// side on a phone).
  static const double mastheadKeyline = 22;

  /// Keys of the cover's artwork and of its blurred backdrop (tests).
  static const ValueKey<String> artworkKey = ValueKey<String>(
    'magazine-cover-artwork',
  );
  static const ValueKey<String> backdropKey = ValueKey<String>(
    'magazine-cover-backdrop',
  );

  /// Below this width side lines are not shown (L3).
  static const double sideLineMinWidth = 340;

  /// The share of an Album cover's visible height (above the pager's
  /// controls) its whole square artwork aims for; the title gives up size
  /// first. Cover revision A5 (2026-12-05): 0.47 of the visible height (A4
  /// aimed at 0.54 of the whole height, controls included), so the square
  /// clears the issue line, keeps about 18 dp of air above the kicker and
  /// holds one size from album to album, while the facts keep an
  /// Artist-like rhythm.
  static const double albumArtShare = 0.55;

  /// The square's share at large text sizes (the cover scrolls).
  static const double albumLargeTextArtShare = 0.34;

  /// The Album square's smallest side, in units of a 393 dp screen: a
  /// cover too short for it scrolls rather than shrink the artwork away.
  static const double albumMinSquare = 128;

  /// The image a cover draws for [path]: decoded once at the screen's
  /// longest side (at most 2048 px), whatever the composition.
  static ImageProvider artworkProvider(String path, BuildContext context) =>
      artworkProviderFor(
        path,
        MediaQuery.sizeOf(context),
        MediaQuery.devicePixelRatioOf(context),
      );

  /// [artworkProvider] for a screen of [size] at [ratio].
  static ImageProvider artworkProviderFor(
    String path,
    Size size,
    double ratio,
  ) {
    final longest = math.max(size.width, size.height) * ratio;
    return ResizeImage(
      FileImage(File(path)),
      width: math.min(2048, longest.round()),
      allowUpscaling: false,
    );
  }

  /// The small copy of the artwork at [path] that the blurred backdrop and
  /// the halo are drawn from (one decode, shared by both).
  static ImageProvider backdropProvider(String path) =>
      ResizeImage(FileImage(File(path)), width: 64);

  /// The share of the artwork's width a cover of [kind] and [coverSize]
  /// shows, as its measurements are keyed.
  static double visibleWidthFor(MagazineCoverKind kind, Size coverSize) {
    final visible = switch (kind) {
      MagazineCoverKind.album || MagazineCoverKind.library => 1.0,
      _ => math.min(1.0, coverSize.width / coverSize.height),
    };
    return (visible * 20).round() / 20;
  }

  /// Starts, or joins, everything a cover of [kind] showing [path] at
  /// [coverSize] needs before it can draw: the artwork, its small copy and
  /// its measurements. Completes when they are ready (or have failed: the
  /// cover then shows its fallbacks as before). Nothing is drawn or changed.
  static Future<void> prepare(
    BuildContext context, {
    required String path,
    required MagazineCoverKind kind,
    required Size coverSize,
    CoverArtworkInsights? insights,
  }) {
    void ignore(Object error, StackTrace? stackTrace) {}
    return Future.wait<Object?>([
      precacheImage(artworkProvider(path, context), context, onError: ignore),
      precacheImage(backdropProvider(path), context, onError: ignore),
      (insights ?? CoverArtworkInsights.shared).analyse(
        path,
        visibleWidth: visibleWidthFor(kind, coverSize),
      ),
    ]);
  }

  @override
  State<MagazineCoverView> createState() => _MagazineCoverViewState();
}

enum _Composition { portrait, immersive, release, field }

class _MagazineCoverViewState extends State<MagazineCoverView> {
  CoverArtworkAnalysis? _analysis;
  String? _requested;

  CoverArtworkInsights get _insights =>
      widget.insights ?? CoverArtworkInsights.shared;

  String? get _art {
    final path = widget.artworkPath?.trim();
    return path == null || path.isEmpty ? null : path;
  }

  _Composition get _composition {
    final kind = widget.copy.kind;
    if (_art == null) return _Composition.field;
    return switch (kind) {
      MagazineCoverKind.artist => _Composition.portrait,
      MagazineCoverKind.song => _Composition.immersive,
      MagazineCoverKind.album ||
      MagazineCoverKind.library => _Composition.release,
      MagazineCoverKind.welcome => _Composition.field,
    };
  }

  void _requestAnalysis(String path, double visibleWidth) {
    final key = CoverArtworkInsights.keyFor(path, visibleWidth);
    if (key == _requested) return;
    _requested = key;
    _analysis = _insights.cached(key);
    if (_analysis != null) return;
    _insights.analyse(path, visibleWidth: visibleWidth).then((value) {
      if (!mounted || _requested != key || value == null) return;
      setState(() => _analysis = value);
    });
  }

  @override
  void didUpdateWidget(MagazineCoverView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artworkPath != widget.artworkPath) {
      _requested = null;
      _analysis = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(
          constraints.maxWidth,
          constraints.hasBoundedHeight
              ? constraints.maxHeight
              : constraints.maxWidth * 2.1,
        );
        final composition = _composition;
        final art = _art;
        if (art != null) {
          final visible = composition == _Composition.release
              ? 1.0
              : math.min(1.0, size.width / size.height);
          _requestAnalysis(art, (visible * 20).round() / 20);
        }
        final plan = _CoverPlan.compute(
          context: context,
          size: size,
          copy: widget.copy,
          composition: composition,
          analysis: _analysis,
          bottomReserve: widget.bottomReserve,
          hasAction: widget.onAction != null && widget.copy.action != null,
        );
        widget.onLayout?.call(plan.layout);

        return Semantics(
          container: true,
          label: widget.copy.spokenSummary(
            position: widget.semanticPosition,
            count: widget.semanticCount,
          ),
          hint: widget.semanticHint,
          customSemanticsActions: widget.semanticActions.isEmpty
              ? null
              : widget.semanticActions,
          onTap: widget.onOpen,
          onTapHint: widget.onOpen == null ? null : widget.openHint,
          child: GestureDetector(
            key: const ValueKey<String>('magazine-cover-open'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: widget.onOpen,
            child: ClipRect(
              child: ColoredBox(
                color: MagazineCoverColors.ink,
                child: plan.layout.stacked
                    ? _stacked(plan, art)
                    : _fullBleed(plan, art),
              ),
            ),
          ),
        );
      },
    );
  }

  Color get _accent => MagazineCoverColors.accentFor(widget.copy.kind);

  /// The blended masthead's paint, one per accent: a text style compares
  /// its paint by identity, so a fresh paint on every build would re-lay
  /// out and repaint the masthead whenever the cover rebuilds.
  static final Map<Color, Paint> _screenPaints = {};

  static Paint _screenPaint(Color accent) => _screenPaints.putIfAbsent(
    accent,
    () => Paint()
      ..color = accent
      ..blendMode = BlendMode.screen,
  );

  // ----------------------------------------------------------- full bleed

  Widget _fullBleed(_CoverPlan plan, String? art) {
    final size = plan.size;
    final u = plan.unit;
    final lowerTop =
        size.height - widget.bottomReserve - plan.bottomGap - plan.lowerHeight;
    final fadeStart = ((lowerTop - 110 * u) / size.height).clamp(0.0, 1.0);
    final solidFrom = (lowerTop / size.height).clamp(fadeStart, 1.0);

    final portrait = plan.composition == _Composition.portrait && art != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (portrait)
          _PlacedPortrait(
            path: art,
            top: plan.portraitTop(size.height),
            fallback: _Field(accent: _accent),
          )
        else if (art != null && plan.songArt != null)
          _SongCanvas(
            path: art,
            rect: plan.songArt!,
            fadeTop: plan.songFadeTop,
            fadeBottom: plan.songFadeBottom,
            band: size.height - widget.bottomReserve,
          )
        else if (art != null)
          _Artwork(
            path: art,
            alignment: Alignment.center,
            fallback: _Field(accent: _accent),
          )
        else
          _Field(accent: _accent),
        if (plan.composition == _Composition.portrait) const _Vignette(),
        // Over the Song's artwork the solid letters carry their own
        // darkening: the scrim stays light.
        _TopScrim(
          until: (plan.mastheadBottom + 24 * u) / size.height,
          strong:
              plan.layout.masthead == MastheadTreatment.overlaid &&
              art != null &&
              plan.songArt == null,
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [
                  Color(0x00000000),
                  Color(0xD9000000),
                  Color(0xF5000000),
                ],
                stops: [fadeStart, solidFrom, 1],
              ),
            ),
          ),
        ),
        _issueLine(plan),
        _masthead(plan),
        ..._sideLines(plan),
        Positioned(
          left: plan.inset,
          right: plan.inset,
          bottom: widget.bottomReserve + plan.bottomGap,
          child: _lowerBlock(plan),
        ),
      ],
    );
  }

  // -------------------------------------------------------------- stacked

  Widget _stacked(_CoverPlan plan, String? art) {
    final size = plan.size;
    final u = plan.unit;
    final release = plan.composition == _Composition.release;
    final cinematic = plan.composition == _Composition.immersive;
    const base = MagazineCoverColors.ink;
    final artHeight = plan.artHeight;
    // The Album's blur fills the whole cover behind its whole square
    // (cover revisions A4 and A5).
    final integrated = release && art != null;
    // The Song's whole artwork rests on a blur of itself that fills the
    // cover, under its text too.
    final song = cinematic && art != null;

    final artBlock = SizedBox(
      height: artHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (integrated) ...[
            _TopScrim(
              until: (plan.mastheadBottom + 24 * u) / artHeight,
              strong: true,
            ),
            _FramedArtwork(
              path: art,
              rect: Rect.fromLTWH(
                plan.inset,
                artHeight - plan.squareBottomInset - plan.squareSide,
                plan.squareSide,
                plan.squareSide,
              ),
            ),
          ] else if (song) ...[
            _SongCanvas(
              path: art,
              rect: plan.songArt!,
              fadeTop: plan.songFadeTop,
              fadeBottom: plan.songFadeBottom,
              band: artHeight,
            ),
            _TopScrim(
              until: (plan.mastheadBottom + 24 * u) / artHeight,
              strong: false,
            ),
          ] else if (art != null && plan.composition == _Composition.portrait)
            _PlacedPortrait(
              path: art,
              top: plan.portraitTop(artHeight),
              fallback: _Field(accent: _accent),
            )
          else if (art != null)
            _Artwork(
              path: art,
              fallback: _Field(accent: _accent),
            )
          else
            _Field(accent: _accent),
          if (!integrated && !song)
            _TopScrim(
              until: (plan.mastheadBottom + 24 * u) / artHeight,
              strong:
                  plan.layout.masthead == MastheadTreatment.overlaid &&
                  art != null,
            ),
          // The artwork's lower edge meets the field below.
          if (!integrated)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [base.withValues(alpha: 0), base],
                    stops: const [0.82, 1],
                  ),
                ),
              ),
            ),
          _issueLine(plan),
          _masthead(plan),
          ..._sideLines(plan),
          // The figure column reads on a soft shade of the blur beside the
          // square (never over it).
          if (integrated && plan.columnStats.isNotEmpty)
            Positioned(
              left: plan.inset + plan.squareSide,
              right: 0,
              bottom: plan.squareBottomInset,
              height: plan.squareSide,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(-0.2, 0.3),
                      radius: 1.15,
                      colors: [Color(0xBF000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
          if (integrated && plan.columnStats.isNotEmpty)
            Positioned(
              left: plan.columnLeft,
              bottom: plan.squareBottomInset,
              child: ExcludeSemantics(
                child: _FigureColumn(
                  stats: plan.columnStats,
                  accent: _accent,
                  plan: plan,
                  cellGap: _CoverPlan.albumCellGap,
                ),
              ),
            ),
        ],
      ),
    );

    final artFraction = (artHeight / size.height).clamp(0.0, 1.0);
    final field = integrated
        // The blur of the artwork fills the cover, darkening towards the
        // text so it reads on it.
        ? BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [
                Color(0x14000000),
                Color(0x38000000),
                Color(0x9E000000),
                Color(0xC7000000),
                Color(0xE0000000),
              ],
              stops: [
                0,
                artFraction * 0.75,
                artFraction,
                math.min(1, artFraction + 0.1),
                1,
              ],
            ),
          )
        : const BoxDecoration(color: MagazineCoverColors.ink);
    final content = DecoratedBox(
      decoration: field,
      // The text scrolls above the pager's controls, never beneath them.
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0, size.height - widget.bottomReserve),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      artBlock,
                      Expanded(child: SizedBox(height: plan.artGap)),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: plan.inset),
                        child: _lowerBlock(plan),
                      ),
                      SizedBox(height: plan.bottomGap),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: widget.bottomReserve),
        ],
      ),
    );
    if (!integrated) return content;
    return Stack(
      fit: StackFit.expand,
      children: [
        _Backdrop(path: art, dim: 0, sigma: 28),
        content,
      ],
    );
  }

  // ---------------------------------------------------------------- parts

  List<Widget> _sideLines(_CoverPlan plan) => [
    if (plan.layout.leftSideLine)
      Positioned(
        left: plan.inset,
        top: plan.mastheadBottom + plan.size.height * 0.06,
        child: _SideLine(
          text: widget.copy.leftSideLine!,
          accent: _accent,
          unit: plan.unit,
        ),
      ),
    if (plan.layout.rightSideLine)
      Positioned(
        right: plan.inset,
        top: plan.mastheadBottom + plan.size.height * 0.2,
        child: _SideLine(
          text: widget.copy.rightSideLine!,
          accent: _accent,
          unit: plan.unit,
          alignEnd: true,
        ),
      ),
  ];

  Widget _issueLine(_CoverPlan plan) => Positioned(
    top: plan.issueTop,
    left: plan.inset,
    right: plan.inset,
    child: ExcludeSemantics(
      child: Text(
        widget.copy.issueLine.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
        style: plan.issueStyle,
      ),
    ),
  );

  Widget _masthead(_CoverPlan plan) {
    final blended = plan.layout.masthead == MastheadTreatment.blended;
    // Over the Song's and the Album's untouched artwork the solid letters
    // carry their own darkening (one style for both, so they never drift)
    // in place of a scrim on the picture.
    final overArt =
        !blended &&
        widget.artworkPath != null &&
        (plan.songArt != null || plan.composition == _Composition.release);
    final style = HomecomingType.masthead.copyWith(fontSize: 200);
    final letters = Text(
      'SONUS',
      textScaler: TextScaler.noScaling,
      style: style.copyWith(
        color: blended ? null : _accent,
        foreground: blended ? _screenPaint(_accent) : null,
        shadows: overArt ? _MastheadUnderlay.shadows : null,
      ),
    );
    return Positioned(
      top: plan.mastheadTop,
      left: plan.mastheadInset,
      width: plan.mastheadWidth,
      height: plan.mastheadBottom - plan.mastheadTop,
      child: ExcludeSemantics(
        child: overArt
            // Drawn once into its own layer.
            ? RepaintBoundary(
                child: FittedBox(
                  fit: BoxFit.fitWidth,
                  alignment: AlignmentDirectional.topStart,
                  child: Stack(
                    children: [
                      _MastheadUnderlay(style: style),
                      letters,
                    ],
                  ),
                ),
              )
            : FittedBox(
                fit: BoxFit.fitWidth,
                alignment: AlignmentDirectional.topStart,
                child: letters,
              ),
      ),
    );
  }

  Widget _lowerBlock(_CoverPlan plan) {
    final copy = widget.copy;
    final u = plan.unit;
    final scaler = plan.scaler;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (copy.periodLabel != null) ...[
          ExcludeSemantics(
            child: Text(
              copy.periodLabel!.toUpperCase(),
              style: plan.kickerStyle.copyWith(color: Colors.white70),
              textScaler: scaler,
            ),
          ),
          SizedBox(height: plan.gaps.period),
        ],
        ExcludeSemantics(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 8 * u, vertical: 4 * u),
            decoration: BoxDecoration(
              border: Border.all(color: _accent, width: 1.2),
            ),
            child: Text(
              copy.kicker.toUpperCase(),
              style: plan.kickerStyle,
              textScaler: scaler,
            ),
          ),
        ),
        SizedBox(height: plan.gaps.kickerAbove(plan.nameStyle.fontSize!)),
        ExcludeSemantics(
          child: Text(
            copy.name,
            maxLines: plan.layout.nameEllipsized ? plan.layout.nameLines : null,
            overflow: plan.layout.nameEllipsized
                ? TextOverflow.ellipsis
                : TextOverflow.visible,
            textScaler: plan.nameScaler,
            style: plan.nameStyle,
          ),
        ),
        if (copy.byline != null) ...[
          SizedBox(height: plan.gaps.byline),
          ExcludeSemantics(
            child: Text(
              copy.byline!,
              style: plan.bylineStyle,
              textScaler: scaler,
            ),
          ),
        ],
        if (copy.editorial != null) ...[
          SizedBox(height: plan.gaps.editorial),
          ExcludeSemantics(
            child: Text(
              copy.editorial!.displayText,
              style: plan.editorialStyle,
              textScaler: scaler,
            ),
          ),
        ],
        if (plan.rowStats.isNotEmpty) ...[
          SizedBox(height: plan.gaps.stats),
          ExcludeSemantics(
            child: _StatRow(stats: plan.rowStats, accent: _accent, plan: plan),
          ),
        ],
        if (plan.lowerFacts.isNotEmpty) SizedBox(height: plan.gaps.facts),
        for (final fact in plan.gaps.factLines(plan.lowerFacts))
          ExcludeSemantics(
            child: Text(fact, style: plan.factStyle, textScaler: scaler),
          ),
        if (plan.hasAction) ...[
          SizedBox(height: 14 * u),
          FilledButton(
            onPressed: widget.onAction,
            style: FilledButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: Colors.black,
              minimumSize: const Size(64, 48),
              textStyle:
                  (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
                      .merge(plan.factStyle)
                      .copyWith(fontWeight: FontWeight.w700, fontSize: 15 * u),
            ),
            child: Text(copy.action!.label),
          ),
        ],
      ],
    );
  }
}

/// Every size and decision for one cover, from the same styles the widgets
/// use, so the measurement and the drawing agree.
class _CoverPlan {
  _CoverPlan._({
    required this.size,
    required this.unit,
    required this.composition,
    required this.scaler,
    required this.nameScaler,
    required this.issueStyle,
    required this.kickerStyle,
    required this.nameStyle,
    required this.bylineStyle,
    required this.editorialStyle,
    required this.factStyle,
    required this.inset,
    required this.mastheadInset,
    required this.mastheadWidth,
    required this.issueTop,
    required this.mastheadTop,
    required this.mastheadBottom,
    required this.lowerHeight,
    required this.bottomGap,
    required this.artHeight,
    required this.squareSide,
    required this.squareBottomInset,
    required this.columnStats,
    required this.columnLeft,
    required this.rowStats,
    required this.lowerFacts,
    required this.artGap,
    required this.songArt,
    required this.songFadeTop,
    required this.songFadeBottom,
    required this.songComposition,
    required this.hasAction,
    required this.layout,
    required this.gaps,
  });

  final Size size;
  final double unit;
  final _Composition composition;
  final TextScaler scaler;
  final TextScaler nameScaler;
  final TextStyle issueStyle;
  final TextStyle kickerStyle;
  final TextStyle nameStyle;
  final TextStyle bylineStyle;
  final TextStyle editorialStyle;
  final TextStyle factStyle;
  final double inset;
  final double mastheadInset;
  final double mastheadWidth;
  final double issueTop;
  final double mastheadTop;
  final double mastheadBottom;
  final double lowerHeight;
  final double bottomGap;
  final double artHeight;

  /// The Album's square artwork: its side, bottom-aligned in the artwork
  /// band on the text's left edge (A5). Zero for other covers.
  final double squareSide;

  /// The space between the Album's square and the foot of its band.
  final double squareBottomInset;

  /// The Album's figures in a column beside its square (A6), from
  /// [columnLeft]; empty when they stay in the lower block.
  final List<CoverStat> columnStats;
  final double columnLeft;

  /// The figures and facts the lower block shows.
  final List<CoverStat> rowStats;
  final List<String> lowerFacts;

  /// The least space between the artwork and the text below it.
  final double artGap;

  /// Where the Song's whole artwork is drawn (null on other covers).
  final Rect? songArt;

  /// How far the Song's artwork dissolves into its blur from its top and
  /// bottom edges (zero where the edge is the cover's own).
  final double songFadeTop;
  final double songFadeBottom;

  /// The Song composition drawn (null on other covers).
  final SongComposition? songComposition;

  final bool hasAction;
  final _Gaps gaps;

  /// The space between the Song's artwork and its kicker, at unit 1.
  static const double songArtGap = 17;

  /// The family rule's top for the Song's and the Album's square artwork.
  static double familySquareTop(double mastheadTop, double mastheadBottom) =>
      mastheadTop +
      MagazineCoverView.familySquareTopShare * (mastheadBottom - mastheadTop);

  /// The widest square beside a figure column [column] wide: the cover's
  /// width less the text inset, the family gap and the column (and any
  /// [margin] on the square's far side).
  static double besideColumn(
    double width,
    double inset,
    double column,
    double u, {
    double margin = 0,
  }) => width - inset - MagazineCoverView.familyColumnGap * u - column - margin;

  /// The family square's side: as large as its band allows from [top] to
  /// [bottom], never wider than [maxSide]. The Song sets it flush with the
  /// right edge, the Album inset on the text's left edge (mirrored).
  static double familySquareSide({
    required double maxSide,
    required double top,
    required double bottom,
  }) => math.max(0.0, math.min(maxSide, bottom - top));

  /// Where a portrait's top edge goes in a picture area [bottom] tall, so
  /// that its eye line ([MagazineCoverView.portraitEyeLine]) falls just
  /// below the masthead, which still overlaps the picture's top (the
  /// editorial layering). Assumes a square photo, as artist images are.
  double portraitTop(double bottom) {
    final target = mastheadBottom + 6 * unit;
    const eye = MagazineCoverView.portraitEyeLine;
    final width = size.width;
    // A box taller than wide shows the photo at the box's height.
    var top = (target - eye * bottom) / (1 - eye);
    if (bottom - top < width) {
      top = target - eye * width;
      // A short picture keeps the photo's upper 40 % in view, so a face set
      // lower in the photo is never pushed out of it.
      top = math.min(top, bottom - 0.4 * width);
    }
    // Never below the masthead's middle: the photo always meets it.
    final limit = (mastheadTop + mastheadBottom) / 2;
    return top.clamp(0.0, math.max(0.0, math.min(limit, bottom - 40 * unit)));
  }

  final MagazineCoverLayout layout;

  /// The system's condensed sans (Roboto Condensed on Android) for the
  /// editorial and side lines; other platforms fall back to the app font.
  static const String condensed = 'sans-serif-condensed';

  static _CoverPlan compute({
    required BuildContext context,
    required Size size,
    required MagazineCoverCopy copy,
    required _Composition composition,
    required CoverArtworkAnalysis? analysis,
    required double bottomReserve,
    required bool hasAction,
  }) {
    final media = MediaQuery.of(context);
    final scaler = media.textScaler;
    final textScale = scaler.scale(10) / 10;
    final large = textScale > MagazineCoverView.largeTextScale;
    final nameScaler = TextScaler.linear(
      math.min(textScale, MagazineCoverView.largeTextScale),
    );
    final u = (size.width / 393).clamp(0.75, 1.2);
    // Song and Album: the tighter editorial rhythm of cover revisions S3
    // and A4 (approved 2026-12-05); the Song (S6) opens the kicker and
    // byline gaps again so the title breathes.
    final compact =
        (composition == _Composition.release ||
        composition == _Composition.immersive);
    final release = composition == _Composition.release;
    var gaps = release
        ? _Gaps.album(u)
        : _Gaps(
            u,
            compact: compact,
            song: composition == _Composition.immersive,
          );
    final inset = 20 * u;
    final maxWidth = math.max(1.0, size.width - inset * 2);
    final accent = MagazineCoverColors.accentFor(copy.kind);
    // Every style starts from the text style the cover is drawn in (the
    // app font and typography preset), so what is measured here is what
    // the Text widgets draw.
    final ambient = DefaultTextStyle.of(context).style;

    final issueStyle = ambient.merge(
      TextStyle(
        fontSize: 11 * u,
        letterSpacing: 2.2,
        fontWeight: FontWeight.w500,
        color: Colors.white.withValues(alpha: 0.88),
      ),
    );
    final kickerStyle = ambient.merge(
      TextStyle(
        fontSize: 11.5 * u,
        letterSpacing: 1.6,
        fontWeight: FontWeight.w700,
        color: accent,
        height: 1.25,
      ),
    );
    final bylineStyle = ambient.merge(
      TextStyle(
        fontSize: 17 * u,
        fontWeight: FontWeight.w500,
        letterSpacing: copy.kind == MagazineCoverKind.album ? 1.2 : 0.2,
        color: Colors.white,
        height: 1.25,
      ),
    );
    final editorialStyle = ambient.merge(
      TextStyle(
        fontFamily: condensed,
        fontSize: 21 * u,
        fontWeight: FontWeight.w700,
        height: 1.1,
        letterSpacing: 0.4,
        color: accent,
      ),
    );
    final factStyle = ambient.merge(
      TextStyle(
        fontSize: 14 * u,
        height: 1.32,
        color: Colors.white.withValues(alpha: 0.92),
      ),
    );

    // The name: the largest step that fits without breaking a word.
    final inFraunces = frauncesCovers(copy.name);
    var nameBase = ambient.merge(
      HomecomingType.nameStyleFor(copy.name).copyWith(color: Colors.white),
    );
    // The Song's two-line titles are set tight (as the Artist's name), so
    // the two lines read as one headline over the byline.
    if (composition == _Composition.immersive && inFraunces) {
      nameBase = nameBase.copyWith(height: 1.06);
    }
    final steps = switch (copy.kind) {
      MagazineCoverKind.song => MagazineCoverView.songSteps,
      MagazineCoverKind.artist => MagazineCoverView.artistSteps,
      _ => MagazineCoverView.releaseSteps,
    };
    final narrow = size.width < 360;
    // Song titles keep to two lines where any step allows (device review
    // 2026-12-05); three only when no step fits two, never shortened.
    final baseLines = copy.kind == MagazineCoverKind.song
        ? 2
        : narrow
        ? 3
        : 2;
    final scaledSteps = [for (final s in steps) s * u];
    var fit = _fitName(
      copy.name,
      nameBase,
      maxWidth,
      nameScaler,
      scaledSteps,
      baseLines,
    );

    // Device review 2026-12-05: the masthead sits higher and a little
    // smaller, on the text's left edge, so more of the artwork (and an
    // artist's face) shows below it on in-page covers.
    final issueTop = 12 * u;
    final issueHeight = _height(
      copy.issueLine.toUpperCase(),
      issueStyle,
      double.infinity,
      scaler,
    );
    final mastheadInset = inset;
    final mastheadWidth =
        (size.width - mastheadInset * 2) * MagazineCoverView.mastheadScale;
    final mastheadTop = issueTop + issueHeight + 2 * u;
    final mastheadBottom = mastheadTop + mastheadWidth * 0.3;
    final bottomGap = gaps.bottom;

    // What the lower block carries: the Album may move its figures (and
    // its streams) into a column beside its square (A6).
    var rowStats = copy.stats;
    var lowerFacts = copy.facts;
    // The Song is artwork-led: its picture stands above a distinct lower
    // editorial area (device review 2026-12-05).
    final cinematic = composition == _Composition.immersive;

    // The lower block, measured with the drawing's styles.
    double measureLower(double nameHeight) {
      double h = 0;
      if (copy.periodLabel != null) {
        h +=
            _height(
              copy.periodLabel!.toUpperCase(),
              kickerStyle,
              maxWidth,
              scaler,
            ) +
            gaps.period;
      }
      h +=
          _height(
            copy.kicker.toUpperCase(),
            kickerStyle,
            maxWidth - 16 * u,
            scaler,
          ) +
          8 * u +
          2.4 +
          gaps.kickerAbove(fit.size);
      h += nameHeight;
      if (copy.byline != null) {
        h += gaps.byline + _height(copy.byline!, bylineStyle, maxWidth, scaler);
      }
      if (copy.editorial != null) {
        h +=
            gaps.editorial +
            _height(
              copy.editorial!.displayText,
              editorialStyle,
              maxWidth,
              scaler,
            );
      }
      if (rowStats.isNotEmpty) {
        h +=
            gaps.stats +
            _statRowHeight(rowStats, factStyle, maxWidth, u, scaler);
      }
      if (lowerFacts.isNotEmpty) h += gaps.facts;
      for (final fact in gaps.factLines(lowerFacts)) {
        h += _height(fact, factStyle, maxWidth, scaler);
      }
      if (hasAction && copy.action != null) {
        h += 14 * u + math.max(48.0, 15 * u * textScale * 1.4 + 20);
      }
      return h + 4;
    }

    var lowerHeight = measureLower(fit.height);

    // Full bleed only when the text fits below the masthead with artwork
    // still showing between them; otherwise stack (L2).
    final minArtGap = size.height * 0.16;
    final fitsFullBleed =
        !large &&
        lowerHeight <=
            size.height -
                bottomReserve -
                bottomGap -
                mastheadBottom -
                minArtGap;
    final artGap = cinematic ? songArtGap * u : gaps.spacer;
    // The Song's artwork is set down [MagazineCoverView.songArtTop] of the
    // way into the masthead (the family rule shared with the Album): the
    // letters' upper part stands on the blur and only their lower part
    // overlaps the picture's top, above a subject's eyes.
    final songTop = cinematic
        ? familySquareTop(mastheadTop, mastheadBottom)
        : 0.0;
    // The Song is drawn full bleed, its text over the artwork as on the
    // Artist cover; only large text stacks (and scrolls).
    final stacked =
        composition == _Composition.release ||
        (cinematic ? large : !fitsFullBleed);
    // A stacked cover that would still scroll with its artwork at the
    // smallest height takes a smaller name step first (still whole, never
    // shortened), so the facts stay on screen at rest where possible.
    if (stacked) {
      final roomAtSmallestArt =
          size.height -
          bottomReserve -
          bottomGap -
          artGap -
          (mastheadBottom + 16 * u);
      while (lowerHeight > roomAtSmallestArt) {
        final smaller = scaledSteps.where((s) => s < fit.size).toList();
        if (smaller.isEmpty) break;
        final next = _fitName(
          copy.name,
          nameBase,
          maxWidth,
          nameScaler,
          smaller,
          baseLines,
        );
        if (next.ellipsized) break;
        fit = next;
        lowerHeight = measureLower(fit.height);
      }
    }
    // The Song's title gives up size (two lines or fewer, never shortened,
    // never below [MagazineCoverView.songCompactMinStep]) until its text
    // leaves the upper [MagazineCoverView.songTextTop] of the cover to the
    // artwork.
    if (cinematic && !large) {
      final floor = MagazineCoverView.songCompactMinStep * u;
      final clearTo =
          (size.height - bottomReserve) * MagazineCoverView.songTextTop;
      while (size.height - bottomReserve - bottomGap - lowerHeight < clearTo) {
        final smaller = scaledSteps
            .where((s) => s < fit.size && s >= floor - 0.01)
            .toList();
        if (smaller.isEmpty) break;
        final next = _fitName(
          copy.name,
          nameBase,
          maxWidth,
          nameScaler,
          smaller,
          baseLines,
        );
        if (next.ellipsized || next.lines > math.max(2, fit.lines)) break;
        fit = next;
        lowerHeight = measureLower(fit.height);
      }
    }
    // A6: the Album's square rises under the lower part of the masthead
    // (the Song's rule), on the text's left edge; its figures stand in a
    // column beside it, bottom-aligned with it, so the lower block keeps
    // to the kicker, title, artist, headline and any chart facts.
    final squareTop = familySquareTop(mastheadTop, mastheadBottom);
    final visibleHeight = size.height - bottomReserve;
    final columnGap = MagazineCoverView.familyColumnGap * u;
    var squareTarget = 0.0;
    var columnStats = const <CoverStat>[];
    var columnWidth = 0.0;
    var releaseArt = 0.0;
    var squareBottomInset = 0.0;
    double releaseRoom(double lower) =>
        size.height - bottomReserve - bottomGap - lower - gaps.spacer;
    if (release) {
      final baseFit = fit;
      final streams = copy.streamsStat;
      final foldable =
          streams != null &&
          copy.facts.isNotEmpty &&
          copy.facts.first == streams.spoken;
      final candidates = <List<CoverStat>>[
        if (!large && copy.stats.isNotEmpty && foldable)
          [...copy.stats, streams],
        if (!large && copy.stats.isNotEmpty) copy.stats,
        const [],
      ];
      for (final column in candidates) {
        columnStats = column;
        rowStats = column.isEmpty ? copy.stats : const [];
        lowerFacts = column.length > copy.stats.length
            ? copy.facts.sublist(1)
            : copy.facts;
        gaps = _Gaps.album(u);
        fit = baseFit;
        lowerHeight = measureLower(fit.height);
        columnWidth = column.isEmpty
            ? 0.0
            : _figureColumnWidth(column, factStyle, u, scaler);
        final widthRoom = column.isEmpty
            ? maxWidth
            : besideColumn(size.width, inset, columnWidth, u, margin: 12 * u);
        final shareTarget =
            visibleHeight *
            (large
                ? MagazineCoverView.albumLargeTextArtShare
                : MagazineCoverView.albumArtShare);
        squareTarget = math.min(widthRoom, shareTarget);
        // A column so wide (a long genre) that the square would give up
        // more than 15 % of its size returns the figures to the row.
        if (column.isNotEmpty &&
            squareTarget < math.min(maxWidth, shareTarget) * 0.85) {
          continue;
        }
        if (!large) {
          // The title gives up size (two lines or fewer, never shortened,
          // never below [songArtworkLedMinStep]) before the square shrinks
          // below its target; then the rhythm tightens a little.
          final floor = MagazineCoverView.songArtworkLedMinStep * u;
          while (releaseRoom(lowerHeight) < squareTop + squareTarget) {
            final smaller = scaledSteps
                .where((s) => s < fit.size && s >= floor)
                .toList();
            if (smaller.isEmpty) break;
            final next = _fitName(
              copy.name,
              nameBase,
              maxWidth,
              nameScaler,
              smaller,
              baseLines,
            );
            if (next.ellipsized || next.lines > math.max(2, fit.lines)) {
              break;
            }
            fit = next;
            lowerHeight = measureLower(fit.height);
          }
          // Only a clear shortfall tightens the rhythm; a few dp short,
          // the square gives them up instead.
          if (releaseRoom(lowerHeight) < squareTop + squareTarget * 0.95) {
            gaps = _Gaps.album(u, tight: true);
            lowerHeight = measureLower(fit.height);
          }
        }
        // The square never falls below [albumMinSquare] (a cover that
        // short scrolls instead).
        releaseArt = math.max(
          releaseRoom(lowerHeight),
          squareTop +
              math.min(squareTarget, MagazineCoverView.albumMinSquare * u),
        );
        final side = familySquareSide(
          maxSide: squareTarget,
          top: squareTop,
          bottom: releaseArt,
        );
        // Room to spare sets the square a little lower, between the
        // masthead and the text, as the Song's picture (40 % above it).
        squareBottomInset = (releaseArt - squareTop - side) * 0.6;
        if (column.isEmpty) break;
        // The column stands beside the square, below the masthead, and
        // the square keeps most of its target.
        final columnTop =
            releaseArt -
            squareBottomInset -
            _figureColumnHeight(column, factStyle, u, scaler, albumCellGap);
        if (columnTop >= mastheadBottom && side >= squareTarget * 0.85) {
          break;
        }
      }
    }
    final nameStyle = nameBase.copyWith(fontSize: fit.size);
    // A stacked cover gives up artwork height before it scrolls: every fact
    // stays on screen at rest when the artwork can shrink to just below the
    // masthead and still make room (complete facts without clipping).
    final roomForArt =
        size.height - bottomReserve - bottomGap - lowerHeight - artGap;
    final preferredArt = composition == _Composition.release
        ? math.min(size.width, size.height * (large ? 0.36 : 0.62))
        : cinematic
        ? size.height
        : math.max(mastheadBottom + 40 * u, size.height * (large ? 0.3 : 0.42));
    // Large text scrolls anyway: the Song's artwork keeps a recognisable
    // size rather than shrinking to a sliver under the masthead.
    final minArt = math.max(
      mastheadBottom + 16 * u,
      cinematic && large ? songTop + size.height * 0.24 : 0.0,
    );
    final artHeight = release
        ? releaseArt
        : stacked
        ? math.max(math.min(preferredArt, roomForArt), minArt)
        : preferredArt;
    final squareSide = release
        ? familySquareSide(
            maxSide: squareTarget,
            top: squareTop,
            bottom: artHeight,
          )
        : 0.0;
    if (!release) squareBottomInset = 0;

    // The Song's artwork (App Update 1.4): drawn over the whole cover,
    // never a tile inside it. Its top follows the artwork's framing:
    // measured quiet artwork may sit up to its quiet share under the
    // masthead's letters (never past its subject's focus); unmeasured
    // artwork lets them stand on at most [MagazineCoverView.fallbackInkShare]
    // of it.
    Rect? songArt;
    var songFadeTop = 0.0;
    var songFadeBottom = 0.0;
    SongComposition? songComposition;
    if (cinematic) {
      // The band the artwork fills: the visible cover, or on a stacked
      // (large text) cover its artwork block.
      final band = large ? artHeight : size.height - bottomReserve;
      final w = size.width;
      final clearLine =
          mastheadTop +
          MagazineCoverView.mastheadInkBottom * (mastheadBottom - mastheadTop) +
          4 * u;
      final framing = analysis?.framing ?? ArtworkFraming.unknown;
      final confident = framing.confident;
      final double quiet = confident
          ? math
                .min(
                  framing.quietTop,
                  framing.focusY - MagazineCoverView.focusClearance,
                )
                .clamp(0.0, MagazineCoverView.maxQuietShare)
                .toDouble()
          : MagazineCoverView.fallbackInkShare;
      // Full bleed: just large enough to fill the band below its top, and
      // never cropped by more than [MagazineCoverView.songMaxCropScale]
      // (a taller cover lets its foot dissolve into the blur instead).
      final maxSide = w * MagazineCoverView.songMaxCropScale;
      Rect crop() {
        var top = (clearLine - quiet * band) / (1 - quiet);
        var side = band - top;
        if (side < w) {
          side = w;
          top = clearLine - quiet * w;
        } else if (side > maxSide) {
          side = maxSide;
          top = clearLine - quiet * maxSide;
        }
        top = math.max(0.0, top);
        side = (band - top).clamp(w, maxSide);
        // Centred; measured, half-way towards its focus (the measured
        // focus can be wrong, so it only biases the crop).
        final centred = (w - side) / 2;
        final double left = confident
            ? (centred +
                      MagazineCoverView.focusBias *
                          (w / 2 - framing.focusX * side - centred))
                  .clamp(w - side, 0.0)
            : centred;
        return Rect.fromLTWH(left, top, side, side);
      }

      // The whole artwork at full width; unmeasured, as low as the band
      // allows (its foot on the band's) so the letters stand on as little
      // of it as possible, but never lower than just under their ink.
      Rect canvas() {
        final top = confident
            ? clearLine - quiet * w
            : (band - w).clamp(
                clearLine - quiet * w,
                clearLine - MagazineCoverView.canvasLeastInkShare * w,
              );
        return Rect.fromLTWH(0, math.max(0.0, top), w, w);
      }

      var mode =
          MagazineCoverView.debugSongComposition ??
          MagazineCoverView.songComposition;
      if (large) mode = SongComposition.extendedCanvas;
      if (mode == SongComposition.adaptive) {
        final r = crop();
        final focusX = r.left + framing.focusX * r.width;
        final focusY = r.top + framing.focusY * r.height;
        final textTop = band - bottomGap - lowerHeight;
        final safe =
            confident &&
            focusX >= w * 0.15 &&
            focusX <= w * 0.85 &&
            focusY <= textTop - 0.08 * r.height;
        mode = safe
            ? SongComposition.fullBleedCrop
            : SongComposition.extendedCanvas;
      }
      songComposition = mode;
      final rect = mode == SongComposition.fullBleedCrop ? crop() : canvas();
      songArt = rect;
      if (rect.top > 0.5) {
        songFadeTop = (rect.top * 1.2).clamp(24 * u, rect.height * 0.3);
      }
      if (!large && rect.bottom < band - 0.5) {
        songFadeBottom = rect.height * 0.18;
      }
    }

    // The Song's and the Album's mastheads are always solid, with letter-local darkening
    // over its artwork (family rule with the Album, 2026-12-05).
    final masthead =
        composition == _Composition.field ||
            composition == _Composition.release ||
            cinematic ||
            analysis == null
        ? MastheadTreatment.overlaid
        : analysis.masthead;

    // Side lines (L3): wide enough, normal text, full bleed, room between
    // masthead and text, and quiet dark artwork behind them.
    final sideAllowed =
        (!stacked || cinematic) &&
        size.width >= MagazineCoverView.sideLineMinWidth &&
        textScale <= MagazineCoverView.largeTextScale &&
        (copy.kind == MagazineCoverKind.artist ||
            copy.kind == MagazineCoverKind.song);
    // Side lines stand over the artwork: above the text on a full-bleed
    // cover, inside the picture on the Song's.
    final regionBottom = stacked
        ? artHeight
        : size.height - bottomReserve - bottomGap - lowerHeight;
    final sideRoom =
        regionBottom - (mastheadBottom + size.height * 0.2) >
        110 * u * textScale;
    final leftRoom =
        !stacked ||
        regionBottom - (mastheadBottom + size.height * 0.06) >
            110 * u * textScale;
    // On the Song a side line stands beside the artwork, never over it.
    bool besideArt(String? text, double free) =>
        songArt == null ||
        (text != null && _SideLine.widthOf(text, u) + 10 * u <= free);
    final left =
        sideAllowed &&
        leftRoom &&
        besideArt(copy.leftSideLine, (songArt?.left ?? 0) - inset) &&
        copy.leftSideLine != null &&
        (composition == _Composition.field ||
            songArt != null ||
            (analysis?.leftSideReadable ?? false));
    final right =
        sideAllowed &&
        sideRoom &&
        besideArt(
          copy.rightSideLine,
          size.width - (songArt?.right ?? 0) - inset,
        ) &&
        copy.rightSideLine != null &&
        (composition == _Composition.field ||
            songArt != null ||
            (analysis?.rightSideReadable ?? false));

    // C7: at large text the Song and the Album scroll; at rest the fold
    // falls between lines (or groups), never through one, and the rest
    // follows just below it.
    final gapAbove = release ? gaps.spacer : artGap;
    final foldPush = large && (cinematic || release)
        ? _foldPush(
            fold: size.height - bottomReserve - artHeight - gapAbove,
            bottomGap: bottomGap,
            atoms: _lowerInk(
              copy: copy,
              gaps: gaps,
              u: u,
              maxWidth: maxWidth,
              scaler: scaler,
              nameScaler: nameScaler,
              kickerStyle: kickerStyle,
              nameStyle: nameStyle,
              bylineStyle: bylineStyle,
              editorialStyle: editorialStyle,
              factStyle: factStyle,
              rowStats: rowStats,
              lowerFacts: lowerFacts,
              action: hasAction && copy.action != null,
              textScale: textScale,
            ),
          )
        : 0.0;

    return _CoverPlan._(
      size: size,
      unit: u,
      composition: composition,
      scaler: scaler,
      nameScaler: nameScaler,
      issueStyle: issueStyle,
      kickerStyle: kickerStyle,
      nameStyle: nameStyle,
      bylineStyle: bylineStyle,
      editorialStyle: editorialStyle,
      factStyle: factStyle,
      inset: inset,
      mastheadInset: mastheadInset,
      mastheadWidth: mastheadWidth,
      issueTop: issueTop,
      mastheadTop: mastheadTop,
      mastheadBottom: mastheadBottom,
      lowerHeight: lowerHeight,
      bottomGap: bottomGap,
      artHeight: artHeight,
      squareSide: squareSide,
      squareBottomInset: squareBottomInset,
      columnStats: columnStats,
      columnLeft: inset + squareSide + columnGap,
      rowStats: rowStats,
      lowerFacts: lowerFacts,
      artGap: gapAbove + foldPush,
      songArt: songArt,
      songFadeTop: songFadeTop,
      songFadeBottom: songFadeBottom,
      songComposition: songComposition,
      hasAction: hasAction,
      gaps: gaps,
      layout: MagazineCoverLayout(
        stacked: stacked,
        nameSize: fit.size / u,
        nameLines: fit.lines,
        nameEllipsized: fit.ellipsized,
        nameInFraunces: inFraunces,
        masthead: masthead,
        leftSideLine: left,
        rightSideLine: right,
      ),
    );
  }

  static ({double size, int lines, bool ellipsized, double height}) _fitName(
    String name,
    TextStyle base,
    double maxWidth,
    TextScaler scaler,
    List<double> steps,
    int baseLines,
  ) {
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    for (final maxLines in {baseLines, 3}) {
      for (final size in steps) {
        final style = base.copyWith(fontSize: size);
        final wordsFit = words.every(
          (word) => _width(word, style, scaler) <= maxWidth,
        );
        if (!wordsFit) continue;
        final painter = TextPainter(
          text: TextSpan(text: name, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: maxLines,
        )..layout(maxWidth: maxWidth);
        if (!painter.didExceedMaxLines) {
          final lines = painter.computeLineMetrics().length;
          final height = painter.height;
          painter.dispose();
          return (size: size, lines: lines, ellipsized: false, height: height);
        }
        painter.dispose();
      }
    }
    // Only a name too long for three lines at the smallest step is
    // shortened; the full name stays in the spoken summary.
    final style = base.copyWith(fontSize: steps.last);
    final painter = TextPainter(
      text: TextSpan(text: name, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 3,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    final height = painter.height;
    painter.dispose();
    return (size: steps.last, lines: 3, ellipsized: true, height: height);
  }

  static double _width(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// The lower block's ink, line by line from its top, as drawn: each
  /// line from its font's ascent to its descent (before any line height),
  /// each framed kicker or figure run whole; then the end of the block.
  static ({List<(double, double)> ink, double end}) _lowerInk({
    required MagazineCoverCopy copy,
    required _Gaps gaps,
    required double u,
    required double maxWidth,
    required TextScaler scaler,
    required TextScaler nameScaler,
    required TextStyle kickerStyle,
    required TextStyle nameStyle,
    required TextStyle bylineStyle,
    required TextStyle editorialStyle,
    required TextStyle factStyle,
    required List<CoverStat> rowStats,
    required List<String> lowerFacts,
    required bool action,
    required double textScale,
  }) {
    final ink = <(double, double)>[];
    var y = 0.0;
    void lines(String text, TextStyle style, double width, TextScaler s) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: s,
      )..layout(maxWidth: width);
      for (final line in painter.computeLineMetrics()) {
        final unscaled = line.ascent > 0
            ? line.unscaledAscent / line.ascent
            : 1.0;
        ink.add((
          y + line.baseline - line.unscaledAscent,
          y + line.baseline + line.descent * unscaled,
        ));
      }
      y += painter.height;
      painter.dispose();
    }

    void box(double height) {
      ink.add((y, y + height));
      y += height;
    }

    if (copy.periodLabel != null) {
      lines(copy.periodLabel!.toUpperCase(), kickerStyle, maxWidth, scaler);
      y += gaps.period;
    }
    box(
      _height(
            copy.kicker.toUpperCase(),
            kickerStyle,
            maxWidth - 16 * u - 2.4,
            scaler,
          ) +
          8 * u +
          2.4,
    );
    y += gaps.kickerAbove(nameStyle.fontSize!);
    lines(copy.name, nameStyle, maxWidth, nameScaler);
    if (copy.byline != null) {
      y += gaps.byline;
      lines(copy.byline!, bylineStyle, maxWidth, scaler);
    }
    if (copy.editorial != null) {
      y += gaps.editorial;
      lines(copy.editorial!.displayText, editorialStyle, maxWidth, scaler);
    }
    if (rowStats.isNotEmpty) {
      // The figure row's runs, as its Wrap lays them out.
      y += gaps.stats;
      final value = statValueStyle(factStyle, Colors.white, u);
      final label = statLabelStyle(factStyle, u);
      var used = 0.0;
      var run = 0.0;
      for (final (i, stat) in rowStats.indexed) {
        final w =
            math.max(
              _width(stat.value, value, scaler),
              _width(stat.label, label, scaler),
            ) +
            (i == 0 ? 0 : 12 * u + 1) +
            12 * u;
        final h =
            _height(stat.value, value, maxWidth, scaler) +
            _height(stat.label, label, maxWidth, scaler);
        if (used > 0 && used + w > maxWidth) {
          box(run);
          y += 8 * u;
          used = 0;
          run = 0;
        }
        used += w;
        run = math.max(run, h);
      }
      box(run);
    }
    if (lowerFacts.isNotEmpty) y += gaps.facts;
    for (final fact in gaps.factLines(lowerFacts)) {
      lines(fact, factStyle, maxWidth, scaler);
    }
    if (action) {
      y += 14 * u;
      box(math.max(48.0, 15 * u * textScale * 1.4 + 20));
    }
    return (ink: ink, end: y);
  }

  /// How far to set the lower block down so the fold, [fold] below its
  /// top, falls clear of every line (by 2 dp); zero when it all fits.
  static double _foldPush({
    required double fold,
    required double bottomGap,
    required ({List<(double, double)> ink, double end}) atoms,
  }) {
    if (fold <= 0 || atoms.end + bottomGap <= fold) return 0;
    const clear = 2.0;
    final spans = [for (final (a, b) in atoms.ink) (a - clear, b + clear)]
      ..sort((x, y) => x.$1.compareTo(y.$1));
    final merged = <(double, double)>[];
    for (final span in spans) {
      if (merged.isNotEmpty && span.$1 <= merged.last.$2) {
        merged.last = (merged.last.$1, math.max(merged.last.$2, span.$2));
      } else {
        merged.add(span);
      }
    }
    for (final (a, b) in merged) {
      if (fold > a && fold < b) return fold - a;
    }
    return 0;
  }

  static double _height(
    String text,
    TextStyle style,
    double maxWidth,
    TextScaler scaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: maxWidth);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  static TextStyle statValueStyle(TextStyle fact, Color accent, double u) =>
      fact.copyWith(
        color: accent,
        fontSize: 19 * u,
        fontWeight: FontWeight.w700,
        height: 1.15,
      );

  static TextStyle statLabelStyle(TextStyle fact, double u) => fact.copyWith(
    fontSize: 10.5 * u,
    letterSpacing: 1.4,
    color: Colors.white70,
    height: 1.25,
  );

  static double _statRowHeight(
    List<CoverStat> stats,
    TextStyle fact,
    double maxWidth,
    double u,
    TextScaler scaler,
  ) {
    // Conservative: as if every cell wrapped onto its own run.
    final value = statValueStyle(fact, Colors.white, u);
    final label = statLabelStyle(fact, u);
    var widthUsed = 0.0;
    var runs = 1;
    var runHeight = 0.0;
    var total = 0.0;
    for (final stat in stats) {
      final w =
          math.max(
            _width(stat.value, value, scaler),
            _width(stat.label, label, scaler),
          ) +
          26 * u;
      final cellHeight =
          _height(stat.value, value, maxWidth, scaler) +
          _height(stat.label, label, maxWidth, scaler);
      if (widthUsed > 0 && widthUsed + w > maxWidth) {
        runs++;
        total += runHeight + 8 * u;
        widthUsed = 0;
        runHeight = 0;
      }
      widthUsed += w;
      runHeight = math.max(runHeight, cellHeight);
    }
    return total + runHeight + (runs > 1 ? 2 : 0);
  }

  /// The figure column beside the Album's square artwork: one
  /// cell per figure, a short hairline between, [cellGap] above and below
  /// it (at unit 1).
  static const double albumCellGap = 7;

  static double _figureColumnWidth(
    List<CoverStat> stats,
    TextStyle fact,
    double u,
    TextScaler scaler,
  ) {
    final value = statValueStyle(fact, Colors.white, u);
    final label = statLabelStyle(fact, u);
    var widest = 0.0;
    for (final stat in stats) {
      widest = math.max(
        widest,
        math.max(
          _width(stat.value, value, scaler),
          _width(stat.label, label, scaler),
        ),
      );
    }
    return widest.ceilToDouble() + 2;
  }

  static double _figureColumnHeight(
    List<CoverStat> stats,
    TextStyle fact,
    double u,
    TextScaler scaler,
    double cellGap,
  ) {
    final value = statValueStyle(fact, Colors.white, u);
    final label = statLabelStyle(fact, u);
    var h = 0.0;
    for (final (i, stat) in stats.indexed) {
      if (i > 0) h += cellGap * u * 2 + 1;
      h +=
          _height(stat.value, value, double.infinity, scaler) +
          _height(stat.label, label, double.infinity, scaler);
    }
    return h + 2;
  }
}

/// The lower editorial area's vertical rhythm, shared by the measurement
/// and the drawing. [compact] (Song and Album, covers S3 and A4): tighter
/// gaps, and the facts on one line. [song] (cover S6): the kicker and
/// byline gaps a little wider, under a two-line title.
class _Gaps {
  _Gaps(double u, {required this.compact, this.song = false})
    : unit = u,
      period = (compact ? 4 : 6) * u,
      kicker = (song ? 10 : (compact ? 8 : 10)) * u,
      byline = (song ? 7 : (compact ? 2 : 4)) * u,
      editorial = (compact ? 6 : 8) * u,
      stats = (compact ? 8 : 10) * u,
      facts = (compact ? 6 : 8) * u,
      spacer = (compact ? 6 : 12) * u,
      bottom = (compact ? 8 : 10) * u;

  /// The Album's calmer rhythm (cover revision A5), after the Artist's:
  /// air between the square and the kicker, the title and artist as one
  /// group, then the headline and the facts each on their own. [tight]
  /// when the square would otherwise shrink below its target. The facts
  /// still share one line.
  _Gaps.album(double u, {bool tight = false})
    : compact = true,
      song = false,
      unit = u,
      period = 5 * u,
      kicker = (tight ? 11 : 14) * u,
      byline = 6 * u,
      editorial = (tight ? 9 : 13) * u,
      stats = (tight ? 8 : 10) * u,
      facts = (tight ? 5 : 6) * u,
      spacer = (tight ? 14 : 18) * u,
      bottom = 12 * u;

  final bool compact;
  final bool song;
  final double unit;
  final double period;
  final double kicker;

  /// The space between the kicker and a title set at [nameSize]. A larger
  /// Song title sits lower in its line box, so the gap shrinks with it and
  /// the kicker keeps the same distance to the title's letters (cover S8).
  double kickerAbove(double nameSize) => song
      ? math.max(5 * unit, kicker - 0.37 * (nameSize - 36 * unit))
      : kicker;
  final double byline;
  final double editorial;
  final double stats;
  final double facts;
  final double spacer;
  final double bottom;

  /// The facts as drawn: one line each, or (compact) one paragraph.
  List<String> factLines(List<String> facts) =>
      compact && facts.length > 1 ? [facts.join('  ·  ')] : facts;
}

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.path,
    required this.fallback,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final String path;
  final BoxFit fit;
  final Alignment alignment;
  final Widget fallback;

  @override
  Widget build(BuildContext context) => Image(
    key: MagazineCoverView.artworkKey,
    image: MagazineCoverView.artworkProvider(path, context),
    fit: fit,
    alignment: alignment,
    width: double.infinity,
    height: double.infinity,
    gaplessPlayback: true,
    excludeFromSemantics: true,
    errorBuilder: (context, error, stackTrace) => fallback,
  );
}

/// An artist photo set down from the cover's top by [top], so the face
/// clears the masthead. Above it, a blur of the same photo; the photo's top
/// edge fades into it.
class _PlacedPortrait extends StatelessWidget {
  const _PlacedPortrait({
    required this.path,
    required this.top,
    required this.fallback,
  });

  final String path;
  final double top;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final photo = _Artwork(
      path: path,
      alignment: Alignment.topCenter,
      fallback: fallback,
    );
    if (top <= 0) return photo;
    return Stack(
      fit: StackFit.expand,
      children: [
        _Backdrop(path: path, dim: 0.35),
        Positioned(
          top: top,
          left: 0,
          right: 0,
          bottom: 0,
          child: RepaintBoundary(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                stops: [0, (top * 1.2 / bounds.height).clamp(0.05, 0.4)],
              ).createShader(bounds),
              child: photo,
            ),
          ),
        ),
      ],
    );
  }
}

/// A whole square artwork at [rect] in its band (the Album's, cover
/// revisions A5 and A6, and the Song's, cover revision S8). The picture is
/// drawn untouched (never blurred, feathered or tinted). Behind it, a blur
/// of the same artwork at the same place glows out past its edges, so the
/// square sits in its own atmosphere rather than on it, and a soft shadow
/// gives it depth without a hard ledge.
class _FramedArtwork extends StatelessWidget {
  const _FramedArtwork({required this.path, required this.rect});

  final String path;
  final Rect rect;

  static const ValueKey<String> haloKey = ValueKey<String>(
    'magazine-cover-album-halo',
  );

  @override
  Widget build(BuildContext context) => Positioned.fromRect(
    rect: rect,
    child: Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: RepaintBoundary(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 28,
                sigmaY: 28,
                tileMode: TileMode.decal,
              ),
              child: Image(
                key: haloKey,
                image: MagazineCoverView.backdropProvider(path),
                fit: BoxFit.fill,
                filterQuality: FilterQuality.low,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: const BoxDecoration(
            boxShadow: [BoxShadow(color: Color(0x4D000000), blurRadius: 24)],
          ),
          child: _Artwork(
            path: path,
            fit: BoxFit.contain,
            fallback: const SizedBox.shrink(),
          ),
        ),
      ],
    ),
  );
}

/// The Song's artwork over the cover (App Update 1.4): the picture at
/// [rect] - whole ([SongComposition.extendedCanvas]) or filling the cover
/// with a little of its sides cropped ([SongComposition.fullBleedCrop]) -
/// never blurred, tinted or distorted. Where it does not reach an edge of
/// its [band], the blur of the same artwork fills the rest and the
/// picture's edge dissolves into it over [fadeTop] (or [fadeBottom]), so
/// no boundary shows. One blur and one gradient mask at most: no more
/// effect layers than the framed square it replaces (blur and halo).
class _SongCanvas extends StatelessWidget {
  const _SongCanvas({
    required this.path,
    required this.rect,
    required this.fadeTop,
    required this.fadeBottom,
    required this.band,
  });

  final String path;
  final Rect rect;
  final double fadeTop;
  final double fadeBottom;
  final double band;

  @override
  Widget build(BuildContext context) {
    final cropped = rect.width > rect.height + 0.5 || rect.left < -0.5;
    Widget picture = _Artwork(
      path: path,
      fit: cropped || rect.left < -0.5 ? BoxFit.cover : BoxFit.contain,
      fallback: const SizedBox.shrink(),
    );
    if (fadeTop > 0 || fadeBottom > 0) {
      final h = rect.height;
      picture = RepaintBoundary(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              fadeTop > 0 ? const Color(0x00FFFFFF) : const Color(0xFFFFFFFF),
              const Color(0xFFFFFFFF),
              const Color(0xFFFFFFFF),
              fadeBottom > 0
                  ? const Color(0x00FFFFFF)
                  : const Color(0xFFFFFFFF),
            ],
            stops: [
              0,
              (fadeTop / h).clamp(0.0, 0.5),
              (1 - fadeBottom / h).clamp(0.5, 1.0),
              1,
            ],
          ).createShader(bounds),
          child: picture,
        ),
      );
    }
    final covers = rect.top <= 0.5 && rect.bottom >= band - 0.5;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!covers) _Backdrop(path: path, dim: 0),
        Positioned.fromRect(rect: rect, child: picture),
      ],
    );
  }
}

/// A restrained blur of the artwork, darkened by [dim]: decoded tiny and
/// drawn once into its own layer, so sliding covers stays cheap.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.path, required this.dim, this.sigma = 18});

  final String path;
  final double dim;
  final double sigma;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.clamp,
              ),
              child: Image(
                key: MagazineCoverView.backdropKey,
                image: MagazineCoverView.backdropProvider(path),
                fit: BoxFit.cover,
                filterQuality: FilterQuality.low,
                width: double.infinity,
                height: double.infinity,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
            ),
          ),
          ColoredBox(color: Colors.black.withValues(alpha: dim)),
        ],
      ),
    ),
  );
}

/// The artwork-safe field: no picture pretends to be artwork.
class _Field extends StatelessWidget {
  const _Field({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0.55, -0.25),
        radius: 1.25,
        colors: [
          Color.lerp(accent, Colors.black, 0.58)!,
          MagazineCoverColors.ink,
        ],
      ),
    ),
  );
}

class _Vignette extends StatelessWidget {
  const _Vignette();

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.25),
          radius: 0.95,
          colors: [Color(0x00000000), Color(0x8C000000)],
          stops: [0.55, 1],
        ),
      ),
    ),
  );
}

class _TopScrim extends StatelessWidget {
  const _TopScrim({required this.until, required this.strong});

  final double until;
  final bool strong;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            strong ? const Color(0xCC000000) : const Color(0x8C000000),
            strong ? const Color(0x99000000) : const Color(0x33000000),
            const Color(0x00000000),
          ],
          stops: [0, (until * 0.75).clamp(0.0, 1.0), until.clamp(0.0, 1.0)],
        ),
      ),
    ),
  );
}

class _SideLine extends StatelessWidget {
  const _SideLine({
    required this.text,
    required this.accent,
    required this.unit,
    this.alignEnd = false,
  });

  final String text;
  final Color accent;
  final double unit;
  final bool alignEnd;

  static TextStyle styleFor(double unit) => TextStyle(
    fontFamily: _CoverPlan.condensed,
    fontSize: 14 * unit,
    height: 1.12,
    letterSpacing: 1.6,
    color: Colors.white,
    shadows: const [Shadow(blurRadius: 6, color: Colors.black87)],
  );

  /// The widest row of [text] as drawn.
  static double widthOf(String text, double unit) {
    final style = styleFor(unit);
    var widest = 0.0;
    for (final row in sideLineRows(text)) {
      widest = math.max(
        widest,
        _CoverPlan._width(row, style, TextScaler.noScaling),
      );
    }
    return widest;
  }

  @override
  Widget build(BuildContext context) {
    final words = sideLineRows(text);
    final style = styleFor(unit);
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: alignEnd
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          for (final word in words)
            Text(
              word,
              textAlign: alignEnd ? TextAlign.end : TextAlign.start,
              style: style,
              textScaler: TextScaler.noScaling,
            ),
          SizedBox(height: 4 * unit),
          Text(
            '»',
            textScaler: TextScaler.noScaling,
            style: TextStyle(color: accent, fontSize: 16 * unit),
          ),
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.stats,
    required this.accent,
    required this.plan,
  });

  final List<CoverStat> stats;
  final Color accent;
  final _CoverPlan plan;

  @override
  Widget build(BuildContext context) {
    final u = plan.unit;
    final value = _CoverPlan.statValueStyle(plan.factStyle, accent, u);
    final label = _CoverPlan.statLabelStyle(plan.factStyle, u);
    return Wrap(
      spacing: 0,
      runSpacing: 8 * u,
      children: [
        for (final (i, stat) in stats.indexed)
          Container(
            padding: EdgeInsets.only(left: i == 0 ? 0 : 12 * u, right: 12 * u),
            decoration: i == 0
                ? null
                : const BoxDecoration(
                    border: Border(left: BorderSide(color: Colors.white38)),
                  ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(stat.value, style: value, textScaler: plan.scaler),
                Text(stat.label, style: label, textScaler: plan.scaler),
              ],
            ),
          ),
      ],
    );
  }
}

/// The masthead's letter-local darkening over artwork, shared by the Song
/// and the Album: a soft dark keyline hugging the letters, drawn beneath
/// them, and a soft shadow ([shadows]) on the letters themselves. In the
/// 200 pt masthead's own units (it is fitted down about 2.6 times).
class _MastheadUnderlay extends StatelessWidget {
  const _MastheadUnderlay({required this.style});

  final TextStyle style;

  static const List<Shadow> shadows = [
    Shadow(color: Color(0xB3000000), blurRadius: 18),
    Shadow(color: Color(0x80000000), blurRadius: 48),
  ];

  /// One paint for every build (a text style compares its paint by
  /// identity: a fresh one would re-lay out the keyline on each rebuild).
  static final Paint _keyline = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = MagazineCoverView.mastheadKeyline
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xD9000000)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);

  @override
  Widget build(BuildContext context) => Text(
    'SONUS',
    textScaler: TextScaler.noScaling,
    style: style.copyWith(foreground: _keyline),
  );
}

/// The figures as a column beside a square artwork (Song and Album).
class _FigureColumn extends StatelessWidget {
  const _FigureColumn({
    required this.stats,
    required this.accent,
    required this.plan,
    required this.cellGap,
  });

  final List<CoverStat> stats;
  final Color accent;
  final _CoverPlan plan;

  /// The space above and below each hairline, at unit 1.
  final double cellGap;

  @override
  Widget build(BuildContext context) {
    final u = plan.unit;
    final value = _CoverPlan.statValueStyle(plan.factStyle, accent, u);
    final label = _CoverPlan.statLabelStyle(plan.factStyle, u);
    final gap = cellGap * u;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, stat) in stats.indexed) ...[
          if (i > 0) ...[
            SizedBox(height: gap),
            const SizedBox(
              width: 22,
              height: 1,
              child: ColoredBox(color: Colors.white38),
            ),
            SizedBox(height: gap),
          ],
          Text(stat.value, style: value, textScaler: plan.scaler),
          Text(stat.label, style: label, textScaler: plan.scaler),
        ],
      ],
    );
  }
}

/// A side cover line as short stacked rows, as on the concept board: words
/// share a row up to [maxRow] characters ("THE SONG / OF THE / MOMENT").
@visibleForTesting
List<String> sideLineRows(String text, {int maxRow = 9}) {
  final rows = <String>[];
  for (final word in text.toUpperCase().split(' ')) {
    if (word.isEmpty) continue;
    if (rows.isNotEmpty && rows.last.length + 1 + word.length <= maxRow) {
      rows.last = '${rows.last} $word';
    } else {
      rows.add(word);
    }
  }
  return rows;
}

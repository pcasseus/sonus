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
/// - Song: immersive and title-led, artwork full bleed, title up to three
///   lines;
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

  /// Where the Album's square starts, as a share of the masthead's height
  /// below its top (A6, the Song's rule): under the masthead's lower part.
  static const double albumSquareTopShare = 0.35;

  /// The width of the soft dark keyline under the Album's masthead
  /// letters, in the 200 pt masthead's own units (about 4 dp a side).
  static const double albumMastheadKeyline = 22;

  /// The space between the Album's square and its figure column, at unit 1.
  static const double albumColumnGap = 14;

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
        else if (art != null)
          _Artwork(
            path: art,
            alignment: Alignment.center,
            fallback: _Field(accent: _accent),
          )
        else
          _Field(accent: _accent),
        if (plan.composition == _Composition.portrait)
          const _Vignette()
        else if (plan.composition == _Composition.immersive)
          const ColoredBox(color: Color(0x1F000000)),
        _TopScrim(
          until: (plan.mastheadBottom + 24 * u) / size.height,
          strong:
              plan.layout.masthead == MastheadTreatment.overlaid && art != null,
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

    final artBlock = SizedBox(
      height: artHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // A5: the Album's scrim darkens only the blur behind the issue
          // line and masthead; it is drawn beneath the square, so the
          // artwork itself is never tinted.
          if (integrated) ...[
            _TopScrim(
              until: (plan.mastheadBottom + 24 * u) / artHeight,
              strong: true,
            ),
            _FramedSquare(
              path: art,
              side: plan.squareSide,
              left: plan.inset,
              bottom: plan.squareBottomInset,
            ),
          ] else if (cinematic && art != null) ...[
            // The Song's whole artwork, uncropped and untouched, over a
            // darkened blur of itself in place of side panels (cover
            // revision S3, approved 2026-12-05).
            _Backdrop(path: art, dim: 0.5),
            _Artwork(
              path: art,
              fit: BoxFit.contain,
              fallback: const SizedBox.shrink(),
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
          if (!integrated)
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
                      center: Alignment(-0.2, 0.45),
                      radius: 0.95,
                      colors: [Color(0x80000000), Color(0x00000000)],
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
                      Expanded(child: SizedBox(height: plan.gaps.spacer)),
                      // The Song's lower editorial area starts at a rule in
                      // its accent, under the artwork.
                      if (cinematic) ...[
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: plan.inset),
                          child: SizedBox(
                            height: _CoverPlan.ruleThickness,
                            child: ColoredBox(
                              color: _accent.withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                        SizedBox(height: plan.ruleGap),
                      ],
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
    final release = plan.composition == _Composition.release;
    final style = HomecomingType.masthead.copyWith(fontSize: 200);
    final word = Text(
      'SONUS',
      textScaler: TextScaler.noScaling,
      style: style.copyWith(
        color: blended ? null : _accent,
        // A6: the Album's solid gold letters stand over its artwork on a
        // soft shadow of their own, never a scrim over the art. In the
        // 200 pt text's own units: the masthead is fitted down about 2.6
        // times (about 8 and 17 dp on a phone).
        shadows: release
            ? const [
                Shadow(color: Color(0x99000000), blurRadius: 22),
                Shadow(color: Color(0x66000000), blurRadius: 44),
              ]
            : null,
        foreground: blended
            ? (Paint()
                ..color = _accent
                ..blendMode = BlendMode.screen)
            : null,
      ),
    );
    return Positioned(
      top: plan.mastheadTop,
      left: plan.mastheadInset,
      width: plan.mastheadWidth,
      height: plan.mastheadBottom - plan.mastheadTop,
      child: ExcludeSemantics(
        child: _cachedIf(
          release,
          FittedBox(
            fit: BoxFit.fitWidth,
            alignment: AlignmentDirectional.topStart,
            child: release
                ? Stack(
                    children: [
                      // A soft dark keyline hugging the letters (about
                      // 4 dp), so the gold reads on light artwork too.
                      Text(
                        'SONUS',
                        textScaler: TextScaler.noScaling,
                        style: style.copyWith(
                          foreground: Paint()
                            ..style = PaintingStyle.stroke
                            ..strokeWidth =
                                MagazineCoverView.albumMastheadKeyline
                            ..strokeJoin = StrokeJoin.round
                            ..color = const Color(0xB3000000)
                            ..maskFilter = const MaskFilter.blur(
                              BlurStyle.normal,
                              5,
                            ),
                        ),
                      ),
                      word,
                    ],
                  )
                : word,
          ),
        ),
      ),
    );
  }

  /// The Album's shadowed masthead is drawn once into its own layer.
  static Widget _cachedIf(bool cached, Widget child) =>
      cached ? RepaintBoundary(child: child) : child;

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
        SizedBox(height: plan.gaps.kicker),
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
    required this.ruleGap,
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
  final double ruleGap;
  final bool hasAction;
  final _Gaps gaps;

  static const double ruleThickness = 1.5;

  /// The share of a Song cover its artwork aims for.
  static const double songMinArtShare = 0.4;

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
    // and A4 (approved 2026-12-05).
    final compact =
        (composition == _Composition.release ||
        composition == _Composition.immersive);
    final release = composition == _Composition.release;
    var gaps = release ? _Gaps.album(u) : _Gaps(u, compact: compact);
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
    final nameBase = ambient.merge(
      HomecomingType.nameStyleFor(copy.name).copyWith(color: Colors.white),
    );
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
          gaps.kicker;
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
    // The Song is artwork-led: the picture fills everything above a
    // distinct lower editorial area (device review 2026-12-05).
    final cinematic = composition == _Composition.immersive;
    final ruleSpace = cinematic ? ruleThickness + gaps.rule : 0.0;
    final stacked =
        composition == _Composition.release || cinematic || !fitsFullBleed;
    // A stacked cover that would still scroll with its artwork at the
    // smallest height takes a smaller name step first (still whole, never
    // shortened), so the facts stay on screen at rest where possible.
    if (stacked) {
      final roomAtSmallestArt =
          size.height -
          bottomReserve -
          bottomGap -
          gaps.spacer -
          ruleSpace -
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
    // Artwork-led: the Song's title gives up size (still two lines or
    // fewer, never shortened, never below [songArtworkLedMinStep]) until the
    // picture has [songMinArtShare] of the cover.
    if (cinematic) {
      double artRoom(double lower) =>
          size.height -
          bottomReserve -
          bottomGap -
          lower -
          gaps.spacer -
          ruleSpace;
      final floor = MagazineCoverView.songArtworkLedMinStep * u;
      while (artRoom(lowerHeight) < size.height * songMinArtShare) {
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
        if (next.ellipsized || next.lines > math.max(2, fit.lines)) break;
        fit = next;
        lowerHeight = measureLower(fit.height);
      }
    }
    // A6: the Album's square rises under the lower part of the masthead
    // (the Song's rule), on the text's left edge; its figures stand in a
    // column beside it, bottom-aligned with it, so the lower block keeps
    // to the kicker, title, artist, headline and any chart facts.
    final squareTop =
        mastheadTop +
        MagazineCoverView.albumSquareTopShare * (mastheadBottom - mastheadTop);
    final visibleHeight = size.height - bottomReserve;
    final columnGap = MagazineCoverView.albumColumnGap * u;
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
            : size.width - inset - columnGap - columnWidth - 12 * u;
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
        final side = math.min(squareTarget, releaseArt - squareTop);
        // Room to spare sets the square a little lower, between the
        // masthead and the text, as the Song's picture (40 % above it).
        squareBottomInset = (releaseArt - squareTop - side) * 0.6;
        if (column.isEmpty) break;
        // The column stands beside the square, below the masthead, and
        // the square keeps most of its target.
        final columnTop =
            releaseArt -
            squareBottomInset -
            _figureColumnHeight(column, factStyle, u, scaler);
        if (columnTop >= mastheadBottom && side >= squareTarget * 0.85) {
          break;
        }
      }
    }
    final nameStyle = nameBase.copyWith(fontSize: fit.size);
    final preferredArt = release
        ? releaseArt
        : cinematic
        ? size.height
        : math.max(mastheadBottom + 40 * u, size.height * (large ? 0.3 : 0.42));
    // A stacked cover gives up artwork height before it scrolls: every fact
    // stays on screen at rest when the artwork can shrink to just below the
    // masthead and still make room (complete facts without clipping).
    final roomForArt =
        size.height -
        bottomReserve -
        bottomGap -
        lowerHeight -
        gaps.spacer -
        ruleSpace;
    final artHeight = release
        ? releaseArt
        : stacked
        ? math.max(math.min(preferredArt, roomForArt), mastheadBottom + 16 * u)
        : preferredArt;
    final squareSide = release
        ? math.min(squareTarget, math.max(0.0, artHeight - squareTop))
        : 0.0;
    if (!release) squareBottomInset = 0;

    // A5: the Album's masthead is always solid gold (never screen-blended,
    // which let the artwork show through the letters).
    final masthead =
        composition == _Composition.field ||
            composition == _Composition.release ||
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
    final left =
        sideAllowed &&
        leftRoom &&
        copy.leftSideLine != null &&
        (composition == _Composition.field ||
            (analysis?.leftSideReadable ?? false));
    final right =
        sideAllowed &&
        sideRoom &&
        copy.rightSideLine != null &&
        (composition == _Composition.field ||
            (analysis?.rightSideReadable ?? false));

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
      ruleGap: gaps.rule,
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

  /// The Album's figure column (A6), after the Song's: one figure per cell,
  /// a short hairline between.
  static const double figureCellGap = 7;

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
  ) {
    final value = statValueStyle(fact, Colors.white, u);
    final label = statLabelStyle(fact, u);
    var h = 0.0;
    for (final (i, stat) in stats.indexed) {
      if (i > 0) h += figureCellGap * u * 2 + 1;
      h +=
          _height(stat.value, value, double.infinity, scaler) +
          _height(stat.label, label, double.infinity, scaler);
    }
    return h + 2;
  }
}

/// The lower editorial area's vertical rhythm, shared by the measurement
/// and the drawing. [compact] (Song and Album, covers S3 and A4): tighter
/// gaps, and the facts on one line.
class _Gaps {
  _Gaps(double u, {required this.compact})
    : period = (compact ? 4 : 6) * u,
      kicker = (compact ? 8 : 10) * u,
      byline = (compact ? 2 : 4) * u,
      editorial = (compact ? 6 : 8) * u,
      stats = (compact ? 8 : 10) * u,
      facts = (compact ? 6 : 8) * u,
      spacer = (compact ? 6 : 12) * u,
      rule = (compact ? 8 : 10) * u,
      bottom = (compact ? 8 : 10) * u;

  /// The Album's calmer rhythm (cover revision A5), after the Artist's:
  /// air between the square and the kicker, the title and artist as one
  /// group, then the headline and the facts each on their own. [tight]
  /// when the square would otherwise shrink below its target. The facts
  /// still share one line.
  _Gaps.album(double u, {bool tight = false})
    : compact = true,
      period = 5 * u,
      kicker = (tight ? 11 : 14) * u,
      byline = 6 * u,
      editorial = (tight ? 9 : 13) * u,
      stats = (tight ? 8 : 10) * u,
      facts = (tight ? 5 : 6) * u,
      spacer = (tight ? 14 : 18) * u,
      rule = 8 * u,
      bottom = 12 * u;

  final bool compact;
  final double period;
  final double kicker;
  final double byline;
  final double editorial;
  final double stats;
  final double facts;
  final double spacer;
  final double rule;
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

/// The Album's whole square artwork (cover revision A5): [side] wide,
/// bottom-aligned in its band [left] from the cover's edge, on the text's
/// left edge. The picture is drawn untouched (never blurred, feathered or
/// tinted). Behind it, a blur of the same artwork at the same place glows
/// out past its edges, so the square sits in its own atmosphere rather than
/// on it, and a soft shadow gives it depth without a hard ledge.
class _FramedSquare extends StatelessWidget {
  const _FramedSquare({
    required this.path,
    required this.side,
    required this.left,
    this.bottom = 0,
  });

  final String path;
  final double side;
  final double left;
  final double bottom;

  static const ValueKey<String> haloKey = ValueKey<String>(
    'magazine-cover-album-halo',
  );

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomLeft,
    child: Padding(
      padding: EdgeInsets.only(left: left, bottom: bottom),
      child: SizedBox.square(
        dimension: side,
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
                    image: ResizeImage(FileImage(File(path)), width: 64),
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
                boxShadow: [
                  BoxShadow(color: Color(0x4D000000), blurRadius: 24),
                ],
              ),
              child: _Artwork(
                path: path,
                fit: BoxFit.contain,
                fallback: const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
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
                image: ResizeImage(FileImage(File(path)), width: 64),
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

  @override
  Widget build(BuildContext context) {
    final words = sideLineRows(text);
    final style = TextStyle(
      fontFamily: _CoverPlan.condensed,
      fontSize: 14 * unit,
      height: 1.12,
      letterSpacing: 1.6,
      color: Colors.white,
      shadows: const [Shadow(blurRadius: 6, color: Colors.black87)],
    );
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

/// The Album's figures as a column beside its square (A6), after the Song's
/// figure column.
class _FigureColumn extends StatelessWidget {
  const _FigureColumn({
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
    final gap = _CoverPlan.figureCellGap * u;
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

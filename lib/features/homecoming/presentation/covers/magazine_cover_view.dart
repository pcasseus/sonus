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
/// - Song: immersive and title-led, the whole artwork against the cover's
///   right edge, its top a third of the way into the masthead, framed by a
///   halo of itself over a blur that fills the cover, its figures in a
///   column beside it and its headline under the byline (cover revision S8,
///   2026-12-05);
/// - Album: atmospheric and premium, the release artwork as the cover's
///   picture at its full width, as the Artist's photo is, framed per
///   artwork ([AlbumComposition], cover revision A7, 2026-12-05), its title
///   and figures over a gradient;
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

  /// How the Album cover frames its artwork (lab-selectable; the default is
  /// the shipped composition, cover revision A7, 2026-12-05).
  @visibleForTesting
  static AlbumComposition debugAlbumComposition = AlbumComposition.adaptive;

  /// The least share of an Album cover's visible height (above the pager's
  /// controls) left open between the masthead and the text, so the artwork
  /// reads as the cover's picture and not as a band behind the text: the
  /// title gives up size first (never shortened).
  static const double albumArtWindow = 0.24;

  /// The open share at large text sizes, where the text scrolls over the
  /// artwork: enough of the picture shows at rest to recognise it.
  static const double albumLargeTextWindow = 0.12;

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
    // The Album's artwork is the cover's picture, over a blur of itself
    // that fills the cover (cover revision A7).
    final integrated = release && art != null;
    // The Song's whole artwork rests on a blur of itself that fills the
    // cover, under its text too.
    final song = cinematic && art != null;

    final artBlock = SizedBox(
      height: artHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (integrated)
            _TopScrim(
              until: (plan.mastheadBottom + 24 * u) / artHeight,
              strong: false,
            )
          else if (song) ...[
            // The Song's scrim darkens only the blur around the masthead,
            // never the artwork drawn over it.
            _TopScrim(
              until: (plan.mastheadBottom + 24 * u) / artHeight,
              strong: plan.layout.masthead == MastheadTreatment.overlaid,
            ),
            _FramedArtwork(path: art, rect: plan.songArt!),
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
          if (!integrated && !song)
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
          if (song && plan.statsBeside)
            Positioned(
              left: plan.inset,
              bottom: artHeight - plan.songArt!.bottom,
              child: ExcludeSemantics(
                child: _FigureColumn(
                  stats: widget.copy.stats,
                  accent: _accent,
                  plan: plan,
                  cellGap: _CoverPlan.songCellGap,
                ),
              ),
            ),
        ],
      ),
    );

    // The Album's text carries its own shade, which scrolls with it.
    final field = integrated
        ? const BoxDecoration()
        : song
        ? BoxDecoration(gradient: _songField(plan))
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
                      if (integrated)
                        _TextShade(
                          rise: 84 * u,
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: plan.inset,
                              right: plan.inset,
                              bottom: plan.bottomGap,
                            ),
                            child: _lowerBlock(plan),
                          ),
                        )
                      else ...[
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: plan.inset,
                          ),
                          child: _lowerBlock(plan),
                        ),
                        SizedBox(height: plan.bottomGap),
                      ],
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
    if (!integrated && !song) return content;
    return Stack(
      fit: StackFit.expand,
      children: [
        _Backdrop(path: art, dim: 0, sigma: integrated ? 28 : 18),
        if (integrated) _AlbumArtwork(path: art, frame: plan.albumFrame!),
        content,
      ],
    );
  }

  /// The Song's field over its blur: open around the artwork, so the blur
  /// reads as the artwork's own light, and deepening under the text.
  LinearGradient _songField(_CoverPlan plan) {
    final h = plan.size.height;
    final artBottom = (plan.songArt!.bottom / h).clamp(0.0, 1.0);
    final textTop = ((plan.songArt!.bottom + plan.artGap) / h).clamp(
      artBottom,
      1.0,
    );
    final settled = (textTop + 0.12).clamp(textTop, 1.0);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [
        Color(0x66000000),
        Color(0xA6000000),
        Color(0xB8000000),
        Color(0xE6000000),
        Color(0xF0000000),
      ],
      stops: [0, artBottom * 0.6, textTop, settled, 1],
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
        if (plan.rowStats.isNotEmpty && !plan.statsBeside) ...[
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
    required this.albumFrame,
    required this.rowStats,
    required this.lowerFacts,
    required this.artGap,
    required this.songArt,
    required this.statsBeside,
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

  /// Where the Album draws its artwork (cover revision A7); null on other
  /// covers.
  final AlbumFrame? albumFrame;

  /// The figures and facts the lower block shows.
  final List<CoverStat> rowStats;
  final List<String> lowerFacts;

  /// The least space between the artwork and the text below it.
  final double artGap;

  /// Where the Song's whole artwork is drawn (null on other covers).
  final Rect? songArt;

  /// The Song's figures stand beside its artwork, not in the lower block.
  final bool statsBeside;
  final bool hasAction;
  final _Gaps gaps;

  /// The space between the Song's artwork and its kicker, at unit 1.
  static const double songArtGap = 17;

  /// The most of the Song's picture the masthead's box may cover.
  static const double songMastheadOverlap = 0.27;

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

    // The Song's figures stand in a column beside its artwork, under the
    // masthead, when they fit there at normal text sizes: the lower block
    // keeps four groups, as on the Artist cover, and the artwork the room.
    final statsColumnWidth = cinematic && copy.stats.isNotEmpty
        ? _figureColumnWidth(copy.stats, factStyle, u, scaler)
        : 0.0;
    final statsColumnHeight = cinematic && copy.stats.isNotEmpty
        ? _figureColumnHeight(copy.stats, factStyle, u, scaler, songCellGap)
        : 0.0;
    var statsBeside =
        cinematic &&
        !large &&
        copy.stats.isNotEmpty &&
        besideColumn(size.width, inset, statsColumnWidth, u) >=
            size.width * 0.5;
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
      if (rowStats.isNotEmpty && !statsBeside) {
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
    // Artwork-led: the Song's title gives up size (still two lines or
    // fewer, never shortened, never below [songArtworkLedMinStep]) until the
    // picture has [songMinArtShare] of the cover and is tall enough for the
    // figure column beside it.
    final columnNeed = statsColumnHeight + (mastheadBottom + 8 * u - songTop);
    if (cinematic) {
      double artRoom(double lower) =>
          size.height - bottomReserve - bottomGap - lower - artGap;
      final floor = MagazineCoverView.songArtworkLedMinStep * u;
      final target = math.max(
        size.height * songMinArtShare,
        statsBeside ? columnNeed : 0.0,
      );
      while (artRoom(lowerHeight) - songTop < target) {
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
    // A7: the Album's artwork is the cover's picture (see
    // [frameAlbumArtwork]); its figures share one row over the gradient,
    // with the streams among them when all four fit on one line, so the
    // lower block stays compact and the picture keeps its window.
    final visibleHeight = size.height - bottomReserve;
    var releaseArt = 0.0;
    if (release) {
      gaps = _Gaps.album(u);
      rowStats = copy.stats;
      lowerFacts = copy.facts;
      final streams = copy.streamsStat;
      if (streams != null &&
          copy.stats.isNotEmpty &&
          copy.facts.isNotEmpty &&
          copy.facts.first == streams.spoken) {
        final four = [...copy.stats, streams];
        if (_statRuns(four, factStyle, maxWidth, u, scaler) == 1) {
          rowStats = four;
          lowerFacts = copy.facts.sublist(1);
        }
      }
      lowerHeight = measureLower(fit.height);
      double window(double lower) =>
          visibleHeight - bottomGap - lower - mastheadBottom;
      if (!large) {
        // The title gives up size (two lines or fewer, never shortened,
        // never below [songArtworkLedMinStep]) before the picture's window
        // narrows; then the rhythm tightens a little.
        final target = visibleHeight * MagazineCoverView.albumArtWindow;
        final floor = MagazineCoverView.songArtworkLedMinStep * u;
        while (window(lowerHeight) < target) {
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
        if (window(lowerHeight) < target) {
          gaps = _Gaps.album(u, tight: true);
          lowerHeight = measureLower(fit.height);
        }
      }
      // The band above the text holds the issue line and the masthead; the
      // text sits at the foot of the cover (or, too tall, scrolls from
      // just below the large-text window).
      final atRest = visibleHeight - bottomGap - lowerHeight - gaps.spacer;
      releaseArt = math.max(
        atRest,
        mastheadBottom +
            (large
                ? visibleHeight * MagazineCoverView.albumLargeTextWindow
                : 8 * u),
      );
    }
    final nameStyle = nameBase.copyWith(fontSize: fit.size);
    // A stacked cover gives up artwork height before it scrolls: every fact
    // stays on screen at rest when the artwork can shrink to just below the
    // masthead and still make room (complete facts without clipping).
    var roomForArt =
        size.height - bottomReserve - bottomGap - lowerHeight - artGap;
    final songMaxSide = statsBeside
        ? besideColumn(size.width, inset, statsColumnWidth, u)
        : size.width;
    if (statsBeside &&
        math.min(songMaxSide, roomForArt - songTop) < columnNeed) {
      // No room for the column beside the artwork: the figures go back
      // into the lower block.
      statsBeside = false;
      lowerHeight = measureLower(fit.height);
      roomForArt =
          size.height - bottomReserve - bottomGap - lowerHeight - artGap;
    }
    final preferredArt = cinematic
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

    // The Song's whole square artwork.
    Rect? songArt;
    if (cinematic) {
      // Flush with the cover's right edge; the column it leaves on the left,
      // under the masthead, carries the side line.
      // A short cover rises toward the top edge, under more of the
      // masthead, before its picture falls below [songMinArtShare] of the
      // visible cover.
      final short =
          (size.height - bottomReserve) * songMinArtShare -
          (artHeight - songTop);
      var top = !large && short > 0 ? math.max(0.0, songTop - short) : songTop;
      double sideAt(double t) => familySquareSide(
        maxSide: statsBeside ? songMaxSide : size.width,
        top: t,
        bottom: artHeight,
      );
      // Face clearance (the Song's eye line): the masthead's box covers at
      // most [songMastheadOverlap] of the picture, so the letters stay on
      // hair or sky above the eyes. Only a crowded short cover, whose
      // picture would otherwise shrink below half the width, keeps the
      // lift instead.
      var clearTop = top;
      for (var i = 0; i < 4; i++) {
        final clear = mastheadBottom - sideAt(clearTop) * songMastheadOverlap;
        if (clearTop >= clear) break;
        clearTop = math.min(songTop, clear);
      }
      if (clearTop == top || sideAt(clearTop) >= size.width * 0.5) {
        top = clearTop;
      }
      final side = sideAt(top);
      // The top stays on the family line; any room to spare goes to the
      // gap above the kicker.
      songArt = Rect.fromLTWH(size.width - side, top, side, side);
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
        !statsBeside &&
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
              rowStats: statsBeside ? const [] : rowStats,
              lowerFacts: lowerFacts,
              action: hasAction && copy.action != null,
              textScale: textScale,
            ),
          )
        : 0.0;

    // The Album's artwork, framed against where its text starts at rest.
    final albumFrame = release
        ? frameAlbumArtwork(
            visible: Size(size.width, visibleHeight),
            mastheadBottom: mastheadBottom,
            textTop: math.max(
              artHeight + gapAbove + foldPush,
              visibleHeight - bottomGap - lowerHeight,
            ),
            framing: analysis?.framing ?? ArtworkFraming.unknown,
            composition: MagazineCoverView.debugAlbumComposition,
            unit: u,
          )
        : null;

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
      albumFrame: albumFrame,
      rowStats: rowStats,
      lowerFacts: lowerFacts,
      artGap: gapAbove + foldPush,
      songArt: songArt,
      statsBeside: statsBeside,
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

  /// How many runs the figure row's Wrap lays [stats] out in, [maxWidth]
  /// wide (each cell as [_StatRow] draws it).
  static int _statRuns(
    List<CoverStat> stats,
    TextStyle fact,
    double maxWidth,
    double u,
    TextScaler scaler,
  ) {
    final value = statValueStyle(fact, Colors.white, u);
    final label = statLabelStyle(fact, u);
    var runs = 1;
    var used = 0.0;
    for (final (i, stat) in stats.indexed) {
      final w =
          math.max(
            _width(stat.value, value, scaler),
            _width(stat.label, label, scaler),
          ) +
          (i == 0 ? 0 : 12 * u + 1) +
          12 * u;
      if (used > 0 && used + w > maxWidth) {
        runs++;
        used = 0;
      }
      used += w;
    }
    return runs;
  }

  /// The figure column beside a square artwork (Song and Album): one
  /// cell per figure, a short hairline between, [cellGap] above and below
  /// it (at unit 1).
  static const double songCellGap = 7;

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

/// A whole square artwork at [rect] in its band (the Song's, cover
/// revision S8). The picture is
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

/// The Album's artwork as the cover's picture (cover revision A7): the
/// whole square at [AlbumFrame.art], drawn untouched (never blurred or
/// tinted, never distorted), each edge that lies inside the cover
/// dissolving into the blur of itself behind it, so no square boundary
/// shows. One mask layer, no image filter of its own.
class _AlbumArtwork extends StatelessWidget {
  const _AlbumArtwork({required this.path, required this.frame});

  final String path;
  final AlbumFrame frame;

  @override
  Widget build(BuildContext context) {
    final picture = _Artwork(
      path: path,
      // Square artwork fills its square either way; anything else is
      // shown whole on the uncropped canvas and filled on the crop.
      fit: frame.composition == AlbumComposition.fullBleedCrop
          ? BoxFit.cover
          : BoxFit.contain,
      fallback: const SizedBox.shrink(),
    );
    final mask = frame.mask;
    return Positioned.fromRect(
      rect: frame.art,
      child: RepaintBoundary(
        child: mask == null
            ? picture
            : ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: mask.createShader,
                child: picture,
              ),
      ),
    );
  }
}

/// The shade the Album's text reads on, as the Artist's: rising [rise]
/// above the text from clear to dark, then deepening to its foot. Part of
/// the text, so it scrolls with it at large text sizes.
class _TextShade extends StatelessWidget {
  const _TextShade({required this.rise, required this.child});

  final double rise;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.passthrough,
    children: [
      // One gradient from the rise to the foot (two boxes would leave a
      // light seam where they meet).
      Positioned(
        left: 0,
        right: 0,
        top: -rise,
        bottom: 0,
        child: IgnorePointer(
          child: CustomPaint(painter: _ShadePainter(rise)),
        ),
      ),
      child,
    ],
  );
}

class _ShadePainter extends CustomPainter {
  const _ShadePainter(this.rise);

  final double rise;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0x00000000),
            Color(0x52000000),
            Color(0xB3000000),
            Color(0xE6000000),
            Color(0xF2000000),
          ],
          stops: [
            0,
            0.45 * rise / size.height,
            rise / size.height,
            (rise + 0.35 * (size.height - rise)) / size.height,
            1,
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_ShadePainter oldDelegate) => oldDelegate.rise != rise;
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

/// How an Album cover frames its square artwork (cover revision A7,
/// 2026-12-05). Never a tile floating in the cover: the artwork is the
/// cover's picture, full width, as the Artist's photo is.
enum AlbumComposition {
  /// The square scaled to fill the cover's visible height, a bounded share
  /// cut off its sides (centred, or around its subject when the analysis is
  /// confident); the masthead stands on its upper part.
  fullBleedCrop,

  /// The whole square at the cover's full width, nothing cut: set down so
  /// the masthead clears its subject, its top edge dissolving into a blur
  /// of itself that fills the rest of the cover.
  extendedCanvas,

  /// Per artwork: [fullBleedCrop] when the analysis is confident and the
  /// crop keeps the subject clear of the masthead and the text, otherwise
  /// [extendedCanvas] (always when the analysis is not confident).
  adaptive,
}

/// Where an Album cover draws its artwork: the whole square [art] (in the
/// cover's coordinates, possibly reaching past its edges) and how far each
/// edge that lies inside the visible cover dissolves into the blur behind.
@immutable
class AlbumFrame {
  const AlbumFrame({
    required this.art,
    required this.visible,
    required this.composition,
    this.fadeTop = 0,
    this.fadeBottom = 0,
    this.fadeLeft = 0,
    this.fadeRight = 0,
  });

  /// The whole square artwork, never distorted.
  final Rect art;

  /// The cover's visible box (above the pager's controls), from 0,0.
  final Size visible;

  /// [AlbumComposition.fullBleedCrop] or [AlbumComposition.extendedCanvas].
  final AlbumComposition composition;

  /// The length, in dp, over which each edge fades (0: the edge lies on or
  /// past the cover's edge).
  final double fadeTop;
  final double fadeBottom;
  final double fadeLeft;
  final double fadeRight;

  /// The share of the artwork inside the visible cover.
  double get visibleShare {
    final shown = art.intersect(Offset.zero & visible);
    if (shown.isEmpty || art.isEmpty) return 0;
    return (shown.width * shown.height) / (art.width * art.height);
  }

  /// The share of the artwork outside the visible cover.
  double get cropShare => 1 - visibleShare;

  /// The edge fades as one gradient over the artwork's box (null without
  /// any). The geometry never fades both a vertical and a horizontal edge.
  LinearGradient? get mask {
    final vertical = fadeTop > 0 || fadeBottom > 0;
    final horizontal = fadeLeft > 0 || fadeRight > 0;
    if (!vertical && !horizontal) return null;
    final length = vertical ? art.height : art.width;
    final start = vertical ? fadeTop : fadeLeft;
    final end = vertical ? fadeBottom : fadeRight;
    // An eased ramp, low for its first half (an edge that lies under the
    // masthead stays dissolved there): a straight one shows a band where
    // it meets the blur.
    const ramp = [0.0, 0.45, 0.8, 1.0];
    const alpha = [0x00, 0x20, 0x90, 0xFF];
    final colors = <Color>[];
    final stops = <double>[];
    for (var i = 0; i < ramp.length; i++) {
      if (start <= 0 && i < ramp.length - 1) continue;
      colors.add(Color.fromARGB(alpha[i], 255, 255, 255));
      stops.add((ramp[i] * start / length).clamp(0.0, 1.0));
    }
    for (var i = ramp.length - 1; i >= 0; i--) {
      if (end <= 0 && i < ramp.length - 1) continue;
      colors.add(Color.fromARGB(alpha[i], 255, 255, 255));
      stops.add((1 - ramp[i] * end / length).clamp(0.0, 1.0));
    }
    return LinearGradient(
      begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
      end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
      colors: colors,
      stops: stops,
    );
  }

  @override
  String toString() =>
      '${composition.name} ${art.left.toStringAsFixed(1)},'
      '${art.top.toStringAsFixed(1)} ${art.width.toStringAsFixed(1)}² '
      'visible ${(visibleShare * 100).toStringAsFixed(1)} %';
}

/// The most of the artwork's height, from its top, the masthead may lie on
/// when nothing is known of the subject: the Song's eye-line rule, so the
/// letters stay on hair or sky above a face's eyes.
const double _albumUnknownOverlap = 0.27;

/// How far above its measured centre a subject is taken to reach, as a
/// share of the artwork (a face's brow above its centre).
const double _albumSubjectReach = 0.2;

/// The full-bleed crop's bound: the square at most this many times the
/// cover's width (a tenth off each side), and the adaptive cover's most
/// cropped share of the artwork.
const double _albumMaxCropScale = 1.25;
const double _albumAdaptiveMaxCrop = 0.2;

/// Where an Album cover of [visible] size draws its square artwork, for
/// [composition] (see [AlbumComposition]); [mastheadBottom] is the
/// masthead's foot and [textTop] where the text starts at rest. Pure and
/// deterministic: computed once per layout, from the artwork's framing
/// measured once per file.
@visibleForTesting
AlbumFrame frameAlbumArtwork({
  required Size visible,
  required double mastheadBottom,
  required double textTop,
  required ArtworkFraming framing,
  required AlbumComposition composition,
  required double unit,
}) {
  final w = visible.width;
  final h = visible.height;
  final known = framing.confident;
  // The share of the artwork's height, from its top, the masthead may lie
  // on: its quiet top or what lies above its subject, or the safe rule.
  final clear = known
      ? math.max(framing.quietTop, framing.focusY - _albumSubjectReach)
            .clamp(0.0, 0.6)
      : _albumUnknownOverlap;

  AlbumFrame fade(Rect art, AlbumComposition chosen) {
    double edge(double gap, double side) =>
        gap <= 0.5 ? 0 : (gap * 0.9).clamp(24 * unit, 0.2 * side);
    return AlbumFrame(
      art: art,
      visible: visible,
      composition: chosen,
      fadeTop: edge(art.top, art.height),
      fadeBottom: edge(h - art.bottom, art.height),
      fadeLeft: edge(art.left, art.width),
      fadeRight: edge(w - art.right, art.width),
    );
  }

  AlbumFrame extended() {
    final side = math.min(w, h);
    final lowest = h - side;
    var top = lowest;
    if (known) {
      final cleared = mastheadBottom - clear * side;
      // The subject midway between the masthead and the text, where the
      // masthead still clears it.
      final ideal = (mastheadBottom + textTop) / 2 - framing.focusY * side;
      top = math.max(cleared, ideal).clamp(0.0, lowest);
    }
    return fade(
      Rect.fromLTWH((w - side) / 2, top, side, side),
      AlbumComposition.extendedCanvas,
    );
  }

  AlbumFrame crop() {
    // The square fills the visible height below [top], and [top] keeps the
    // masthead on the share it may lie on: solved together.
    var top = math.max(0.0, (mastheadBottom - clear * h) / (1 - clear));
    var side = h - top;
    if (side < w) {
      side = w;
      top = math.max(0.0, mastheadBottom - clear * w);
    }
    side = math.min(side, w * _albumMaxCropScale);
    final fx = known ? framing.focusX : 0.5;
    final left = (w / 2 - fx * side).clamp(w - side, 0.0);
    return fade(
      Rect.fromLTWH(left, top, side, side),
      AlbumComposition.fullBleedCrop,
    );
  }

  switch (composition) {
    case AlbumComposition.extendedCanvas:
      return extended();
    case AlbumComposition.fullBleedCrop:
      final c = crop();
      return c.cropShare <= 1 - 1 / _albumMaxCropScale + 0.01 ? c : extended();
    case AlbumComposition.adaptive:
      if (!known) return extended();
      final c = crop();
      final focus = c.art.top + framing.focusY * c.art.height;
      final clearOfText = focus <= textTop - 12 * unit;
      final clearOfMasthead = focus >= mastheadBottom + 12 * unit;
      return c.cropShare <= _albumAdaptiveMaxCrop &&
              clearOfText &&
              clearOfMasthead
          ? c
          : extended();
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

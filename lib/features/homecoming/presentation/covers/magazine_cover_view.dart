import 'dart:io';
import 'dart:math' as math;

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
  static const List<double> songSteps = [66, 58, 50, 42, 36, 30];
  static const List<double> releaseSteps = [60, 52, 46, 40, 34, 30];

  /// Above this text scale the name stops growing and the cover stacks
  /// (L2).
  static const double largeTextScale = 1.3;

  /// Below this width side lines are not shown (L3).
  static const double sideLineMinWidth = 340;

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

    return Stack(
      fit: StackFit.expand,
      children: [
        if (art != null)
          _Artwork(
            path: art,
            alignment: plan.composition == _Composition.portrait
                ? const Alignment(0, -0.35)
                : Alignment.center,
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
        if (plan.layout.leftSideLine)
          Positioned(
            left: plan.inset,
            top: plan.mastheadBottom + size.height * 0.06,
            child: _SideLine(
              text: widget.copy.leftSideLine!,
              accent: _accent,
              unit: u,
            ),
          ),
        if (plan.layout.rightSideLine)
          Positioned(
            right: plan.inset,
            top: plan.mastheadBottom + size.height * 0.2,
            child: _SideLine(
              text: widget.copy.rightSideLine!,
              accent: _accent,
              unit: u,
              alignEnd: true,
            ),
          ),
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
    final base = release && _analysis != null
        ? Color.lerp(_analysis!.baseColor, Colors.black, 0.62)!
        : MagazineCoverColors.ink;
    final artHeight = plan.artHeight;

    final artBlock = SizedBox(
      height: artHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (art != null)
            _Artwork(
              path: art,
              fit: release ? BoxFit.contain : BoxFit.cover,
              alignment: plan.composition == _Composition.portrait
                  ? const Alignment(0, -0.5)
                  : Alignment.center,
              fallback: _Field(accent: _accent),
            )
          else
            _Field(accent: _accent),
          _TopScrim(
            until: (plan.mastheadBottom + 24 * u) / artHeight,
            strong:
                plan.layout.masthead == MastheadTreatment.overlaid &&
                art != null,
          ),
          // The artwork's lower edge meets the field below.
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
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [base, MagazineCoverColors.ink],
          stops: const [0.45, 1],
        ),
      ),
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
                      const Expanded(child: SizedBox(height: 12)),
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
  }

  // ---------------------------------------------------------------- parts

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
    return Positioned(
      top: plan.mastheadTop,
      left: plan.mastheadInset,
      right: plan.mastheadInset,
      height: plan.mastheadBottom - plan.mastheadTop,
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.fitWidth,
          alignment: Alignment.topCenter,
          child: Text(
            'SONUS',
            textScaler: TextScaler.noScaling,
            style: HomecomingType.masthead.copyWith(
              fontSize: 200,
              color: blended ? null : _accent,
              foreground: blended
                  ? (Paint()
                      ..color = _accent
                      ..blendMode = BlendMode.screen)
                  : null,
            ),
          ),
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
          SizedBox(height: 6 * u),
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
        SizedBox(height: 10 * u),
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
          SizedBox(height: 4 * u),
          ExcludeSemantics(
            child: Text(
              copy.byline!,
              style: plan.bylineStyle,
              textScaler: scaler,
            ),
          ),
        ],
        if (copy.editorial != null) ...[
          SizedBox(height: 8 * u),
          ExcludeSemantics(
            child: Text(
              copy.editorial!.displayText,
              style: plan.editorialStyle,
              textScaler: scaler,
            ),
          ),
        ],
        if (copy.stats.isNotEmpty) ...[
          SizedBox(height: 10 * u),
          ExcludeSemantics(
            child: _StatRow(stats: copy.stats, accent: _accent, plan: plan),
          ),
        ],
        if (copy.facts.isNotEmpty) SizedBox(height: 8 * u),
        for (final fact in copy.facts)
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
    required this.issueTop,
    required this.mastheadTop,
    required this.mastheadBottom,
    required this.lowerHeight,
    required this.bottomGap,
    required this.artHeight,
    required this.hasAction,
    required this.layout,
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
  final double issueTop;
  final double mastheadTop;
  final double mastheadBottom;
  final double lowerHeight;
  final double bottomGap;
  final double artHeight;
  final bool hasAction;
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
    final baseLines = copy.kind == MagazineCoverKind.song || narrow ? 3 : 2;
    final scaledSteps = [for (final s in steps) s * u];
    var fit = _fitName(
      copy.name,
      nameBase,
      maxWidth,
      nameScaler,
      scaledSteps,
      baseLines,
    );

    final issueTop = 18 * u;
    final issueHeight = _height(
      copy.issueLine.toUpperCase(),
      issueStyle,
      double.infinity,
      scaler,
    );
    final mastheadInset = 12 * u;
    final mastheadTop = issueTop + issueHeight + 2 * u;
    final mastheadBottom = mastheadTop + (size.width - mastheadInset * 2) * 0.3;
    final bottomGap = 10 * u;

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
            6 * u;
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
          10 * u;
      h += nameHeight;
      if (copy.byline != null) {
        h += 4 * u + _height(copy.byline!, bylineStyle, maxWidth, scaler);
      }
      if (copy.editorial != null) {
        h +=
            8 * u +
            _height(
              copy.editorial!.displayText,
              editorialStyle,
              maxWidth,
              scaler,
            );
      }
      if (copy.stats.isNotEmpty) {
        h +=
            10 * u + _statRowHeight(copy.stats, factStyle, maxWidth, u, scaler);
      }
      if (copy.facts.isNotEmpty) h += 8 * u;
      for (final fact in copy.facts) {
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
    final stacked = composition == _Composition.release || !fitsFullBleed;
    // A stacked cover that would still scroll with its artwork at the
    // smallest height takes a smaller name step first (still whole, never
    // shortened), so the facts stay on screen at rest where possible.
    if (stacked) {
      final roomAtSmallestArt =
          size.height -
          bottomReserve -
          bottomGap -
          12 * u -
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
    final nameStyle = nameBase.copyWith(fontSize: fit.size);
    final preferredArt = composition == _Composition.release
        ? math.min(size.width, size.height * (large ? 0.36 : 0.62))
        : math.max(mastheadBottom + 40 * u, size.height * (large ? 0.3 : 0.42));
    // A stacked cover gives up artwork height before it scrolls: every fact
    // stays on screen at rest when the artwork can shrink to just below the
    // masthead and still make room (complete facts without clipping).
    final roomForArt =
        size.height - bottomReserve - bottomGap - lowerHeight - 12 * u;
    final artHeight = stacked
        ? math.max(math.min(preferredArt, roomForArt), mastheadBottom + 16 * u)
        : preferredArt;

    final masthead = composition == _Composition.field || analysis == null
        ? MastheadTreatment.overlaid
        : analysis.masthead;

    // Side lines (L3): wide enough, normal text, full bleed, room between
    // masthead and text, and quiet dark artwork behind them.
    final sideAllowed =
        !stacked &&
        size.width >= MagazineCoverView.sideLineMinWidth &&
        textScale <= MagazineCoverView.largeTextScale &&
        (copy.kind == MagazineCoverKind.artist ||
            copy.kind == MagazineCoverKind.song);
    final lowerTop = size.height - bottomReserve - bottomGap - lowerHeight;
    final sideRoom =
        lowerTop - (mastheadBottom + size.height * 0.2) > 110 * u * textScale;
    final left =
        sideAllowed &&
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
      issueTop: issueTop,
      mastheadTop: mastheadTop,
      mastheadBottom: mastheadBottom,
      lowerHeight: lowerHeight,
      bottomGap: bottomGap,
      artHeight: artHeight,
      hasAction: hasAction,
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

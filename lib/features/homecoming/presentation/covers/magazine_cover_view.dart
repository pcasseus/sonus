import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../../core/design/sonus_brand.dart';
import '../editorial/magazine_cover_copy.dart';
import '../typography/homecoming_typography.dart';
import 'cover_artwork_analysis.dart';

/// Template accents from the approved concept board.
///
/// App Update 1.5 Expression (B3 S7, B2-D2): the category inks are the
/// brand's editorial inks, [SonusEditorialInks]: Artist red, Song blue,
/// Album gold (unchanged). Text drawn on an ink uses
/// [SonusEditorialInks.onInk]. Only the live covers on Home use these
/// inks; archived issues (the Sonus Cover Archive) are drawn in the theme's
/// colours and never change with them.
abstract final class MagazineCoverColors {
  static const Color artist = SonusEditorialInks.artist;
  static const Color song = SonusEditorialInks.song;
  static const Color album = SonusEditorialInks.album;

  /// The dark field behind text and around artwork.
  static const Color ink = SonusEditorialInks.coverInk;

  /// A contrast-safe label colour for text on [accent] (WCAG AA).
  static Color onAccent(Color accent, {bool large = false}) =>
      SonusEditorialInks.onInk(accent, large: large);

  static Color accentFor(MagazineCoverKind kind) => switch (kind) {
    MagazineCoverKind.artist => artist,
    MagazineCoverKind.song => song,
    MagazineCoverKind.album || MagazineCoverKind.library => album,
    MagazineCoverKind.welcome => song,
  };
}

/// How the Song and the Album covers draw their square artwork (App Update
/// 1.4, after the user's direction 2026-12-05: never a floating tile inside
/// the cover). One rule for both, so they read as one family with the
/// Artist cover; see [frameCoverArtwork].
enum ArtworkComposition {
  /// The artwork fills the cover as the Artist's photo does, scaled just
  /// enough to fill it: a little of its sides is cropped (centred, or
  /// towards its measured focus), never its top or its subject.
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

/// What a cover's hero shows around its artwork (device-QA refinement
/// 2026-12-09, PROTOTYPE: opt-in, nothing selects it in the app). The
/// owner found the blurred extension of the artwork above the picture
/// artificial, and that it spends height the photograph could use.
///
/// Every treatment keeps the cover's text, masthead and issue line where
/// [blurExtension] puts them (the layout is computed once, as today); only
/// how the picture is placed and what lies around it changes.
enum CoverHeroTreatment {
  /// Today's, the default: the Song's and the Album's square artwork set
  /// under the masthead (see [frameCoverArtwork]) and the Artist's photo
  /// set down below it, a blur of the same picture filling the cover above
  /// and its top edge dissolving into that blur.
  blurExtension,

  /// Option A, enlarged fill: no extension of the picture at all. The
  /// square is enlarged a little ([MagazineCoverView.heroFillScale], a few
  /// per cent of each side cropped, centred or towards its measured focus)
  /// and raised to the masthead rule's limit, so the letters stand on its
  /// top fifth (unmeasured) or its measured quiet share, as
  /// [frameCoverArtwork] allows, never on its subject; its foot runs under
  /// the text. Above it only the strip behind the status bar and the
  /// floating controls remains, where its top edge dissolves into the
  /// cover's dark ink: the one natural fade at the top. The Artist's photo
  /// keeps today's placement and dissolves into the ink the same way.
  enlargedFill,

  /// Option B, tonal field: today's placement, the whole picture uncropped,
  /// but the blur above it is replaced by a still field of the artwork's
  /// own top-edge colour (darkening towards the status bar), into which the
  /// picture's top edge dissolves over a shorter distance: no repeated
  /// shapes.
  tonalField,

  /// Option C, top-anchored (the literal "full height", shown for
  /// comparison): the picture starts at the cover's top edge under the
  /// status bar, uncropped (a square is enlarged only if it would not reach
  /// the text, at most [MagazineCoverView.heroMaxCropScale]); no field and
  /// no extension. The masthead then lies across the picture's middle
  /// third, where most subjects are.
  topAnchored,
}

/// The Song cover's composition (see [ArtworkComposition]).
typedef SongComposition = ArtworkComposition;

/// The Album cover's composition (see [ArtworkComposition]).
typedef AlbumComposition = ArtworkComposition;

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
    this.topReserve = 0,
    this.onAction,
    this.semanticPosition,
    this.semanticCount,
    this.semanticHint,
    this.semanticActions = const {},
    this.insights,
    this.onLayout,
    this.onOpen,
    this.openHint,
    this.heroTreatment,
  });

  final MagazineCoverCopy copy;
  final String? artworkPath;

  /// Space kept free at the bottom for the pager's indicator and control.
  final double bottomReserve;

  /// Space at the top under the status bar and the shell's floating
  /// controls (EXPR-1.5-FINAL-POLISH): the artwork fills it, the text
  /// starts below it.
  final double topReserve;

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

  /// How the hero shows its artwork (refinement prototype); null:
  /// [debugHeroTreatment], whose default is today's
  /// [CoverHeroTreatment.blurExtension].
  final CoverHeroTreatment? heroTreatment;

  /// The treatment covers without their own [heroTreatment] use (the
  /// refinement renders select the options on the real page with it).
  @visibleForTesting
  static CoverHeroTreatment debugHeroTreatment =
      CoverHeroTreatment.blurExtension;

  /// The most a square artwork is enlarged past the cover's width by
  /// [CoverHeroTreatment.topAnchored] (about 8 % of each side cropped, as
  /// [songMaxCropScale]).
  static const double heroMaxCropScale = 1.2;

  /// How much [CoverHeroTreatment.enlargedFill] enlarges a square artwork
  /// past the cover's width (about 4.5 % of each side cropped).
  static const double heroFillScale = 1.1;

  /// The luminance the refinement treatments' scrim leaves, at most,
  /// behind the issue line and the masthead: white issue text then keeps
  /// about 4.8:1 (WCAG AA), and the scrim is only as dark as the artwork
  /// behind it needs.
  static const double heroScrimTarget = 0.17;

  /// The lightest the refinement scrim gets over dark artwork (the status
  /// bar's white icons still need a little shade).
  static const double heroScrimFloor = 0.28;

  /// The darkest it gets over very bright artwork.
  static const double heroScrimCeiling = 0.8;

  /// Reports each refined hero's geometry (the refinement renders).
  @visibleForTesting
  static ValueChanged<String>? debugHeroReport;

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

  /// How the Album cover frames its artwork (lab-selectable; the default is
  /// the shipped composition, cover revision A7, 2026-12-05).
  @visibleForTesting
  static AlbumComposition debugAlbumComposition = AlbumComposition.adaptive;

  /// The least share of an Album cover's visible height (above the pager's
  /// controls) left open between the masthead and the text, so the artwork
  /// reads as the cover's picture and not as a band behind the text: the
  /// title gives up size first (never shortened).
  static const double albumArtWindow = 0.24;

  /// The open share at large text sizes (the cover stacks and scrolls):
  /// enough of the picture shows at rest to recognise it, and the headline
  /// still reads.
  static const double albumLargeTextWindow = 0.12;

  /// Unmeasured artwork whose subject the analysis places this low (as a
  /// share of its height; a hint only, not trusted) sits as high as the
  /// masthead rule allows, so more of its lower part clears the text.
  static const double lowSubjectHint = 0.7;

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

  /// The lowest share of a Song's or Album's square artwork, where
  /// releases carry their Parental Advisory badge and logos (on the
  /// owner's covers from 0.89 of the height down). Where it lies under the
  /// text's gradient on a full-bleed cover, that share of the picture is
  /// left out of the drawing (the artwork itself is never changed), so a
  /// badge does not show through the gradient beside the text
  /// (2026-12-05). The picture dissolves over [artworkFootRamp] above it.
  static const double artworkFootShare = 0.13;

  /// How much of the artwork's height, above [artworkFootShare], the
  /// picture takes to dissolve.
  static const double artworkFootRamp = 0.06;

  /// How much lower (dp) an unmeasured Album artwork resting on the cover's
  /// foot may sit, its foot passing under the controls only where it is
  /// left out anyway (2026-12-05: a band across the top of the artwork
  /// met the lower edge of the SONUS letters on the phone).
  static const double albumFootSlack = 4;

  /// The faint glow under the solid SONUS letters over the Song's and the
  /// Album's artwork, in the 200 pt masthead's own units (it is fitted down
  /// about 2.6 times): wide and low, so the letters keep a little depth
  /// over bright or busy artwork without the outline the user rejected
  /// (2026-12-05: the dark keyline and the heavy shadows are gone). One
  /// list for both covers, so they never drift.
  static const List<Shadow> mastheadGlow = [
    Shadow(color: Color(0x73000000), blurRadius: 28),
    Shadow(color: Color(0x4D000000), blurRadius: 72),
  ];

  /// Keys of the cover's artwork and of its blurred backdrop (tests).
  static const ValueKey<String> artworkKey = ValueKey<String>(
    'magazine-cover-artwork',
  );
  static const ValueKey<String> backdropKey = ValueKey<String>(
    'magazine-cover-backdrop',
  );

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
          copy: _shown,
          composition: composition,
          analysis: _analysis,
          bottomReserve: widget.bottomReserve,
          topReserve: widget.topReserve,
          hasAction: widget.onAction != null && _shown.action != null,
        );
        widget.onLayout?.call(plan.layout);

        return Semantics(
          container: true,
          label: _shown.spokenSummary(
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
    final refined = _refines(plan, art);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (refined)
          ..._heroLayers(
            plan,
            art!,
            band: size.height - widget.bottomReserve,
            pictureBottom: size.height,
            stacked: false,
          )
        else if (portrait)
          _PlacedPortrait(
            path: art,
            top: plan.portraitTop(size.height),
            fallback: _Field(accent: _accent),
          )
        else if (art != null && plan.canvas != null)
          _CoverCanvas(
            path: art,
            frame: plan.canvas!,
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
        if (!refined && plan.composition == _Composition.portrait)
          const _Vignette(),
        // Over the Song's and the Album's artwork the solid letters carry
        // a faint glow of their own: the scrim stays light.
        if (!refined)
          _TopScrim(
            until: (plan.mastheadBottom + 24 * u) / size.height,
            strong:
                plan.layout.masthead == MastheadTreatment.overlaid &&
                art != null &&
                plan.canvas == null,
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
    const base = MagazineCoverColors.ink;
    final artHeight = plan.artHeight;
    // The Song's and the Album's artwork fills the artwork block over a
    // blur of itself (large text: the text below scrolls).
    final canvas = art != null && plan.canvas != null;
    final refined = _refines(plan, art);

    final artBlock = SizedBox(
      height: artHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (refined)
            ..._heroLayers(
              plan,
              art!,
              band: artHeight,
              pictureBottom: artHeight,
              stacked: true,
            )
          else if (canvas) ...[
            _CoverCanvas(path: art, frame: plan.canvas!, band: artHeight),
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
          if (!canvas && !refined)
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
          ..._sideLines(plan),
        ],
      ),
    );

    return DecoratedBox(
      decoration: const BoxDecoration(color: MagazineCoverColors.ink),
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
  }

  // ------------------------------------------- hero (refinement prototype)

  CoverHeroTreatment get _heroTreatment =>
      widget.heroTreatment ?? MagazineCoverView.debugHeroTreatment;

  /// Whether this cover draws its artwork by a refinement treatment: only
  /// a cover with artwork (the Artist's photo, the Song's and the Album's
  /// square) and a treatment other than today's.
  bool _refines(_CoverPlan plan, String? art) =>
      art != null &&
      _heroTreatment != CoverHeroTreatment.blurExtension &&
      (plan.composition == _Composition.portrait || plan.canvas != null);

  /// The picture, what lies around it and the scrim under the issue line
  /// and the masthead, for [_heroTreatment] (see [CoverHeroTreatment]).
  /// [band] is the height the cover shows (above the pager's controls, or
  /// a stacked cover's artwork block); [pictureBottom] where the Artist's
  /// photo box ends.
  List<Widget> _heroLayers(
    _CoverPlan plan,
    String art, {
    required double band,
    required double pictureBottom,
    required bool stacked,
  }) {
    final hero = _heroTreatment;
    final u = plan.unit;
    final w = plan.size.width;
    final analysis = _analysis;
    final textTop = stacked ? band : band - plan.bottomGap - plan.lowerHeight;
    // Just below the masthead letters' ink (as [frameCoverArtwork]).
    final clearLine =
        plan.mastheadTop +
        MagazineCoverView.mastheadInkBottom *
            (plan.mastheadBottom - plan.mastheadTop) +
        4 * u;
    final tone = analysis?.topColor ?? Color.lerp(_accent, Colors.black, 0.7)!;

    late final Rect rect;
    late final Widget picture;
    double imageTop;
    if (plan.composition == _Composition.portrait) {
      final current = plan.portraitTop(pictureBottom);
      imageTop = hero == CoverHeroTreatment.topAnchored ? 0.0 : current;
      rect = Rect.fromLTRB(0, imageTop, w, pictureBottom);
      final photo = _Artwork(
        path: art,
        alignment: Alignment.topCenter,
        fallback: _Field(accent: _accent),
      );
      final fade = imageTop <= 0.5
          ? 0.0
          : (imageTop * 0.6).clamp(24 * u, rect.height * 0.2).toDouble();
      picture = Stack(
        fit: StackFit.expand,
        children: [
          if (imageTop > 0.5 && hero == CoverHeroTreatment.tonalField)
            _TonalField(color: tone, imageTop: imageTop, textTop: textTop),
          Positioned.fromRect(
            rect: rect,
            child: fade <= 0
                ? photo
                : RepaintBoundary(
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                        stops: [0, (fade / bounds.height).clamp(0.02, 0.5)],
                      ).createShader(bounds),
                      child: photo,
                    ),
                  ),
          ),
          const _Vignette(),
        ],
      );
    } else {
      final frame = plan.canvas!;
      final framing = analysis?.framing ?? ArtworkFraming.unknown;
      var fadeTop = 0.0, fadeBottom = 0.0, footClear = 0.0;
      double top, side;
      switch (hero) {
        case CoverHeroTreatment.enlargedFill:
        case CoverHeroTreatment.topAnchored:
          if (hero == CoverHeroTreatment.enlargedFill) {
            // The masthead rule of [frameCoverArtwork]: the letters stand
            // on the picture's quiet top (measured) or its top fifth.
            final quiet = framing.confident
                ? math
                      .min(
                        framing.quietTop,
                        framing.focusY - MagazineCoverView.focusClearance,
                      )
                      .clamp(0.0, MagazineCoverView.maxQuietShare)
                      .toDouble()
                : MagazineCoverView.fallbackInkShare;
            side = math.max(
              frame.art.width,
              w * MagazineCoverView.heroFillScale,
            );
            // Never lower than today's (it only rises), never above the top.
            top = (clearLine - quiet * side)
                .clamp(0.0, math.max(0.0, frame.art.top))
                .toDouble();
          } else {
            top = 0.0;
            final reach = (stacked ? band : textTop + 40 * u) - top;
            side = reach
                .clamp(w, w * MagazineCoverView.heroMaxCropScale)
                .toDouble();
          }
          fadeTop = top <= 0.5
              ? 0.0
              : (top * 0.8).clamp(24 * u, side * 0.18).toDouble();
          // The picture's foot (badges, logos) dissolves under the text and
          // is left out where it would still show.
          final foot = side * MagazineCoverView.artworkFootShare;
          if (!stacked && top + side - foot < band - 0.5) {
            footClear = foot;
            fadeBottom = side * 0.12;
          } else if (top + side < band - 0.5) {
            fadeBottom = side * 0.2;
          }
        default:
          top = frame.art.top;
          side = frame.art.width;
          fadeTop = top <= 0.5
              ? 0.0
              : (top * 0.6).clamp(24 * u, side * 0.2).toDouble();
          fadeBottom = frame.fadeBottom;
          footClear = frame.footClear;
      }
      // Wider than the cover: centred, or half-way towards a confidently
      // measured focus (as the Song's full-bleed crop).
      var left = frame.art.left;
      if (hero != CoverHeroTreatment.tonalField &&
          side > frame.art.width + 0.5) {
        final centred = (w - side) / 2;
        left = framing.confident
            ? (centred +
                      MagazineCoverView.focusBias *
                          (w / 2 - framing.focusX * side - centred))
                  .clamp(w - side, 0.0)
                  .toDouble()
            : centred;
      }
      rect = Rect.fromLTWH(left, top, side, side);
      imageTop = top;
      picture = _CoverCanvas(
        path: art,
        band: band,
        frame: ArtworkFrame(
          art: rect,
          band: Size(w, band),
          composition: frame.composition,
          fadeTop: fadeTop,
          fadeBottom: fadeBottom,
          footClear: footClear,
        ),
        background: hero == CoverHeroTreatment.tonalField
            ? _TonalField(color: tone, imageTop: imageTop, textTop: textTop)
            : const SizedBox.shrink(),
      );
    }

    // The scrim: only as dark as the picture (or the field) behind the
    // issue line and the masthead needs for white text to keep
    // [MagazineCoverView.heroScrimTarget].
    double? brightest;
    final portrait = plan.composition == _Composition.portrait;
    for (var y = plan.issueTop; y <= plan.mastheadBottom; y += 6) {
      double? l;
      if (y >= rect.top) {
        // The Artist's photo is drawn at its box's height (a wide or square
        // photo in a taller box), so rows map to the box.
        l = analysis?.luminanceAt((y - rect.top) / math.max(1.0, rect.height));
      }
      if (y < rect.top + 24 * u) {
        final field = hero == CoverHeroTreatment.tonalField
            ? _TonalField.colorAt(tone, y, imageTop, textTop).computeLuminance()
            : MagazineCoverColors.ink.computeLuminance();
        l = math.max(l ?? 0, field);
      }
      if (l != null) brightest = math.max(brightest ?? 0, l);
    }
    final alpha = brightest == null
        ? 0.55
        : (1 - MagazineCoverView.heroScrimTarget / math.max(brightest, 1e-3))
              .clamp(
                MagazineCoverView.heroScrimFloor,
                MagazineCoverView.heroScrimCeiling,
              )
              .toDouble();
    MagazineCoverView.debugHeroReport?.call(
      '${widget.copy.kind.name} ${hero.name}: picture '
      '${rect.left.toStringAsFixed(1)},${rect.top.toStringAsFixed(1)} '
      '${rect.width.toStringAsFixed(1)}x${rect.height.toStringAsFixed(1)} '
      'in ${w.toStringAsFixed(0)}x${band.toStringAsFixed(0)}; '
      'width shown ${portrait ? 'n/a' : '${(w / rect.width * 100).toStringAsFixed(1)} %'}; '
      'text top ${textTop.toStringAsFixed(0)}; masthead '
      '${plan.mastheadTop.toStringAsFixed(0)}-'
      '${plan.mastheadBottom.toStringAsFixed(0)}; brightest '
      '${brightest?.toStringAsFixed(3) ?? '?'}; scrim '
      '${alpha.toStringAsFixed(2)}${stacked ? ' (stacked)' : ''}',
    );
    final until = ((plan.mastheadBottom + 24 * u) / band).clamp(0.05, 1.0);
    return [
      picture,
      IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: alpha),
                Colors.black.withValues(alpha: alpha * 0.9),
                const Color(0x00000000),
              ],
              stops: [0, until * 0.8, until],
            ),
          ),
        ),
      ),
    ];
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
    // carry only a faint, wide glow of their own (one style for both, so
    // they never drift) in place of a scrim on the picture: no outline, as
    // clean as the Artist's masthead (user direction 2026-12-05).
    final overArt =
        !blended && widget.artworkPath != null && plan.canvas != null;
    final style = HomecomingType.masthead.copyWith(fontSize: 200);
    final letters = Text(
      'SONUS',
      textScaler: TextScaler.noScaling,
      style: style.copyWith(
        color: blended ? null : _accent,
        foreground: blended ? _screenPaint(_accent) : null,
        shadows: overArt ? MagazineCoverView.mastheadGlow : null,
      ),
    );
    return Positioned(
      top: plan.mastheadTop,
      left: plan.mastheadInset,
      width: plan.mastheadWidth,
      height: plan.mastheadBottom - plan.mastheadTop,
      child: ExcludeSemantics(
        child: overArt
            // The glow is drawn once into its own layer.
            ? RepaintBoundary(
                child: FittedBox(
                  fit: BoxFit.fitWidth,
                  alignment: AlignmentDirectional.topStart,
                  child: letters,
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

  /// The copy as shown: above [MagazineCoverView.largeTextScale] the
  /// compact headline, so it reads at rest (App Update 1.4 final release).
  MagazineCoverCopy get _shown =>
      MediaQuery.textScalerOf(context).scale(10) / 10 >
          MagazineCoverView.largeTextScale
      ? widget.copy.forLargeText()
      : widget.copy;

  Widget _lowerBlock(_CoverPlan plan) {
    final copy = _shown;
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
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: plan.nameWidth ?? double.infinity,
            ),
            child: Text(
              copy.name,
              maxLines: plan.layout.nameEllipsized
                  ? plan.layout.nameLines
                  : null,
              overflow: plan.layout.nameEllipsized
                  ? TextOverflow.ellipsis
                  : TextOverflow.visible,
              textScaler: plan.nameScaler,
              style: plan.nameStyle,
            ),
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
              foregroundColor: MagazineCoverColors.onAccent(_accent),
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
    required this.rowStats,
    required this.lowerFacts,
    required this.artGap,
    required this.canvas,
    required this.hasAction,
    required this.layout,
    required this.gaps,
    this.nameWidth,
  });

  final Size size;

  /// The width the name wraps in when narrower than the text column (a
  /// balanced two-line title, see [balancedNameWidth]); null: the column.
  final double? nameWidth;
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

  /// The figures and facts the lower block shows.
  final List<CoverStat> rowStats;
  final List<String> lowerFacts;

  /// The least space between the artwork and the text below it.
  final double artGap;

  /// Where the Song's or the Album's artwork is drawn over the cover
  /// (null on other covers): see [frameCoverArtwork].
  final ArtworkFrame? canvas;

  /// The Song's artwork (null on other covers).
  Rect? get songArt =>
      composition == _Composition.immersive ? canvas?.art : null;

  final bool hasAction;
  final _Gaps gaps;

  /// The space between the Song's artwork and its kicker, at unit 1.
  static const double songArtGap = 17;

  /// The family rule's top for the Song's and the Album's square artwork.
  static double familySquareTop(double mastheadTop, double mastheadBottom) =>
      mastheadTop +
      MagazineCoverView.familySquareTopShare * (mastheadBottom - mastheadTop);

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
    double topReserve = 0,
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
    final issueTop = topReserve + 12 * u;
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
    // The Song and the Album are drawn full bleed, their text over the
    // artwork as on the Artist cover; only large text stacks (and scrolls),
    // or text too tall to stand below the masthead.
    var stacked = (cinematic || release) ? large : !fitsFullBleed;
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
    // A7: the Album's figures share one row over the gradient, with the
    // streams among them when all four fit on one line, so the lower block
    // stays compact and the picture keeps its window.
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
        // Text too tall to stand below the masthead stacks and scrolls.
        stacked = window(lowerHeight) < 8 * u;
      }
      // Stacked, the artwork block holds the issue line, the masthead and
      // a window of the picture; the text follows (and scrolls).
      final atRest = visibleHeight - bottomGap - lowerHeight - gaps.spacer;
      releaseArt = math.max(
        atRest,
        mastheadBottom + visibleHeight * MagazineCoverView.albumLargeTextWindow,
      );
    }
    final nameStyle = nameBase.copyWith(fontSize: fit.size);
    // A Song or Album title that would leave one word alone on its second
    // line wraps balanced instead, at the same size and line count (so
    // nothing else moves): "U, Me & / My Ego", not "U, Me & My / Ego".
    final nameWidth =
        (cinematic || release) && fit.lines == 2 && !fit.ellipsized
        ? balancedNameWidth(copy.name, nameStyle, maxWidth, nameScaler)
        : null;
    // A stacked cover gives up artwork height before it scrolls: every fact
    // stays on screen at rest when the artwork can shrink to just below the
    // masthead and still make room (complete facts without clipping).
    final roomForArt =
        size.height - bottomReserve - bottomGap - lowerHeight - artGap;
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

    // The Song's and the Album's artwork (App Update 1.4): drawn over the
    // whole cover, never a tile inside it, by one rule (see
    // [frameCoverArtwork]).
    ArtworkFrame? canvas;
    if (cinematic || release) {
      // The band the artwork fills: the visible cover, or on a stacked
      // (large text) cover its artwork block.
      final band = stacked ? artHeight : size.height - bottomReserve;
      canvas = frameCoverArtwork(
        width: size.width,
        band: band,
        clearLine:
            mastheadTop +
            MagazineCoverView.mastheadInkBottom *
                (mastheadBottom - mastheadTop) +
            4 * u,
        textTop: band - bottomGap - lowerHeight,
        framing: analysis?.framing ?? ArtworkFraming.unknown,
        composition: stacked
            ? ArtworkComposition.extendedCanvas
            : cinematic
            ? MagazineCoverView.debugSongComposition ??
                  MagazineCoverView.songComposition
            : MagazineCoverView.debugAlbumComposition,
        stacked: stacked,
        unit: u,
        footSlack: release ? MagazineCoverView.albumFootSlack * u : 0,
      );
    }
    final songArt = cinematic ? canvas?.art : null;

    // The Song's and the Album's mastheads are always solid, with a faint
    // glow of their own over the artwork (family rule, 2026-12-05).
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
      rowStats: rowStats,
      lowerFacts: lowerFacts,
      artGap: gapAbove + foldPush,
      canvas: canvas,
      hasAction: hasAction,
      gaps: gaps,
      nameWidth: nameWidth,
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

/// The Song's and the Album's artwork over the cover (App Update 1.4): the
/// picture at [ArtworkFrame.art] - whole ([ArtworkComposition.extendedCanvas])
/// or filling the cover with a little of its sides cropped
/// ([ArtworkComposition.fullBleedCrop]) - never blurred, tinted or
/// distorted. Where it does not reach an edge of its [band], the blur of the
/// same artwork fills the rest and the picture's edge dissolves into it, so
/// no boundary shows. One blur and one gradient mask at most: no more
/// effect layers than the framed square it replaces (blur and halo).
class _CoverCanvas extends StatelessWidget {
  const _CoverCanvas({
    required this.path,
    required this.frame,
    required this.band,
    this.background,
  });

  final String path;
  final ArtworkFrame frame;
  final double band;

  /// What fills the band where the picture does not reach (null: the blur
  /// of the artwork, today's).
  final Widget? background;

  @override
  Widget build(BuildContext context) {
    final rect = frame.art;
    final fadeTop = frame.fadeTop;
    final fadeBottom = frame.fadeBottom;
    final footClear = frame.footClear;
    final cropped = rect.width > rect.height + 0.5 || rect.left < -0.5;
    Widget picture = _Artwork(
      path: path,
      fit: cropped ? BoxFit.cover : BoxFit.contain,
      fallback: const SizedBox.shrink(),
    );
    if (footClear > 0) {
      // The picture's foot is left out under the text (see
      // [MagazineCoverView.artworkFootShare]).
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
              const Color(0x00FFFFFF),
              const Color(0x00FFFFFF),
            ],
            stops: [
              0,
              (fadeTop / h).clamp(0.0, 0.5),
              (1 - (fadeBottom + footClear) / h).clamp(0.5, 1.0),
              (1 - footClear / h).clamp(0.5, 1.0),
              1,
            ],
          ).createShader(bounds),
          child: picture,
        ),
      );
    } else if (fadeTop > 0 || fadeBottom > 0) {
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
        if (!covers) background ?? _Backdrop(path: path, dim: 0),
        Positioned.fromRect(rect: rect, child: picture),
      ],
    );
  }
}

/// A restrained blur of the artwork, darkened by [dim]: decoded tiny and
/// drawn once into its own layer, so sliding covers stays cheap.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.path, required this.dim});

  final String path;
  final double dim;

  static const double sigma = 18;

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

/// The refinement prototype's still field above (and below) a picture: its
/// own top-edge colour, darkening towards the status bar and towards the
/// text; no image, so no repeated shapes.
class _TonalField extends StatelessWidget {
  const _TonalField({
    required this.color,
    required this.imageTop,
    required this.textTop,
  });

  final Color color;
  final double imageTop;
  final double textTop;

  static const Color _ink = MagazineCoverColors.ink;

  /// The field's colour at [y] (dp from the cover's top).
  static Color colorAt(Color color, double y, double imageTop, double textTop) {
    if (y <= imageTop) {
      final t = imageTop <= 0 ? 1.0 : (y / imageTop).clamp(0.0, 1.0);
      return Color.lerp(
        Color.lerp(color, _ink, 0.6),
        Color.lerp(color, _ink, 0.15),
        t,
      )!;
    }
    return Color.lerp(color, _ink, 0.15)!;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final h = math.max(1.0, constraints.maxHeight);
      final at = (imageTop / h).clamp(0.0, 1.0);
      final text = (textTop / h).clamp(at, 1.0);
      return IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(color, _ink, 0.6)!,
                Color.lerp(color, _ink, 0.15)!,
                Color.lerp(color, _ink, 0.55)!,
                _ink,
              ],
              stops: [0, at, text, 1],
            ),
          ),
        ),
      );
    },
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

/// Where a Song or Album cover draws its square artwork: the whole square
/// [art] (in the cover's coordinates, possibly reaching past its edges) and
/// how far its top and bottom edges dissolve into the blur behind where
/// they lie inside the band it fills.
@immutable
class ArtworkFrame {
  const ArtworkFrame({
    required this.art,
    required this.band,
    required this.composition,
    this.fadeTop = 0,
    this.fadeBottom = 0,
    this.footClear = 0,
  });

  /// The whole square artwork, never distorted.
  final Rect art;

  /// The band the artwork fills, from 0,0.
  final Size band;

  /// [ArtworkComposition.fullBleedCrop] or
  /// [ArtworkComposition.extendedCanvas].
  final ArtworkComposition composition;

  /// The length, in dp, over which the top and bottom edges fade (0: the
  /// edge lies on or past the band's edge).
  final double fadeTop;
  final double fadeBottom;

  /// The length, in dp, of the artwork's foot left out of the drawing
  /// under the text (0: none); the picture dissolves over [fadeBottom]
  /// above it. See [MagazineCoverView.artworkFootShare].
  final double footClear;

  /// The share of the artwork inside the band.
  double get visibleShare {
    final shown = art.intersect(Offset.zero & band);
    if (shown.isEmpty || art.isEmpty) return 0;
    return (shown.width * shown.height) / (art.width * art.height);
  }

  /// The share of the artwork outside the band.
  double get cropShare => 1 - visibleShare;

  @override
  String toString() =>
      '${composition.name} ${art.left.toStringAsFixed(1)},'
      '${art.top.toStringAsFixed(1)} ${art.width.toStringAsFixed(1)}² '
      'visible ${(visibleShare * 100).toStringAsFixed(1)} %';
}

/// Where a Song or Album cover [width] wide draws its square artwork in a
/// [band] that tall (the visible cover, or a stacked cover's artwork
/// block), for [composition] (see [ArtworkComposition]). [clearLine] lies
/// just below the masthead letters' ink and [textTop] where the text
/// starts. Pure and deterministic: computed once per layout from the
/// artwork's framing, measured once per file.
///
/// The masthead rule, shared by both covers: measured artwork may sit up to
/// its quiet share under the letters, never closer than
/// [MagazineCoverView.focusClearance] above its subject's focus;
/// unmeasured artwork lets them stand on at most
/// [MagazineCoverView.fallbackInkShare] of it, and its whole canvas sits at
/// the band's foot (or, when the unmeasured analysis places its subject
/// low, as high as that rule allows, so more of it clears the text).
/// [footSlack] lets such an unmeasured canvas resting on the band's foot
/// sit that much lower where its foot is left out (see
/// [MagazineCoverView.artworkFootShare]): the Album's
/// [MagazineCoverView.albumFootSlack].
@visibleForTesting
ArtworkFrame frameCoverArtwork({
  required double width,
  required double band,
  required double clearLine,
  required double textTop,
  required ArtworkFraming framing,
  required ArtworkComposition composition,
  required bool stacked,
  required double unit,
  double footSlack = 0,
}) {
  final w = width;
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
  // never cropped by more than [MagazineCoverView.songMaxCropScale] (a
  // taller band lets its foot dissolve into the blur instead).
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
    // Centred; measured, half-way towards its focus (the measured focus
    // can be wrong, so it only biases the crop).
    final centred = (w - side) / 2;
    final double left = confident
        ? (centred +
                  MagazineCoverView.focusBias *
                      (w / 2 - framing.focusX * side - centred))
              .clamp(w - side, 0.0)
        : centred;
    return Rect.fromLTWH(left, top, side, side);
  }

  // The whole artwork at full width.
  Rect canvas({double slack = 0}) {
    double top;
    if (confident || framing.focusY >= MagazineCoverView.lowSubjectHint) {
      top = clearLine - quiet * w;
    } else {
      top = (band - w + slack).clamp(
        clearLine - quiet * w,
        clearLine - MagazineCoverView.canvasLeastInkShare * w,
      );
    }
    // Unmeasured, it is never cropped (but for [footSlack] of its foot,
    // which is never drawn); measured, its subject's clearance comes first
    // and its foot may pass under the controls, but never its focus.
    if (!stacked && band >= w) {
      top = math.min(
        top,
        confident ? band - (framing.focusY + 0.05) * w : band - w + slack,
      );
    }
    return Rect.fromLTWH(0, math.max(0.0, top), w, w);
  }

  var mode = composition;
  if (mode == ArtworkComposition.adaptive) {
    final r = crop();
    final focusX = r.left + framing.focusX * r.width;
    final focusY = r.top + framing.focusY * r.height;
    final safe =
        confident &&
        focusX >= w * 0.15 &&
        focusX <= w * 0.85 &&
        focusY <= textTop - 0.08 * r.height;
    mode = safe
        ? ArtworkComposition.fullBleedCrop
        : ArtworkComposition.extendedCanvas;
  }
  // The artwork's foot (badges, logos) is left out where it shows on the
  // cover and the picture's whole dissolve lies under the text, past the
  // gradient's opaque edge: the open picture above the text is untouched.
  final foot = w * MagazineCoverView.artworkFootShare;
  bool clears(Rect r) =>
      !stacked &&
      r.bottom - r.height * MagazineCoverView.artworkFootShare < band - 0.5 &&
      r.bottom -
              r.height *
                  (MagazineCoverView.artworkFootShare +
                      MagazineCoverView.artworkFootRamp) >=
          textTop;
  var rect = mode == ArtworkComposition.fullBleedCrop ? crop() : canvas();
  // An unmeasured whole artwork resting on the band's foot may sit
  // [footSlack] lower, its foot passing under the controls only where that
  // foot is left out anyway: nothing drawn is lost, and its top clears the
  // masthead's letters by that much more.
  if (footSlack > 0 && mode == ArtworkComposition.extendedCanvas) {
    final lowered = canvas(slack: math.min(footSlack, foot));
    if (lowered.top > rect.top && clears(lowered)) rect = lowered;
  }
  final fadeTop = rect.top > 0.5
      ? (rect.top * 1.2).clamp(24 * unit, rect.height * 0.3)
      : 0.0;
  final clearsFoot = clears(rect);
  return ArtworkFrame(
    art: rect,
    band: Size(w, band),
    composition: mode,
    fadeTop: fadeTop,
    fadeBottom: clearsFoot
        ? rect.height * MagazineCoverView.artworkFootRamp
        : !stacked && rect.bottom < band - 0.5
        ? rect.height * 0.18
        : 0,
    footClear: clearsFoot
        ? rect.height * MagazineCoverView.artworkFootShare
        : 0,
  );
}

/// The narrowest width at which [name], set in two lines at [style],
/// still takes two lines - the balanced break - when the text column
/// [maxWidth] would leave a single word alone on its second line; null
/// otherwise (the column's own wrapping stands). The name itself is
/// never changed: only the width it wraps in.
@visibleForTesting
double? balancedNameWidth(
  String name,
  TextStyle style,
  double maxWidth,
  TextScaler scaler,
) {
  final words = name.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.length < 3) return null;
  double width(int from, int to) =>
      _CoverPlan._width(words.sublist(from, to).join(' '), style, scaler);
  if (width(0, words.length) <= maxWidth) return null;
  // The column's greedy break, and whether it leaves an orphan.
  var greedy = 0;
  for (var k = 1; k < words.length; k++) {
    if (width(0, k) <= maxWidth) greedy = k;
  }
  if (greedy != words.length - 1) return null;
  double? best;
  for (var k = 1; k < words.length; k++) {
    final w = math.max(width(0, k), width(k, words.length));
    if (w <= maxWidth && (best == null || w < best)) best = w;
  }
  if (best == null || best >= maxWidth - 0.5) return null;
  // A hair of room: the paragraph measures as the painter does.
  return math.min(maxWidth, best + 1);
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

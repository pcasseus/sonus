// Album Profile V2 (App Update 1.5 Expression, acceptance item 11): the
// release's cover as the page itself rather than a picture placed on a
// coloured page. The cover is composed by its own shape (never cropped or
// stretched), a derived layer of the same image extends it under the
// status bar and toolbar and on down behind the title, controls and the
// first tracks, and an adaptive scrim keeps every line of text at 4.5:1
// or better whatever the cover's brightness.
//
// Album-local on purpose: the shared profile components
// (sonus_immersive_profile.dart, sonus_artwork_environment.dart) are also
// part of the protected Now Playing screen, and the Artist Profile must
// not change with this page.
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_contrast.dart';
import '../../../../../core/design/widgets/sonus_artwork_environment.dart';
import 'album_page_tone.dart';

/// How the cover is placed on the page.
enum AlbumCoverComposition {
  /// Portrait artwork: the page's full width from the very top, under the
  /// status bar and toolbar, at its own height (spec: "portrait art may
  /// take more of the page").
  poster,

  /// Square and landscape artwork, the page's full width and the whole
  /// original visible. Square art (up to [AlbumCoverLayout.squareUpTo])
  /// starts at the very top of the screen, under the status bar and the
  /// toolbar's glass controls; wider art starts just under the toolbar,
  /// with the derived layer extending it above.
  edgeToEdge,

  /// A framed cover with rounded corners: wide screens (beside the
  /// details), missing artwork, and the flat appearances (High contrast,
  /// Low effects, Decoration Off), where nothing is blurred or extended.
  framed,
}

/// Where the cover sits in the page's first screen, and at what size.
/// Pure geometry: the rect always has the artwork's own aspect, so the
/// cover is never cropped beyond it, letterboxed or stretched.
@immutable
class AlbumCoverLayout {
  const AlbumCoverLayout({
    required this.rect,
    required this.composition,
    required this.aspect,
    required this.toolbarBottom,
  });

  /// The cover, in page coordinates (0 is the top of the screen at rest).
  final Rect rect;
  final AlbumCoverComposition composition;

  /// Width over height of [rect]: the artwork's own (1 until it is known).
  final double aspect;

  /// The bottom of the toolbar: the status bar inset plus the toolbar.
  final double toolbarBottom;

  /// Below this aspect, artwork is composed as a [AlbumCoverComposition.poster].
  static const double portraitBelow = 0.9;

  /// A poster takes up to this share of the page's height.
  static const double posterShare = 0.7;

  /// Up to this aspect, an edge-to-edge cover starts at the top of the
  /// screen, as a poster does; wider covers start under the toolbar.
  static const double squareUpTo = 1.25;

  /// Square and landscape covers take up to this share of the height.
  static const double coverShare = 0.5;

  /// How far an edge-to-edge cover tucks under the toolbar's lower edge:
  /// below the round controls, which end 4 dp above it.
  static const double toolbarTuck = 4;

  /// Lays the cover out on a page [width] x [height] whose toolbar ends
  /// [toolbarBottom] from the top. [aspect] is null without artwork.
  /// [immersive] is false where the appearance draws no artwork
  /// environment (High contrast, Low effects, Decoration Off).
  static AlbumCoverLayout resolve({
    required double width,
    required double height,
    required double toolbarBottom,
    required double? aspect,
    required bool immersive,
    required bool wide,
    required double gutter,
  }) {
    final page = !height.isFinite || height <= 0 ? 800.0 : height;
    final a = aspect == null || !aspect.isFinite || aspect <= 0 ? 1.0 : aspect;
    Size fit(double maxWidth, double maxHeight) {
      final w = math.min(maxWidth, maxHeight * a);
      return Size(w, w / a);
    }

    AlbumCoverLayout at(Rect rect, AlbumCoverComposition composition) =>
        AlbumCoverLayout(
          rect: rect,
          composition: composition,
          aspect: a,
          toolbarBottom: toolbarBottom,
        );

    if (wide) {
      final side = math.min(width * 0.4, page * 0.62).clamp(160.0, 420.0);
      final size = fit(side, side);
      return at(
        Offset(gutter, toolbarBottom + 8) & size,
        AlbumCoverComposition.framed,
      );
    }
    if (!immersive || aspect == null) {
      final size = fit(
        (width - 2 * gutter).clamp(140.0, 560.0),
        (page * 0.46).clamp(180.0, 520.0),
      );
      return at(
        Offset((width - size.width) / 2, toolbarBottom + 4) & size,
        AlbumCoverComposition.framed,
      );
    }
    if (a < portraitBelow) {
      final size = fit(width, page * posterShare);
      return at(
        Offset((width - size.width) / 2, 0) & size,
        AlbumCoverComposition.poster,
      );
    }
    final size = fit(width, (page * coverShare).clamp(200.0, 560.0));
    return at(
      Offset(
            (width - size.width) / 2,
            a <= squareUpTo ? 0 : toolbarBottom - toolbarTuck,
          ) &
          size,
      AlbumCoverComposition.edgeToEdge,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AlbumCoverLayout &&
      other.rect == rect &&
      other.composition == composition &&
      other.aspect == aspect &&
      other.toolbarBottom == toolbarBottom;

  @override
  int get hashCode => Object.hash(rect, composition, aspect, toolbarBottom);
}

/// Where an immersive cover dissolves into the page and the hero's text
/// begins (Album Profile V2 closure). Page coordinates, at rest.
///
/// The page's colour rises over the cover's lower edge from [fadeStart]
/// and is solid from [fadeEnd]. The title starts at [textTop], where the
/// page colour covers at least [textCoverage]: just enough for every line
/// of text to keep 4.5:1 over this cover's lower edge. A dark lower edge
/// needs nothing, so the title sits in the cover's dissolving edge; a
/// bright one needs most of the page colour, so the title moves down and
/// the dissolve is longer.
@immutable
class AlbumHeroFade {
  const AlbumHeroFade({
    required this.fadeStart,
    required this.textTop,
    required this.textCoverage,
    required this.fadeEnd,
  });

  /// [layout]'s dissolve for a page colour [coverage] (0 to 1) needed
  /// under the text.
  factory AlbumHeroFade.resolve(AlbumCoverLayout layout, double coverage) {
    final c = coverage.clamp(0.0, 1.0);
    final bottom = layout.rect.bottom;
    // A brighter lower edge dissolves over a longer reach, so the change
    // to the page colour stays soft.
    final fadeStart = bottom - AlbumCoverArt.featherBottom - brightReach * c;
    final textTop = bottom - textOverlap + (textOverlap + textGap) * c;
    // One eased curve from fadeStart to fadeEnd; it ends as low as it can
    // ([dissolveBelowText] under the title) while still covering c at the
    // title.
    var fadeEnd = textTop + dissolveBelowText;
    if (c > 0 && textTop > fadeStart) {
      final within = _inverseSmoothstep(c);
      fadeEnd = math.min(fadeEnd, fadeStart + (textTop - fadeStart) / within);
    }
    fadeEnd = math.max(fadeEnd, fadeStart + 8);
    return AlbumHeroFade(
      fadeStart: fadeStart,
      textTop: textTop,
      textCoverage: c,
      fadeEnd: fadeEnd,
    );
  }

  /// How far the title rises into a dark cover's dissolving edge.
  static const double textOverlap = 28;

  /// How far below a bright cover the title starts.
  static const double textGap = 52;

  /// How much further up the cover the dissolve starts for a bright lower
  /// edge (scaled by the coverage it needs).
  static const double brightReach = 40;

  /// How far below the title's top the dissolve may run.
  static const double dissolveBelowText = 64;

  final double fadeStart;
  final double textTop;
  final double textCoverage;
  final double fadeEnd;

  /// The page colour's coverage at [y]: an eased rise from [fadeStart] to
  /// [fadeEnd].
  double coverageAt(double y) {
    if (y <= fadeStart) return 0;
    if (y >= fadeEnd) return 1;
    final t = (y - fadeStart) / (fadeEnd - fadeStart);
    return t * t * (3 - 2 * t);
  }

  static double _inverseSmoothstep(double v) {
    // smoothstep is monotonic on [0, 1]: bisect.
    var low = 0.0, high = 1.0;
    for (var i = 0; i < 24; i++) {
      final mid = (low + high) / 2;
      if (mid * mid * (3 - 2 * mid) < v) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return math.max(high, 0.05);
  }

  @override
  bool operator ==(Object other) =>
      other is AlbumHeroFade &&
      other.fadeStart == fadeStart &&
      other.textTop == textTop &&
      other.textCoverage == textCoverage &&
      other.fadeEnd == fadeEnd;

  @override
  int get hashCode => Object.hash(fadeStart, textTop, textCoverage, fadeEnd);
}

/// How an immersive cover dissolves into the page ([AlbumCoverDissolve]).
enum AlbumDissolveStyle {
  /// The page colour rising over the cover's lower edge (shipped).
  standard,

  /// Refinement proposal (2026-12-09, opt-in). Where the page colour has
  /// to hide a lighter or busier lower edge (light and mid-tone covers),
  /// the seam becomes two gentle stages instead of one short one: the
  /// crisp cover first melts into its own soft derived layer over a
  /// longer feather ([AlbumCoverDissolve.organicFeather]), then that soft
  /// colour settles into the page colour on a slower curve that starts a
  /// little higher ([AlbumCoverDissolve.organicReach]). Nothing is blurred
  /// beyond the seam, the title does not move, and from the title down the
  /// dissolve is exactly [standard], so text contrast is unchanged. Covers
  /// whose lower edge needs no cover (dark covers) are drawn exactly as
  /// [standard].
  organic,
}

/// The page colour rising over the cover's lower edge and the derived
/// layer under it ([AlbumHeroFade]), drawn over both, so the artwork
/// dissolves into the page with no visible boundary. Spans [topFor] (for
/// the standard dissolve [AlbumHeroFade.fadeStart]) to a little past
/// [AlbumHeroFade.fadeEnd].
class AlbumCoverDissolve extends StatelessWidget {
  const AlbumCoverDissolve({
    super.key,
    required this.fade,
    required this.ground,
    this.style = AlbumDissolveStyle.standard,
  });

  final AlbumHeroFade fade;
  final Color ground;

  /// [AlbumDissolveStyle.standard] unless the organic proposal is chosen.
  final AlbumDissolveStyle style;

  /// The solid page colour drawn past [AlbumHeroFade.fadeEnd], so the
  /// derived layer's clipped end never shows.
  static const double overrun = 4;

  /// How much higher up the cover the organic dissolve starts, at full
  /// strength ([organicStrength]).
  static const double organicReach = 32;

  /// How much longer the cover's lower feather into its derived layer is
  /// in the organic dissolve, at full strength.
  static const double organicFeather = 64;

  /// How strongly the organic dissolve applies to [fade]: 0 (exactly
  /// standard) where the text needs at most a quarter of the page colour
  /// over the cover's lower edge (dark lower edges), 1 from three
  /// quarters (light and busy ones), eased between.
  static double organicStrength(AlbumHeroFade fade, AlbumDissolveStyle style) {
    if (style == AlbumDissolveStyle.standard) return 0;
    return _smooth((fade.textCoverage - 0.25) / 0.5);
  }

  /// The cover's lower feather ([AlbumCoverArt.featherBottom], longer in
  /// the organic dissolve).
  static double featherFor(AlbumHeroFade? fade, AlbumDissolveStyle style) {
    if (fade == null) return AlbumCoverArt.featherBottom;
    return AlbumCoverArt.featherBottom +
        organicFeather * organicStrength(fade, style);
  }

  /// Where the dissolve starts, in page coordinates.
  static double topFor(AlbumHeroFade fade, AlbumDissolveStyle style) =>
      fade.fadeStart - organicReach * organicStrength(fade, style);

  static double _smooth(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }

  @override
  Widget build(BuildContext context) {
    final solid = ground.withValues(alpha: 1);
    final k = organicStrength(fade, style);
    final top = topFor(fade, style);
    final colors = <Color>[];
    final stops = <double>[];
    final total = fade.fadeEnd - top + overrun;
    final textTop = math.max(fade.textTop, top + 8);
    if (k == 0) {
      final span = fade.fadeEnd - fade.fadeStart;
      const steps = 10;
      for (var i = 0; i <= steps; i++) {
        colors.add(
          solid.withValues(
            alpha: fade.coverageAt(fade.fadeStart + span * i / steps),
          ),
        );
        stops.add(span * i / steps / total);
      }
    } else {
      // Organic: from [top] to the title the page colour rises on a
      // slower curve (the soft derived layer stays visible longer),
      // reaching the title's coverage exactly where the title starts.
      // From the title down, exactly the standard dissolve.
      final c = fade.coverageAt(textTop);
      final exponent = 1 + 0.5 * k;
      const steps = 24;
      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final y = top + (textTop - top) * u;
        final alpha = c * math.pow(_smooth(u), exponent).toDouble();
        colors.add(solid.withValues(alpha: alpha));
        stops.add((y - top) / total);
      }
      if (fade.fadeEnd > textTop) {
        const tail = 8;
        for (var i = 1; i <= tail; i++) {
          final y = textTop + (fade.fadeEnd - textTop) * i / tail;
          colors.add(solid.withValues(alpha: fade.coverageAt(y)));
          stops.add((y - top) / total);
        }
      }
    }
    colors.add(solid);
    stops.add(1);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: DecoratedBox(
          key: const ValueKey<String>('album-profile-dissolve'),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
              stops: stops,
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// The lightness compression applied to the derived artwork layer
/// ([SonusArtworkEnvironment.toneMapWith]): each channel becomes
/// `chroma * c + (slope - chroma) * L + lift`, so lightness stays within
/// [lift, lift + slope] while the colour's difference from grey is kept.
@immutable
class AlbumToneMap {
  const AlbumToneMap({
    required this.chroma,
    required this.slope,
    required this.lift,
  });

  /// Dark themes: the cover's own colour and light, only the brightest
  /// whites taken down a touch, so the layer continues the cover with no
  /// seam. Text gets its contrast from the adaptive scrim
  /// ([albumScrimAlpha]), not from darkening the artwork.
  static const AlbumToneMap dark = AlbumToneMap(
    chroma: 1,
    slope: 0.94,
    lift: 0.02,
  );

  /// Light themes: the cover's own colour, its deepest tones lifted a
  /// touch.
  static const AlbumToneMap light = AlbumToneMap(
    chroma: 0.96,
    slope: 0.9,
    lift: 0.08,
  );

  /// No change: the raw colours anything could show.
  static const AlbumToneMap identity = AlbumToneMap(
    chroma: 1,
    slope: 1,
    lift: 0,
  );

  final double chroma;
  final double slope;
  final double lift;

  ColorFilter get filter => SonusArtworkEnvironment.toneMapWith(
    chroma: chroma,
    slope: slope,
    lift: lift,
  );

  /// [colour] after the tone map, clamped as the GPU clamps it.
  Color apply(Color colour) {
    final luma = 0.2126 * colour.r + 0.7152 * colour.g + 0.0722 * colour.b;
    double channel(double c) =>
        (chroma * c + (slope - chroma) * luma + lift).clamp(0.0, 1.0);
    return Color.from(
      alpha: 1,
      red: channel(colour.r),
      green: channel(colour.g),
      blue: channel(colour.b),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AlbumToneMap &&
      other.chroma == chroma &&
      other.slope == slope &&
      other.lift == lift;

  @override
  int get hashCode => Object.hash(chroma, slope, lift);
}

/// The least opacity of [ground] laid over [tone]-mapped artwork at which
/// each of [texts] keeps [minimum] contrast against the artwork.
///
/// With [artwork] (the cover's own extremes, [AlbumArtworkLight]) the
/// result fits this cover: a dark cover needs little or no scrim under
/// light text, a near-white one a lot. Without it, the worst case:
/// colours across the whole RGB cube (its corners included, where the
/// brightest and darkest results lie). Where the theme's own text and
/// ground offer less than [minimum], that is the floor instead, so the
/// result never asks for more than a solid [ground] gives.
///
/// Computed once per combination and kept.
double albumScrimAlpha({
  required Color ground,
  required List<Color> texts,
  required AlbumToneMap tone,
  List<Color>? artwork,
  double minimum = 4.5,
}) {
  final key = Object.hash(
    ground,
    Object.hashAll(texts),
    tone,
    artwork == null ? null : Object.hashAll(artwork),
    minimum,
  );
  final cached = _scrimCache[key];
  if (cached != null) return cached;

  const levels = [0.0, 0.25, 0.5, 0.75, 1.0];
  final samples = [
    if (artwork != null)
      for (final colour in artwork) tone.apply(colour)
    else
      for (final r in levels)
        for (final g in levels)
          for (final b in levels)
            tone.apply(Color.from(alpha: 1, red: r, green: g, blue: b)),
  ];
  final solid = ground.withValues(alpha: 1);
  final floors = [
    for (final text in texts)
      math.min(minimum, SonusContrast.ratio(text, solid) - 0.01),
  ];

  var result = 1.0;
  for (var step = 0; step <= 40; step++) {
    final alpha = step / 40;
    final cover = solid.withValues(alpha: alpha);
    var readable = true;
    for (final sample in samples) {
      final mixed = Color.alphaBlend(cover, sample);
      for (final (index, text) in texts.indexed) {
        if (SonusContrast.ratio(text, mixed) < floors[index]) {
          readable = false;
          break;
        }
      }
      if (!readable) break;
    }
    if (readable) {
      result = alpha;
      break;
    }
  }
  if (_scrimCache.length > 64) _scrimCache.remove(_scrimCache.keys.first);
  return _scrimCache[key] = result;
}

final LinkedHashMap<int, double> _scrimCache = LinkedHashMap<int, double>();

/// Measured covers by path (see [AlbumArtworkExtension]).
final LinkedHashMap<String, AlbumArtworkLight> _lightCache =
    LinkedHashMap<String, AlbumArtworkLight>();

/// The light of a cover as the blurred layer shows it: the image pooled
/// into soft blocks (about what the blur leaves), and the brightest and
/// darkest of them, over the whole cover and over its top (what sits
/// under the status bar and the toolbar controls).
@immutable
class AlbumArtworkLight {
  const AlbumArtworkLight({
    required this.extremes,
    required this.topExtremes,
    List<Color>? bottomExtremes,
    this.sample,
  }) : bottomExtremes = bottomExtremes ?? extremes;

  /// Reads RGBA [pixels] of a [width] x [height] image.
  factory AlbumArtworkLight.fromRgba(Uint8List pixels, int width, int height) {
    final columns = math.min(columnCount, width);
    final block = width / columns;
    final rows = math.max(1, (height / block).round());
    final blockHeight = height / rows;
    final all = <Color>[];
    final top = <Color>[];
    final bottom = <Color>[];
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        var r = 0, g = 0, b = 0, n = 0;
        final y0 = (row * blockHeight).floor();
        final y1 = math.max(y0 + 1, ((row + 1) * blockHeight).floor());
        final x0 = (column * block).floor();
        final x1 = math.max(x0 + 1, ((column + 1) * block).floor());
        for (var y = y0; y < y1 && y < height; y++) {
          for (var x = x0; x < x1 && x < width; x++) {
            final i = (y * width + x) * 4;
            r += pixels[i];
            g += pixels[i + 1];
            b += pixels[i + 2];
            n++;
          }
        }
        if (n == 0) continue;
        final colour = Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
        all.add(colour);
        if (row < rows * topShare) top.add(colour);
        if (row >= rows * (1 - bottomShare) - 0.001) bottom.add(colour);
      }
    }
    return AlbumArtworkLight(
      extremes: _extremes(all),
      topExtremes: _extremes(top.isEmpty ? all : top),
      bottomExtremes: _extremes(bottom.isEmpty ? all : bottom),
      sample: AlbumArtworkSample.fromRgba(pixels, width, height),
    );
  }

  /// The blocks across the image: about the blur's reach at its width.
  static const int columnCount = 12;

  /// The share of the image counted as its top.
  static const double topShare = 0.3;

  /// The share of the image counted as its bottom: what the cover
  /// dissolves through, under the title.
  static const double bottomShare = 0.18;

  /// The brightest and darkest blocks of the whole cover.
  final List<Color> extremes;

  /// The brightest and darkest blocks of its top.
  final List<Color> topExtremes;

  /// The brightest and darkest blocks of its bottom.
  final List<Color> bottomExtremes;

  /// The page colour and accent read from the pixels (null where the
  /// light was given rather than measured).
  final AlbumArtworkSample? sample;

  static List<Color> _extremes(List<Color> colours) {
    final sorted = [...colours]
      ..sort((a, b) => a.computeLuminance().compareTo(b.computeLuminance()));
    if (sorted.length <= 8) return sorted;
    return [...sorted.take(4), ...sorted.skip(sorted.length - 4)];
  }

  @override
  bool operator ==(Object other) =>
      other is AlbumArtworkLight &&
      listEquals(other.extremes, extremes) &&
      listEquals(other.topExtremes, topExtremes) &&
      listEquals(other.bottomExtremes, bottomExtremes) &&
      other.sample == sample;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(extremes),
    Object.hashAll(topExtremes),
    Object.hashAll(bottomExtremes),
    sample,
  );
}

/// The cover's derived layer: the artwork, mirrored outward from the
/// cover's rect so its edges continue without a seam, blurred, tone-mapped
/// for the theme and covered by an adaptive scrim from where text begins.
/// It runs under the status bar and toolbar and fades out well below the
/// hero, behind the first tracks.
///
/// Decoded small ([decodeWidth]); never read by screen readers; painted
/// once into its own layer, so scrolling only moves it.
class AlbumArtworkExtension extends StatefulWidget {
  const AlbumArtworkExtension({
    super.key,
    required this.path,
    required this.cover,
    required this.ground,
    required this.tone,
    required this.texts,
    required this.clearUntil,
    required this.fadeFrom,
    required this.fadeTo,
    this.scrimRamp = 16,
    this.onLight,
    this.dissolveAt,
  });

  /// Under a cover with the page below it ([AlbumHeroFade]): the layer is
  /// drawn as it is, with no scrim or fade of its own, and ends here,
  /// where the page colour over it ([AlbumCoverDissolve]) is solid. Null
  /// beside the cover (wide screens), where the layer keeps its own scrim
  /// and fade.
  final double? dissolveAt;

  final String path;

  /// The cover's rect, the centre tile the layer is mirrored out from.
  final Rect cover;

  /// The page colour the scrim and the fade lead into.
  final Color ground;
  final AlbumToneMap tone;

  /// The text colours over the layer: wherever text can sit, the scrim
  /// is just opaque enough for each to keep 4.5:1 over this cover
  /// ([albumScrimAlpha] with its [AlbumArtworkLight]).
  final List<Color> texts;

  /// Down to here the layer is unscrimmed (the cover and toolbar zone);
  /// within the next [scrimRamp] the scrim rises to the text opacity.
  final double clearUntil;
  final double scrimRamp;

  /// Told the cover's light once it is measured.
  final ValueChanged<AlbumArtworkLight>? onLight;

  /// From here the layer fades out, reaching nothing at [fadeTo] (or at
  /// the bottom of the page, if that comes first).
  final double fadeFrom;
  final double fadeTo;

  static const int decodeWidth = 160;
  static const double blurSigma = 24;

  @override
  State<AlbumArtworkExtension> createState() => _AlbumArtworkExtensionState();
}

class _AlbumArtworkExtensionState extends State<AlbumArtworkExtension> {
  ImageStream? _stream;
  ImageInfo? _info;
  AlbumArtworkLight? _light;
  int _request = 0;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: (error, stackTrace) => _setInfo(null, null),
  );

  /// The layer shows once the cover's light is measured, so its scrim is
  /// right from the first frame it is seen. Measurements are kept per
  /// cover, so a page built again (after a route transition, or coming
  /// back) shows its layer at once.
  Future<void> _onImage(ImageInfo info, bool synchronous) async {
    final request = ++_request;
    final path = widget.path;
    final known = _lightCache[path];
    if (known != null) {
      _setInfo(info, known);
      return;
    }
    AlbumArtworkLight? light;
    try {
      final image = info.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data != null) {
        light = AlbumArtworkLight.fromRgba(
          data.buffer.asUint8List(),
          image.width,
          image.height,
        );
      }
    } catch (_) {
      light = null;
    }
    if (light != null) {
      if (_lightCache.length >= 48) _lightCache.remove(_lightCache.keys.first);
      _lightCache[path] = light;
    }
    if (request != _request) {
      info.dispose();
      return;
    }
    _setInfo(light == null ? null : info, light);
    if (light == null) info.dispose();
  }

  void _setInfo(ImageInfo? info, AlbumArtworkLight? light) {
    if (!mounted) {
      info?.dispose();
      return;
    }
    setState(() {
      _info?.dispose();
      _info = info;
      _light = light;
    });
    // After this frame: the image can arrive while the page is building.
    if (light != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onLight?.call(light);
      });
    }
  }

  void _resolve() {
    _stream?.removeListener(_listener);
    _stream = ResizeImage(
      FileImage(File(widget.path)),
      width: AlbumArtworkExtension.decodeWidth,
    ).resolve(createLocalImageConfiguration(context));
    _stream!.addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _resolve();
  }

  @override
  void didUpdateWidget(AlbumArtworkExtension oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The previous edition's layer stays until the next one is decoded.
    if (oldWidget.path != widget.path) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _info?.image;
    final light = _light;
    if (image == null || light == null) return const SizedBox.shrink();
    final dissolveAt = widget.dissolveAt;
    if (dissolveAt != null) {
      return ExcludeSemantics(
        child: RepaintBoundary(
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              key: const ValueKey<String>('album-profile-artwork-extension'),
              height: math.max(0, dissolveAt),
              width: double.infinity,
              // Clipped to its own height: the mirrored tiles are painted
              // well past it, for the blur.
              child: ClipRect(
                child: ColorFiltered(
                  colorFilter: widget.tone.filter,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: AlbumArtworkExtension.blurSigma,
                      sigmaY: AlbumArtworkExtension.blurSigma,
                    ),
                    child: CustomPaint(
                      painter: _MirroredArtworkPainter(
                        image: image,
                        cover: widget.cover,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final textAlpha = albumScrimAlpha(
      ground: widget.ground,
      texts: widget.texts,
      tone: widget.tone,
      artwork: light.extremes,
      // A little over 4.5:1: the measured blocks stand for the blur.
      minimum: 4.6,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        double at(double y) => (y / height).clamp(0.0, 1.0);
        final clear = at(widget.clearUntil);
        final scrimmed = at(widget.clearUntil + widget.scrimRamp);
        final end = at(widget.fadeTo);
        final fade = math.min(at(widget.fadeFrom), end * 0.8);
        final ground = widget.ground.withValues(alpha: 1);
        return ExcludeSemantics(
          child: RepaintBoundary(
            child: ClipRect(
              child: ShaderMask(
                key: const ValueKey<String>('album-profile-artwork-extension'),
                blendMode: BlendMode.dstIn,
                // Eased, so the layer dissolves into the page with no
                // visible end.
                shaderCallback: (rect) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: const [
                    Color(0xFFFFFFFF),
                    Color(0xFFFFFFFF),
                    Color(0x99FFFFFF),
                    Color(0x33FFFFFF),
                    Color(0x00FFFFFF),
                    Color(0x00FFFFFF),
                  ],
                  stops: [
                    0,
                    fade,
                    fade + (end - fade) * 0.35,
                    fade + (end - fade) * 0.7,
                    end,
                    1,
                  ],
                ).createShader(rect),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColorFiltered(
                      colorFilter: widget.tone.filter,
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: AlbumArtworkExtension.blurSigma,
                          sigmaY: AlbumArtworkExtension.blurSigma,
                        ),
                        child: CustomPaint(
                          painter: _MirroredArtworkPainter(
                            image: image,
                            cover: widget.cover,
                          ),
                        ),
                      ),
                    ),
                    DecoratedBox(
                      key: const ValueKey<String>('album-profile-text-scrim'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            ground.withValues(alpha: 0),
                            ground.withValues(alpha: 0),
                            ground.withValues(alpha: textAlpha),
                            ground.withValues(alpha: textAlpha),
                            ground.withValues(
                              alpha: textAlpha + (1 - textAlpha) * 0.5,
                            ),
                          ],
                          stops: [
                            0,
                            clear,
                            scrimmed,
                            math.max(scrimmed, fade),
                            math.max(scrimmed, end),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Paints [image] into [cover] and mirrored copies of it all around, out
/// past the canvas by the blur's reach, so the field is continuous with
/// the cover at every edge (each neighbour is the cover's reflection).
class _MirroredArtworkPainter extends CustomPainter {
  _MirroredArtworkPainter({required this.image, required this.cover});

  final ui.Image image;
  final Rect cover;

  @override
  void paint(Canvas canvas, Size size) {
    final w = cover.width, h = cover.height;
    if (w <= 0 || h <= 0) return;
    const reach = AlbumArtworkExtension.blurSigma * 3;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final paint = Paint()..filterQuality = FilterQuality.low;
    final firstColumn = ((-reach - cover.left) / w).floor();
    final lastColumn = ((size.width + reach - cover.left) / w).ceil();
    final firstRow = ((-reach - cover.top) / h).floor();
    final lastRow = ((size.height + reach - cover.top) / h).ceil();
    for (var column = firstColumn; column < lastColumn; column++) {
      for (var row = firstRow; row < lastRow; row++) {
        final centre = Offset(
          cover.left + (column + 0.5) * w,
          cover.top + (row + 0.5) * h,
        );
        canvas
          ..save()
          ..translate(centre.dx, centre.dy)
          ..scale(column.isOdd ? -1 : 1, row.isOdd ? -1 : 1)
          ..drawImageRect(
            image,
            src,
            Rect.fromCenter(center: Offset.zero, width: w, height: h),
            paint,
          )
          ..restore();
      }
    }
  }

  @override
  bool shouldRepaint(_MirroredArtworkPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.cover != cover;
}

/// The cover itself, crisp, at exactly [AlbumCoverLayout.rect]'s size and
/// its own aspect ([BoxFit.contain]: never cropped or stretched).
///
/// Immersive compositions dissolve their inner edges into the derived
/// layer over a few dp ([featherTop], [featherBottom]) so there is no hard
/// line; a framed cover keeps rounded corners, a soft depth where glow is
/// allowed and, under High contrast, a solid border.
class AlbumCoverArt extends StatelessWidget {
  const AlbumCoverArt({
    super.key,
    required this.layout,
    required this.image,
    required this.fallback,
    required this.feather,
    this.imageKey,
    this.borderRadius = 10,
    this.border,
    this.shadows,
    this.bottomFeather = featherBottom,
  });

  final AlbumCoverLayout layout;

  /// The decoded cover; null without artwork.
  final ImageProvider? image;
  final Widget fallback;

  /// Whether the edges dissolve into the derived layer.
  final bool feather;
  final Key? imageKey;
  final double borderRadius;
  final BoxBorder? border;
  final List<BoxShadow>? shadows;

  /// The feather at the bottom of an immersive cover: [featherBottom]
  /// unless the organic dissolve proposal lengthens it
  /// ([AlbumCoverDissolve.featherFor]).
  final double bottomFeather;

  /// The feather at the top of a cover that starts under the toolbar (a
  /// cover from the top of the screen has none).
  static const double featherTop = 20;

  /// The feather at the bottom, through which the cover dissolves into
  /// the derived layer and the page colour ([AlbumHeroFade]).
  static const double featherBottom = 24;

  /// The feather at the sides of a cover narrower than the page.
  static const double featherSide = 14;

  /// The space from a framed cover's lower edge to the title.
  static const double titleGap = 30;

  @override
  Widget build(BuildContext context) {
    final size = layout.rect.size;
    final framed = layout.composition == AlbumCoverComposition.framed;
    final radius = BorderRadius.circular(framed ? borderRadius : 0);
    final provider = image;
    Widget picture = provider == null
        ? fallback
        : Image(
            key: imageKey,
            image: provider,
            fit: BoxFit.contain,
            width: size.width,
            height: size.height,
            // Keeps the previous edition's cover until the next one is
            // ready, so switching editions never flashes empty.
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) => fallback,
          );
    if (feather && !framed && provider != null) {
      final top = layout.rect.top <= 0 ? 0.0 : featherTop / size.height;
      final bottom = 1 - bottomFeather / size.height;
      if (layout.rect.left > 0.5) {
        final side = featherSide / size.width;
        picture = ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            colors: const [
              Color(0x00FFFFFF),
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: [0, side, 1 - side, 1],
          ).createShader(rect),
          child: picture,
        );
      }
      picture = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0x00FFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0, top, bottom, 1],
        ).createShader(rect),
        child: picture,
      );
    }
    return SizedBox.fromSize(
      size: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: framed ? shadows : null,
          border: framed ? border : null,
        ),
        child: ClipRRect(borderRadius: radius, child: picture),
      ),
    );
  }
}

/// The page's artwork stage: lays the cover out by its own shape
/// ([AlbumCoverLayout]), decodes it at its display width, and puts the
/// derived layer ([AlbumArtworkExtension]) behind the scrolling content
/// [builder] returns (the hero and the track list, each its own sliver),
/// moved with the scroll offset, so the artwork's atmosphere runs from
/// under the status bar down into the tracks and scrolls with them.
///
/// Where the appearance is not [immersive], or there is no artwork, no
/// layer is drawn.
class AlbumArtworkStage extends StatefulWidget {
  const AlbumArtworkStage({
    super.key,
    required this.path,
    required this.viewport,
    required this.toolbarBottom,
    required this.immersive,
    required this.wide,
    required this.gutter,
    required this.ground,
    required this.tone,
    required this.texts,
    required this.builder,
    this.onLight,
  });

  final String? path;

  /// The page's own size (the scroll view's viewport).
  final Size viewport;
  final double toolbarBottom;
  final bool immersive;
  final bool wide;
  final double gutter;
  final Color ground;
  final AlbumToneMap tone;

  /// The text colours over the layer (see [AlbumArtworkExtension.texts]).
  final List<Color> texts;

  /// Told the cover's light once it is measured (the toolbar uses it).
  final ValueChanged<AlbumArtworkLight>? onLight;

  /// Builds the scrolling content over the layer, given the cover's layout,
  /// its decoded image (null without artwork) and, for an immersive cover
  /// above the details, where it dissolves into the page and the text
  /// starts (null otherwise). Its vertical scroll view (notification depth
  /// 0) moves the layer.
  final Widget Function(
    BuildContext context,
    AlbumCoverLayout layout,
    ImageProvider? image,
    AlbumHeroFade? fade,
  )
  builder;

  @override
  State<AlbumArtworkStage> createState() => _AlbumArtworkStageState();
}

class _AlbumArtworkStageState extends State<AlbumArtworkStage> {
  ImageStream? _stream;
  ImageProvider? _provider;
  double? _aspect;

  /// The cover's light, once measured, with the path it was measured for.
  AlbumArtworkLight? _light;
  String? _lightPath;

  /// The content's scroll offset, which the layer follows.
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: (error, stackTrace) {},
  );

  String? get _path {
    final path = widget.path?.trim();
    return path == null || path.isEmpty ? null : path;
  }

  AlbumCoverLayout _layout({double? aspect}) => AlbumCoverLayout.resolve(
    width: widget.viewport.width,
    height: widget.viewport.height,
    toolbarBottom: widget.toolbarBottom,
    aspect: aspect,
    immersive: widget.immersive,
    wide: widget.wide,
    gutter: widget.gutter,
  );

  void _onImage(ImageInfo info, bool synchronous) {
    final image = info.image;
    final aspect = image.width / image.height;
    info.dispose();
    if (!mounted || (aspect - (_aspect ?? -1)).abs() < 0.0001) return;
    setState(() => _aspect = aspect);
  }

  /// Decoded at the widest the cover can be laid out in this mode (in
  /// 64 px steps, so small layout changes reuse the picture), never at
  /// full resolution.
  void _resolve() {
    final path = _path;
    ImageProvider? provider;
    if (path != null) {
      final widest = _layout(aspect: 1000).rect.width;
      final ratio = MediaQuery.devicePixelRatioOf(context);
      final width = ((widest * ratio / 64).floor() * 64).clamp(64, 2048);
      provider = ResizeImage(FileImage(File(path)), width: width);
    }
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
  void didUpdateWidget(AlbumArtworkStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The previous cover's shape is kept until the next one is known, so
    // switching editions does not jump through a square.
    _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _offset.dispose();
    super.dispose();
  }

  void _follow(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      _offset.value = metrics.pixels;
    }
  }

  /// The dissolve for an immersive cover above the details: the page
  /// colour under the text is just enough for every text colour to keep
  /// 4.5:1 over this cover's lower edge, or, before the cover has been
  /// measured, the full page colour.
  AlbumHeroFade? _fade(AlbumCoverLayout layout, String? path) {
    if (!widget.immersive ||
        widget.wide ||
        path == null ||
        layout.composition == AlbumCoverComposition.framed) {
      return null;
    }
    final light = _lightPath == path ? _light : null;
    final coverage = light == null
        ? 1.0
        : albumScrimAlpha(
            ground: widget.ground,
            texts: widget.texts,
            tone: AlbumToneMap.identity,
            artwork: light.bottomExtremes,
            minimum: 4.6,
          );
    return AlbumHeroFade.resolve(layout, coverage);
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    final layout = _layout(aspect: path == null ? null : (_aspect ?? 1));
    final extension = widget.immersive && path != null;
    final reach = layout.rect.bottom + widget.viewport.height * 1.15;
    final fade = _fade(layout, path);
    return Stack(
      key: const ValueKey<String>('album-profile-stage'),
      children: [
        if (extension)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: reach,
            child: ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (context, offset, child) =>
                  Transform.translate(offset: Offset(0, -offset), child: child),
              child: AlbumArtworkExtension(
                path: path,
                cover: layout.rect,
                ground: widget.ground,
                tone: widget.tone,
                texts: widget.texts,
                onLight: (light) {
                  if (mounted && (_light != light || _lightPath != path)) {
                    setState(() {
                      _light = light;
                      _lightPath = path;
                    });
                  }
                  widget.onLight?.call(light);
                },
                // Ends inside the dissolve's solid overrun.
                dissolveAt: fade?.fadeEnd,
                // Beside the cover (wide screens) text starts under the
                // toolbar, so the scrim rises over the status bar and the
                // toolbar. Under the cover, it rises through the cover's
                // dissolving lower edge to full strength before the title.
                clearUntil: widget.wide
                    ? 0
                    : layout.rect.bottom - AlbumCoverArt.featherBottom,
                scrimRamp: widget.wide
                    ? widget.toolbarBottom
                    : AlbumCoverArt.featherBottom + AlbumCoverArt.titleGap - 4,
                fadeFrom: layout.rect.bottom + widget.viewport.height * 0.4,
                fadeTo: reach,
              ),
            ),
          ),
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            _follow(notification.metrics, notification.depth);
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              _follow(notification.metrics, notification.depth);
              return false;
            },
            child: widget.builder(context, layout, _provider, fade),
          ),
        ),
      ],
    );
  }
}

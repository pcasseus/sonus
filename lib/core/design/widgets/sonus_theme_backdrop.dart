import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../sonus_theme_definition.dart';
import '../sonus_theme_treatment.dart';
import '../sonus_tokens.dart';

/// The page backdrop of an Expression theme (B3 S3): the background colour,
/// the theme's atmosphere, texture and lighting, and its optional
/// decorative motion, behind [child].
///
/// Drawn only for themes with an explicit Expression treatment
/// ([SonusThemeTreatment.expressive]); for every other theme it returns
/// [child] untouched, so nothing they draw changes. Every page route gets
/// one through the theme's page transitions (pages are transparent under
/// these themes), so artwork-owned pages (Now Playing, Artist and Album
/// profiles) and Homecoming, which paint their own backgrounds, keep them.
///
/// Atmosphere and lighting are already removed from the treatment under
/// High contrast, low effects and Decoration off; motion is removed under
/// Reduce motion and low effects, and pauses while the app is in the
/// background.
class SonusThemeBackdrop extends StatelessWidget {
  const SonusThemeBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final treatment = theme.extension<SonusThemeTreatment>();
    final colors = theme.extension<SonusColors>();
    if (treatment == null || colors == null || !treatment.expressive) {
      return child;
    }
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: RepaintBoundary(
                key: const ValueKey<String>('sonus-theme-backdrop'),
                child: _BackdropLayers(treatment: treatment, colors: colors),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _BackdropLayers extends StatefulWidget {
  const _BackdropLayers({required this.treatment, required this.colors});

  final SonusThemeTreatment treatment;
  final SonusColors colors;

  @override
  State<_BackdropLayers> createState() => _BackdropLayersState();
}

class _BackdropLayersState extends State<_BackdropLayers>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// The motion phase, 0 to 1 over one cycle.
  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  Ticker? _ticker;
  Duration _lastFrame = Duration.zero;
  bool _resumed = true;

  /// Decorative motion never draws faster than 30 frames a second.
  static const Duration frameInterval = Duration(microseconds: 33334);

  SonusDecorativeMotion get _motion => widget.treatment.decorativeMotion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _BackdropLayers oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  void _syncTicker() {
    final run = _motion != SonusDecorativeMotion.none && _resumed;
    if (run) {
      _ticker ??= createTicker(_tick);
      if (!_ticker!.isActive) {
        _lastFrame = Duration.zero;
        _ticker!.start();
      }
    } else {
      _ticker?.stop();
    }
  }

  void _tick(Duration elapsed) {
    if (elapsed - _lastFrame < frameInterval) return;
    _lastFrame = elapsed;
    final cycle = switch (_motion) {
      SonusDecorativeMotion.beatPulse => 2400,
      SonusDecorativeMotion.highlightShimmer => 6000,
      SonusDecorativeMotion.atmosphereDrift => 24000,
      SonusDecorativeMotion.none => 1,
    };
    _phase.value = (elapsed.inMilliseconds % cycle) / cycle;
  }

  @visibleForTesting
  bool get isAnimating => _ticker?.isActive ?? false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: SonusBackdropPainter(
        treatment: widget.treatment,
        colors: widget.colors,
        topInset: MediaQuery.maybePaddingOf(context)?.top ?? 0,
        phase: _phase,
      ),
      size: Size.infinite,
    );
  }
}

/// Paints one Expression backdrop: background, atmosphere, texture and
/// lighting, with the motion [phase] applied. Deterministic: the same size
/// and phase always paint the same picture.
class SonusBackdropPainter extends CustomPainter {
  SonusBackdropPainter({
    required this.treatment,
    required this.colors,
    this.topInset = 0,
    ValueNotifier<double>? phase,
  }) : _phase = phase,
       super(repaint: phase);

  final SonusThemeTreatment treatment;
  final SonusColors colors;

  /// The top system inset (status bar), where edge decorations sit.
  final double topInset;
  final ValueNotifier<double>? _phase;

  double get phase => _phase?.value ?? 0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(rect)
      ..drawRect(rect, Paint()..color = colors.background);
    _atmosphere(canvas, rect);
    _texture(canvas, size);
    _lighting(canvas, rect);
    if (treatment.decorativeMotion == SonusDecorativeMotion.highlightShimmer) {
      _shimmer(canvas, rect);
    }
    canvas.restore();
  }

  void _radial(
    Canvas canvas,
    Rect rect,
    Alignment center,
    double radius,
    Color colour,
    double alpha,
  ) {
    if (alpha <= 0) return;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: center,
          radius: radius,
          colors: [
            colour.withValues(alpha: alpha),
            colour.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  void _atmosphere(Canvas canvas, Rect rect) {
    final atmosphere = treatment.atmosphere;
    if (atmosphere == null) return;
    var primary = const Alignment(-0.5, -1.0);
    var secondary = const Alignment(1.0, 0.35);
    if (treatment.decorativeMotion == SonusDecorativeMotion.atmosphereDrift) {
      final a = phase * 2 * math.pi;
      primary += Alignment(0.25 * math.sin(a), 0.08 * math.cos(a));
      secondary += Alignment(-0.2 * math.cos(a), 0.12 * math.sin(a));
    }
    _radial(canvas, rect, primary, 1.5, atmosphere.primary, 0.85);
    if (atmosphere.secondary != colors.background) {
      _radial(canvas, rect, secondary, 1.2, atmosphere.secondary, 0.85);
    }
  }

  void _lighting(Canvas canvas, Rect rect) {
    var pulse = 1.0;
    if (treatment.decorativeMotion == SonusDecorativeMotion.beatPulse) {
      pulse = 0.75 + 0.25 * math.sin(phase * 2 * math.pi).abs();
    }
    final primary = colors.accentPrimary;
    final secondary = colors.accentSecondary;
    switch (treatment.lighting) {
      case SonusLighting.none:
        break;
      case SonusLighting.topGlow:
        _radial(
          canvas,
          rect,
          const Alignment(0, -1.2),
          0.9,
          primary,
          0.22 * pulse,
        );
      case SonusLighting.spotlight:
        _radial(
          canvas,
          rect,
          const Alignment(0.3, -0.9),
          0.75,
          Colors.white,
          0.10 * pulse,
        );
      case SonusLighting.vignette:
        canvas.drawRect(
          rect,
          Paint()
            ..shader = const RadialGradient(
              radius: 0.95,
              colors: [Color(0x00000000), Color(0x73000000)],
            ).createShader(rect),
        );
      case SonusLighting.neonBloom:
        _radial(
          canvas,
          rect,
          const Alignment(-0.9, -0.75),
          0.9,
          primary,
          0.20 * pulse,
        );
        _radial(
          canvas,
          rect,
          const Alignment(0.95, 0.6),
          0.8,
          secondary,
          0.16 * pulse,
        );
      case SonusLighting.sunset:
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                secondary.withValues(alpha: 0.20 * pulse),
                primary.withValues(alpha: 0.07 * pulse),
                primary.withValues(alpha: 0),
              ],
              stops: const [0, 0.3, 0.6],
            ).createShader(rect),
        );
      case SonusLighting.rimLight:
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.08 * pulse),
                Colors.white.withValues(alpha: 0),
              ],
              stops: const [0, 0.12],
            ).createShader(rect),
        );
    }
  }

  void _texture(Canvas canvas, Size size) {
    final strength = treatment.textureStrength;
    if (strength <= 0) return;
    final ink = colors.textPrimary.withValues(alpha: strength);
    final paint = Paint()..color = ink;
    final random = math.Random(48);
    switch (treatment.texture) {
      case SonusTextureKind.none:
        break;
      case SonusTextureKind.grain:
        final count = math.min(900, (size.width * size.height / 300).round());
        for (var i = 0; i < count; i++) {
          canvas.drawCircle(
            Offset(
              random.nextDouble() * size.width,
              random.nextDouble() * size.height,
            ),
            0.6 + random.nextDouble() * 0.6,
            paint,
          );
        }
      case SonusTextureKind.paperFibre:
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..strokeCap = StrokeCap.round;
        final count = math.min(420, (size.width * size.height / 700).round());
        for (var i = 0; i < count; i++) {
          final start = Offset(
            random.nextDouble() * size.width,
            random.nextDouble() * size.height,
          );
          final angle = random.nextDouble() * math.pi;
          final length = 4 + random.nextDouble() * 9;
          canvas.drawLine(
            start,
            start + Offset(math.cos(angle) * length, math.sin(angle) * length),
            paint,
          );
        }
      case SonusTextureKind.scanlines:
        paint.strokeWidth = 1;
        for (var y = 0.5; y < size.height; y += 3) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
      case SonusTextureKind.grid:
        paint.strokeWidth = 0.6;
        for (var x = 0.0; x < size.width; x += 24) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        }
        for (var y = 0.0; y < size.height; y += 24) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
      case SonusTextureKind.halftone:
        for (var y = 6.0; y < size.height; y += 12) {
          final fade = 1 - (y / size.height);
          for (var x = (y ~/ 12).isEven ? 6.0 : 12.0; x < size.width; x += 12) {
            canvas.drawCircle(Offset(x, y), 0.4 + 1.4 * fade, paint);
          }
        }
      case SonusTextureKind.starfield:
        final count = math.min(160, (size.width * size.height / 2600).round());
        for (var i = 0; i < count; i++) {
          final y = math.pow(random.nextDouble(), 1.6) * size.height * 0.75;
          final star = Paint()
            ..color = colors.textPrimary.withValues(
              alpha: (strength * (2 + random.nextDouble() * 6)).clamp(0, 0.6),
            );
          canvas.drawCircle(
            Offset(random.nextDouble() * size.width, y.toDouble()),
            0.5 + random.nextDouble() * 1.1,
            star,
          );
        }
      case SonusTextureKind.brushed:
        paint.strokeWidth = 0.5;
        for (var i = 0; i < size.height / 2; i++) {
          final y = random.nextDouble() * size.height;
          final x = random.nextDouble() * size.width;
          canvas.drawLine(
            Offset(x, y),
            Offset(x + 20 + random.nextDouble() * 60, y),
            paint,
          );
        }
      case SonusTextureKind.tapeStripes:
        // Two cassette-label stripes inside the top system inset (under
        // the status bar), so they never cross a page title.
        final band = math.min(
          size.shortestSide * 0.035,
          math.max(3.0, topInset / 2.5),
        );
        final top = math.max(0.0, topInset - band * 2.5);
        final alpha = (strength * 4).clamp(0.0, 0.35);
        canvas
          ..drawRect(
            Rect.fromLTWH(0, top, size.width, band),
            Paint()..color = colors.accentSecondary.withValues(alpha: alpha),
          )
          ..drawRect(
            Rect.fromLTWH(0, top + band * 1.5, size.width, band),
            Paint()..color = colors.accentPrimary.withValues(alpha: alpha),
          );
    }
  }

  void _shimmer(Canvas canvas, Rect rect) {
    final x = -0.6 + phase * 2.2;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(x - 0.3, -1),
          end: Alignment(x + 0.3, 1),
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.05),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(SonusBackdropPainter oldDelegate) =>
      oldDelegate.treatment != treatment ||
      oldDelegate.colors != colors ||
      oldDelegate.topInset != topInset;
}

/// Gives every page route an Expression backdrop, then runs [inner]'s
/// transition, so pages slide and fade over opaque, themed backgrounds.
class SonusBackdropPageTransitionsBuilder extends PageTransitionsBuilder {
  const SonusBackdropPageTransitionsBuilder(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return inner.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      SonusThemeBackdrop(child: child),
    );
  }
}

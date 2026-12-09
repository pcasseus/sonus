import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// What the shell tells a root page it places below its floating controls
/// (EXPR-1.5-REFINEMENT): how far above the page's top the screen's top
/// edge is ([bleed]), and how far the page's content has scrolled under
/// the controls ([scrolled]).
///
/// The shell lays every root page but a full-bleed Home out below the
/// status bar and the controls' band, so the page's content never starts
/// under them. A page with a background of its own (the Library's artwork
/// atmosphere) paints it through [ShellPageBackground], which reaches up
/// by [bleed] to the top edge, so no strip of the shell's backdrop shows
/// behind the controls and there is no edge where the page begins.
class ShellPageFrame extends InheritedWidget {
  const ShellPageFrame({
    super.key,
    required this.bleed,
    required this.scrolled,
    required this.backgrounds,
    required super.child,
  });

  /// How far above the page's top the screen's top edge is.
  final double bleed;

  /// How far the page's content has scrolled under the controls: 0 at
  /// rest, 1 once it has passed them ([ShellTopDissolve]).
  final ValueListenable<double> scrolled;

  /// The [ShellPageBackground]s in the page: while there is one, the page
  /// dissolves only its content as it scrolls, never its background.
  final ShellPageBackgrounds backgrounds;

  /// The frame around [context]'s root page, or null outside one (a page
  /// pushed on its own, a full-bleed Home, the header chrome).
  static ShellPageFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellPageFrame>();

  @override
  bool updateShouldNotify(ShellPageFrame oldWidget) =>
      oldWidget.bleed != bleed ||
      oldWidget.scrolled != scrolled ||
      oldWidget.backgrounds != backgrounds;
}

/// Counts the [ShellPageBackground]s in one root page, and keeps the
/// colour its background ends with at the bottom ([bottom]).
class ShellPageBackgrounds extends ChangeNotifier {
  int _count = 0;
  Color? _bottom;

  /// Whether the page paints a background of its own.
  bool get any => _count > 0;

  /// The colour the page's own background ends with at its bottom edge,
  /// or null when it paints none. The area around the floating dock below
  /// the page takes it, so the page's atmosphere continues behind the
  /// dock with no band (EXPR-1.5-REFINEMENT); the dock itself keeps its
  /// own look.
  Color? get bottom => _bottom;

  bool _disposed = false;

  void _setBottom(Color? value) {
    // Handed over after a frame, by when the shell may have gone.
    if (_disposed || value == _bottom) return;
    _bottom = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _add() {
    _count++;
    if (_count == 1) notifyListeners();
  }

  void _remove() {
    _count--;
    if (_count == 0) notifyListeners();
  }
}

/// A root page's own [background] (an artwork atmosphere, say) behind its
/// [child], the page's content.
///
/// Inside a [ShellPageFrame] the background is laid out and painted from
/// the screen's top edge, behind the shell's floating controls, to the
/// page's bottom; the content keeps the page's own box, so nothing in it
/// moves. As the content scrolls under the controls it dissolves into the
/// background ([ShellTopDissolve]); the background itself never does.
/// Elsewhere this is just the background behind the content.
class ShellPageBackground extends StatefulWidget {
  const ShellPageBackground({
    super.key,
    required this.background,
    required this.child,
    this.bottomColor,
  });

  final Widget background;
  final Widget child;

  /// The colour [background] ends with at its bottom edge, for the area
  /// around the floating dock below the page ([ShellPageBackgrounds.bottom]).
  final Color? bottomColor;

  @override
  State<ShellPageBackground> createState() => _ShellPageBackgroundState();
}

class _ShellPageBackgroundState extends State<ShellPageBackground> {
  ShellPageBackgrounds? _counted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final backgrounds = ShellPageFrame.maybeOf(context)?.backgrounds;
    if (identical(backgrounds, _counted)) return;
    final previous = _counted;
    _counted = backgrounds?.._add();
    if (previous != null) {
      previous._remove();
      _publishBottom(previous, null);
    }
    _publishBottom(_counted, widget.bottomColor);
  }

  @override
  void didUpdateWidget(ShellPageBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bottomColor != widget.bottomColor) {
      _publishBottom(_counted, widget.bottomColor);
    }
  }

  @override
  void dispose() {
    final counted = _counted;
    _counted = null;
    counted?._remove();
    _publishBottom(counted, null);
    super.dispose();
  }

  /// Hands [color] to [backgrounds] after this frame: its listeners (the
  /// dock's area) rebuild, which must not happen while this page builds.
  static void _publishBottom(ShellPageBackgrounds? backgrounds, Color? color) {
    if (backgrounds == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      backgrounds._setBottom(color);
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final frame = ShellPageFrame.maybeOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        _Bleed(top: frame?.bleed ?? 0, child: widget.background),
        if (frame == null)
          widget.child
        else
          ValueListenableBuilder<double>(
            valueListenable: frame.scrolled,
            child: widget.child,
            builder: (context, amount, child) =>
                ShellTopDissolve(amount: amount, child: child),
          ),
      ],
    );
  }
}

/// Lays [child] out [top] dp taller than itself and paints it that much
/// higher, so it reaches above its own box.
class _Bleed extends SingleChildRenderObjectWidget {
  const _Bleed({required this.top, super.child});

  final double top;

  @override
  _RenderBleed createRenderObject(BuildContext context) => _RenderBleed(top);

  @override
  void updateRenderObject(BuildContext context, _RenderBleed renderObject) {
    renderObject.top = top;
  }
}

class _RenderBleed extends RenderProxyBox {
  _RenderBleed(this._top);

  double _top;
  set top(double value) {
    if (value == _top) return;
    _top = value;
    markNeedsLayout();
  }

  Offset get _shift => Offset(0, -_top);

  @override
  void performLayout() {
    final child = this.child;
    size = constraints.biggest;
    child?.layout(BoxConstraints.tight(Size(size.width, size.height + _top)));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset + _shift);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: _shift,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(_shift.dx, _shift.dy, 0, 1);
  }

  @override
  Rect get paintBounds => Rect.fromLTRB(0, -_top, size.width, size.height);
}

/// EXPR-1.5-REFINEMENT: a scrolled page's content dissolves over its top
/// [fade] dp, an alpha fade, so whatever is behind it (the theme's
/// backdrop, or the page's own [ShellPageBackground]) shows through
/// unchanged: no colour is painted over the content and there is no edge.
/// [amount] is how far the page has scrolled under the top (0 at rest, 1
/// once it has passed the controls).
///
/// With [unless] and a [ShellPageBackground] in the page, the page is
/// painted unchanged: it dissolves its content itself, over its own
/// background.
///
/// Cost: at rest ([amount] 0) the page is painted directly, with no layer
/// of its own; the widget stays in the tree, so starting to scroll never
/// rebuilds the page. Once scrolled, the page is painted into one shader
/// mask layer (an offscreen pass the page's size, masked by one gradient
/// rectangle) on each frame that repaints it.
class ShellTopDissolve extends SingleChildRenderObjectWidget {
  const ShellTopDissolve({
    super.key,
    required this.amount,
    this.unless,
    super.child,
  });

  /// How far the dissolve runs into the page.
  static const double fade = 48;

  final double amount;
  final ShellPageBackgrounds? unless;

  @override
  RenderShellTopDissolve createRenderObject(BuildContext context) =>
      RenderShellTopDissolve(amount, unless);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderShellTopDissolve renderObject,
  ) {
    renderObject
      ..amount = amount
      ..unless = unless;
  }
}

class RenderShellTopDissolve extends RenderProxyBox {
  RenderShellTopDissolve(this._amount, this._unless);

  double _amount;

  /// How far the page has scrolled under the top, 0–1.
  double get amount => _amount;
  set amount(double value) {
    if (value == _amount) return;
    final masked = _masks;
    _amount = value;
    _changed(masked);
  }

  ShellPageBackgrounds? _unless;
  set unless(ShellPageBackgrounds? value) {
    if (identical(value, _unless)) return;
    final masked = _masks;
    if (attached) _unless?.removeListener(_backgroundsChanged);
    _unless = value;
    if (attached) _unless?.addListener(_backgroundsChanged);
    _changed(masked);
  }

  bool _lastMasks = false;

  void _backgroundsChanged() {
    _changed(_lastMasks);
    // A page's background leaves when the tree is finalised, after this
    // frame has painted and while no new frame can be requested the usual
    // way: ask for the next one, so the page is masked again at once.
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.scheduleFrame();
    }
  }

  void _changed(bool masked) {
    if (_masks != masked) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  bool get _masks => _amount > 0 && !(_unless?.any ?? false);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _unless?.addListener(_backgroundsChanged);
  }

  @override
  void detach() {
    _unless?.removeListener(_backgroundsChanged);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _masks;

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  /// The mask: clear over the first third, so a row cut at the edge is gone
  /// rather than faintly legible (on the device a large bold figure at a
  /// few percent still showed a hard cut at the edge), then opaque from
  /// [ShellTopDissolve.fade].
  Shader _shader(Size size) {
    final end = size.height <= 0
        ? 1.0
        : (ShellTopDissolve.fade / size.height).clamp(0.0, 1.0);
    Color keep(double alpha) =>
        const Color(0xFFFFFFFF).withValues(alpha: 1 - _amount * alpha);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [keep(1), keep(1), keep(0.5), keep(0)],
      stops: [0, end * 0.35, end * 0.7, end],
    ).createShader(Offset.zero & size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    _lastMasks = _masks;
    if (child == null || !_masks) {
      layer = null;
      if (child != null) context.paintChild(child, offset);
      return;
    }
    layer ??= ShaderMaskLayer();
    layer!
      ..shader = _shader(size)
      ..maskRect = offset & size
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(layer!, super.paint, offset);
  }
}

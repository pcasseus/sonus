import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays out Import Review's pager: Previous, the position and Next.
///
/// Each button is measured at its natural one-line width, so a label never
/// wraps (device QA 2026-12-09: "Previous" broke onto a second line on a
/// 384 dp screen with Bold text). The first arrangement that fits is used:
///
/// 1. One row: Previous, the position, Next; the buttons share the space
///    left by the position equally.
/// 2. The position above; Previous and Next below at equal widths.
/// 3. The position above; Previous and Next below at their own widths,
///    sharing what is left over.
/// 4. The position above; Previous, then Next, each the full width.
///
/// [stacked] skips the single row (the page's narrow-screen and large-text
/// rule). The position keeps [positionWidth] when that is wider than its
/// text, so changing songs never resizes the buttons or switches the
/// arrangement while the queue length stays the same.
class ImportReviewPagerLayout extends MultiChildRenderObjectWidget {
  ImportReviewPagerLayout({
    super.key,
    required Widget previous,
    required Widget position,
    required Widget next,
    this.positionWidth = 0,
    this.stacked = false,
    this.gap = 8,
    this.stackedGap = 12,
    this.runGap = 8,
  }) : super(children: [previous, position, next]);

  /// The width the position reserves (its widest text for this queue).
  final double positionWidth;

  /// Never put everything in one row.
  final bool stacked;

  /// Between each button and the position in the single row.
  final double gap;

  /// Between Previous and Next when they sit side by side under the
  /// position.
  final double stackedGap;

  /// Between the rows when stacked.
  final double runGap;

  @override
  RenderImportReviewPager createRenderObject(BuildContext context) =>
      RenderImportReviewPager(
        positionWidth: positionWidth,
        stacked: stacked,
        gap: gap,
        stackedGap: stackedGap,
        runGap: runGap,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderImportReviewPager renderObject,
  ) {
    renderObject
      ..positionWidth = positionWidth
      ..stacked = stacked
      ..gap = gap
      ..stackedGap = stackedGap
      ..runGap = runGap;
  }
}

/// The arrangement [RenderImportReviewPager] chose at its last layout.
enum ImportReviewPagerArrangement { row, stackedEqual, stackedNatural, column }

class _PagerParentData extends ContainerBoxParentData<RenderBox> {}

typedef _ChildSizer = Size Function(RenderBox child, BoxConstraints c);

class RenderImportReviewPager extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PagerParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PagerParentData> {
  RenderImportReviewPager({
    required double positionWidth,
    required bool stacked,
    required double gap,
    required double stackedGap,
    required double runGap,
  }) {
    _positionWidth = positionWidth;
    _stacked = stacked;
    _gap = gap;
    _stackedGap = stackedGap;
    _runGap = runGap;
  }

  late double _positionWidth;
  set positionWidth(double value) {
    if (value == _positionWidth) return;
    _positionWidth = value;
    markNeedsLayout();
  }

  late bool _stacked;
  set stacked(bool value) {
    if (value == _stacked) return;
    _stacked = value;
    markNeedsLayout();
  }

  late double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  late double _stackedGap;
  set stackedGap(double value) {
    if (value == _stackedGap) return;
    _stackedGap = value;
    markNeedsLayout();
  }

  late double _runGap;
  set runGap(double value) {
    if (value == _runGap) return;
    _runGap = value;
    markNeedsLayout();
  }

  /// The arrangement of the last layout (for tests and evidence).
  ImportReviewPagerArrangement get arrangement => _arrangement;
  ImportReviewPagerArrangement _arrangement = ImportReviewPagerArrangement.row;

  RenderBox get _previous => firstChild!;
  RenderBox get _position => childAfter(firstChild!)!;
  RenderBox get _next => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PagerParentData) {
      child.parentData = _PagerParentData();
    }
  }

  double _natural(RenderBox child) =>
      child.getMaxIntrinsicWidth(double.infinity);

  double get _positionSlot => math.max(_positionWidth, _natural(_position));

  ImportReviewPagerArrangement _arrange(double width) {
    final previous = _natural(_previous);
    final next = _natural(_next);
    final widest = math.max(previous, next);
    if (!_stacked) {
      final share = (width - _positionSlot - 2 * _gap) / 2;
      if (share >= widest) return ImportReviewPagerArrangement.row;
    }
    if ((width - _stackedGap) / 2 >= widest) {
      return ImportReviewPagerArrangement.stackedEqual;
    }
    if (previous + next + _stackedGap <= width) {
      return ImportReviewPagerArrangement.stackedNatural;
    }
    return ImportReviewPagerArrangement.column;
  }

  /// Lays out (or dry-lays out) the children; returns the size and, when
  /// [place] is set, the offset of each child.
  Size _layout(
    BoxConstraints constraints,
    _ChildSizer size, {
    void Function(RenderBox child, Offset offset)? place,
  }) {
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : constraints.constrainWidth(computeMaxIntrinsicWidth(double.infinity));
    final arrangement = _arrange(width);
    if (place != null) _arrangement = arrangement;

    BoxConstraints tight(double w) => BoxConstraints.tightFor(width: w);

    switch (arrangement) {
      case ImportReviewPagerArrangement.row:
        final slot = _positionSlot;
        final share = (width - slot - 2 * _gap) / 2;
        final previous = size(_previous, tight(share));
        final position = size(_position, tight(slot));
        final next = size(_next, tight(share));
        final height = math.max(
          previous.height,
          math.max(position.height, next.height),
        );
        place?.call(_previous, Offset(0, (height - previous.height) / 2));
        place?.call(
          _position,
          Offset(share + _gap, (height - position.height) / 2),
        );
        place?.call(_next, Offset(width - share, (height - next.height) / 2));
        return constraints.constrain(Size(width, height));
      case ImportReviewPagerArrangement.stackedEqual:
      case ImportReviewPagerArrangement.stackedNatural:
        final position = size(_position, tight(width));
        final double previousWidth;
        final double nextWidth;
        if (arrangement == ImportReviewPagerArrangement.stackedEqual) {
          previousWidth = (width - _stackedGap) / 2;
          nextWidth = previousWidth;
        } else {
          final previous = _natural(_previous);
          final next = _natural(_next);
          final spare = (width - previous - next - _stackedGap) / 2;
          previousWidth = previous + spare;
          nextWidth = next + spare;
        }
        final previous = size(_previous, tight(previousWidth));
        final next = size(_next, tight(nextWidth));
        final rowTop = position.height + _runGap;
        final rowHeight = math.max(previous.height, next.height);
        place?.call(_position, Offset.zero);
        place?.call(
          _previous,
          Offset(0, rowTop + (rowHeight - previous.height) / 2),
        );
        place?.call(
          _next,
          Offset(width - nextWidth, rowTop + (rowHeight - next.height) / 2),
        );
        return constraints.constrain(Size(width, rowTop + rowHeight));
      case ImportReviewPagerArrangement.column:
        final position = size(_position, tight(width));
        final previous = size(_previous, tight(width));
        final next = size(_next, tight(width));
        final previousTop = position.height + _runGap;
        final nextTop = previousTop + previous.height + _runGap;
        place?.call(_position, Offset.zero);
        place?.call(_previous, Offset(0, previousTop));
        place?.call(_next, Offset(0, nextTop));
        return constraints.constrain(Size(width, nextTop + next.height));
    }
  }

  @override
  void performLayout() {
    size = _layout(
      constraints,
      (child, c) {
        child.layout(c, parentUsesSize: true);
        return child.size;
      },
      place: (child, offset) {
        (child.parentData! as _PagerParentData).offset = offset;
      },
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _layout(constraints, (child, c) => child.getDryLayout(c));

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _natural(_position),
    math.max(_natural(_previous), _natural(_next)),
  );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _natural(_previous) + _positionSlot + _natural(_next) + 2 * _gap;

  @override
  double computeMinIntrinsicHeight(double width) => _layout(
    BoxConstraints.tightFor(width: width),
    (child, c) => child.getDryLayout(c),
  ).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

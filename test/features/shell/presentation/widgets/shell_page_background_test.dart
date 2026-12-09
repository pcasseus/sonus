// EXPR-1.5-REFINEMENT: a root page's own background reaches up behind the
// shell's floating controls (ShellPageFrame.bleed) while its content keeps
// the page's box; once scrolled, only the content dissolves, over that
// background, never the background itself.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_page_background.dart';

const ValueKey<String> _background = ValueKey<String>('background');
const ValueKey<String> _content = ValueKey<String>('content');
const ValueKey<String> _outer = ValueKey<String>('outer');

/// A 400 dp screen; the page's box starts [top] dp down, as the shell
/// places a root page below its controls.
Widget _app({
  required double top,
  ShellPageBackgrounds? backgrounds,
  ValueListenable<double>? scrolled,
  bool withBackground = true,
}) {
  final page = withBackground
      ? const ShellPageBackground(
          background: ColoredBox(key: _background, color: Color(0xFF223344)),
          child: SizedBox.expand(key: _content),
        )
      : const SizedBox.expand(key: _content);
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Padding(
      padding: EdgeInsets.only(top: top),
      child: backgrounds == null
          ? page
          : ShellPageFrame(
              bleed: top,
              scrolled: scrolled!,
              backgrounds: backgrounds,
              child: ValueListenableBuilder<double>(
                valueListenable: scrolled,
                child: page,
                builder: (context, amount, page) => ShellTopDissolve(
                  key: _outer,
                  amount: amount,
                  unless: backgrounds,
                  child: page,
                ),
              ),
            ),
    ),
  );
}

ShaderMaskLayer? _mask(WidgetTester tester, Finder finder) {
  final layer = tester.renderObject(finder).debugLayer;
  return layer is ShaderMaskLayer ? layer : null;
}

Finder _inner() => find.descendant(
  of: find.byType(ShellPageBackground),
  matching: find.byType(ShellTopDissolve),
);

void main() {
  testWidgets('outside a shell frame the background is the page\'s own box', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(300, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(top: 92));

    expect(
      tester.getRect(find.byKey(_background)),
      const Rect.fromLTRB(0, 92, 300, 400),
    );
    expect(
      tester.getRect(find.byKey(_content)),
      const Rect.fromLTRB(0, 92, 300, 400),
    );
    expect(find.byType(ShellTopDissolve), findsNothing);
  });

  testWidgets('in a shell frame the background reaches the top edge; the '
      'content stays in the page\'s box', (tester) async {
    await tester.binding.setSurfaceSize(const Size(300, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backgrounds = ShellPageBackgrounds();
    addTearDown(backgrounds.dispose);
    final scrolled = ValueNotifier<double>(0);
    addTearDown(scrolled.dispose);
    await tester.pumpWidget(
      _app(top: 92, backgrounds: backgrounds, scrolled: scrolled),
    );

    expect(
      tester.getRect(find.byKey(_background)),
      const Rect.fromLTRB(0, 0, 300, 400),
    );
    expect(
      tester.getRect(find.byKey(_content)),
      const Rect.fromLTRB(0, 92, 300, 400),
    );
    expect(backgrounds.any, isTrue);
  });

  testWidgets('scrolled: the content dissolves over the background; the '
      'page as a whole, background and all, does not', (tester) async {
    await tester.binding.setSurfaceSize(const Size(300, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backgrounds = ShellPageBackgrounds();
    addTearDown(backgrounds.dispose);
    final scrolled = ValueNotifier<double>(0);
    addTearDown(scrolled.dispose);
    await tester.pumpWidget(
      _app(top: 92, backgrounds: backgrounds, scrolled: scrolled),
    );
    expect(_mask(tester, find.byKey(_outer)), isNull);
    expect(_mask(tester, _inner()), isNull);

    scrolled.value = 1;
    await tester.pump();
    expect(_mask(tester, find.byKey(_outer)), isNull);
    final mask = _mask(tester, _inner())!;
    expect(mask.blendMode, BlendMode.dstIn);
    // Over the content's box, from the page's top.
    expect(mask.maskRect, const Rect.fromLTRB(0, 92, 300, 400));
  });

  testWidgets('a page without a background of its own dissolves as a whole', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(300, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backgrounds = ShellPageBackgrounds();
    addTearDown(backgrounds.dispose);
    final scrolled = ValueNotifier<double>(1);
    addTearDown(scrolled.dispose);
    await tester.pumpWidget(
      _app(top: 92, backgrounds: backgrounds, scrolled: scrolled),
    );
    expect(_mask(tester, find.byKey(_outer)), isNull);

    // The background goes (the page now shows something else): the page
    // dissolves as a whole again.
    await tester.pumpWidget(
      _app(
        top: 92,
        backgrounds: backgrounds,
        scrolled: scrolled,
        withBackground: false,
      ),
    );
    expect(backgrounds.any, isFalse);
    // The background leaves the tree once the frame is drawn; the page is
    // masked from the frame that follows, which is asked for.
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(_mask(tester, find.byKey(_outer)), isNotNull);
  });
}

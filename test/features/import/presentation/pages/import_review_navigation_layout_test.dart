// Import Review's pager (Previous, "Song X of Y", Next) keeps every label
// on one line (device QA 2026-12-09, shot 82: "Previous" wrapped its final
// letter on the S26 Ultra with Y2K Replay, Editorial and Bold text). Real
// faces, the device's appearance, 354 songs in review, at 320, 360 and 384
// wide, text 1.0, 1.3 and 2.0, with Bold text on and off.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/import/presentation/pages/import_review_page.dart';
import 'package:sonus_next/features/import/presentation/widgets/import_review_pager_layout.dart';

import '../../../../support/bundled_fonts.dart';
import '../../../../support/device_layout.dart';
import '../../support/import_review_navigation_fixture.dart';

final _previous = find.byKey(
  const ValueKey<String>('import-review-previous-button'),
);
final _next = find.byKey(const ValueKey<String>('import-review-next-button'));
final _position = find.byKey(const ValueKey<String>('import-review-position'));

RenderParagraph _paragraph(WidgetTester tester, Finder text) =>
    tester.renderObject<RenderParagraph>(text);

/// Laid out at least as wide as its one-line width: nothing wraps.
void _expectOneLine(WidgetTester tester, Finder text, String reason) {
  final paragraph = _paragraph(tester, text);
  final oneLine = paragraph.getMaxIntrinsicWidth(double.infinity);
  expect(
    paragraph.size.width,
    greaterThanOrEqualTo(oneLine - 0.01),
    reason:
        '$reason: one line needs ${oneLine.toStringAsFixed(1)}, '
        'laid out at ${paragraph.size.width.toStringAsFixed(1)}',
  );
}

void main() {
  setUpAll(() async {
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  for (final width in const [320.0, 360.0, 384.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      for (final bold in const [false, true]) {
        final tag =
            '${width.toInt()}dp, text ${scale}x, '
            'bold ${bold ? 'on' : 'off'}';

        testWidgets('pager labels stay on one line, $tag', (tester) async {
          setDevice(tester, size: Size(width, 832), ratio: 2.8125);
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: deviceFaithfulTheme(deviceReviewSpec(boldText: bold)),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  boldText: bold,
                ),
                child: child!,
              ),
              home: ImportReviewPage(
                service: manySongsReviewService(),
                userId: null,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull, reason: tag);
          expect(find.text('Song 1 of 354'), findsOneWidget);

          _expectOneLine(
            tester,
            find.descendant(of: _previous, matching: find.text('Previous')),
            'Previous, $tag',
          );
          _expectOneLine(
            tester,
            find.descendant(of: _next, matching: find.text('Next')),
            'Next, $tag',
          );
          _expectOneLine(tester, _position, 'position, $tag');

          // Accessible targets, inside the page's margins.
          for (final button in [_previous, _next]) {
            final rect = tester.getRect(button);
            expect(rect.height, greaterThanOrEqualTo(48), reason: tag);
            expect(rect.width, greaterThanOrEqualTo(48), reason: tag);
            expect(rect.left, greaterThanOrEqualTo(16 - 0.01), reason: tag);
            expect(rect.right, lessThanOrEqualTo(width - 16 + 0.01));
          }

          // The owner's device case keeps the position between the buttons.
          final pager = tester.renderObject<RenderImportReviewPager>(
            find.byKey(const ValueKey<String>('import-review-pager')),
          );
          if (width == 384 && scale == 1.0 && bold) {
            expect(pager.arrangement, ImportReviewPagerArrangement.row);
          }

          // Previous comes before Next, and nothing overlaps.
          final previous = tester.getRect(_previous);
          final next = tester.getRect(_next);
          final position = tester.getRect(_position);
          expect(
            previous.right <= next.left || previous.bottom <= next.top,
            isTrue,
            reason: tag,
          );
          expect(previous.overlaps(position), isFalse, reason: tag);
          expect(next.overlaps(position), isFalse, reason: tag);
        });
      }
    }
  }
}

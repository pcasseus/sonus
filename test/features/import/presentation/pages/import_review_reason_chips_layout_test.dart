// Import Review's review-reason chips show their whole text (device QA
// 2026-12-09: at large text "Metadata guessed from file or folder" was cut
// off at the card's edge). Every reason label, including the title-only
// label left after a release confirmation, on the owner's appearance (Y2K
// Replay, Editorial typography) in real faces, at 320, 360 and 384 wide,
// text 1.0, 1.3 and 2.0, with Bold text on and off. A label that does not
// fit on one line wraps inside its chip; nothing is clipped, and each chip
// still reads its label.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/presentation/pages/import_review_page.dart';
import 'package:sonus_next/features/import/presentation/widgets/import_review_reason_label.dart';

import '../../../../support/bundled_fonts.dart';
import '../../../../support/device_layout.dart';
import '../../support/import_review_navigation_fixture.dart';

void main() {
  setUpAll(() async {
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  const reasons = ImportReviewReason.values;

  for (final width in const [320.0, 360.0, 384.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      for (final bold in const [false, true]) {
        final tag =
            '${width.toInt()}dp, text ${scale}x, '
            'bold ${bold ? 'on' : 'off'}';

        testWidgets('reason chips are never clipped, $tag', (tester) async {
          setDevice(tester, size: Size(width, 832), ratio: 2.8125);
          final handle = tester.ensureSemantics();

          for (final confirmed in const [false, true]) {
            await tester.pumpWidget(const SizedBox.shrink());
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
                  service: manySongsReviewService(
                    count: 3,
                    reasons: reasons,
                    artistAndAlbumConfirmed: confirmed,
                  ),
                  userId: null,
                ),
              ),
            );
            await tester.pumpAndSettle();
            final case_ = '$tag, ${confirmed ? 'confirmed' : 'unconfirmed'}';
            expect(tester.takeException(), isNull, reason: case_);

            final labels = [
              for (final reason in reasons)
                reason == ImportReviewReason.fallbackMetadata && confirmed
                    ? importReviewTitleGuessedLabel
                    : importReviewReasonLabel(reason),
            ];
            final card = tester.getRect(
              find.byKey(const ValueKey<String>('import-review-item-song-1')),
            );
            final chips = find.byType(Chip);
            expect(chips, findsNWidgets(labels.length), reason: case_);

            for (final label in labels) {
              final chip = find.ancestor(
                of: find.text(label),
                matching: find.byType(Chip),
              );
              expect(chip, findsOneWidget, reason: '$label, $case_');
              final why = '"$label", $case_';

              // The chip stays inside the card.
              final chipRect = tester.getRect(chip);
              expect(
                chipRect.left,
                greaterThanOrEqualTo(card.left),
                reason: why,
              );
              expect(
                chipRect.right,
                lessThanOrEqualTo(card.right + 0.01),
                reason: why,
              );

              // The whole label is laid out: at the width the chip gave
              // it, every line it needs fits inside the label's box (a
              // clipped label is cut to one line or to a shorter box).
              final paragraph = tester.renderObject<RenderParagraph>(
                find.descendant(of: chip, matching: find.text(label)),
              );
              expect(paragraph.didExceedMaxLines, isFalse, reason: why);
              final available = paragraph.constraints.maxWidth;
              final painter = TextPainter(
                text: paragraph.text,
                textDirection: TextDirection.ltr,
                textScaler: paragraph.textScaler,
              )..layout(maxWidth: available);
              expect(
                painter.width,
                lessThanOrEqualTo(paragraph.size.width + 0.01),
                reason: why,
              );
              expect(
                paragraph.size.height,
                greaterThanOrEqualTo(painter.height - 0.01),
                reason:
                    '$why: needs ${painter.height.toStringAsFixed(1)} tall '
                    'at ${available.toStringAsFixed(1)} wide, laid out '
                    '${paragraph.size.height.toStringAsFixed(1)}',
              );
              painter.dispose();
              final textRect = tester.getRect(
                find.descendant(of: chip, matching: find.text(label)),
              );
              expect(
                chipRect.inflate(0.01).contains(textRect.topLeft) &&
                    chipRect.inflate(0.01).contains(textRect.bottomRight),
                isTrue,
                reason: '$why: text $textRect outside chip $chipRect',
              );

              // Semantics unchanged: the chip reads its label.
              expect(
                tester.getSemantics(chip),
                isSemantics(label: label, isButton: false),
                reason: why,
              );
            }
          }
          handle.dispose();
        });
      }
    }
  }
}

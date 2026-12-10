// Render evidence for EXPR-1.5-ACCEPTANCE-CLOSURE (imports): "Mark release
// as reviewed" on the Import Review page. The real page and sheet with the
// in-memory fixture (one release with five songs in review, another with
// one), whose decisions are the real planner's. Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/import/presentation/pages/import_review_page.dart';

import '../features/import/support/release_review_fixture.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Widget _app({required double textScale}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: baselineTheme(const SonusAppearanceSpec()),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: ImportReviewPage(
      service: ReleaseReviewFixture().service(),
      userId: null,
    ),
  );
}

void main() {
  const devices = <(String, Size, double)>[
    ('s26', s26UltraSize, s26UltraRatio),
    ('360x780', Size(360, 780), 2),
  ];

  final markButton = find.byKey(
    const ValueKey<String>('import-review-mark-release-button'),
  );
  final sheet = find.byKey(
    const ValueKey<String>('import-release-review-sheet'),
  );

  for (final (device, size, ratio) in devices) {
    for (final scale in const [1.0, 2.0]) {
      final tag = '${device}_text${scale.toInt()}x';

      testWidgets('Import Review release action, $tag', (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await tester.pumpWidget(_app(textScale: scale));
        await tester.pumpAndSettle();
        await _shot(tester, 'review_${tag}_top');

        // The page with the release card and its action in view.
        final page = find
            .descendant(
              of: find.byKey(const ValueKey<String>('import-review-page')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(markButton, 120, scrollable: page);
        await tester.pumpAndSettle();
        await _shot(tester, 'review_${tag}_release_card');

        await tester.tap(markButton);
        await tester.pumpAndSettle();
        await _shot(tester, 'sheet_${tag}_open');

        final list = find
            .descendant(of: sheet, matching: find.byType(Scrollable))
            .first;

        // The titles switch on: the summary and the songs change. Brought
        // to the top of the list so the pinned buttons never cover it.
        final titles = find.byKey(
          const ValueKey<String>('import-release-review-titles'),
        );
        await tester.scrollUntilVisible(titles, 80, scrollable: list);
        await tester.ensureVisible(titles);
        await tester.pumpAndSettle();
        await tester.tap(titles);
        await tester.pumpAndSettle();
        await _shot(tester, 'sheet_${tag}_titles_on');
        await tester.tap(titles);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(titles).value,
          isFalse,
          reason: 'confirmed without titles below',
        );

        await tester.scrollUntilVisible(
          find.text('Songs in review on this release'),
          120,
          scrollable: list,
        );
        await tester.pumpAndSettle();
        await _shot(tester, 'sheet_${tag}_songs');

        await tester.scrollUntilVisible(
          find.text(
            "Only these songs' review status changes. No song details "
            'are edited, and other releases are not affected.',
          ),
          120,
          scrollable: list,
        );
        await tester.pumpAndSettle();
        await _shot(tester, 'sheet_${tag}_end');

        // Confirm (artist and album only).
        await tester.tap(
          find.byKey(const ValueKey<String>('import-release-review-confirm')),
        );
        await tester.pumpAndSettle();
        tester.state<ScrollableState>(page).position.jumpTo(0);
        await tester.pumpAndSettle();
        await _shot(tester, 'after_${tag}_top');

        await tester.scrollUntilVisible(markButton, 120, scrollable: page);
        await tester.pumpAndSettle();
        await _shot(tester, 'after_${tag}_release_card');
      });
    }
  }
}

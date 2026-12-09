// Render evidence for the 2026-12-09 refinement "import-review"
// (EXPR-1.5-REFINEMENT, owner-approved): Import Review's pager (Previous,
// "Song 1 of 354", Next) and its review-reason chips, on the owner's
// appearance (Y2K Replay, Editorial typography) in real faces, at the S26
// Ultra, 360 and 320 wide, text 1.0, 1.3 and 2.0, Bold text on and off, and
// High contrast; every reason label at 2.0; the "This release" card and the
// "Mark release as reviewed" sheet at 2.0; keyboard focus on the pager.
// Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden; asserts only that nothing overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/import/application/services/import_review_service.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/presentation/pages/import_review_page.dart';

import '../features/import/support/import_review_navigation_fixture.dart';
import '../features/import/support/release_review_fixture.dart';
import '../support/bundled_fonts.dart';
import '../support/device_layout.dart';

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

Widget _app(
  ImportReviewService service, {
  required double scale,
  required bool bold,
  bool highContrast = false,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: deviceFaithfulTheme(
    deviceReviewSpec(boldText: bold, highContrast: highContrast),
  ),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(scale), boldText: bold),
    child: child!,
  ),
  home: ImportReviewPage(service: service, userId: null),
);

final _page = find
    .descendant(
      of: find.byKey(const ValueKey<String>('import-review-page')),
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls the page so [target] sits 24 dp from the top.
Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 120, scrollable: _page);
  await tester.pumpAndSettle();
  final top = tester.getTopLeft(target).dy;
  final position = tester.state<ScrollableState>(_page).position;
  position.jumpTo(
    (position.pixels + top - 24).clamp(0.0, position.maxScrollExtent),
  );
  await tester.pumpAndSettle();
}

final _reasons = find.text('Why this needs review');

void main() {
  setUpAll(() async {
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  const devices = <(String, Size, double)>[
    ('s26', s26UltraSize, s26UltraRatio),
    ('360x780', Size(360, 780), 3.0),
    ('320x700', Size(320, 700), 3.0),
  ];

  // The device case: the pager and the guessed-metadata chip.
  for (final (device, size, ratio) in devices) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      for (final bold in const [true, false]) {
        final tag = '${device}__text${scale}__bold_${bold ? 'on' : 'off'}';
        testWidgets('Import Review, $tag', (tester) async {
          setDevice(tester, size: size, ratio: ratio);
          await tester.pumpWidget(
            _app(manySongsReviewService(), scale: scale, bold: bold),
          );
          await tester.pumpAndSettle();
          await _shot(tester, '${tag}__top');
          await _scrollTo(tester, _reasons);
          await _shot(tester, '${tag}__reasons');
        });
      }
    }
  }

  // High contrast.
  for (final scale in const [1.0, 2.0]) {
    testWidgets('Import Review, high contrast, text $scale', (tester) async {
      final (device, size, ratio) = devices.first;
      setDevice(tester, size: size, ratio: ratio);
      await tester.pumpWidget(
        _app(
          manySongsReviewService(),
          scale: scale,
          bold: true,
          highContrast: true,
        ),
      );
      await tester.pumpAndSettle();
      final tag = '${device}__text${scale}__high_contrast';
      await _shot(tester, '${tag}__top');
      await _scrollTo(tester, _reasons);
      await _shot(tester, '${tag}__reasons');
    });
  }

  // Every reason label at 2.0, before and after a release confirmation
  // (the guessed-metadata reason then names the title alone).
  for (final (device, size, ratio) in devices) {
    for (final confirmed in const [false, true]) {
      final tag =
          '${device}__text2.0__all_reasons'
          '${confirmed ? '__title_only' : ''}';
      testWidgets('Import Review, $tag', (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await tester.pumpWidget(
          _app(
            manySongsReviewService(
              count: 3,
              reasons: ImportReviewReason.values,
              artistAndAlbumConfirmed: confirmed,
            ),
            scale: 2.0,
            bold: true,
          ),
        );
        await tester.pumpAndSettle();
        await _scrollTo(tester, _reasons);
        await _shot(tester, '${tag}__1');
        final position = tester.state<ScrollableState>(_page).position;
        position.jumpTo(
          (position.pixels + size.height * 0.6).clamp(
            0.0,
            position.maxScrollExtent,
          ),
        );
        await tester.pumpAndSettle();
        await _shot(tester, '${tag}__2');
      });
    }
  }

  // "This release" and the release review sheet at 2.0.
  final markButton = find.byKey(
    const ValueKey<String>('import-review-mark-release-button'),
  );
  final sheet = find.byKey(
    const ValueKey<String>('import-release-review-sheet'),
  );
  for (final (device, size, ratio) in devices) {
    testWidgets('Import Review release, $device text 2.0', (tester) async {
      setDevice(tester, size: size, ratio: ratio);
      await tester.pumpWidget(
        _app(ReleaseReviewFixture().service(), scale: 2.0, bold: true),
      );
      await tester.pumpAndSettle();
      final tag = '${device}__text2.0__release';
      await _scrollTo(tester, _reasons);
      await _shot(tester, '${tag}__1_reasons');
      await _scrollTo(tester, find.text('This release'));
      await _shot(tester, '${tag}__2_card');

      await tester.scrollUntilVisible(markButton, 120, scrollable: _page);
      await tester.pumpAndSettle();
      await tester.tap(markButton);
      await tester.pumpAndSettle();
      await _shot(tester, '${tag}__3_sheet_open');

      final list = find
          .descendant(of: sheet, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.text('Songs in review on this release'),
        120,
        scrollable: list,
      );
      await tester.pumpAndSettle();
      await _shot(tester, '${tag}__4_sheet_songs');
      await tester.scrollUntilVisible(
        find.text(
          "Only these songs' review status changes. No song details "
          'are edited, and other releases are not affected.',
        ),
        120,
        scrollable: list,
      );
      await tester.pumpAndSettle();
      await _shot(tester, '${tag}__5_sheet_end');
    });
  }

  // Keyboard focus on the pager's Next (Previous is disabled on song 1).
  for (final (device, size, ratio) in devices.take(2)) {
    testWidgets('Import Review, keyboard focus, $device', (tester) async {
      setDevice(tester, size: size, ratio: ratio);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pumpWidget(
        _app(manySongsReviewService(), scale: 1.0, bold: true),
      );
      await tester.pumpAndSettle();
      final next = find.byKey(
        const ValueKey<String>('import-review-next-button'),
      );
      var reached = false;
      for (var i = 0; i < 8 && !reached; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final focused = FocusManager.instance.primaryFocus?.context;
        reached =
            focused != null &&
            find
                .ancestor(
                  of: find.byElementPredicate((e) => e == focused),
                  matching: next,
                )
                .evaluate()
                .isNotEmpty;
      }
      expect(reached, isTrue, reason: 'Tab reaches Next');
      await _shot(tester, '${device}__text1.0__bold_on__focus_next');
    });
  }
}

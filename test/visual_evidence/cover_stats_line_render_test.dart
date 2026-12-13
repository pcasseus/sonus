import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_cover_copy.dart';

import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../support/device_layout.dart' show realRobotoFamily;

/// Evidence for UI polish 2026-12-11: the Artist cover's streams and
/// listening time on one line on the S26, and on a line each on a narrow
/// screen at 2x text (scrolled to the facts). Writes PNGs only with
/// --dart-define=SONUS_EVIDENCE_OUT.
const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

void main() {
  final copy = MagazineCoverCopyBuilder.build(
    artistCover(streams: 124, listening: const Duration(hours: 8, minutes: 42)),
    issue: MagazineIssue(month: december),
  );

  Future<void> render(
    WidgetTester tester,
    String name, {
    required Size size,
    required double scale,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: realRobotoFamily),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Material(child: MagazineCoverView(copy: copy)),
          ),
        ),
      ),
    );
    final scroll = find.byType(SingleChildScrollView);
    if (scroll.evaluate().isNotEmpty) {
      await tester.drag(scroll, const Offset(0, -2000));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull, reason: name);
    if (_out.isEmpty) return;
    await tester.runAsync(() async {
      final image = await captureImage(
        tester.element(find.byType(MaterialApp)),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('one line on the S26, a line each when narrow at 2x', (
    tester,
  ) async {
    final line = copy.statsLine!;
    await render(
      tester,
      '10a_stats_line_s26',
      size: const Size(411, 891),
      scale: 1,
    );
    expect(find.text('124 streams · 8 hr 42 min listened'), findsOneWidget);

    await render(
      tester,
      '10b_stats_line_320_2x_fallback',
      size: const Size(320, 640),
      scale: 2,
    );
    expect(find.text(line.joined), findsNothing);
    for (final part in line.parts) {
      expect(find.text(part), findsOneWidget, reason: part);
    }
  });
}

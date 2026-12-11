// Renders the Trophy Case at the S26's size and density for review. With
// --dart-define=SONUS_EVIDENCE_OUT=<dir> each scene is written as a PNG;
// without it the scenes still have to render without an exception.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/intelligence/domain/listening_facts.dart';
import 'package:sonus_next/features/intelligence/domain/records/records_ledger.dart';
import 'package:sonus_next/features/intelligence/presentation/pages/records_ledger_page.dart';

import '../support/bundled_fonts.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/baseline_fonts.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp).first);
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

FinalizedChartWeek _week(DateTime start, List<(String, String, String)> rows) =>
    FinalizedChartWeek(
      weekStartUtc: start,
      weekEndUtc: start.add(const Duration(days: 7)),
      entries: [
        for (final (i, (id, title, artist)) in rows.indexed)
          FinalizedChartEntry(
            entityId: id,
            rank: i + 1,
            title: title,
            artistId: 'artist-$artist',
            artistName: artist,
          ),
      ],
    );

/// Fictional weeks: a run at No. 1, a tie, a 30-song career tie.
RecordsLedger _ledger() {
  final start = DateTime.utc(2026, 9, 6, 5);
  DateTime w(int i) => start.add(Duration(days: 7 * i));
  final fillers = [
    for (var i = 0; i < 30; i++) ('f$i', 'Synthetic Song $i', 'Filler Band'),
  ];
  const a = ('a', 'Glasshouse Summer', 'Nova Reyes');
  const b = ('b', 'Paper Planes at Midnight', 'The Lanterns');
  const c = ('c', 'Undertow', 'Kai Morrow');
  return RecordsLedgerBuilder().build(
    songWeeks: [
      _week(w(0), [a, b, ...fillers]),
      _week(w(1), [a, b, c, ...fillers]),
      _week(w(2), [a, c, b, ...fillers]),
      _week(w(3), [b, a, c, ...fillers]),
      _week(w(4), [c, a, b, ...fillers]),
    ],
    albumWeeks: [
      for (var i = 0; i < 4; i++)
        _week(w(i), [
          ('al1', 'Northern Lights', 'Nova Reyes'),
          ('al2', 'Lantern Hours', 'The Lanterns'),
          if (i > 1) ('al3', 'Low Tide', 'Kai Morrow'),
        ]),
    ],
  );
}

void main() {
  setUpAll(() async {
    await loadBaselineFonts();
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  for (final (name, spec, scale) in [
    ('default', const SonusAppearanceSpec(), 1.0),
    (
      'daylight',
      const SonusAppearanceSpec(themeId: SonusThemeId.daylight),
      1.0,
    ),
    ('large_text', const SonusAppearanceSpec(), 1.6),
  ]) {
    testWidgets('Trophy Case, $name', (tester) async {
      final ledger = _ledger();
      tester.view.physicalSize = s26UltraSize * s26UltraRatio;
      tester.view.devicePixelRatio = s26UltraRatio;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: withRealRoboto(baselineTheme(spec)),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: RecordsLedgerPage(
            load: () async => ledger,
            artwork: (_, _) => null,
          ),
        ),
      );
      await settle(tester);
      await _shot(tester, 'trophy_${name}_1_artists');

      final list = find.byType(Scrollable).first;
      await tester.drag(list, const Offset(0, -560));
      await settle(tester);
      await _shot(tester, 'trophy_${name}_2_artists_scrolled');

      await tester.drag(list, const Offset(0, 4000));
      await settle(tester);
      await tester.tap(find.text('Songs'));
      await settle(tester);
      await _shot(tester, 'trophy_${name}_3_songs');

      await tester.drag(list, const Offset(0, -6000));
      await settle(tester);
      await _shot(tester, 'trophy_${name}_4_watch');

      await tester.drag(list, const Offset(0, 6000));
      await settle(tester);
      final record = find.byKey(const ValueKey('trophy-songWeeksAtNumberOne'));
      await tester.ensureVisible(record);
      await settle(tester);
      await tester.tap(record);
      await settle(tester);
      await _shot(tester, 'trophy_${name}_5_detail');

      await tester.drag(find.byType(Scrollable).last, const Offset(0, -700));
      await settle(tester);
      await _shot(tester, 'trophy_${name}_6_detail_scrolled');
    });
  }
}

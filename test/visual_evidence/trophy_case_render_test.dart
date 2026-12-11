// Renders the Trophy Case at the S26's size and density for review. With
// --dart-define=SONUS_EVIDENCE_OUT=<dir> each scene is written as a PNG;
// without it the scenes still have to render without an exception.
//
// Fictional chart weeks: a two-artist tie (Most No. 1 songs), a three-artist
// tie (Most charting albums), a 33-song tie (Longest chart career). Each
// artist has their own synthetic portrait, so a mixed-up picture shows.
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

const _nova = 'Nova Reyes';
const _lanterns = 'The Lanterns';
const _kai = 'Kai Morrow';

RecordsLedger _ledger() {
  final start = DateTime.utc(2026, 9, 6, 5);
  DateTime w(int i) => start.add(Duration(days: 7 * i));
  final fillers = [
    for (var i = 0; i < 30; i++) ('f$i', 'Synthetic Song $i', 'Filler Band'),
  ];
  const a = ('a', 'Glasshouse Summer', _nova);
  const b = ('b', 'Paper Planes at Midnight', _lanterns);
  const c = ('c', 'Undertow', _kai);
  final albums = [
    ('n1', 'Northern Lights', _nova),
    ('l1', 'Lantern Hours', _lanterns),
    ('k1', 'Low Tide', _kai),
    ('n2', 'Afterglow', _nova),
    ('l2', 'Paper Moons', _lanterns),
    ('k2', 'High Water', _kai),
  ];
  return RecordsLedgerBuilder().build(
    songWeeks: [
      _week(w(0), [a, b, c, ...fillers]),
      _week(w(1), [a, c, b, ...fillers]),
      _week(w(2), [b, a, c, ...fillers]),
      _week(w(3), [b, c, a, ...fillers]),
      _week(w(4), [a, b, c, ...fillers]),
    ],
    albumWeeks: [
      _week(w(0), albums.sublist(0, 3)),
      _week(w(1), albums),
      _week(w(2), albums),
      _week(w(3), albums),
    ],
  );
}

/// A synthetic portrait per artist: its own colours and a silhouette.
Future<Map<String, String>> _portraits(String dir) async {
  final palette = {
    'artist-$_nova': (const Color(0xFF2E7D9A), const Color(0xFFF2C9A0)),
    'artist-$_lanterns': (const Color(0xFF8E3B5F), const Color(0xFFFFD36B)),
    'artist-$_kai': (const Color(0xFF3F6E3A), const Color(0xFFE0E7EC)),
    'artist-Filler Band': (const Color(0xFF5A5A70), const Color(0xFFC0C0D0)),
  };
  final out = <String, String>{};
  for (final MapEntry(key: id, value: (bg, face)) in palette.entries) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const s = 256.0;
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, s, s),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(s, s), [
          bg,
          Color.lerp(bg, Colors.black, 0.5)!,
        ]),
    );
    canvas.drawCircle(
      const Offset(s / 2, s * 0.42),
      s * 0.2,
      Paint()..color = face,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(s / 2, s),
        width: s * 0.8,
        height: s * 0.7,
      ),
      Paint()..color = face.withValues(alpha: 0.9),
    );
    final image = await recorder.endRecording().toImage(256, 256);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$dir/${id.replaceAll(' ', '_')}.png')
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    out[id] = file.path;
  }
  return out;
}

void main() {
  late Map<String, String> portraits;

  setUpAll(() async {
    await loadBaselineFonts();
    await loadRealRoboto();
    await loadBundledSonusFonts();
    final dir = Directory.systemTemp.createTempSync('trophy_portraits');
    portraits = await _portraits(dir.path);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester);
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
            artwork: (subject, id) => portraits[id],
          ),
        ),
      );
      await settle(tester);
      await _shot(tester, 'trophy_${name}_1_artists');

      await scrollTo(
        tester,
        find.byKey(const ValueKey('trophy-platform-artistNumberOnes')),
      );
      await _shot(tester, 'trophy_${name}_2_two_way');

      await scrollTo(
        tester,
        find.byKey(const ValueKey('trophy-platform-artistChartingAlbums')),
      );
      await _shot(tester, 'trophy_${name}_3_three_way');

      await scrollTo(tester, find.byKey(const ValueKey('record-watch')));
      await _shot(tester, 'trophy_${name}_4_watch');

      await tester.tap(
        find.byKey(const ValueKey('trophy-artistChartingAlbums')),
      );
      await settle(tester);
      await _shot(tester, 'trophy_${name}_5_detail_shared');
      await tester.pageBack();
      await settle(tester);

      await tester.scrollUntilVisible(
        find.text('Songs'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Songs'));
      await settle(tester);
      await _shot(tester, 'trophy_${name}_6_songs');
      await scrollTo(
        tester,
        find.byKey(const ValueKey('trophy-platform-songLongestChartCareer')),
      );
      await _shot(tester, 'trophy_${name}_7_large_tie');
    });
  }
}

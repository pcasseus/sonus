// Render evidence for EXPR-1.5-ACCEPTANCE items 15-19 and 18: the Insights
// ranking cards (Top artists, Top tracks, Top albums & EPs), a selected
// Pulse day close up, and Settings › Home. Real pages, generated artwork,
// fixture listening. Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/analytics/presentation/controllers/pulse_insights_controller.dart';
import 'package:sonus_next/features/analytics/presentation/pages/pulse_insights_page.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_hero.dart';
import 'package:sonus_next/features/analytics/presentation/pulse/pulse_ring_layout.dart';
import 'package:sonus_next/features/homecoming/presentation/home_experience/home_experience.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/home_settings_page.dart';

import '../features/analytics/presentation/support/pulse_rails_fixtures.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Future<ui.Image> _capture(WidgetTester tester) async {
  final element = tester.element(find.byType(MaterialApp));
  return (await tester.runAsync(() => captureImage(element)))!;
}

Future<void> _write(WidgetTester tester, ui.Image image, String name) async {
  await tester.runAsync(() async {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final image = await _capture(tester);
  await _write(tester, image, name);
  image.dispose();
}

/// [rect] (logical pixels) of the screen, enlarged [zoom] times.
Future<void> _closeUp(
  WidgetTester tester,
  String name,
  Rect rect, {
  double zoom = 2,
}) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final full = await _capture(tester);
  final ratio = tester.view.devicePixelRatio;
  final src = Rect.fromLTRB(
    rect.left * ratio,
    rect.top * ratio,
    rect.right * ratio,
    rect.bottom * ratio,
  );
  final size = Size(
    rect.width * ratio * zoom / 2,
    rect.height * ratio * zoom / 2,
  );
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    full,
    src,
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final image = await tester.runAsync(
    () => picture.toImage(size.width.round(), size.height.round()),
  );
  await _write(tester, image!, name);
  image.dispose();
  full.dispose();
}

/// Artwork decodes outside the fake clock.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

Widget _app(
  Widget home, {
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: baselineTheme(spec),
  themeAnimationDuration: Duration.zero,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(textScale),
      highContrast: spec.highContrast,
      disableAnimations: spec.reduceMotion,
    ),
    child: child!,
  ),
  home: home,
);

Future<PulseInsightsController> _pumpInsights(
  WidgetTester tester, {
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
}) async {
  final art = BaselineArtworkFiles.ensure();
  final controller = PulseInsightsController(
    loader: RailsPulseLoader(),
    directory: RailsDirectory(cover: art.coverFor, portrait: art.portraitFor),
    nowLocal: () => railsNow,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _app(
      Scaffold(
        body: SafeArea(
          child: ChangeNotifierProvider<PulseInsightsController?>.value(
            value: controller,
            child: PulseInsightsPage(nowLocal: () => railsNow),
          ),
        ),
      ),
      spec: spec,
      textScale: textScale,
    ),
  );
  await tester.runAsync(controller.initialize);
  await _settle(tester);
  return controller;
}

final Finder _pageScroll = find
    .descendant(
      of: find.byKey(const ValueKey('pulse-page')),
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls the card titled [title] to the top of the screen.
Future<void> _scrollToCard(WidgetTester tester, String title) async {
  final kind = switch (title) {
    'Top artists' => 'artist',
    'Top tracks' => 'track',
    _ => 'release',
  };
  final finder = find.descendant(
    of: find.byKey(ValueKey('pulse-card-$kind')),
    matching: find.text(title),
  );
  await tester.scrollUntilVisible(
    find.byKey(ValueKey('pulse-card-$kind')),
    300,
    scrollable: _pageScroll,
  );
  await tester.scrollUntilVisible(finder, 300, scrollable: _pageScroll);
  await tester.pumpAndSettle();
  await tester.runAsync(
    () => Scrollable.ensureVisible(
      tester.element(finder),
      alignment: 0.0,
      duration: Duration.zero,
    ),
  );
  await tester.drag(_pageScroll, const Offset(0, 30));
  await _settle(tester);
}

Future<void> _rankingShots(WidgetTester tester, String tag) async {
  await _shot(tester, '${tag}_1_top');
  await _scrollToCard(tester, 'Top artists');
  await _shot(tester, '${tag}_2_artists');
  await _scrollToCard(tester, 'Top tracks');
  await _shot(tester, '${tag}_3_tracks');
  await _scrollToCard(tester, 'Top albums & EPs');
  await _shot(tester, '${tag}_4_albums');
}

class _Store implements HomeExperienceStore {
  _Store(this.value);

  final String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String storageId) async {}
}

void main() {
  for (final (label, size, ratio) in const [
    ('s26', s26UltraSize, s26UltraRatio),
    ('w360', Size(360, 780), 2.0),
  ]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('Insights rankings, $label, text $scale', (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await _pumpInsights(tester, textScale: scale);
        await _rankingShots(
          tester,
          'insights_${label}_text${scale == 1.3 ? '1.3' : scale.toStringAsFixed(0)}',
        );
      });
    }
  }

  testWidgets('Insights rankings, artwork tint (Dusk, an artist open)', (
    tester,
  ) async {
    setDevice(tester);
    await _pumpInsights(
      tester,
      spec: const SonusAppearanceSpec(themeId: SonusThemeId.dusk),
    );
    await _scrollToCard(tester, 'Top artists');
    await tester.tap(find.byKey(const ValueKey('pulse-row-artist-a1')));
    await _settle(tester);
    await _shot(tester, 'insights_s26_dusk_tint_artist_open');
    await _scrollToCard(tester, 'Top tracks');
    await _shot(tester, 'insights_s26_dusk_tint_tracks');
  });

  testWidgets('Insights rankings, high contrast', (tester) async {
    setDevice(tester);
    await _pumpInsights(
      tester,
      spec: const SonusAppearanceSpec(highContrast: true),
    );
    await _rankingShots(tester, 'insights_s26_high_contrast');
  });

  testWidgets('Insights rankings, high contrast, text 2', (tester) async {
    setDevice(tester);
    await _pumpInsights(
      tester,
      spec: const SonusAppearanceSpec(highContrast: true),
      textScale: 2,
    );
    await _rankingShots(tester, 'insights_s26_high_contrast_text2');
  });

  for (final (tag, spec) in const [
    ('standard', SonusAppearanceSpec()),
    ('low_effects', SonusAppearanceSpec(lowEffects: true)),
  ]) {
    testWidgets('Pulse: a selected day close up, $tag', (tester) async {
      setDevice(tester);
      await _pumpInsights(tester, spec: spec);
      final hero = find.byKey(const ValueKey('pulse-hero'));
      final heroState = tester.state<PulseHeroState>(hero);
      final ring = find.descendant(
        of: hero,
        matching: find.byType(GestureDetector),
      );
      final box = tester.getRect(ring.first);
      final geometry = PulseRingGeometry.of(
        heroState.widget.data.period,
        box.size,
      );
      // Day 12 of November: a busy day.
      final angle = geometry.angles[11];
      final point = geometry.point(angle, geometry.outerRadius * 0.7);
      await tester.tapAt(box.topLeft + point);
      await _settle(tester);
      expect(heroState.selectedDay, 11);
      await _closeUp(
        tester,
        'pulse_selected_day_$tag',
        Rect.fromLTRB(box.left, box.top, box.right, box.bottom + 56),
      );
      // Switch to Streams with the day still selected.
      await tester.tap(find.text('Streams').first);
      await _settle(tester);
      await _closeUp(
        tester,
        'pulse_selected_day_${tag}_streams',
        Rect.fromLTRB(box.left, box.top, box.right, box.bottom + 56),
      );
    });
  }

  testWidgets('Pulse: year view, a selected day close up', (tester) async {
    setDevice(tester);
    await _pumpInsights(tester);
    await tester.tap(find.text('Year'));
    await _settle(tester);
    final hero = find.byKey(const ValueKey('pulse-hero'));
    final heroState = tester.state<PulseHeroState>(hero);
    final ring = find.descendant(
      of: hero,
      matching: find.byType(GestureDetector),
    );
    final box = tester.getRect(ring.first);
    final geometry = PulseRingGeometry.of(
      heroState.widget.data.period,
      box.size,
    );
    // 12 November.
    final index = heroState.widget.data.days.indexWhere(
      (d) => d.localDate == DateTime(2026, 11, 12),
    );
    final point = geometry.point(
      geometry.angles[index],
      geometry.outerRadius * 0.7,
    );
    await tester.tapAt(box.topLeft + point);
    await _settle(tester);
    expect(heroState.selectedDay, index);
    await _closeUp(
      tester,
      'pulse_selected_day_year',
      Rect.fromLTRB(box.left, box.top, box.right, box.bottom + 56),
    );
  });

  for (final stored in const ['living_magazine', 'legacy']) {
    testWidgets('Settings › Home, stored $stored', (tester) async {
      setDevice(tester);
      await tester.pumpWidget(
        _app(
          HomeExperienceScope(
            store: _Store(stored),
            child: const HomeSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _shot(tester, 'settings_home_stored_$stored');
    });
  }
}

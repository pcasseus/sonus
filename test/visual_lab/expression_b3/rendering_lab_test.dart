// App Update 1.5 Expression, Checkpoint B3 S3: the production rendering
// engine on real pages. Nothing here is a reference image; boards are
// written only with --dart-define=SONUS_LAB_OUT=<folder> (outside the
// repository). Without it the lab still renders every page and asserts
// nothing overflows.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_definition.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_theme_treatment.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/widgets/sonus_theme_backdrop.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/application/services/appearance_schedule_resolver.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';
import 'package:sonus_next/features/settings/presentation/pages/appearance_settings_page.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../features/settings/application/services/appearance_test_time_zones.dart';
import '../../support/device_layout.dart';
import '../chart_studio_render_test.dart' as studio;
import '../expression_brand/support/expression_capture.dart' as ex;
import '../support/lab_board.dart';
import '../support/lab_harness.dart' as lab;

const double _ratio = 1.5;
const _appearanceKey = ValueKey<String>('s3-appearance');

/// One rendering condition of a theme.
class Condition {
  const Condition(this.label, this.spec, [this.textScale = 1]);
  final String label;
  final SonusAppearanceSpec spec;
  final double textScale;
}

List<Condition> conditionsFor(SonusThemeId id) => [
  Condition('Standard', SonusAppearanceSpec(themeId: id)),
  Condition(
    'High contrast',
    SonusAppearanceSpec(themeId: id, highContrast: true),
  ),
  Condition('Low effects', SonusAppearanceSpec(themeId: id, lowEffects: true)),
  Condition('Text 1.3×', SonusAppearanceSpec(themeId: id), 1.3),
  Condition('Text 2.0×', SonusAppearanceSpec(themeId: id), 2.0),
];

Future<ui.Image> _grab(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() => boundary.toImage(pixelRatio: _ratio)))!;
}

/// The real Sonus 100 page under the production theme: top, then rows.
Future<List<ui.Image>> chartScreens(WidgetTester tester, Condition c) async {
  await tester.pumpWidget(const SizedBox());
  await studio.pumpChartStudio(
    tester,
    device: lab.LabDevice.s26.withText(c.textScale),
    theme: SonusThemeFactory.build(c.spec),
  );
  expect(tester.takeException(), isNull, reason: 'chart ${c.label}');
  final top = await _grab(tester, lab.labCaptureKey);
  final scroll = tester
      .widget<CustomScrollView>(find.byType(CustomScrollView).first)
      .controller!;
  scroll.jumpTo(math.min(620, scroll.position.maxScrollExtent));
  await tester.pump();
  await lab.settleLab(tester);
  expect(tester.takeException(), isNull, reason: 'chart rows ${c.label}');
  final rows = await _grab(tester, lab.labCaptureKey);
  await tester.pumpWidget(const SizedBox());
  return [top, rows];
}

/// The real Appearance page under the production theme.
Future<ui.Image> appearanceScreen(
  WidgetTester tester,
  SonusThemeId selected,
  Condition c,
) async {
  setDevice(tester, size: s26UltraSize, ratio: s26UltraRatio);
  final storage = <String, String>{};
  final controller = AppearanceController(
    store: AppearancePreferencesStore.forTesting(
      getString: (key) async => storage[key],
      setString: (key, value) async => storage[key] = value,
    ),
    resolver: const AppearanceScheduleResolver(
      timeZone: FixedTestZone(Duration.zero),
    ),
    now: () => DateTime.utc(2026, 12, 7, 12),
  );
  addTearDown(controller.dispose);
  await controller.load();
  await controller.selectTheme(selected);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ChangeNotifierProvider<AppearanceController>.value(
      value: controller,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: SonusThemeFactory.build(c.spec),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => RepaintBoundary(
          key: _appearanceKey,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(c.textScale)),
            child: child!,
          ),
        ),
        home: const AppearanceSettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: 'appearance ${c.label}');
  final image = await _grab(tester, _appearanceKey);
  await tester.pumpWidget(const SizedBox());
  return image;
}

/// One backdrop swatch, painted by the production painter.
Future<ui.Image> swatch(
  WidgetTester tester,
  SonusColors colors,
  SonusThemeTreatment treatment,
) async {
  const size = Size(260, 420);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(_ratio);
  SonusBackdropPainter(
    treatment: treatment,
    colors: colors,
  ).paint(canvas, size);
  return (await tester.runAsync(
    () => recorder.endRecording().toImage(
      (size.width * _ratio).round(),
      (size.height * _ratio).round(),
    ),
  ))!;
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  testWidgets('R01 Sonus Signal: production backdrop on the real pages', (
    tester,
  ) async {
    final conditions = conditionsFor(SonusThemeId.sonusSignal);
    final columns = <List<ui.Image>>[];
    for (final c in conditions) {
      columns.add([
        ...await chartScreens(tester, c),
        await appearanceScreen(tester, SonusThemeId.sonusSignal, c),
      ]);
    }
    const rows = ['Sonus 100 top', 'Sonus 100 rows', 'Appearance'];
    await ex.board(
      tester,
      'R01_signal_backdrop.png',
      'B3 S3 · R01 · Sonus Signal, production backdrop (atmosphere, top '
          'glow, glass surfaces) and its safeguards',
      [
        for (final (r, name) in rows.indexed)
          [
            for (final (i, c) in conditions.indexed)
              BoardCell('$name · ${c.label}', columns[i][r]),
          ],
      ],
      cellHeight: 900,
    );
  });

  testWidgets('R02 every texture and lighting, production painter', (
    tester,
  ) async {
    final theme = SonusThemeFactory.build(
      const SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal),
    );
    final colors = theme.extension<SonusColors>()!;
    final base = theme.extension<SonusThemeTreatment>()!.copyWith(
      lighting: SonusLighting.none,
      texture: SonusTextureKind.none,
      textureStrength: 0,
    );
    final textures = [
      for (final t in SonusTextureKind.values.skip(1))
        BoardCell(
          'Texture ${t.name}',
          await swatch(
            tester,
            colors,
            base.copyWith(texture: t, textureStrength: 0.05),
          ),
        ),
    ];
    final lights = [
      for (final l in SonusLighting.values.skip(1))
        BoardCell(
          'Lighting ${l.name}',
          await swatch(tester, colors, base.copyWith(lighting: l)),
        ),
    ];
    await ex.board(
      tester,
      'R02_textures_lighting.png',
      'B3 S3 · R02 · procedural textures (strength 0.05) and lighting '
          'over the Signal atmosphere',
      [
        textures.sublist(0, 4),
        textures.sublist(4),
        lights.sublist(0, 3),
        lights.sublist(3),
      ],
      cellHeight: 640,
    );
  });
}

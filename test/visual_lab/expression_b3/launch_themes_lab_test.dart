// App Update 1.5 Expression, Checkpoint B3 S4: the four new launch themes
// (and Sonus Signal for reference) on five real destinations, drawn with
// the real bundled faces. Boards only with --dart-define=SONUS_LAB_OUT=
// <folder> (outside the repository); without it the lab still renders
// every destination and asserts nothing overflows, including at 360 dp
// with 2.0× text. Nothing here is a reference image.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_font_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_theme_treatment.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/application/services/appearance_schedule_resolver.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';
import 'package:sonus_next/features/settings/presentation/pages/appearance_settings_page.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';

import '../../features/homecoming/support/homecoming_page_fixtures.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../features/settings/application/services/appearance_test_time_zones.dart';
import '../../support/bundled_fonts.dart';
import '../../support/device_layout.dart';
import '../chart_studio_render_test.dart' as studio;
import '../expression_brand/support/expression_capture.dart' as ex;
import '../homecoming_covers/support/cover_artwork.dart';
import '../homecoming_page/homecoming_page_render_test.dart' as home;
import '../support/lab_board.dart';
import '../support/lab_harness.dart' as lab;

const double _ratio = 1.5;
const _homeKey = ValueKey<String>('s4-home');
const _appearanceKey = ValueKey<String>('s4-appearance');

const launchThemes = [
  SonusThemeId.sonusSignal,
  SonusThemeId.newsprintNight,
  SonusThemeId.voltage,
  SonusThemeId.dusk,
  SonusThemeId.tapeDeck,
];

/// The production theme, with the platform face drawn in real Roboto (the
/// test runner's own font draws boxes). Catalog faces are untouched.
ThemeData productionTheme(SonusAppearanceSpec spec) {
  final base = SonusThemeFactory.build(spec);
  TextStyle? real(TextStyle? style) =>
      style == null ||
          SonusFontCatalog.bundledFamilies.contains(style.fontFamily)
      ? style
      : style.copyWith(fontFamily: realRobotoFamily);
  final t = base.textTheme;
  final treatment = base.extension<SonusThemeTreatment>()!;
  return base.copyWith(
    textTheme: TextTheme(
      displayLarge: real(t.displayLarge),
      displayMedium: real(t.displayMedium),
      displaySmall: real(t.displaySmall),
      headlineLarge: real(t.headlineLarge),
      headlineMedium: real(t.headlineMedium),
      headlineSmall: real(t.headlineSmall),
      titleLarge: real(t.titleLarge),
      titleMedium: real(t.titleMedium),
      titleSmall: real(t.titleSmall),
      bodyLarge: real(t.bodyLarge),
      bodyMedium: real(t.bodyMedium),
      bodySmall: real(t.bodySmall),
      labelLarge: real(t.labelLarge),
      labelMedium: real(t.labelMedium),
      labelSmall: real(t.labelSmall),
    ),
    extensions: [
      ...base.extensions.values.where((e) => e is! SonusThemeTreatment),
      treatment.copyWith(accentStyle: real(treatment.accentStyle)),
    ],
  );
}

Future<ui.Image> _grab(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() => boundary.toImage(pixelRatio: _ratio)))!;
}

final _insights = CoverArtworkInsights();
Map<CoverArt, String>? _art;

/// The real Homecoming page: the cover, then the sections below it.
Future<List<ui.Image>> homeScreens(
  WidgetTester tester,
  ThemeData theme, {
  Size size = s26UltraSize,
  double ratio = s26UltraRatio,
  double textScale = 1,
  bool capture = true,
}) async {
  final art = _art ??= await home.paintHomecomingArt(tester);
  await tester.runAsync(() async {
    for (final path in art.values) {
      for (final visible in const [0.45, 1.0]) {
        await _insights.analyse(path, visibleWidth: visible);
      }
      await home.decodeHomecomingImage(
        MagazineCoverView.artworkProviderFor(path, size, ratio),
      );
    }
  });
  final controller = home.homecomingArtSources(art).controller();
  addTearDown(controller.dispose);
  await controller.load();
  await tester.pumpWidget(const SizedBox());
  await pumpHomecomingPage(
    tester,
    controller: controller,
    size: size,
    ratio: ratio,
    textScale: textScale,
    theme: theme,
    insights: _insights,
    captureKey: _homeKey,
    shell: AppShellController()..attachNavigator((_) {}),
  );
  await home.settleHomecomingImages(tester);
  final position = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  final out = <ui.Image>[];
  for (var i = 0; i < 2; i++) {
    expect(tester.takeException(), isNull, reason: 'home $i');
    if (capture) out.add(await _grab(tester, _homeKey));
    position.jumpTo(
      (position.pixels + size.height - 120).clamp(0, position.maxScrollExtent),
    );
    await tester.pump();
    await home.settleHomecomingImages(tester);
  }
  expect(tester.takeException(), isNull, reason: 'home end');
  await tester.pumpWidget(const SizedBox());
  return out;
}

/// The real Sonus 100 page: the top, then the ranked rows.
Future<List<ui.Image>> chartScreens(
  WidgetTester tester,
  ThemeData theme, {
  lab.LabDevice device = lab.LabDevice.s26,
  bool capture = true,
}) async {
  await tester.pumpWidget(const SizedBox());
  await studio.pumpChartStudio(tester, device: device, theme: theme);
  expect(tester.takeException(), isNull, reason: 'chart top');
  final out = <ui.Image>[];
  if (capture) out.add(await _grab(tester, lab.labCaptureKey));
  final scroll = tester
      .widget<CustomScrollView>(find.byType(CustomScrollView).first)
      .controller!;
  scroll.jumpTo(math.min(620, scroll.position.maxScrollExtent));
  await tester.pump();
  await lab.settleLab(tester);
  expect(tester.takeException(), isNull, reason: 'chart rows');
  if (capture) out.add(await _grab(tester, lab.labCaptureKey));
  await tester.pumpWidget(const SizedBox());
  return out;
}

/// The real Appearance page with [selected] chosen.
Future<ui.Image?> appearanceScreen(
  WidgetTester tester,
  SonusThemeId selected,
  ThemeData theme, {
  Size size = s26UltraSize,
  double ratio = s26UltraRatio,
  double textScale = 1,
  bool capture = true,
}) async {
  setDevice(tester, size: size, ratio: ratio);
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
        theme: theme,
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => RepaintBoundary(
          key: _appearanceKey,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
        home: const AppearanceSettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: 'appearance');
  final image = capture ? await _grab(tester, _appearanceKey) : null;
  await tester.pumpWidget(const SizedBox());
  return image;
}

void main() {
  setUpAll(() async {
    await loadHomecomingTestFonts();
    await lab.loadBaselineFonts();
    await loadBundledSonusFonts();
  });

  for (final id in launchThemes.skip(1)) {
    testWidgets('${id.label}: five destinations at 360 dp with 2.0× text, '
        'no overflow', (tester) async {
      final theme = productionTheme(SonusAppearanceSpec(themeId: id));
      const small = Size(360, 780);
      await homeScreens(
        tester,
        theme,
        size: small,
        ratio: 3,
        textScale: 2,
        capture: false,
      );
      await chartScreens(
        tester,
        theme,
        device: lab.LabDevice.small.withText(2),
        capture: false,
      );
      await appearanceScreen(
        tester,
        id,
        theme,
        size: small,
        ratio: 3,
        textScale: 2,
        capture: false,
      );
    });
  }

  testWidgets('L01 the launch themes on five real destinations',
      (tester) async {
    if (ex.labOut.isEmpty) {
      markTestSkipped('SONUS_LAB_OUT not set');
      return;
    }
    final columns = <List<ui.Image>>[];
    for (final id in launchThemes) {
      final theme = productionTheme(SonusAppearanceSpec(themeId: id));
      columns.add([
        ...await homeScreens(tester, theme),
        ...await chartScreens(tester, theme),
        (await appearanceScreen(tester, id, theme))!,
      ]);
    }
    const rows = ['Home cover', 'Home sections', 'Sonus 100 top',
        'Sonus 100 rows', 'Appearance'];
    await ex.board(tester, 'L01_launch_themes.png',
        'B3 S4 · L01 · Sonus Signal and the four new launch themes, '
        'production engine, real faces', [
      for (final (r, name) in rows.indexed)
        [
          for (final (i, id) in launchThemes.indexed)
            BoardCell('$name · ${id.label}', columns[i][r]),
        ],
    ], cellHeight: 900);
  });

  testWidgets('L02 the new themes at 2.0× text, High contrast and low '
      'effects', (tester) async {
    if (ex.labOut.isEmpty) {
      markTestSkipped('SONUS_LAB_OUT not set');
      return;
    }
    final cells = <List<BoardCell>>[];
    for (final id in launchThemes.skip(1)) {
      final row = <BoardCell>[];
      for (final (label, spec, scale) in [
        ('Text 2.0×', SonusAppearanceSpec(themeId: id), 2.0),
        ('High contrast', SonusAppearanceSpec(themeId: id, highContrast: true), 1.0),
        ('Low effects', SonusAppearanceSpec(themeId: id, lowEffects: true), 1.0),
        ('Bold text', SonusAppearanceSpec(themeId: id, boldText: true), 1.0),
      ]) {
        final theme = productionTheme(spec);
        final chart = await chartScreens(
          tester,
          theme,
          device: lab.LabDevice.s26.withText(scale),
        );
        row.add(BoardCell('${id.label} · $label', chart.first));
      }
      cells.add(row);
    }
    await ex.board(tester, 'L02_new_themes_accessibility.png',
        'B3 S4 · L02 · Sonus 100 in the new themes: 2.0× text, High '
        'contrast, low effects, Bold text', cells, cellHeight: 900);
  });
}

// App Update 1.5 Expression, Checkpoint B3 S5: review boards of the
// Appearance gallery, the theme preview and the font picker, drawn with
// the real bundled faces. Boards only with --dart-define=SONUS_LAB_OUT=
// <folder> (outside the repository). Nothing here is a reference image.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/application/services/appearance_schedule_resolver.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';
import 'package:sonus_next/features/settings/presentation/pages/appearance_settings_page.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../features/settings/application/services/appearance_test_time_zones.dart';
import '../../support/bundled_fonts.dart';
import '../../support/device_layout.dart';
import '../expression_brand/support/expression_capture.dart' as ex;
import '../support/lab_board.dart';
import '../support/lab_harness.dart' as lab;
import 'launch_themes_lab_test.dart' as s4;

const _key = ValueKey<String>('s5-capture');

Future<ui.Image> _grab(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  return (await tester.runAsync(() => boundary.toImage(pixelRatio: 1.5)))!;
}

/// The real Appearance page in [current], at [textScale].
Future<AppearanceController> pumpGallery(
  WidgetTester tester, {
  SonusThemeId current = SonusThemeId.sonusSignal,
  double textScale = 1,
}) async {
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
  await controller.selectTheme(current);
  await controller.toggleFavourite(SonusThemeId.dusk);
  await controller.toggleFavourite(SonusThemeId.newsprintNight);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ChangeNotifierProvider<AppearanceController>.value(
      value: controller,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: s4.productionTheme(controller.spec),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => RepaintBoundary(
          key: _key,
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
  return controller;
}

Future<void> _show(WidgetTester tester, Finder finder) async {
  // Lazily built lists: scroll the top page's list until it exists.
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _show(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

ValueKey<String> k(String v) => ValueKey<String>(v);

Future<List<ui.Image>> screens(WidgetTester tester, double scale) async {
  final out = <ui.Image>[];
  await pumpGallery(tester, textScale: scale);
  await _show(tester, find.byKey(k('appearance-theme-search')));
  out.add(await _grab(tester));
  await _show(tester, find.byKey(k('appearance-theme-tape_deck')));
  out.add(await _grab(tester));
  await tester.enterText(find.byKey(k('appearance-theme-search')), 'neon');
  await tester.pumpAndSettle();
  await _show(tester, find.byKey(k('appearance-theme-search')));
  out.add(await _grab(tester));
  await tester.enterText(find.byKey(k('appearance-theme-search')), '');
  await tester.pumpAndSettle();
  await _tap(tester, find.byKey(k('appearance-theme-voltage')));
  out.add(await _grab(tester));
  await _tap(
    tester,
    find.descendant(
      of: find.byKey(k('appearance-theme-preview')),
      matching: find.byKey(k('appearance-preview-kind-chart')),
    ),
  );
  out.add(await _grab(tester));
  await _show(tester, find.byKey(k('appearance-preview-role-display')));
  out.add(await _grab(tester));
  await _tap(tester, find.byKey(k('appearance-preview-role-display')));
  out.add(await _grab(tester));
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  return out;
}

/// Tiles build their own themes, so historical themes ask for the platform
/// face by its own name; register the SDK's real Roboto under it (lab only).
Future<void> _loadPlatformRoboto() async {
  final dir = Directory(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  );
  final loader = FontLoader('Roboto');
  for (final file in dir.listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    if (name.startsWith('roboto-') && name.endsWith('.ttf')) {
      loader.addFont(
        Future.value(ByteData.sublistView(await file.readAsBytes())),
      );
    }
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _loadPlatformRoboto();
    await loadHomecomingTestFonts();
    await lab.loadBaselineFonts();
    await loadBundledSonusFonts();
  });

  testWidgets('G01 gallery, preview and font picker', (tester) async {
    if (ex.labOut.isEmpty) {
      markTestSkipped('SONUS_LAB_OUT not set');
      return;
    }
    final normal = await screens(tester, 1);
    final large = await screens(tester, 2);
    const names = [
      'Gallery top (favourites)',
      'Gallery grid',
      'Search "neon"',
      'Preview: Voltage, Home',
      'Preview: Sonus 100',
      'Customise',
      'Display font picker',
    ];
    await ex.board(
      tester,
      'G01_gallery.png',
      'B3 S5 · G01 · Appearance gallery in Sonus Signal: 1.0× (top) and '
          '2.0× (bottom)',
      [
        [for (final (i, n) in names.indexed) BoardCell('$n · 1.0×', normal[i])],
        [for (final (i, n) in names.indexed) BoardCell('$n · 2.0×', large[i])],
      ],
      cellHeight: 900,
    );
  });
}

// Phase 5 render lab: Edit Home (default and edited, 393 and 320 dp, 2x
// text, Daylight) and the end of the Living Magazine with its Edit Home
// button. Boards are written only with --dart-define=SONUS_LAB_OUT=<dir>.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/homecoming/application/models/home_layout.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/edit_home_page.dart';

import '../../features/homecoming/support/homecoming_page_fixtures.dart';
import '../../features/homecoming/support/homecoming_page_harness.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../support/lab_board.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const _capture = ValueKey<String>('edit-home-capture');

final HomeLayout _edited = HomeLayout.defaults
    .moved(HomeSectionId.headlines, 0)
    .withHidden(HomeSectionId.hot100Bulletin, hidden: true);

/// The harness swaps the text theme to the bundled Roboto, but the app
/// bar's title style was taken before the swap; give it the swapped one (in
/// the app the theme's own font is loaded).
ThemeData _withLabTitleFont(ThemeData theme) => theme.copyWith(
  appBarTheme: theme.appBarTheme.copyWith(
    titleTextStyle: theme.textTheme.titleLarge,
  ),
);

Future<ui.Image> _shot(WidgetTester tester, double ratio) async =>
    (await tester.runAsync(
      () => tester
          .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
          .toImage(pixelRatio: ratio),
    ))!;

void main() {
  setUpAll(loadHomecomingTestFonts);

  testWidgets('Edit Home and the end of Home', (tester) async {
    final cells = <BoardCell>[];

    Future<void> editor(
      String caption, {
      Size size = const Size(393, 852),
      double textScale = 1,
      HomeLayout? layout,
      SonusThemeId theme = SonusThemeId.defaultTheme,
    }) async {
      // A fresh tree per shot: re-used switches would be caught mid-way
      // through animating from the previous shot's state.
      await tester.pumpWidget(const SizedBox());
      setPhone(tester, size: size);
      final controller = HomePageSources().controller();
      addTearDown(controller.dispose);
      await controller.load();
      if (layout != null) await controller.updateLayout(layout);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _withLabTitleFont(homecomingTheme(themeId: theme)),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: RepaintBoundary(key: _capture, child: child),
          ),
          home: EditHomePage(controller: controller),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull, reason: caption);
      cells.add(BoardCell(caption, await _shot(tester, 2)));
    }

    await editor('Edit Home · default');
    await editor('Edit Home · edited', layout: _edited);
    await editor('Edit Home · 320 dp', size: const Size(320, 693));
    await editor('Edit Home · text 2.0', textScale: 2);
    await editor(
      'Edit Home · Daylight, edited',
      layout: _edited,
      theme: SonusThemeId.daylight,
    );

    // The end of the magazine, with Edit Home above the colophon.
    final controller = HomePageSources().controller();
    addTearDown(controller.dispose);
    await controller.load();
    await pumpHomecomingPage(
      tester,
      controller: controller,
      captureKey: _capture,
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    cells.add(BoardCell('Home · the end, Edit Home', await _shot(tester, 2)));
    await tester.pumpWidget(const SizedBox());

    if (_out.isEmpty) return;
    await writeBoard(tester, '$_out/edit_home.png', 'Sonus · Edit Home', [
      cells.sublist(0, 3),
      cells.sublist(3),
    ]);
  });
}

// Checkpoint E: accessibility and gestures of the whole page, alone and
// inside the real app shell (through its test page builder; the shell
// itself is unchanged and still shows the original Home in the app).
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';

import '../../support/homecoming_page_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_test_fonts.dart';

Future<HomecomingController> _loaded() async {
  final controller = HomePageSources().controller();
  addTearDown(controller.dispose);
  await controller.load();
  return controller;
}

Finder _key(String key) => find.byKey(ValueKey<String>(key));

ScrollPosition _pagePosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(HomecomingPage),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

PageController _coverPages(WidgetTester tester) => tester
    .widget<PageView>(
      find.descendant(
        of: find.byType(MagazineCoverPager),
        matching: find.byType(PageView),
      ),
    )
    .controller!;

MagazineCoverPagerState _pager(WidgetTester tester) =>
    tester.state<MagazineCoverPagerState>(find.byType(MagazineCoverPager));

Future<void> _jumpTo(WidgetTester tester, String key) async {
  final position = _pagePosition(tester);
  for (var step = 0; _key(key).evaluate().isEmpty; step++) {
    if (step > 80) fail('never built: $key');
    position.jumpTo(position.pixels + 300);
    await tester.pump();
  }
  position.jumpTo(
    (position.pixels + tester.getTopLeft(_key(key)).dy - 120).clamp(
      0,
      position.maxScrollExtent,
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  group('screen readers', () {
    testWidgets('the cover never turns by itself', (tester) async {
      final controller = await _loaded();
      await pumpHomecomingPage(
        tester,
        controller: controller,
        accessibleNavigation: true,
      );
      expect(_pager(tester).isRotating, isFalse);
    });

    testWidgets('the four section titles are headings, in page order', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = await _loaded();
      await pumpHomecomingPage(tester, controller: controller);
      final titles = [
        'Continue Listening',
        'Hot 100 Bulletin',
        'Heavy Rotation',
        'Music Headlines',
      ];
      final keys = [
        'homecoming-section-continue',
        'homecoming-section-bulletin',
        'homecoming-section-heavy',
        'homecoming-section-headlines',
      ];
      double? previous;
      for (final (i, title) in titles.indexed) {
        await _jumpTo(tester, keys[i]);
        final heading = find.descendant(
          of: _key(keys[i]),
          matching: find.text(title),
        );
        expect(
          tester.getSemantics(heading),
          matchesSemantics(isHeader: true, label: title),
        );
        final top =
            tester.getTopLeft(heading).dy + _pagePosition(tester).pixels;
        if (previous != null) expect(top, greaterThan(previous));
        previous = top;
        // The decorative number is not read.
        expect(find.semantics.byLabel('0${i + 1}'), findsNothing);
      }
      semantics.dispose();
    });

    testWidgets('the cover is one labelled item that says where it leads', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = await _loaded();
      await pumpHomecomingPage(tester, controller: controller);
      final data = find.semantics
          .byLabel(RegExp('^Artist cover'))
          .evaluate()
          .single
          .getSemanticsData();
      expect(data.label, contains('Mira Solenne'));
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(
        data.customSemanticsActionIds,
        contains(
          CustomSemanticsAction.getIdentifier(
            const CustomSemanticsAction.overridingAction(
              hint: 'Opens Mira Solenne',
              action: SemanticsAction.tap,
            ),
          ),
        ),
      );
      semantics.dispose();
    });
  });

  group('guidelines', () {
    for (final key in [
      'homecoming-section-continue',
      'homecoming-section-bulletin',
      'homecoming-section-heavy',
      'homecoming-section-headlines',
    ]) {
      testWidgets('$key: tap targets and labels', (tester) async {
        final semantics = tester.ensureSemantics();
        final controller = await _loaded();
        await pumpHomecomingPage(tester, controller: controller);
        await _jumpTo(tester, key);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        semantics.dispose();
      });
    }

    testWidgets('text contrast in every section', (tester) async {
      final semantics = tester.ensureSemantics();
      final controller = await _loaded();
      await pumpHomecomingPage(tester, controller: controller);
      for (final key in [
        'homecoming-section-continue',
        'homecoming-section-bulletin',
        'homecoming-section-heavy',
        'homecoming-section-headlines',
      ]) {
        await _jumpTo(tester, key);
        // Measure below the cover only: the covers have their own checks.
        final position = _pagePosition(tester);
        if (position.pixels < HomecomingPage.coverHeightFor(852)) {
          position.jumpTo(HomecomingPage.coverHeightFor(852));
          await tester.pump();
        }
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      semantics.dispose();
    });

    testWidgets('reduced motion: no turning, the Bulletin opens at once', (
      tester,
    ) async {
      final controller = await _loaded();
      await pumpHomecomingPage(
        tester,
        controller: controller,
        theme: homecomingTheme(reduceMotion: true),
      );
      expect(_pager(tester).isRotating, isFalse);
      await _jumpTo(tester, 'homecoming-bulletin-expand');
      await tester.tap(_key('homecoming-bulletin-expand'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Shown in full on the first frame: nothing grows into place.
      expect(
        find.descendant(
          of: _key('homecoming-section-bulletin'),
          matching: find.byType(AnimatedSize),
        ),
        findsNothing,
      );
      expect(
        tester.getBottomLeft(_key('homecoming-bulletin-10')).dy,
        lessThan(tester.getTopLeft(_key('homecoming-bulletin-expand')).dy + 1),
      );
      expect(_key('homecoming-bulletin-10'), findsOneWidget);
    });
  });

  group('inside the app shell', () {
    late HomecomingController controller;
    late RecordingActions actions;

    Future<void> pumpShell(WidgetTester tester) async {
      setPhone(tester);
      controller = await _loaded();
      actions = RecordingActions();
      await tester.pumpWidget(
        MaterialApp(
          theme: homecomingTheme(),
          home: AppShellPage(
            pageBuilder: (destination) => destination == AppDestination.home
                ? ChangeNotifierProvider<HomecomingController?>.value(
                    value: controller,
                    child: HomecomingPage(
                      actions: actions,
                      now: () => DateTime.utc(2026, 12, 4, 21),
                      toLocal: (instant) => instant.toUtc(),
                    ),
                  )
                : Center(child: Text(destination.name)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    AppShellController shell(WidgetTester tester) =>
        tester.element(find.byType(HomecomingPage)).read<AppShellController>();

    testWidgets('the page fits the shell: the cover leaves the next section '
        'showing above the tab bar', (tester) async {
      await pumpShell(tester);
      expect(shell(tester).currentDestination, AppDestination.home);
      final page = tester.getRect(find.byType(HomecomingPage));
      final cover = tester.getRect(_key('homecoming-cover'));
      expect(cover.height, HomecomingPage.coverHeightFor(page.height));
      expect(
        tester.getTopLeft(_key('homecoming-section-continue')).dy,
        lessThan(page.bottom - 40),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a vertical drag on the cover scrolls the page and stays on '
        'Home', (tester) async {
      await pumpShell(tester);
      await tester.drag(_key('magazine-cover-0'), const Offset(0, -260));
      await tester.pump(const Duration(milliseconds: 600));
      expect(_pagePosition(tester).pixels, greaterThan(150));
      expect(_coverPages(tester).page, 0);
      expect(shell(tester).currentDestination, AppDestination.home);
    });

    testWidgets('a horizontal swipe on the cover turns it, not the tab', (
      tester,
    ) async {
      await pumpShell(tester);
      await tester.fling(_key('magazine-cover-0'), const Offset(-260, 0), 1200);
      await tester.pumpAndSettle();
      expect(_coverPages(tester).page, closeTo(1, 0.01));
      expect(_pagePosition(tester).pixels, 0);
      expect(shell(tester).currentDestination, AppDestination.home);
    });

    testWidgets('another tab pauses the cover; coming back resumes it', (
      tester,
    ) async {
      await pumpShell(tester);
      expect(_pager(tester).isRotating, isTrue);
      final tab = _key('app-tab-${AppDestination.playlists.name}');
      await tester.ensureVisible(tab);
      await tester.pump();
      await tester.tap(tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        find.byType(MagazineCoverPager).evaluate().isEmpty ||
            !_pager(tester).isRotating,
        isTrue,
      );
      final home = _key('app-tab-${AppDestination.home.name}');
      await tester.ensureVisible(home);
      await tester.pump();
      await tester.tap(home);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(_pager(tester).isRotating, isTrue);
    });

    testWidgets('cover and section taps reach their actions in the shell', (
      tester,
    ) async {
      await pumpShell(tester);
      await tester.tap(_key('magazine-cover-open'));
      await _jumpTo(tester, 'homecoming-bulletin-1');
      await tester.tap(_key('homecoming-bulletin-1'));
      expect(actions.log, ['open artist artist-mira', 'song song-1']);
    });
  });
}

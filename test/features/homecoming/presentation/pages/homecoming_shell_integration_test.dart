// Phase 4 (NAV-HOMECOMING-1): the Living Magazine inside the real app
// shell. Only the title-and-actions row collapses, only on Home, following
// the page's scroll; the tab bar stays pinned; other tabs keep the full
// header; the cover keeps its height and the content follows the finger;
// the cover pauses mid-swipe and off Home; a screen reader keeps the row.
// The original Home (any page that does not report) never collapses it.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/charts/presentation/models/charts_presentation_mode.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/application/controllers/shell_home_coordination.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';

import '../../support/homecoming_page_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_test_fonts.dart';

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

MagazineCoverPagerState _pager(WidgetTester tester) =>
    tester.state<MagazineCoverPagerState>(find.byType(MagazineCoverPager));

BuildContext _shellContext(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).first);

ShellHeaderCollapse _collapse(WidgetTester tester) =>
    _shellContext(tester).read<ShellHeaderCollapse>();

ShellTransition _transition(WidgetTester tester) =>
    _shellContext(tester).read<ShellTransition>();

AppShellController _shell(WidgetTester tester) =>
    _shellContext(tester).read<AppShellController>();

Rect _appBar(WidgetTester tester) => tester.getRect(find.byType(AppBar));

Rect _tabBar(WidgetTester tester) => tester.getRect(find.byType(TabBar));

bool _hasSemanticsTooltip(WidgetTester tester, String tooltip) {
  var found = false;
  bool visit(SemanticsNode node) {
    if (node.tooltip == tooltip) found = true;
    node.visitChildren(visit);
    return !found;
  }

  visit(tester.getSemantics(find.byType(AppShellPage)));
  return found;
}

bool _searchIgnoresPointer(WidgetTester tester) {
  final ignoring = tester
      .widgetList<IgnorePointer>(
        find.ancestor(
          of: _key('shell-search-button'),
          matching: find.byType(IgnorePointer),
        ),
      )
      .any((widget) => widget.ignoring);
  return ignoring;
}

Future<void> _scrollTo(WidgetTester tester, double offset) async {
  _pagePosition(tester).jumpTo(offset);
  await tester.pump();
  await tester.pump();
}

/// Records the Hot 100 page's own view controls; reads and changes no
/// chart data.
class _RecordingCharts implements ChartsController {
  final List<String> calls = [];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = invocation.memberName.toString();
    final member = name.substring(8, name.length - 2);
    final argument = invocation.positionalArguments.isEmpty
        ? ''
        : ' ${invocation.positionalArguments.single}';
    // The provider's own listener bookkeeping is not a chart call.
    if (!member.endsWith('Listener')) calls.add('$member$argument');
    // The Bulletin's finalized week is a navigable chart week here.
    if (member == 'selectHistoricalWeek') return true;
    if (member == 'isLoading') return false;
    return Future<void>.value();
  }
}

Future<void> _jumpTo(WidgetTester tester, String key) async {
  final position = _pagePosition(tester);
  for (var step = 0; _key(key).evaluate().isEmpty; step++) {
    if (step > 80) fail('never built: $key');
    position.jumpTo(position.pixels + 300);
    await tester.pump();
  }
  await tester.ensureVisible(_key(key));
  await tester.pump();
}

/// A stand-in for the original Home: scrolls, never reports.
class _OriginalHome extends StatelessWidget {
  const _OriginalHome();

  @override
  Widget build(BuildContext context) => ListView.builder(
    key: const ValueKey<String>('original-home-list'),
    itemCount: 60,
    itemBuilder: (context, index) =>
        SizedBox(height: 80, child: Text('row $index')),
  );
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  late HomecomingController controller;

  Future<void> pumpShell(
    WidgetTester tester, {
    bool magazine = true,
    bool accessibleNavigation = false,
    bool disableAnimations = false,
    ChartsController? charts,
  }) async {
    setPhone(tester);
    controller = HomePageSources().controller();
    addTearDown(controller.dispose);
    await controller.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: homecomingTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            accessibleNavigation: accessibleNavigation,
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: ChangeNotifierProvider<ChartsController?>.value(
          value: charts,
          child: AppShellPage(
            pageBuilder: (destination) => destination == AppDestination.home
                ? magazine
                      ? ChangeNotifierProvider<HomecomingController?>.value(
                          value: controller,
                          child: HomecomingPage(
                            actions: RecordingActions(),
                            now: () => DateTime.utc(2026, 12, 4, 21),
                            toLocal: (instant) => instant.toUtc(),
                          ),
                        )
                      : const _OriginalHome()
                : Center(child: Text(destination.name)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('the header (D-3)', () {
    testWidgets('scrolling collapses only the title-and-actions row; the tab '
        'bar stays pinned at full height', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester);
      final appBar = _appBar(tester);
      final tabs = _tabBar(tester);
      final extent = _collapse(tester).extent;
      expect(extent, greaterThan(40));
      expect(_collapse(tester).applied, 0);
      expect(_hasSemanticsTooltip(tester, 'Search'), isTrue);

      await _scrollTo(tester, extent / 2);
      expect(_collapse(tester).applied, closeTo(0.5, 0.001));
      expect(_appBar(tester).height, closeTo(appBar.height - extent / 2, 0.01));
      expect(_tabBar(tester).height, tabs.height);
      expect(_searchIgnoresPointer(tester), isFalse);

      await _scrollTo(tester, 600);
      expect(_collapse(tester).applied, 1);
      expect(_appBar(tester).height, closeTo(appBar.height - extent, 0.01));
      expect(_tabBar(tester).height, tabs.height);
      expect(_tabBar(tester).top, closeTo(tabs.top - extent, 0.01));
      expect(_tabBar(tester).top, greaterThanOrEqualTo(0));
      // Collapsed: out of reach and out of the semantics tree.
      expect(_searchIgnoresPointer(tester), isTrue);
      expect(_hasSemanticsTooltip(tester, 'Search'), isFalse);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('scrolling back toward the top restores the title row', (
      tester,
    ) async {
      await pumpShell(tester);
      final appBar = _appBar(tester);
      final extent = _collapse(tester).extent;
      await _scrollTo(tester, 900);
      expect(_collapse(tester).applied, 1);
      await _scrollTo(tester, extent * 0.25);
      expect(_collapse(tester).applied, closeTo(0.25, 0.001));
      await _scrollTo(tester, 0);
      expect(_collapse(tester).applied, 0);
      expect(_appBar(tester), appBar);
    });

    testWidgets('the cover keeps its height and the content moves with the '
        'finger while the row collapses', (tester) async {
      await pumpShell(tester);
      final cover = tester.getRect(_key('homecoming-cover'));
      final extent = _collapse(tester).extent;
      for (final offset in [10.0, extent / 2, extent, extent + 40]) {
        await _scrollTo(tester, offset);
        final now = tester.getRect(_key('homecoming-cover'));
        expect(now.height, cover.height, reason: 'at $offset');
        expect(
          now.top,
          closeTo(cover.top - offset, 0.01),
          reason: 'at $offset',
        );
      }
      // A real drag: the content stays under the finger.
      await _scrollTo(tester, 0);
      final before = tester.getTopLeft(_key('homecoming-cover')).dy;
      await tester.drag(
        _key('magazine-cover-0'),
        const Offset(0, -30),
        touchSlopY: 0,
      );
      await tester.pump();
      await tester.pump();
      final moved = before - tester.getTopLeft(_key('homecoming-cover')).dy;
      expect(moved, closeTo(_pagePosition(tester).pixels, 0.01));
    });

    testWidgets('other tabs keep the full header; returning to Home restores '
        'the header for its scroll position', (tester) async {
      await pumpShell(tester);
      final appBar = _appBar(tester);
      await _scrollTo(tester, 700);
      expect(_collapse(tester).applied, 1);

      for (final destination in [
        AppDestination.hot100,
        AppDestination.playlists,
        AppDestination.settings,
      ]) {
        _shell(tester).requestDestination(destination);
        await tester.pumpAndSettle();
        expect(find.text(destination.name), findsOneWidget);
        expect(_collapse(tester).applied, 0, reason: destination.name);
        expect(_appBar(tester), appBar, reason: destination.name);
      }

      _shell(tester).requestDestination(AppDestination.home);
      await tester.pumpAndSettle();
      final offset = _pagePosition(tester).pixels;
      final expected = (offset / _collapse(tester).extent).clamp(0.0, 1.0);
      expect(_collapse(tester).applied, closeTo(expected, 0.001));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a swipe from a collapsed Home blends the header toward the '
        'neighbour\'s full header', (tester) async {
      await pumpShell(tester);
      await _scrollTo(tester, 700);
      expect(_collapse(tester).applied, 1);
      final width = tester.getSize(find.byType(AppShellPage)).width;
      final start = Offset(width - 40, 500);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(Offset(-width * 0.4, 0));
      await tester.pump();
      await tester.pump();
      final applied = _collapse(tester).applied;
      expect(applied, greaterThan(0.2));
      expect(applied, lessThan(0.9));
      await gesture.moveBy(Offset(width * 0.4 + 20, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_shell(tester).currentDestination, AppDestination.home);
      expect(_collapse(tester).applied, 1);
    });

    testWidgets('opening and closing Now Playing keeps the header and the '
        'scroll position', (tester) async {
      await pumpShell(tester);
      await _scrollTo(tester, 420);
      final appBar = _appBar(tester);
      final applied = _collapse(tester).applied;
      Navigator.of(tester.element(find.byType(HomecomingPage))).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => const Scaffold(body: Text('now playing')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('now playing'), findsOneWidget);
      Navigator.of(tester.element(find.text('now playing'))).pop();
      await tester.pumpAndSettle();
      expect(_pagePosition(tester).pixels, 420);
      expect(_collapse(tester).applied, applied);
      expect(_appBar(tester), appBar);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with a screen reader the row never collapses', (tester) async {
      await pumpShell(tester, accessibleNavigation: true);
      final appBar = _appBar(tester);
      await _scrollTo(tester, 800);
      expect(_collapse(tester).applied, 0);
      expect(_appBar(tester), appBar);
      expect(_searchIgnoresPointer(tester), isFalse);
    });

    testWidgets('with reduced motion the row follows the scroll directly (no '
        'animation)', (tester) async {
      await pumpShell(tester, disableAnimations: true);
      final extent = _collapse(tester).extent;
      _pagePosition(tester).jumpTo(extent / 4);
      await tester.pump();
      await tester.pump();
      expect(_collapse(tester).applied, closeTo(0.25, 0.001));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the original Home never collapses the row', (tester) async {
      await pumpShell(tester, magazine: false);
      final appBar = _appBar(tester);
      await tester.drag(_key('original-home-list'), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(
        tester
            .state<ScrollableState>(
              find.descendant(
                of: _key('original-home-list'),
                matching: find.byType(Scrollable),
              ),
            )
            .position
            .pixels,
        greaterThan(300),
      );
      expect(_collapse(tester).requested, 0);
      expect(_collapse(tester).applied, 0);
      expect(_appBar(tester), appBar);
    });
  });

  group('the cover lifecycle (D-5)', () {
    testWidgets('mid-swipe between tabs the cover pauses; settling back on '
        'Home resumes it', (tester) async {
      await pumpShell(tester);
      expect(_pager(tester).isRotating, isTrue);
      expect(_transition(tester).settled, isTrue);

      // Start on the next section's title, below the cover, so the swipe
      // belongs to the shell's pages, not the cover.
      final section = tester.getTopLeft(_key('homecoming-section-continue'));
      final gesture = await tester.startGesture(
        section + const Offset(200, 12),
      );
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump();
      expect(_transition(tester).settled, isFalse);
      final page = tester.state<HomecomingPageState>(
        find.byType(HomecomingPage),
      );
      expect(page.coverActive, isFalse);
      expect(_pager(tester).isRotating, isFalse);
      expect(_shell(tester).currentDestination, AppDestination.home);

      // Let go short of the threshold: back on Home, turning again.
      await gesture.moveBy(const Offset(80, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_transition(tester).settled, isTrue);
      expect(_shell(tester).currentDestination, AppDestination.home);
      expect(page.coverActive, isTrue);
      expect(_pager(tester).isRotating, isTrue);
    });

    testWidgets('a tab tap pauses the cover from the first frame of the '
        'slide', (tester) async {
      await pumpShell(tester);
      await tester.tap(_key('app-tab-${AppDestination.hot100.name}'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(MagazineCoverPager).evaluate().isNotEmpty) {
        expect(_pager(tester).isRotating, isFalse);
      }
      await tester.pumpAndSettle();
      expect(_shell(tester).currentDestination, AppDestination.hot100);
      expect(_transition(tester).settled, isTrue);
    });
  });

  group('View Full Hot 100 (D-4)', () {
    testWidgets('opens the existing Hot 100 tab on its default Songs chart '
        "through the shell's tab navigation", (tester) async {
      final charts = _RecordingCharts();
      await pumpShell(tester, charts: charts);
      await _jumpTo(tester, 'homecoming-bulletin-full-chart');
      expect(find.text(HomecomingSectionCopy.viewFullHot100), findsOneWidget);
      await tester.tap(_key('homecoming-bulletin-full-chart'));
      await tester.pumpAndSettle();
      expect(_shell(tester).currentDestination, AppDestination.hot100);
      expect(find.text('hot100'), findsOneWidget);
      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect(tabBar.controller!.index, AppDestination.hot100.index);
      // App Update 1.4 final release: the Bulletin's own finalized week,
      // not Career standings.
      final week = controller.bulletin.value!.weekStartUtc;
      expect(charts.calls, [
        'selectPresentationMode ${ChartsPresentationMode.charts}',
        'selectChartType ${ChartType.songs}',
        'selectHistoricalWeek $week',
        'selectBoard ${ChartBoard.top100}',
      ]);
      // Home's header is released on the way out.
      expect(_collapse(tester).applied, 0);
    });

    testWidgets('is an accessible button with the approved words', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester);
      await _jumpTo(tester, 'homecoming-bulletin-full-chart');
      final node = tester.getSemantics(_key('homecoming-bulletin-full-chart'));
      expect(node.label, 'View Full Hot 100');
      expect(node.flagsCollection.isButton, isTrue);
      expect(
        tester.getSize(_key('homecoming-bulletin-full-chart')).height,
        greaterThanOrEqualTo(48),
      );
      semantics.dispose();
    });

    testWidgets('outside the app shell it is not offered', (tester) async {
      final controller = HomePageSources().controller();
      addTearDown(controller.dispose);
      await controller.load();
      await pumpHomecomingPage(tester, controller: controller);
      await tester.pump();
      await _jumpTo(tester, 'homecoming-bulletin-expand');
      expect(_key('homecoming-bulletin-full-chart'), findsNothing);
    });
  });

  group('shell navigation (D-4)', () {
    testWidgets('requestDestination moves the tab bar, the pages and the '
        'destination together, as a tab tap does', (tester) async {
      await pumpShell(tester);
      expect(_shell(tester).canNavigate, isTrue);
      _shell(tester).requestDestination(AppDestination.hot100);
      await tester.pumpAndSettle();
      expect(_shell(tester).currentDestination, AppDestination.hot100);
      expect(find.text('hot100'), findsOneWidget);
      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect(tabBar.controller!.index, AppDestination.hot100.index);
    });
  });
}

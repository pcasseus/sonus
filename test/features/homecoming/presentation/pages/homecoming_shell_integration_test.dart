// Phase 4 (NAV-HOMECOMING-1): the Living Magazine inside the real app
// shell. Only the title-and-actions row collapses, only on Home, following
// the page's scroll; the navigation stays (the floating dock since App
// Update 1.5 Expression, B4); other destinations keep the full header; the cover keeps its height and the content follows the finger;
// the cover pauses mid-swipe and off Home; a screen reader keeps the row.
// The original Home (any page that does not report) never collapses it.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/home_experience/home_experience.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/application/controllers/shell_home_coordination.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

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

/// The navigation row (B4: the floating dock; here, without a playback
/// host, the shell's own).
Rect _dockRow(WidgetTester tester) =>
    tester.getRect(_key('shell-dock-navigation'));

/// The destination the dock shows as selected.
String _dockSelection(WidgetTester tester) => tester
    .widget<SonusDockNavigationRow>(find.byType(SonusDockNavigationRow))
    .entries
    .singleWhere((entry) => entry.selected)
    .key;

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

/// The page-colour protection at the top of [destination]'s page, or null
/// while nothing is drawn (EXPR-1.5-ACCEPTANCE-CLOSURE).
LinearGradient? _topEdge(WidgetTester tester, String destination) {
  final box = find.descendant(
    of: _key('shell-top-edge-$destination'),
    matching: find.byType(DecoratedBox),
  );
  if (box.evaluate().isEmpty) return null;
  final decoration = tester.widget<DecoratedBox>(box).decoration;
  return (decoration as BoxDecoration).gradient! as LinearGradient;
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

class _MemoryExperienceStore implements HomeExperienceStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String storageId) async => value = storageId;
}

Finder get _coverPageView => find.descendant(
  of: find.byType(MagazineCoverPager),
  matching: find.byType(PageView),
);

Finder _coverAt(int index) =>
    find.byKey(ValueKey<String>('magazine-cover-$index'), skipOffstage: false);

/// The cover on screen, from where the covers are laid out (not from the
/// pager's own page number).
int _visibleCover(WidgetTester tester) {
  final centre = tester.getRect(_coverPageView).center.dx;
  final shown = [
    for (var i = 0; i < 3; i++)
      if (_coverAt(i).evaluate().isNotEmpty &&
          (tester.getRect(_coverAt(i)).center.dx - centre).abs() < 0.5)
        i,
  ];
  expect(shown, hasLength(1), reason: 'exactly one cover fills the pager');
  return shown.single;
}

/// The cover the indicator marks as selected.
int _selectedDot(WidgetTester tester) {
  final selected = [
    for (var i = 0; i < 3; i++)
      if (tester
              .widget<Semantics>(
                find
                    .ancestor(
                      of: _key('magazine-cover-dot-$i'),
                      matching: find.byType(Semantics),
                    )
                    .first,
              )
              .properties
              .selected ??
          false)
        i,
  ];
  expect(selected, hasLength(1), reason: 'exactly one cover is selected');
  return selected.single;
}

/// The cover screen readers are given (needs semantics enabled).
int _announcedCover(WidgetTester tester) {
  final nodes = find.semantics
      .byLabel(RegExp(r'^\w+ cover, \d of 3\.'))
      .evaluate()
      .toList();
  expect(nodes, hasLength(1), reason: 'screen readers see one cover');
  final number = RegExp(r' cover, (\d) of 3\.').firstMatch(nodes.single.label);
  return int.parse(number![1]!) - 1;
}

/// The cover shown, the indicator and screen readers agree on [cover].
void _expectInStep(WidgetTester tester, int cover, {required String reason}) {
  expect(_visibleCover(tester), cover, reason: '$reason: shown');
  expect(_selectedDot(tester), cover, reason: '$reason: indicator');
  expect(_announcedCover(tester), cover, reason: '$reason: screen reader');
  expect(
    tester.widget<PageView>(_coverPageView).controller!.page,
    cover.toDouble(),
    reason: '$reason: page',
  );
}

/// The interval passes, then the turn runs to its end.
Future<void> _nextTurn(WidgetTester tester) async {
  await tester.pump(MagazineCoverPager.rotationInterval);
  await tester.pumpAndSettle();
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
    ShellChrome chrome = ShellChrome.overlay,
    bool? homeFullBleed,
    ChartsController? charts,
    HomeExperienceController? experiences,
    Size size = const Size(393, 852),
    double textScale = 1,
  }) async {
    setPhone(tester, size: size);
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
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: ChangeNotifierProvider<ChartsController?>.value(
          value: charts,
          child: AppShellPage(
            chrome: chrome,
            homeFullBleed: homeFullBleed,
            pageBuilder: (destination) {
              if (destination != AppDestination.home) {
                return Center(child: Text(destination.name));
              }
              final living =
                  ChangeNotifierProvider<HomecomingController?>.value(
                    value: controller,
                    child: HomecomingPage(
                      actions: RecordingActions(),
                      now: () => DateTime.utc(2026, 12, 4, 21),
                      toLocal: (instant) => instant.toUtc(),
                    ),
                  );
              // As in the app: the Home tab's page follows the chosen Home
              // experience.
              if (experiences != null) {
                return ChangeNotifierProvider<HomeExperienceController>.value(
                  value: experiences,
                  child: HomeDestination(
                    legacy: const _OriginalHome(),
                    livingMagazine: living,
                  ),
                );
              }
              return magazine ? living : const _OriginalHome();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // EXPR-1.5-REFINEMENT: at large text sizes the cover scrolls its own
  // text (the masthead with it) while Home's list stays put, so Home never
  // asked the controls to collapse and the masthead slid under them (360 dp
  // at 2x text). The shell now collapses them for that scroll as it does
  // for Home's own.
  group("the cover's own text scroll (overlay)", () {
    /// The vertical scroll views inside the covers.
    List<ScrollableState> coverScrolls(WidgetTester tester) => tester
        .stateList<ScrollableState>(
          find.descendant(
            of: find.byType(MagazineCoverPager),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            ),
          ),
        )
        .toList();

    /// The scroll view of the cover on screen.
    ScrollPosition shownCoverText(WidgetTester tester) {
      final pager = tester.getRect(_coverPageView);
      final shown = [
        for (final state in coverScrolls(tester))
          if ((tester.getRect(find.byWidget(state.widget)).left - pager.left)
                  .abs() <
              0.5)
            state.position,
      ];
      expect(shown, hasLength(1));
      return shown.single;
    }

    /// The top controls' opacity (1 when nothing is collapsed).
    double controls(WidgetTester tester) {
      final fade = find.ancestor(
        of: _key('shell-search-button'),
        matching: find.byType(Opacity),
      );
      return fade.evaluate().isEmpty
          ? 1
          : tester.widget<Opacity>(fade.first).opacity;
    }

    Future<void> scrollCoverText(
      WidgetTester tester,
      ScrollPosition position,
      double offset,
    ) async {
      position.jumpTo(offset);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('360 dp with large text: the masthead scrolling inside the '
        'cover '
        'collapses the controls as Home\'s own scroll does, and the '
        'status-bar band appears', (tester) async {
      await pumpShell(
        tester,
        chrome: ShellChrome.sevenCompactLabels,
        homeFullBleed: true,
        size: const Size(360, 780),
        // Large enough for the cover's text to scroll with the test fonts
        // (on the phone's fonts it scrolls from 2x).
        textScale: 3,
      );
      final text = shownCoverText(tester);
      expect(text.maxScrollExtent, greaterThan(56), reason: 'precondition');
      expect(controls(tester), 1);
      expect(_topEdge(tester, 'home'), isNull);

      await scrollCoverText(tester, text, 28);
      // Home's own list has not moved and Home asked for nothing.
      expect(_pagePosition(tester).pixels, 0);
      expect(_collapse(tester).requested, 0);
      expect(controls(tester), closeTo(1 - 28 / kToolbarHeight, 0.01));
      expect(_topEdge(tester, 'home'), isNotNull);

      await scrollCoverText(tester, text, text.maxScrollExtent);
      expect(controls(tester), 0);
      expect(_searchIgnoresPointer(tester), isTrue);

      await scrollCoverText(tester, text, 0);
      expect(controls(tester), 1);
      expect(_searchIgnoresPointer(tester), isFalse);
      expect(_topEdge(tester, 'home'), isNull);
    });

    testWidgets('a cover turned away with its text scrolled leaves the '
        'controls to the cover on screen', (tester) async {
      await pumpShell(
        tester,
        chrome: ShellChrome.sevenCompactLabels,
        homeFullBleed: true,
        size: const Size(360, 780),
        // Large enough for the cover's text to scroll with the test fonts
        // (on the phone's fonts it scrolls from 2x).
        textScale: 3,
      );
      final first = shownCoverText(tester);
      await scrollCoverText(tester, first, first.maxScrollExtent);
      expect(controls(tester), 0);

      _pager(tester).showCover(1);
      await tester.pumpAndSettle();
      final second = shownCoverText(tester);
      expect(
        controls(tester),
        closeTo(1 - (second.pixels / kToolbarHeight).clamp(0, 1), 0.01),
      );

      _pager(tester).showCover(0);
      await tester.pumpAndSettle();
      final back = shownCoverText(tester);
      expect(
        controls(tester),
        closeTo(1 - (back.pixels / kToolbarHeight).clamp(0, 1), 0.01),
      );
    });

    testWidgets('with a screen reader the controls stay', (tester) async {
      await pumpShell(
        tester,
        chrome: ShellChrome.sevenCompactLabels,
        homeFullBleed: true,
        accessibleNavigation: true,
        size: const Size(360, 780),
        // Large enough for the cover's text to scroll with the test fonts
        // (on the phone's fonts it scrolls from 2x).
        textScale: 3,
      );
      final text = shownCoverText(tester);
      await scrollCoverText(tester, text, text.maxScrollExtent);
      expect(controls(tester), 1);
      expect(_searchIgnoresPointer(tester), isFalse);
    });
  });

  group('the header (D-3; ShellChrome.header)', () {
    testWidgets('scrolling collapses only the title-and-actions row; the '
        'navigation stays at full height (B4: the dock)', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester, chrome: ShellChrome.header);
      final appBar = _appBar(tester);
      final dock = _dockRow(tester);
      expect(find.byType(TabBar), findsNothing);
      final extent = _collapse(tester).extent;
      expect(extent, greaterThan(40));
      expect(_collapse(tester).applied, 0);
      expect(_hasSemanticsTooltip(tester, 'Search'), isTrue);

      await _scrollTo(tester, extent / 2);
      expect(_collapse(tester).applied, closeTo(0.5, 0.001));
      expect(_appBar(tester).height, closeTo(appBar.height - extent / 2, 0.01));
      expect(_dockRow(tester), dock);
      expect(_searchIgnoresPointer(tester), isFalse);

      await _scrollTo(tester, 600);
      expect(_collapse(tester).applied, 1);
      expect(_appBar(tester).height, closeTo(appBar.height - extent, 0.01));
      expect(_dockRow(tester), dock);
      // Collapsed: out of reach and out of the semantics tree.
      expect(_searchIgnoresPointer(tester), isTrue);
      expect(_hasSemanticsTooltip(tester, 'Search'), isFalse);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('scrolling back toward the top restores the title row', (
      tester,
    ) async {
      await pumpShell(tester, chrome: ShellChrome.header);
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
      await pumpShell(tester, chrome: ShellChrome.header);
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

    testWidgets('other destinations keep the full header; returning to Home '
        'restores the header for its scroll position', (tester) async {
      await pumpShell(tester, chrome: ShellChrome.header);
      final appBar = _appBar(tester);
      await _scrollTo(tester, 700);
      expect(_collapse(tester).applied, 1);

      // B4: the primary destinations; Playlists and Settings open as
      // pages of their own, with their own header.
      for (final destination in [
        AppDestination.hot100,
        AppDestination.library,
        AppDestination.insights,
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
      await pumpShell(tester, chrome: ShellChrome.header);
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
      await pumpShell(tester, chrome: ShellChrome.header);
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
      await pumpShell(
        tester,
        chrome: ShellChrome.header,
        accessibleNavigation: true,
      );
      final appBar = _appBar(tester);
      await _scrollTo(tester, 800);
      expect(_collapse(tester).applied, 0);
      expect(_appBar(tester), appBar);
      expect(_searchIgnoresPointer(tester), isFalse);
    });

    testWidgets('with reduced motion the row follows the scroll directly (no '
        'animation)', (tester) async {
      await pumpShell(
        tester,
        chrome: ShellChrome.header,
        disableAnimations: true,
      );
      final extent = _collapse(tester).extent;
      _pagePosition(tester).jumpTo(extent / 4);
      await tester.pump();
      await tester.pump();
      expect(_collapse(tester).applied, closeTo(0.25, 0.001));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the original Home never collapses the row', (tester) async {
      await pumpShell(tester, chrome: ShellChrome.header, magazine: false);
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

  group('the top overlay (FP-10, the default)', () {
    testWidgets('no header: the waveform S, Search and Imports float over a '
        'full-bleed Home, one tap away', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester, homeFullBleed: true);
      expect(find.byType(AppBar), findsNothing);
      expect(_key('shell-search-button'), findsOneWidget);
      expect(_key('shell-import-button'), findsOneWidget);
      expect(_hasSemanticsTooltip(tester, 'Search'), isTrue);
      // The cover reaches the top edge; the controls sit on it.
      expect(tester.getTopLeft(_key('homecoming-cover')).dy, 0);
      expect(tester.getSize(_key('shell-search-button')).height, 48);
      expect(_collapse(tester).extent, 0);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('scrolling fades the overlay out of reach and out of the '
        'semantics tree; the dock never moves', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester, homeFullBleed: true);
      final dock = _dockRow(tester);
      await _scrollTo(tester, 600);
      expect(_collapse(tester).applied, 1);
      expect(_searchIgnoresPointer(tester), isTrue);
      expect(_hasSemanticsTooltip(tester, 'Search'), isFalse);
      expect(_dockRow(tester), dock);
      await _scrollTo(tester, 0);
      expect(_collapse(tester).applied, 0);
      expect(_searchIgnoresPointer(tester), isFalse);
      semantics.dispose();
    });

    testWidgets('with a screen reader the overlay never fades', (tester) async {
      await pumpShell(tester, homeFullBleed: true, accessibleNavigation: true);
      await _scrollTo(tester, 600);
      expect(_collapse(tester).applied, 0);
      expect(_searchIgnoresPointer(tester), isFalse);
    });

    // EXPR-1.5-ACCEPTANCE-CLOSURE: once Home's content scrolls, the
    // status-bar band takes the page colour, solid, and fades below it; at
    // rest the cover's artwork stays behind the status bar.
    for (final reader in [false, true]) {
      testWidgets(
        'scrolled, the status-bar band is the solid page colour, '
        'fading below it; nothing at rest${reader ? ' (screen reader)' : ''}',
        (tester) async {
          tester.view.padding = const FakeViewPadding(top: 80);
          await pumpShell(
            tester,
            homeFullBleed: true,
            accessibleNavigation: reader,
          );
          expect(_topEdge(tester, 'home'), isNull);
          expect(tester.getTopLeft(_key('homecoming-cover')).dy, 0);

          await _scrollTo(tester, 600);
          final edge = _topEdge(tester, 'home')!;
          final rect = tester.getRect(_key('shell-top-edge-home'));
          expect(rect.top, 0);
          expect(rect.height, 40 + 24);
          expect(edge.colors.first.a, 1);
          expect(edge.colors[1].a, 1);
          expect(edge.stops![1], closeTo(40 / 64, 1e-9));
          expect(edge.colors.last.a, 0);

          await _scrollTo(tester, 0);
          expect(_topEdge(tester, 'home'), isNull);
        },
      );
    }

    testWidgets('other destinations sit below the status bar and overlay; '
        'Home without full bleed is placed the same way', (tester) async {
      await pumpShell(tester);
      final home = tester.getRect(find.byType(HomecomingPage));
      expect(home.top, greaterThanOrEqualTo(52));
      _shell(tester).requestDestination(AppDestination.library);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('library')).dy, greaterThan(52));
      expect(_key('shell-search-button'), findsOneWidget);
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

    testWidgets('a dock tap pauses the cover from the first frame of the '
        'slide', (tester) async {
      await pumpShell(tester);
      await tester.tap(_key('dock-destination-${AppDestination.hot100.name}'));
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

  // EXPR-1.5-ACCEPTANCE item 8: This Week's Top 10 is a magazine feature
  // only. Its "View Full Sonus 100" link (D-4) is gone: the Sonus 100 page
  // is the lifetime chart, not this weekly ranking, and there is no weekly
  // chart page to send it to. (It opened the Hot 100 tab on the Bulletin's
  // week until then.)
  group("This Week's Top 10 links to no chart page (item 8)", () {
    testWidgets('inside the app shell no full-chart link is offered and '
        'expanding changes no destination or chart view', (tester) async {
      final charts = _RecordingCharts();
      await pumpShell(tester, charts: charts);
      await _jumpTo(tester, 'homecoming-bulletin-expand');
      expect(_key('homecoming-bulletin-full-chart'), findsNothing);
      expect(find.text('View Full Sonus 100'), findsNothing);
      await tester.tap(_key('homecoming-bulletin-expand'));
      await tester.pumpAndSettle();
      expect(_key('homecoming-bulletin-10'), findsOneWidget);
      expect(_key('homecoming-bulletin-full-chart'), findsNothing);
      expect(_shell(tester).currentDestination, AppDestination.home);
      expect(charts.calls.where((call) => call.startsWith('select')), isEmpty);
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

  group('a rebuilt Home keeps its covers in step (D1, App Update 1.4 RC2)', () {
    testWidgets('Home, Hot 100, Home and Home, Library, Home, again and '
        'again: the cover shown, the indicator and screen readers agree, '
        'each visit starts on the Artist cover, rotation resumes and the '
        'scroll position is kept', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(tester);
      _expectInStep(tester, 0, reason: 'first visit');
      expect(_pager(tester).isRotating, isTrue);

      for (final (round, away) in [
        AppDestination.hot100,
        AppDestination.library,
        AppDestination.hot100,
        AppDestination.library,
        AppDestination.hot100,
        AppDestination.library,
      ].indexed) {
        final reason = 'round $round (${away.name})';
        // Scroll, then let a cover turn: the turn ends after the list last
        // stored its position.
        await _scrollTo(tester, 240);
        await _nextTurn(tester);
        _expectInStep(tester, 1, reason: '$reason, turned');

        _shell(tester).requestDestination(away);
        await tester.pumpAndSettle();
        expect(find.text(away.name), findsOneWidget, reason: reason);
        expect(find.byType(MagazineCoverPager), findsNothing, reason: reason);

        _shell(tester).requestDestination(AppDestination.home);
        await tester.pumpAndSettle();
        expect(_pagePosition(tester).pixels, 240, reason: '$reason: scroll');
        _expectInStep(tester, 0, reason: '$reason, back on Home');
        expect(_pager(tester).mode, MagazineRotationMode.automatic);
        expect(_pager(tester).isRotating, isTrue, reason: reason);
      }

      await _nextTurn(tester);
      _expectInStep(tester, 1, reason: 'rotation after the last return');
      await _nextTurn(tester);
      _expectInStep(tester, 2, reason: 'and the next');
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('Living Magazine, Legacy Home, Living Magazine (twice): the '
        'covers start on the Artist cover, in step, and rotate', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final experiences = HomeExperienceController(
        store: _MemoryExperienceStore(),
      );
      addTearDown(experiences.dispose);
      await experiences.load();
      await pumpShell(tester, experiences: experiences);
      await tester.pumpAndSettle();
      _expectInStep(tester, 0, reason: 'first visit');

      for (var round = 0; round < 2; round++) {
        await _nextTurn(tester);
        _expectInStep(tester, 1, reason: 'round $round, turned');

        await experiences.select(HomeExperience.legacy);
        await tester.pumpAndSettle();
        expect(_key('original-home-list'), findsOneWidget);
        expect(find.byType(MagazineCoverPager), findsNothing);
        // Legacy Home's own list scrolls and stores its position too.
        tester
            .state<ScrollableState>(
              find.descendant(
                of: _key('original-home-list'),
                matching: find.byType(Scrollable),
              ),
            )
            .position
            .jumpTo(400);
        await tester.pump();

        await experiences.select(HomeExperience.livingMagazine);
        await tester.pumpAndSettle();
        _expectInStep(tester, 0, reason: 'round $round, Living Magazine');
        expect(_pager(tester).isRotating, isTrue);
      }
      await _nextTurn(tester);
      _expectInStep(tester, 1, reason: 'rotation after switching back');
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('to the background and back, on Home and from another tab: '
        'the covers stay in step and rotation resumes', (tester) async {
      final semantics = tester.ensureSemantics();
      final binding = tester.binding;
      void background() {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      }

      void foreground() {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }

      await pumpShell(tester);
      await _nextTurn(tester);
      _expectInStep(tester, 1, reason: 'turned');

      // On Home: the visit continues where it was.
      background();
      await tester.pump();
      expect(_pager(tester).isRotating, isFalse);
      await tester.pump(MagazineCoverPager.rotationInterval * 2);
      _expectInStep(tester, 1, reason: 'no turn in the background');
      foreground();
      await tester.pump();
      expect(_pager(tester).isRotating, isTrue);
      _expectInStep(tester, 1, reason: 'back from the background');
      await _nextTurn(tester);
      _expectInStep(tester, 2, reason: 'rotation resumed');

      // From another tab: a new visit to Home.
      _shell(tester).requestDestination(AppDestination.hot100);
      await tester.pumpAndSettle();
      background();
      await tester.pump();
      foreground();
      await tester.pump();
      _shell(tester).requestDestination(AppDestination.home);
      await tester.pumpAndSettle();
      _expectInStep(tester, 0, reason: 'new visit after the background');
      expect(_pager(tester).isRotating, isTrue);
      await _nextTurn(tester);
      _expectInStep(tester, 1, reason: 'rotation after the new visit');
      semantics.dispose();
    });

    for (final (name, screenReader, reducedMotion) in [
      ('a screen reader', true, false),
      ('reduced motion', false, true),
    ]) {
      testWidgets('with $name: a cover chosen by hand, then another tab and '
          'back, starts on the Artist cover, in step, without turning', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(
          tester,
          accessibleNavigation: screenReader,
          disableAnimations: reducedMotion,
        );
        expect(_pager(tester).isRotating, isFalse);
        await tester.tap(_key('magazine-cover-dot-2'));
        await tester.pumpAndSettle();
        _expectInStep(tester, 2, reason: 'chosen by hand');
        expect(_pager(tester).mode, MagazineRotationMode.manual);

        for (final away in [AppDestination.hot100, AppDestination.library]) {
          _shell(tester).requestDestination(away);
          await tester.pumpAndSettle();
          _shell(tester).requestDestination(AppDestination.home);
          await tester.pumpAndSettle();
          _expectInStep(tester, 0, reason: 'back from ${away.name}');
          expect(_pager(tester).isRotating, isFalse);
          await tester.tap(_key('magazine-cover-dot-1'));
          await tester.pumpAndSettle();
          _expectInStep(tester, 1, reason: 'chosen after ${away.name}');
        }
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }
  });

  group('shell navigation (D-4)', () {
    testWidgets('requestDestination moves the dock, the pages and the '
        'destination together, as a dock tap does', (tester) async {
      await pumpShell(tester);
      expect(_shell(tester).canNavigate, isTrue);
      _shell(tester).requestDestination(AppDestination.hot100);
      await tester.pumpAndSettle();
      expect(_shell(tester).currentDestination, AppDestination.hot100);
      expect(find.text('hot100'), findsOneWidget);
      expect(_dockSelection(tester), 'dock-destination-hot100');
    });

    testWidgets('requestDestination opens a destination More holds as a '
        'page, leaving the current destination (B4)', (tester) async {
      await pumpShell(tester);
      final shell = _shell(tester);
      shell.requestDestination(AppDestination.settings);
      await tester.pumpAndSettle();
      expect(_key('shell-secondary-settings'), findsOneWidget);
      expect(find.text('settings'), findsOneWidget);
      expect(shell.currentDestination, AppDestination.home);
      expect(
        tester
            .element(_key('shell-secondary-settings'))
            .read<AppShellController>(),
        same(shell),
        reason: 'the page can still ask for another destination',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_key('shell-secondary-settings'), findsNothing);
      expect(find.byType(HomecomingPage), findsOneWidget);
    });
  });
}

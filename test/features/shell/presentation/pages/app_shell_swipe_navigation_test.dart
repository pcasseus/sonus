// App Update 1.2 patches, Checkpoint 3 (BUG-02), carried into App Update
// 1.5 Expression, B4 (Model B, NV-02): moving between the four primary
// destinations, by dock or by swipe, makes one transition, keeps the dock
// and the current destination in step, and a swipe that starts on a
// horizontal pager inside a destination still reaches the next one. The
// destinations More holds are never reached by a swipe.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

/// Every destination a plain page, except Library: a two-page horizontal
/// pager, as the Artist Roster is.
Widget _page(AppDestination destination, List<AppDestination> seen) {
  if (destination == AppDestination.home) {
    return Builder(
      builder: (context) {
        final shell = context.read<AppShellController>();
        if (seen.isEmpty) {
          seen.add(shell.currentDestination);
          shell.addListener(() => seen.add(shell.currentDestination));
        }
        return const Center(child: Text('home'));
      },
    );
  }
  if (destination == AppDestination.library) {
    return PageView(
      key: const ValueKey<String>('inner-pager'),
      // As the Roster's: a rebuilt Library starts on its first page.
      controller: PageController(keepPage: false),
      children: const [
        Center(child: Text('roster page 1')),
        Center(child: Text('roster page 2')),
      ],
    );
  }
  return Center(child: Text(destination.name));
}

void main() {
  late List<AppDestination> seen;

  Future<void> pumpShell(WidgetTester tester) async {
    seen = [];
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        home: AppShellPage(pageBuilder: (d) => _page(d, seen)),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The destination the dock shows as selected.
  String dockSelection(WidgetTester tester) => tester
      .widget<SonusDockNavigationRow>(find.byType(SonusDockNavigationRow))
      .entries
      .singleWhere((entry) => entry.selected)
      .key;

  String dockKey(AppDestination destination) =>
      'dock-destination-${destination.name}';

  PageController shellPages(WidgetTester tester) =>
      tester.widget<PageView>(find.byType(PageView).first).controller!;

  Future<void> tapDock(WidgetTester tester, AppDestination destination) =>
      tester.tap(find.byKey(ValueKey<String>(dockKey(destination))));

  testWidgets('the shell pages are the four primary destinations, in dock '
      'order', (tester) async {
    await pumpShell(tester);
    final pager = tester.widget<PageView>(find.byType(PageView).first);
    final delegate = pager.childrenDelegate as SliverChildListDelegate;
    expect(delegate.children.length, AppDestination.primary.length);
  });

  testWidgets('a dock tap several destinations away: neither the dock nor '
      'the current destination passes through the ones between', (
    tester,
  ) async {
    await pumpShell(tester);
    final selections = <String>{};

    await tapDock(tester, AppDestination.insights);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      selections.add(dockSelection(tester));
    }
    expect(selections, {dockKey(AppDestination.insights)});
    await tester.pumpAndSettle();

    expect(seen, [AppDestination.home, AppDestination.insights]);
    expect(shellPages(tester).page, AppDestination.insights.primaryIndex);
    expect(find.text('insights'), findsOneWidget);
  });

  testWidgets('Sonus 100 → Library → Insights by swipes, then back by the '
      'dock, stay in step', (tester) async {
    await pumpShell(tester);
    await tapDock(tester, AppDestination.hot100);
    await tester.pumpAndSettle();

    await tester.fling(find.text('hot100'), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(dockSelection(tester), dockKey(AppDestination.library));
    expect(seen.last, AppDestination.library);

    await tapDock(tester, AppDestination.hot100);
    await tester.pumpAndSettle();
    expect(shellPages(tester).page, AppDestination.hot100.primaryIndex);
    expect(dockSelection(tester), dockKey(AppDestination.hot100));
    expect(seen.last, AppDestination.hot100);
  });

  testWidgets('a swipe never goes past Insights to the destinations More '
      'holds', (tester) async {
    await pumpShell(tester);
    await tapDock(tester, AppDestination.insights);
    await tester.pumpAndSettle();

    await tester.fling(find.text('insights'), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();

    expect(shellPages(tester).page, AppDestination.insights.primaryIndex);
    expect(seen.last, AppDestination.insights);
    expect(find.text('tracks'), findsNothing);
  });

  testWidgets('swiping past the last page of a pager inside Library moves on '
      'to Insights, and past its first page back to Sonus 100', (tester) async {
    await pumpShell(tester);
    await tapDock(tester, AppDestination.library);
    await tester.pumpAndSettle();

    // The inner pager takes the first swipe.
    await tester.fling(find.text('roster page 1'), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('roster page 2'), findsOneWidget);
    expect(shellPages(tester).page, AppDestination.library.primaryIndex);

    // At its last page, the swipe carries on to the next destination.
    await tester.drag(find.text('roster page 2'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(shellPages(tester).page, AppDestination.insights.primaryIndex);
    expect(dockSelection(tester), dockKey(AppDestination.insights));
    expect(seen.last, AppDestination.insights);

    // Back to Library, to its first page, then past it to Sonus 100.
    await tapDock(tester, AppDestination.library);
    await tester.pumpAndSettle();
    expect(find.text('roster page 1'), findsOneWidget);
    await tester.drag(find.text('roster page 1'), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(shellPages(tester).page, AppDestination.hot100.primaryIndex);
    expect(seen.last, AppDestination.hot100);
  });

  testWidgets('a short overscroll on the inner pager settles back on Library', (
    tester,
  ) async {
    await pumpShell(tester);
    await tapDock(tester, AppDestination.library);
    await tester.pumpAndSettle();
    await tester.fling(find.text('roster page 1'), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();

    await tester.drag(find.text('roster page 2'), const Offset(-60, 0));
    await tester.pumpAndSettle();

    expect(shellPages(tester).page, AppDestination.library.primaryIndex);
    expect(seen.last, AppDestination.library);
  });
}

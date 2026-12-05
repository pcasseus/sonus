// Phase 3 cover navigation: a tap opens the cover's subject; screen readers
// get the same action with a spoken hint; a tap neither pauses rotation for
// good nor counts as a swipe.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';

import '../../support/homecoming_cover_fixtures.dart';

Future<List<MagazineCover>> _pump(
  WidgetTester tester,
  MagazineIssueSnapshot issue,
) async {
  tester.view.physicalSize = const Size(393, 852) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final opened = <MagazineCover>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(
        body: MagazineCoverPager(
          issue: issue,
          onOpenCover: opened.add,
          openHintFor: (cover) => CoverDestination.of(cover)?.hint,
          onImportMusic: () {},
        ),
      ),
    ),
  );
  return opened;
}

MagazineCoverPagerState _state(WidgetTester tester) =>
    tester.state<MagazineCoverPagerState>(find.byType(MagazineCoverPager));

void main() {
  testWidgets('a tap opens the cover shown, and stays automatic', (
    tester,
  ) async {
    final issue = threeCoverIssue();
    final opened = await _pump(tester, issue);
    await tester.tap(find.byKey(const ValueKey('magazine-cover-0')));
    await tester.pump();
    expect(opened, [issue.covers.first]);
    expect(_state(tester).mode, MagazineRotationMode.automatic);
    expect(_state(tester).isRotating, isTrue, reason: 'released: restarts');
  });

  testWidgets('screen readers: the summary has an open action and hint', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final issue = threeCoverIssue();
    final opened = await _pump(tester, issue);
    final node = find.semantics.byLabel(RegExp('^Artist cover'));
    final data = node.evaluate().single.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    final hint = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction.overridingAction(
        hint: 'Opens Mira Solenne',
        action: SemanticsAction.tap,
      ),
    );
    expect(data.customSemanticsActionIds, contains(hint));
    tester.semantics.tap(node);
    await tester.pump();
    expect(opened, [issue.covers.first]);
    semantics.dispose();
  });

  testWidgets('Welcome and a removed artist open nothing', (tester) async {
    final semantics = tester.ensureSemantics();
    var opened = await _pump(tester, issueOf([const WelcomeMagazineCover()]));
    await tester.tap(find.byKey(const ValueKey('magazine-cover-0')));
    expect(opened, isEmpty);
    // The Import music button still works on its own.
    expect(find.text('Import music'), findsOneWidget);

    opened = await _pump(tester, issueOf([artistCover(historical: true)]));
    await tester.tap(find.byKey(const ValueKey('magazine-cover-0')));
    expect(opened, isEmpty);
    final data = find.semantics
        .byLabel(RegExp('Artist cover'))
        .evaluate()
        .single
        .getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    semantics.dispose();
  });
}

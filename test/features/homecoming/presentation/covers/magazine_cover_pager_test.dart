// Interaction and accessibility tests for the hybrid cover pager (D7, user
// decisions 2026-12-04).
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';

import '../../support/homecoming_cover_fixtures.dart';

const _interval = MagazineCoverPager.rotationInterval;

Widget _app(
  Widget child, {
  bool disableAnimations = false,
  bool accessibleNavigation = false,
  bool appReducedMotion = false,
}) => MaterialApp(
  theme: ThemeData(
    brightness: Brightness.dark,
    extensions: [
      if (appReducedMotion)
        const SonusMotion(reduced: true, curve: Curves.easeOutCubic),
    ],
  ),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
        accessibleNavigation: accessibleNavigation,
      ),
      child: Scaffold(body: child),
    ),
  ),
);

MagazineCoverPagerState _state(WidgetTester tester) =>
    tester.state<MagazineCoverPagerState>(find.byType(MagazineCoverPager));

final _covers = find.descendant(
  of: find.byType(MagazineCoverPager),
  matching: find.byType(PageView),
);

int _page(WidgetTester tester) =>
    tester.widget<PageView>(_covers).controller!.page!.round();

/// The interval passes, then the turn animation runs to its end.
Future<void> _nextTurn(WidgetTester tester) async {
  await tester.pump(_interval);
  await tester.pumpAndSettle();
}

SemanticsData _summary(Pattern label) =>
    find.semantics.byLabel(label).evaluate().single.getSemanticsData();

Future<void> _pumpPager(
  WidgetTester tester, {
  MagazineIssueSnapshot? issue,
  bool active = true,
  bool disableAnimations = false,
  bool accessibleNavigation = false,
  bool appReducedMotion = false,
  VoidCallback? onImportMusic,
}) async {
  tester.view.physicalSize = const Size(393, 852) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(
      MagazineCoverPager(
        issue: issue ?? threeCoverIssue(),
        active: active,
        onImportMusic: onImportMusic,
      ),
      disableAnimations: disableAnimations,
      accessibleNavigation: accessibleNavigation,
      appReducedMotion: appReducedMotion,
    ),
  );
}

Future<void> _swipeLeft(WidgetTester tester) async {
  await tester.drag(_covers, const Offset(-300, 0));
  await tester.pumpAndSettle();
}

void main() {
  test('D7: the interval is one constant inside 6-8 seconds', () {
    expect(_interval.inMilliseconds, inInclusiveRange(6000, 8000));
  });

  group('automatic rotation', () {
    testWidgets('turns every interval, wrapping round', (tester) async {
      await _pumpPager(tester);
      expect(_page(tester), 0);
      expect(_state(tester).isRotating, isTrue);

      await tester.pump(_interval - const Duration(milliseconds: 100));
      expect(_page(tester), 0);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
      await _nextTurn(tester);
      expect(_page(tester), 2);
      await _nextTurn(tester);
      expect(_page(tester), 0);
      expect(_state(tester).mode, MagazineRotationMode.automatic);
    });

    testWidgets('App Update 1.4 final release: the next cover is built '
        'before a turn, every cover is kept once built, and screen readers '
        'see only the current one', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(tester);
      final views = find.byType(MagazineCoverView, skipOffstage: false);
      // The first frame builds only the first cover (startup).
      expect(views, findsOneWidget);
      // Once it is shown and prepared, the next one is built too.
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('magazine-cover-1'), skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.semantics.byLabel(RegExp(r'^\w+ cover, \d of 3\.')),
        findsOne,
      );
      await _nextTurn(tester);
      await _nextTurn(tester);
      final kept = {
        for (final e in views.evaluate())
          (e.widget.key, (e as StatefulElement).state),
      };
      expect(kept, hasLength(3));
      // A full round later every cover is the same, kept, instance.
      for (var i = 0; i < 3; i++) {
        await _nextTurn(tester);
        expect(
          find.semantics.byLabel(RegExp(r'^\w+ cover, \d of 3\.')),
          findsOne,
        );
      }
      expect(_page(tester), 2);
      expect({
        for (final e in views.evaluate())
          (e.widget.key, (e as StatefulElement).state),
      }, kept);
      semantics.dispose();
    });

    testWidgets('a rebuilt pager starts in step with the cover it shows '
        '(Home rebuilt after a tab switch or a Home experience change)', (
      tester,
    ) async {
      // As on Home: the pager sits under the Home list's PageStorageKey,
      // which the list itself uses to keep its scroll position.
      Widget home() => KeyedSubtree(
        key: const PageStorageKey<String>('homecoming-page'),
        child: MagazineCoverPager(issue: threeCoverIssue(), active: true),
      );
      tester.view.physicalSize = const Size(393, 852) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(home()));
      await _nextTurn(tester);
      expect(_page(tester), 1);
      // Home leaves the tree (another tab, Legacy Home) and comes back.
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(home()));
      await tester.pumpAndSettle();
      final shown = _page(tester);
      // D7: a new visit starts on the first cover, and nothing of the
      // pager's is written where the Home list keeps its scroll position.
      expect(shown, 0);
      // The indicator, the rotation and screen readers follow the page shown.
      final semantics = tester.ensureSemantics();
      expect(
        find.semantics.byLabel(
          RegExp(
            r'^\w+ cover, '
            '${shown + 1}'
            r' of 3\.',
          ),
        ),
        findsOne,
      );
      semantics.dispose();
      final before = shown;
      await _nextTurn(tester);
      expect(_page(tester), (before + 1) % 3, reason: 'rotation moves on');
    });

    testWidgets('no rotation with the system reduced-motion setting', (
      tester,
    ) async {
      await _pumpPager(tester, disableAnimations: true);
      expect(_state(tester).isRotating, isFalse);
      await tester.pump(_interval * 3);
      expect(_page(tester), 0);
      expect(
        find.byKey(const ValueKey('magazine-cover-rotation')),
        findsNothing,
      );
    });

    testWidgets("no rotation with the app's reduced-motion setting", (
      tester,
    ) async {
      await _pumpPager(tester, appReducedMotion: true);
      expect(_state(tester).isRotating, isFalse);
      expect(
        find.byKey(const ValueKey('magazine-cover-rotation')),
        findsNothing,
      );
    });

    testWidgets('no rotation while a screen reader is running', (tester) async {
      await _pumpPager(tester, accessibleNavigation: true);
      expect(_state(tester).isRotating, isFalse);
      await tester.pump(_interval * 2);
      expect(_page(tester), 0);
      expect(
        find.byKey(const ValueKey('magazine-cover-rotation')),
        findsNothing,
      );
    });

    testWidgets('reduced motion keeps swipe paging and the indicator', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(tester, disableAnimations: true);
      await _swipeLeft(tester);
      expect(_page(tester), 1);
      expect(
        find.byKey(const ValueKey('magazine-cover-dot-0')),
        findsOneWidget,
      );
      final data = _summary(RegExp(r'^Song cover, 2 of 3\.'));
      expect(data.label, startsWith('Song cover, 2 of 3.'));
      expect(data.hint, MagazineCoverPager.browseHint);
      expect(data.customSemanticsActionIds, [
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: MagazineCoverPager.nextLabel),
        ),
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: MagazineCoverPager.previousLabel),
        ),
      ]);
      semantics.dispose();
    });
  });

  group('manual mode', () {
    testWidgets('a swipe enters manual mode and announces it once', (
      tester,
    ) async {
      await _pumpPager(tester);
      await _swipeLeft(tester);
      expect(_page(tester), 1);
      expect(_state(tester).mode, MagazineRotationMode.manual);
      expect(_state(tester).isRotating, isFalse);
      expect(tester.takeAnnouncements().map((a) => a.message), [
        MagazineCoverPager.manualAnnouncement,
      ]);

      await tester.pump(_interval * 3);
      expect(_page(tester), 1, reason: 'no automatic turns in manual mode');

      await _swipeLeft(tester);
      expect(_page(tester), 2);
      expect(tester.takeAnnouncements(), isEmpty);
    });

    testWidgets('choosing a cover in the indicator enters manual mode', (
      tester,
    ) async {
      await _pumpPager(tester);
      await tester.tap(find.byKey(const ValueKey('magazine-cover-dot-2')));
      await tester.pumpAndSettle();
      expect(_page(tester), 2);
      expect(_state(tester).mode, MagazineRotationMode.manual);
    });

    testWidgets('leaving Home and returning starts automatic again', (
      tester,
    ) async {
      await _pumpPager(tester);
      await _swipeLeft(tester);
      expect(_state(tester).mode, MagazineRotationMode.manual);

      await _pumpPager(tester, active: false);
      expect(_state(tester).isRotating, isFalse);
      await _pumpPager(tester, active: true);
      expect(_state(tester).mode, MagazineRotationMode.automatic);
      expect(_state(tester).isRotating, isTrue);
      expect(tester.takeAnnouncements().length, 1, reason: 'resumes silently');
    });

    testWidgets('a covering route counts as leaving Home', (tester) async {
      tester.view.physicalSize = const Size(393, 852) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(body: MagazineCoverPager(issue: threeCoverIssue())),
        ),
      );
      await _swipeLeft(tester);
      expect(_state(tester).mode, MagazineRotationMode.manual);

      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pumpAndSettle();
      final state = tester.state<MagazineCoverPagerState>(
        find.byType(MagazineCoverPager, skipOffstage: false),
      );
      expect(state.isRotating, isFalse, reason: 'never turns offscreen');

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(_state(tester).mode, MagazineRotationMode.automatic);
      expect(_state(tester).isRotating, isTrue);
    });
  });

  group('pause and hold', () {
    testWidgets('touch and hold pauses; release restarts the full interval', (
      tester,
    ) async {
      await _pumpPager(tester);
      await tester.pump(const Duration(seconds: 5));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      await tester.pump(_interval * 2);
      expect(_page(tester), 0);
      expect(_state(tester).isRotating, isFalse);

      await gesture.up();
      await tester.pump();
      expect(_state(tester).mode, MagazineRotationMode.automatic);
      await tester.pump(_interval - const Duration(milliseconds: 100));
      expect(_page(tester), 0, reason: 'a full interval after release');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
    });

    testWidgets('the control pauses and resumes, and says so', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(tester);
      final control = find.byKey(const ValueKey('magazine-cover-rotation'));
      expect(
        tester.getSemantics(control),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          label: 'Pause automatic covers',
          value: 'Automatic, changes every 7 seconds',
          hint: 'Double tap to stop the covers changing on their own.',
        ),
      );

      await tester.tap(control);
      await tester.pump();
      expect(_state(tester).mode, MagazineRotationMode.paused);
      expect(_state(tester).isRotating, isFalse);
      expect(
        tester.getSemantics(control),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          label: 'Resume automatic covers',
          value: 'Paused',
          hint: 'Double tap to let the covers change on their own.',
        ),
      );
      await tester.pump(_interval * 2);
      expect(_page(tester), 0);

      await tester.tap(control);
      await tester.pump();
      expect(_state(tester).mode, MagazineRotationMode.automatic);
      await _nextTurn(tester);
      expect(_page(tester), 1);
      semantics.dispose();
    });

    testWidgets('after a swipe the control offers to resume (manual)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(tester);
      await _swipeLeft(tester);
      final control = find.byKey(const ValueKey('magazine-cover-rotation'));
      expect(
        tester.getSemantics(control),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          label: 'Resume automatic covers',
          value: 'Manual',
          hint: 'Double tap to let the covers change on their own.',
        ),
      );
      await tester.tap(control);
      await tester.pump();
      expect(_state(tester).mode, MagazineRotationMode.automatic);
      semantics.dispose();
    });

    testWidgets('no turning while the app is in the background', (
      tester,
    ) async {
      await _pumpPager(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(_state(tester).isRotating, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(_state(tester).isRotating, isTrue);
    });
  });

  group('assistive technology', () {
    testWidgets('each cover is one summary with its place in the issue', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(tester);
      expect(
        find.semantics.byLabel(RegExp(r'^Artist cover, 1 of 3\. Top artist')),
        findsOne,
      );
      semantics.dispose();
    });

    testWidgets('the indicator is labelled buttons with the selected cover', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(tester);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('magazine-cover-dot-1'))),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasSelectedState: true,
          isSelected: false,
          label: 'Show Top Song cover, 2 of 3',
        ),
      );
      tester.semantics.tap(
        find.semantics.byLabel('Show Top Album cover, 3 of 3'),
      );
      await tester.pumpAndSettle();
      expect(_page(tester), 2);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('magazine-cover-dot-2'))),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasSelectedState: true,
          isSelected: true,
          label: 'Show Top Album cover, 3 of 3',
        ),
      );
      semantics.dispose();
    });

    testWidgets('Next and Previous cover actions, wrapping round', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(tester, accessibleNavigation: true);
      const next = CustomSemanticsAction(label: MagazineCoverPager.nextLabel);
      const previous = CustomSemanticsAction(
        label: MagazineCoverPager.previousLabel,
      );
      tester.semantics.customAction(
        find.semantics.byLabel(RegExp('^Artist cover, 1 of 3')),
        next,
      );
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
      expect(
        tester.takeAnnouncements().map((a) => a.message),
        contains('Song cover, 2 of 3'),
        reason: 'manual turns are announced to screen readers',
      );
      tester.semantics.customAction(
        find.semantics.byLabel(RegExp('^Song cover, 2 of 3')),
        previous,
      );
      await tester.pumpAndSettle();
      tester.semantics.customAction(
        find.semantics.byLabel(RegExp('^Artist cover, 1 of 3')),
        previous,
      );
      await tester.pumpAndSettle();
      expect(_page(tester), 2);
      semantics.dispose();
    });
  });

  group('a single fallback cover', () {
    testWidgets('has no indicator, no control, no rotation, no position', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpPager(
        tester,
        issue: issueOf([const WelcomeMagazineCover()]),
        onImportMusic: () {},
      );
      expect(find.byKey(const ValueKey('magazine-cover-dot-0')), findsNothing);
      expect(
        find.byKey(const ValueKey('magazine-cover-rotation')),
        findsNothing,
      );
      expect(_state(tester).isRotating, isFalse);
      expect(
        find.semantics.byLabel(
          'Welcome cover. Your first issue. Welcome to Sonus. Import music to '
          'start your first issue.',
        ),
        findsOne,
      );
      // The Import music button stays its own control.
      expect(
        tester.getSemantics(find.widgetWithText(FilledButton, 'Import music')),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
          label: 'Import music',
        ),
      );
      semantics.dispose();
    });

    testWidgets('Import music runs the supplied action', (tester) async {
      var opened = 0;
      await _pumpPager(
        tester,
        issue: issueOf([const WelcomeMagazineCover()]),
        onImportMusic: () => opened++,
      );
      await tester.tap(find.text('Import music'));
      expect(opened, 1);
    });

    testWidgets('no button without the action', (tester) async {
      await _pumpPager(
        tester,
        issue: issueOf([
          const LibraryMagazineCover(
            songCount: 3,
            artistCount: 1,
            releaseCount: 1,
          ),
        ]),
      );
      expect(find.text('Shuffle library'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('cover gestures never move the app tabs', () {
    testWidgets('no scroll notification reaches the shell', (tester) async {
      final seen = <ScrollNotification>[];
      tester.view.physicalSize = const Size(393, 852) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              seen.add(n);
              return false;
            },
            child: Scaffold(body: MagazineCoverPager(issue: threeCoverIssue())),
          ),
        ),
      );
      await _swipeLeft(tester);
      await _swipeLeft(tester);
      // Past the last cover: overscroll the shell would hand to its tabs.
      await tester.drag(_covers, const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(_page(tester), 2);
      expect(seen, isEmpty);
    });

    testWidgets('inside swipeable tabs, swiping covers keeps the tab', (
      tester,
    ) async {
      final tabs = PageController();
      addTearDown(tabs.dispose);
      tester.view.physicalSize = const Size(393, 852) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PageView(
              controller: tabs,
              children: [
                MagazineCoverPager(issue: threeCoverIssue()),
                const Center(child: Text('Next tab')),
              ],
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.drag(_covers, const Offset(-400, 0));
        await tester.pumpAndSettle();
      }
      expect(tabs.page, 0);
      expect(_page(tester), 2);
    });
  });

  testWidgets('disposing stops the timer', (tester) async {
    await _pumpPager(tester);
    expect(_state(tester).isRotating, isTrue);
    await tester.pumpWidget(const SizedBox());
    // A pending timer would fail the test here.
  });
}

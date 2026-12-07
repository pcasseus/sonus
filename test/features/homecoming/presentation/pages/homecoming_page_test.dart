// Checkpoint D: the whole Living Magazine page. The cover first and nearly
// full-screen with the next section showing, the sections in the stored
// order and numbered as shown, the cover pausing when scrolled away or when
// Home is not the current tab, the cover and section actions, and every
// state, at phone sizes and large text.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

import '../../support/homecoming_page_fixtures.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_test_fonts.dart';

const _sectionKeys = [
  'homecoming-section-continue',
  'homecoming-section-bulletin',
  'homecoming-section-heavy',
  'homecoming-section-headlines',
];

Future<HomecomingController> _loaded(
  WidgetTester tester, [
  HomePageSources? sources,
]) async {
  final controller = (sources ?? HomePageSources()).controller();
  addTearDown(controller.dispose);
  await controller.load();
  return controller;
}

Finder _key(String key) => find.byKey(ValueKey<String>(key));

double _top(WidgetTester tester, String key) => tester.getTopLeft(_key(key)).dy;

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// Moves the page (without a fling) until [finder] is built, then puts its
/// top 120 dp below the top of the screen.
Future<void> _scrollToFinder(WidgetTester tester, Finder finder) async {
  final position = _position(tester);
  for (var step = 0; finder.evaluate().isEmpty; step++) {
    if (step > 80) fail('never built: $finder');
    position.jumpTo(position.pixels + 300);
    await tester.pump();
  }
  final target = position.pixels + tester.getTopLeft(finder.first).dy - 120;
  position.jumpTo(target.clamp(0, position.maxScrollExtent));
  await tester.pump();
}

Future<void> _scrollTo(WidgetTester tester, String key) =>
    _scrollToFinder(tester, _key(key));

/// [key]'s top within the page, whatever the scroll offset.
double _pageTop(WidgetTester tester, String key) =>
    _top(tester, key) + _position(tester).pixels;

/// Moves the page by [delta] dp, as a finger would but without a fling.
Future<void> _moveBy(WidgetTester tester, double delta) async {
  final position = _position(tester);
  position.jumpTo((position.pixels + delta).clamp(0, position.maxScrollExtent));
  await tester.pump();
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  testWidgets('the cover first, nearly full-screen, the next section '
      'showing beneath it', (tester) async {
    final controller = await _loaded(tester);
    await pumpHomecomingPage(tester, controller: controller);

    final cover = tester.getRect(_key('homecoming-cover'));
    expect(cover.top, 0);
    expect(cover.height, HomecomingPage.coverHeightFor(852));
    expect(cover.height, greaterThan(852 * 0.85));
    // The next section's rule and number show in the remaining strip.
    final next = _top(tester, 'homecoming-section-continue');
    expect(next, greaterThan(cover.bottom));
    expect(next, lessThan(852 - 40));
    expect(find.text('01'), findsOneWidget);
  });

  testWidgets('default order: Continue Listening, Hot 100 Bulletin, Heavy '
      'Rotation, Music Headlines, numbered 01-04, then the colophon', (
    tester,
  ) async {
    final controller = await _loaded(tester);
    await pumpHomecomingPage(tester, controller: controller);
    final tops = <double>[];
    for (final (i, key) in _sectionKeys.indexed) {
      await _scrollTo(tester, key);
      tops.add(_pageTop(tester, key));
      expect(
        // The section number (italic Fraunces), not Heavy Rotation's
        // upright index numerals.
        find.descendant(
          of: _key(key),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.data == '0${i + 1}' &&
                w.style?.fontStyle == FontStyle.italic,
          ),
        ),
        findsOneWidget,
        reason: key,
      );
    }
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: _sectionKeys[i]);
    }
    await _scrollToFinder(tester, find.text('SONUS · DECEMBER 2026 ISSUE'));
    expect(find.text('SONUS · DECEMBER 2026 ISSUE'), findsOneWidget);
  });

  testWidgets('a stored layout: hidden sections are left out and the rest '
      'renumbered in their stored order', (tester) async {
    final sources = HomePageSources()
      ..storedLayout = storedLayout(
        order: [
          'headlines',
          'hot100_bulletin',
          'continue_listening',
          'heavy_rotation',
        ],
        hidden: ['heavy_rotation'],
      );
    final controller = await _loaded(tester, sources);
    await pumpHomecomingPage(tester, controller: controller);

    expect(
      find.descendant(
        of: _key('homecoming-section-headlines'),
        matching: find.text('01'),
      ),
      findsOneWidget,
    );
    await _scrollTo(tester, 'homecoming-section-continue');
    expect(
      find.descendant(
        of: _key('homecoming-section-continue'),
        matching: find.text('03'),
      ),
      findsOneWidget,
    );
    await _scrollToFinder(tester, find.text('SONUS · DECEMBER 2026 ISSUE'));
    expect(_key('homecoming-section-heavy'), findsNothing);
  });

  testWidgets('the cover opens its subject; sections act through the same '
      'actions', (tester) async {
    final actions = RecordingActions();
    final controller = await _loaded(tester);
    await pumpHomecomingPage(tester, controller: controller, actions: actions);

    await tester.tap(_key('magazine-cover-open'));
    await _scrollTo(tester, 'homecoming-continue-song-glass');
    await tester.tap(_key('homecoming-continue-song-glass'));
    await _scrollTo(tester, 'homecoming-bulletin-1');
    await tester.tap(_key('homecoming-bulletin-1'));
    await _scrollTo(tester, 'homecoming-heavy-1');
    await tester.tap(_key('homecoming-heavy-1'));
    await _scrollTo(tester, 'homecoming-headline-m-4');
    await tester.tap(_key('homecoming-headline-m-4'));

    expect(actions.log, [
      'open artist artist-mira',
      'resume song-glass',
      'song song-1',
      'play song-rot-0 of 10',
      'story m-4',
    ]);
  });

  testWidgets('the cover turns only while it is mostly on screen', (
    tester,
  ) async {
    final controller = await _loaded(tester);
    await pumpHomecomingPage(tester, controller: controller);
    MagazineCoverPagerState pager() =>
        tester.state<MagazineCoverPagerState>(find.byType(MagazineCoverPager));
    HomecomingPageState page() =>
        tester.state<HomecomingPageState>(find.byType(HomecomingPage));

    expect(page().coverActive, isTrue);
    expect(pager().isRotating, isTrue);

    await _moveBy(tester, 300);
    expect(page().coverActive, isTrue, reason: 'still mostly in view');

    await _moveBy(tester, 300);
    expect(page().coverActive, isFalse);
    expect(pager().isRotating, isFalse);

    await _moveBy(tester, -900);
    expect(page().coverActive, isTrue);
    expect(pager().isRotating, isTrue);
  });

  testWidgets('the cover pauses while another tab is current', (tester) async {
    final shell = AppShellController();
    addTearDown(shell.dispose);
    final controller = await _loaded(tester);
    await pumpHomecomingPage(tester, controller: controller, shell: shell);
    MagazineCoverPagerState pager() =>
        tester.state<MagazineCoverPagerState>(find.byType(MagazineCoverPager));

    expect(pager().isRotating, isTrue);
    shell.selectDestination(AppDestination.library);
    await tester.pump();
    expect(pager().isRotating, isFalse);
    shell.selectDestination(AppDestination.home);
    await tester.pump();
    expect(pager().isRotating, isTrue);
  });

  testWidgets('while loading: the cover placeholder and quiet sections', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final sources = HomePageSources()..hold = Completer<void>();
    final controller = sources.controller();
    addTearDown(controller.dispose);
    await pumpHomecomingPage(tester, controller: controller);
    await tester.pump();

    expect(
      find.semantics.byLabel(HomecomingSectionCopy.coverLoading),
      findsOne,
    );
    expect(find.byType(MagazineCoverPager), findsNothing);
    expect(find.semantics.byLabel('Loading Continue Listening'), findsOne);
    semantics.dispose();
  });

  testWidgets('a failed cover says so; the sections still load', (
    tester,
  ) async {
    final sources = HomePageSources()..coverError = StateError('no covers');
    final controller = await _loaded(tester, sources);
    await pumpHomecomingPage(tester, controller: controller);

    expect(find.text(HomecomingSectionCopy.coverFailed), findsOneWidget);
    await _scrollTo(tester, 'homecoming-continue-song-glass');
    expect(_key('homecoming-continue-song-glass'), findsOneWidget);
  });

  testWidgets('without a Homecoming scope: only the placeholder', (
    tester,
  ) async {
    await pumpHomecomingPage(tester);
    expect(_key('homecoming-cover'), findsOneWidget);
    expect(_key('homecoming-section-continue'), findsNothing);
  });

  testWidgets('phone sizes and large text, top to bottom: no overflow', (
    tester,
  ) async {
    const devices = [Size(320, 693), Size(360, 640), Size(393, 852)];
    for (final size in devices) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        final controller = await _loaded(tester);
        await pumpHomecomingPage(
          tester,
          controller: controller,
          size: size,
          textScale: scale,
        );
        expect(tester.takeException(), isNull, reason: '$size $scale cover');
        for (final key in _sectionKeys) {
          await _scrollTo(tester, key);
          expect(tester.takeException(), isNull, reason: '$size $scale $key');
        }
        await _scrollToFinder(tester, find.textContaining('ISSUE'));
        expect(tester.takeException(), isNull, reason: '$size $scale end');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}

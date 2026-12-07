// Perf Agent C (App Update 1.4): the Living Magazine rebuilds only what
// changed. Scrolling through the shell's collapsing title row, a change to
// one section's data, the shared Moments source and playback ticks leave
// the cover and the other sections alone; a real change still shows; and
// nothing turns or schedules frames while Home is covered, backgrounded or
// on another tab. Counts from `debugOnRebuildDirtyWidget` (see
// homecoming_rebuild_measure_test.dart for the full measurements).
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/homecoming/application/sources/published_moments.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';

import '../../support/homecoming_page_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

const _cover = ['MagazineCoverPager', 'MagazineCoverView'];
const _sections = [
  'ContinueListeningSection',
  'Hot100BulletinSection',
  'HeavyRotationSection',
  'MusicHeadlinesSection',
];

/// Rebuilds of the cover and of each section, by widget type.
class _Rebuilds {
  _Rebuilds() {
    debugOnRebuildDirtyWidget = (element, _) {
      final name = element.widget.runtimeType.toString();
      if (_cover.contains(name) || _sections.contains(name)) {
        counts[name] = (counts[name] ?? 0) + 1;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
  }

  final Map<String, int> counts = {};

  int of(String name) => counts[name] ?? 0;

  int get cover => _cover.fold(0, (sum, name) => sum + of(name));

  int get sections => _sections.fold(0, (sum, name) => sum + of(name));

  void reset() => counts.clear();
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  late HomePageSources sources;
  late HomecomingController controller;
  late RecordingEngine engine;
  final navigatorKey = GlobalKey<NavigatorState>();
  var clock = DateTime.utc(2026, 12, 4, 21);

  Future<void> pumpShell(WidgetTester tester) async {
    setPhone(tester);
    clock = DateTime.utc(2026, 12, 4, 21);
    sources = HomePageSources();
    controller = sources.controller();
    addTearDown(controller.dispose);
    await controller.load();
    engine = RecordingEngine();
    addTearDown(engine.dispose);
    final coordinator = PlaybackCoordinator(engine: engine);
    final playbackState = PlaybackStateController(coordinator: coordinator);
    addTearDown(playbackState.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<PlaybackStateController>.value(
            value: playbackState,
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: homecomingTheme(),
          home: AppShellPage(
            pageBuilder: (destination) => destination == AppDestination.home
                ? ChangeNotifierProvider<HomecomingController?>.value(
                    value: controller,
                    child: HomecomingPage(
                      actions: RecordingActions(),
                      now: () => clock,
                      toLocal: (instant) => instant.toUtc(),
                    ),
                  )
                : Center(child: Text(destination.name)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  ScrollPosition pagePosition(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(HomecomingPage),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  MagazineCoverPagerState pager(WidgetTester tester) =>
      tester.state<MagazineCoverPagerState>(
        find.byType(MagazineCoverPager, skipOffstage: false),
      );

  AppShellController shell(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).first).read<AppShellController>();

  /// Pumps [frames] frames 100 ms apart; how many had a frame requested.
  Future<int> framesRequestedWhileIdle(
    WidgetTester tester, {
    int frames = 50,
  }) async {
    var requested = 0;
    for (var i = 0; i < frames; i++) {
      if (SchedulerBinding.instance.hasScheduledFrame) requested++;
      await tester.pump(const Duration(milliseconds: 100));
    }
    return requested;
  }

  group('scrolling', () {
    testWidgets('through the title row collapse rebuilds neither the cover '
        'nor any section (it rebuilt all of them every frame)', (tester) async {
      await pumpShell(tester);
      final rebuilds = _Rebuilds();
      final position = pagePosition(tester);
      for (var offset = 1; offset <= 56; offset++) {
        position.jumpTo(offset.toDouble());
        await tester.pump();
      }
      expect(rebuilds.sections, 0, reason: '${rebuilds.counts}');
      expect(rebuilds.cover, 0, reason: '${rebuilds.counts}');
    });

    testWidgets('the cover leaving view rebuilds only the cover, which '
        'stops turning', (tester) async {
      await pumpShell(tester);
      expect(pager(tester).isRotating, isTrue);
      final rebuilds = _Rebuilds();
      final position = pagePosition(tester);
      for (var offset = 10; offset <= 1500; offset += 10) {
        position.jumpTo(offset.toDouble());
        await tester.pump();
      }
      expect(rebuilds.sections, 0, reason: '${rebuilds.counts}');
      expect(rebuilds.of('MagazineCoverPager'), 1);
      expect(pager(tester).isRotating, isFalse);
    });
  });

  group('data changes', () {
    testWidgets('the shared Moments source notifying with nothing new '
        'rebuilds neither the cover nor any section', (tester) async {
      await pumpShell(tester);
      final rebuilds = _Rebuilds();
      for (var i = 0; i < 20; i++) {
        sources.moments.value = sources.moments.read();
        await tester.pump();
      }
      expect(rebuilds.sections, 0, reason: '${rebuilds.counts}');
      expect(rebuilds.cover, 0, reason: '${rebuilds.counts}');
    });

    testWidgets('a full refresh rebuilds only the sections whose data '
        'changed', (tester) async {
      await pumpShell(tester);
      final rebuilds = _Rebuilds();
      await controller.refresh();
      await tester.pump();
      // The fixtures return the same snapshots; the Bulletin's is rebuilt
      // from the chart weeks on every read.
      expect(rebuilds.of('Hot100BulletinSection'), 1);
      expect(rebuilds.of('ContinueListeningSection'), 0);
      expect(rebuilds.of('HeavyRotationSection'), 0);
      expect(rebuilds.of('MusicHeadlinesSection'), 0);
      expect(rebuilds.cover, 0);
    });

    testWidgets('new Moments stories rebuild Music Headlines only, and '
        'show', (tester) async {
      await pumpShell(tester);
      final rebuilds = _Rebuilds();
      sources.moments.value = PublishedMoments.ready(
        headlineStories().skip(1).toList(),
      );
      await tester.pump();
      expect(rebuilds.of('MusicHeadlinesSection'), 1);
      expect(rebuilds.sections, 1, reason: '${rebuilds.counts}');
      expect(rebuilds.cover, 0);
      // The old lead story is gone; the next one leads.
      expect(
        find.textContaining('holds at #1 on the Sonus', skipOffstage: false),
        findsNothing,
      );
      expect(
        find.textContaining('climbs 9 spots', skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('a story age still moves on with the clock', (tester) async {
      await pumpShell(tester);
      // The lead story was published at 09:00; it is 21:00.
      expect(find.textContaining('12H', skipOffstage: false), findsWidgets);
      final rebuilds = _Rebuilds();
      // Seconds later, the same ages: a refresh of Home rebuilds nothing
      // here. (An unchanged Moments notification no longer reaches Home
      // at all, so a refresh is what rebuilds it.)
      clock = clock.add(const Duration(seconds: 20));
      await controller.refresh();
      await tester.pump();
      expect(rebuilds.of('MusicHeadlinesSection'), 0);
      // An hour later, the next rebuild of Home shows the new age.
      clock = clock.add(const Duration(hours: 1));
      await controller.refresh();
      await tester.pump();
      expect(rebuilds.of('MusicHeadlinesSection'), 1);
      expect(find.textContaining('13H', skipOffstage: false), findsWidgets);
      expect(find.textContaining('12H', skipOffstage: false), findsNothing);
    });

    testWidgets('removing a song from Continue Listening rebuilds that '
        'section only', (tester) async {
      await pumpShell(tester);
      final item = controller.continueListening.value!.items.first;
      final rebuilds = _Rebuilds();
      await controller.removeFromContinueListening(item);
      await tester.pump();
      expect(rebuilds.of('ContinueListeningSection'), greaterThan(0));
      expect(rebuilds.of('HeavyRotationSection'), 0);
      expect(rebuilds.of('Hot100BulletinSection'), 0);
      expect(rebuilds.of('MusicHeadlinesSection'), 0);
      expect(
        controller.continueListening.value!.items.map((i) => i.track.songId),
        isNot(contains(item.track.songId)),
      );
    });
  });

  testWidgets('100 playback position ticks rebuild nothing on Home', (
    tester,
  ) async {
    await pumpShell(tester);
    // Off the cover, so its own turning is not counted.
    pagePosition(tester).jumpTo(1500);
    await tester.pump();
    await tester.pump();
    final rebuilds = _Rebuilds();
    var pageBuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      final name = element.widget.runtimeType.toString();
      if (name == 'HomecomingPage') pageBuilds++;
      if (_cover.contains(name) || _sections.contains(name)) {
        rebuilds.counts[name] = (rebuilds.counts[name] ?? 0) + 1;
      }
    };
    for (var i = 1; i <= 100; i++) {
      engine.emit(PlaybackState(position: Duration(milliseconds: 200 * i)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(pageBuilds, 0);
    expect(rebuilds.sections, 0);
    expect(rebuilds.cover, 0);
  });

  group('while Home is hidden', () {
    testWidgets('covered by a route: no turn pending, no frames, and a data '
        'change rebuilds no section', (tester) async {
      await pumpShell(tester);
      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('pushed')),
        ),
      );
      await tester.pumpAndSettle();
      expect(pager(tester).isRotating, isFalse);
      expect(await framesRequestedWhileIdle(tester), 0);
      final rebuilds = _Rebuilds();
      sources.moments.value = sources.moments.read();
      await tester.pump();
      expect(rebuilds.sections, 0);
      expect(rebuilds.cover, 0);
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(pager(tester).isRotating, isTrue);
    });

    testWidgets('backgrounded: no turn pending and no frames', (tester) async {
      await pumpShell(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(pager(tester).isRotating, isFalse);
      expect(await framesRequestedWhileIdle(tester), 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(pager(tester).isRotating, isTrue);
    });

    testWidgets('on another tab: Home is gone, no frames; returning reloads '
        'nothing', (tester) async {
      await pumpShell(tester);
      final loads =
          sources.coverLoads + sources.continueLoads + sources.heavyLoads;
      shell(tester).requestDestination(AppDestination.hot100);
      await tester.pumpAndSettle();
      expect(find.byType(HomecomingPage, skipOffstage: false), findsNothing);
      expect(await framesRequestedWhileIdle(tester), 0);
      shell(tester).requestDestination(AppDestination.home);
      await tester.pumpAndSettle();
      expect(find.byType(HomecomingPage), findsOneWidget);
      expect(
        sources.coverLoads + sources.continueLoads + sources.heavyLoads,
        loads,
      );
    });
  });
}

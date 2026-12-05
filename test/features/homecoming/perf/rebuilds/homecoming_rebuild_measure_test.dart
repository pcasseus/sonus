// Perf Agent C (App Update 1.4): measures how much of the Living Magazine
// rebuilds in each everyday scenario, inside the real app shell. Prints one
// `PERF {...}` line per scenario; asserts nothing about the counts (the
// regression tests do). Counts, not timings: desktop timings say nothing
// about the phone.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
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
import '../../support/homecoming_test_fonts.dart';

const _tracked = [
  'HomecomingPage',
  'CustomScrollView',
  'MagazineCoverPager',
  'MagazineCoverView',
  'ContinueListeningSection',
  'Hot100BulletinSection',
  'HeavyRotationSection',
  'MusicHeadlinesSection',
];

class _Counter {
  final Map<String, int> counts = {};
  final Map<String, int> all = {};
  int total = 0;

  /// The most rebuilt widget types since [start].
  Map<String, int> top(int n) {
    final sorted = all.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in sorted.take(n)) e.key: e.value};
  }

  void start() {
    counts.clear();
    all.clear();
    total = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      total++;
      final name = element.widget.runtimeType.toString();
      all[name] = (all[name] ?? 0) + 1;
      if (_tracked.contains(name)) counts[name] = (counts[name] ?? 0) + 1;
    };
  }

  Map<String, Object> stop() {
    debugOnRebuildDirtyWidget = null;
    return {
      for (final name in _tracked) name: counts[name] ?? 0,
      'allElements': total,
    };
  }
}

void _report(String scenario, Map<String, Object> data) {
  // ignore: avoid_print
  print('PERF ${jsonEncode({'scenario': scenario, ...data})}');
}

/// Pumps [frames] frames [step] apart; how many of them had a frame
/// scheduled beforehand (requested by something), and the most transient
/// callbacks (tickers) seen.
Future<Map<String, Object>> _idle(
  WidgetTester tester, {
  int frames = 100,
  Duration step = const Duration(milliseconds: 100),
}) async {
  var scheduled = 0;
  var maxTransient = 0;
  for (var i = 0; i < frames; i++) {
    if (SchedulerBinding.instance.hasScheduledFrame) scheduled++;
    final transient = tester.binding.transientCallbackCount;
    if (transient > maxTransient) maxTransient = transient;
    await tester.pump(step);
  }
  return {'framesRequested': scheduled, 'maxTransientCallbacks': maxTransient};
}

void main() {
  setUpAll(loadHomecomingTestFonts);
  tearDown(() => debugOnRebuildDirtyWidget = null);

  late HomecomingController controller;
  late HomePageSources sources;
  late RecordingEngine engine;
  final navigatorKey = GlobalKey<NavigatorState>();

  Future<void> pumpShell(WidgetTester tester, {bool preload = true}) async {
    setPhone(tester);
    sources = HomePageSources();
    controller = sources.controller();
    addTearDown(controller.dispose);
    if (preload) await controller.load();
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
                      now: () => DateTime.utc(2026, 12, 4, 21),
                      toLocal: (instant) => instant.toUtc(),
                    ),
                  )
                : Center(child: Text(destination.name)),
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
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

  final counter = _Counter();

  testWidgets('initial load (controller already loaded)', (tester) async {
    counter.start();
    await pumpShell(tester);
    await settle(tester);
    _report('initial-preloaded', counter.stop());
  });

  testWidgets('initial load (page asks the controller to load)', (
    tester,
  ) async {
    var notifies = 0;
    counter.start();
    await pumpShell(tester, preload: false);
    controller.addListener(() => notifies++);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    _report('initial-lazy-load', {
      ...counter.stop(),
      'controllerNotifies': notifies,
    });
  });

  testWidgets('a full refresh (listening recorded / library edited)', (
    tester,
  ) async {
    await pumpShell(tester);
    await settle(tester);
    var notifies = 0;
    controller.addListener(() => notifies++);
    counter.start();
    await controller.refresh();
    await tester.pump();
    await tester.pump();
    _report('refresh', {...counter.stop(), 'controllerNotifies': notifies});
  });

  testWidgets('Moments source notifies 20 times (shared Charts source)', (
    tester,
  ) async {
    await pumpShell(tester);
    await settle(tester);
    counter.start();
    for (var i = 0; i < 20; i++) {
      sources.moments.value = sources.moments.read();
      await tester.pump();
    }
    _report('moments-notify-x20', counter.stop());
  });

  testWidgets('song change (Continue Listening refresh)', (tester) async {
    await pumpShell(tester);
    await settle(tester);
    counter.start();
    await controller.refreshContinueListening();
    await tester.pump();
    _report('continue-refresh', counter.stop());
  });

  testWidgets('100 playback position ticks', (tester) async {
    await pumpShell(tester);
    await settle(tester);
    counter.start();
    for (var i = 1; i <= 100; i++) {
      engine.emit(PlaybackState(position: Duration(milliseconds: 200 * i)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    _report('playback-ticks-x100', counter.stop());
  });

  testWidgets('scroll: 56 px through the header collapse, 1 px a frame', (
    tester,
  ) async {
    await pumpShell(tester);
    await settle(tester);
    final position = pagePosition(tester);
    counter.start();
    for (var i = 1; i <= 56; i++) {
      position.jumpTo(i.toDouble());
      await tester.pump();
    }
    final top = counter.top(12);
    _report('scroll-collapse-56px', {...counter.stop(), 'top': top});
  });

  testWidgets('scroll: 400 px below the collapse, 2 px a frame', (
    tester,
  ) async {
    await pumpShell(tester);
    await settle(tester);
    final position = pagePosition(tester);
    position.jumpTo(100);
    await tester.pump();
    await tester.pump();
    counter.start();
    for (var i = 1; i <= 200; i++) {
      position.jumpTo(100 + 2.0 * i);
      await tester.pump();
    }
    _report('scroll-below-400px', counter.stop());
  });

  testWidgets('scroll: a fling-sized drag through the whole page', (
    tester,
  ) async {
    await pumpShell(tester);
    await settle(tester);
    final position = pagePosition(tester);
    counter.start();
    for (var i = 1; i <= 150; i++) {
      position.jumpTo(10.0 * i);
      await tester.pump();
    }
    _report('scroll-1500px-10px-steps', counter.stop());
  });

  testWidgets('one automatic cover turn', (tester) async {
    await pumpShell(tester);
    await settle(tester);
    expect(pager(tester).isRotating, isTrue);
    counter.start();
    await tester.pump(MagazineCoverPager.rotationInterval);
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    _report('cover-auto-turn', counter.stop());
  });

  testWidgets('idle on Home for 10 s', (tester) async {
    await pumpShell(tester);
    await settle(tester);
    counter.start();
    final idle = await _idle(tester);
    _report('idle-home-10s', {...counter.stop(), ...idle});
  });

  testWidgets('switch to Hot 100 and back', (tester) async {
    await pumpShell(tester);
    await settle(tester);
    final loads = [
      sources.coverLoads,
      sources.continueLoads,
      sources.heavyLoads,
    ];
    counter.start();
    shell(tester).requestDestination(AppDestination.hot100);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final away = counter.stop();
    final mountedAway = find.byType(HomecomingPage).evaluate().isNotEmpty;
    counter.start();
    final idle = await _idle(tester, frames: 50);
    final idleAway = counter.stop();
    counter.start();
    shell(tester).requestDestination(AppDestination.home);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final back = counter.stop();
    _report('tab-away', {...away, 'homeMountedWhileAway': mountedAway});
    _report('tab-away-idle-5s', {...idleAway, ...idle});
    _report('tab-back', {
      ...back,
      'reloads':
          sources.coverLoads +
          sources.continueLoads +
          sources.heavyLoads -
          loads.reduce((a, b) => a + b),
    });
  });

  testWidgets('a tab tap from Home to Settings', (tester) async {
    await pumpShell(tester);
    await settle(tester);
    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final key = element.widget.key;
      if (!builtOnce &&
          key is PageStorageKey<String> &&
          key.value.startsWith('app-page-')) {
        built.add(key.value.substring('app-page-'.length));
      }
    };
    shell(tester).requestDestination(AppDestination.settings);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    _report('tab-tap-home-to-settings', {'destinationPagesBuilt': built});
  });

  testWidgets('a route pushed over Home, then idle, then popped', (
    tester,
  ) async {
    await pumpShell(tester);
    await settle(tester);
    counter.start();
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('pushed')),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final push = counter.stop();
    final rotating = pager(tester).isRotating;
    counter.start();
    final idle = await _idle(tester);
    final idleCovered = counter.stop();
    counter.start();
    sources.moments.value = sources.moments.read();
    await tester.pump();
    final notifyCovered = counter.stop();
    counter.start();
    navigatorKey.currentState!.pop();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final pop = counter.stop();
    _report('route-push', {...push, 'coverRotatingWhileCovered': rotating});
    _report('route-covered-idle-10s', {...idleCovered, ...idle});
    _report('route-covered-moments-notify', notifyCovered);
    _report('route-pop', {
      ...pop,
      'coverRotatingAfterPop': pager(tester).isRotating,
    });
  });

  testWidgets('app paused (backgrounded), idle, resumed', (tester) async {
    await pumpShell(tester);
    await settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    final rotating = pager(tester).isRotating;
    counter.start();
    final idle = await _idle(tester);
    final background = counter.stop();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    _report('background-idle-10s', {
      ...background,
      ...idle,
      'coverRotatingWhilePaused': rotating,
      'coverRotatingAfterResume': pager(tester).isRotating,
    });
  });
}

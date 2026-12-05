// A HomecomingController over fixture sources, and the page pumped above
// it, for the Phase 3 page tests and renders.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/services/home_layout_preferences_store.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';

import 'homecoming_chart_fixtures.dart';
import 'homecoming_cover_fixtures.dart';
import 'homecoming_page_harness.dart';
import 'homecoming_section_fixtures.dart';

/// Fixture sources for every Home section.
class HomePageSources {
  HomePageSources() {
    store = ReadOnlyChartStore([
      chartWeek(DateTime.utc(2026, 11, 22)),
      chartWeek(DateTime.utc(2026, 11, 15)),
      chartWeek(DateTime.utc(2026, 11, 22), type: ChartType.albums),
    ]);
  }

  late ReadOnlyChartStore store;
  final moments = FakeMomentsReader();
  MagazineIssueSnapshot issue = threeCoverIssue();
  ContinueListeningSnapshot continueListening = continueSnapshot();
  HeavyRotationSnapshot heavy = rotationSnapshot();
  Object? coverError;
  String? storedLayout;

  /// While set, every loader waits for it (a Home still loading).
  Completer<void>? hold;

  /// Phase 5: layout reads and writes (the stored JSON, in order); a read
  /// waits for [layoutReadHold] while set; writes throw [layoutSaveError].
  int layoutReads = 0;
  final List<String> layoutWrites = [];
  Completer<void>? layoutReadHold;
  Object? layoutSaveError;

  /// How many times each loader ran.
  int coverLoads = 0;
  int continueLoads = 0;
  int heavyLoads = 0;

  HomecomingController controller() => HomecomingController(
    covers: ({required referenceLocal, required charts}) async {
      coverLoads++;
      await hold?.future;
      if (coverError case final error?) throw error;
      return issue;
    },
    continueListening:
        ({required referenceLocal, excludeSongId, dismissals}) async {
          continueLoads++;
          await hold?.future;
          return continueListening;
        },
    heavyRotation: ({required referenceLocal}) async {
      heavyLoads++;
      await hold?.future;
      return heavy;
    },
    chartWeeks: RepositoryFinalizedChartWeeksReader(store),
    moments: moments,
    layoutStore: HomeLayoutPreferencesStore.forTesting(
      getString: (_) async {
        layoutReads++;
        await layoutReadHold?.future;
        return storedLayout;
      },
      setString: (_, value) async {
        if (layoutSaveError case final error?) throw error;
        layoutWrites.add(value);
        storedLayout = value;
      },
    ),
    now: () => homeNow,
  );
}

/// A stored layout, as the preferences store writes it.
String storedLayout({
  required List<String> order,
  List<String> hidden = const [],
}) =>
    '{"version":1,"order":[${order.map((s) => '"$s"').join(',')}],'
    '"hidden":[${hidden.map((s) => '"$s"').join(',')}]}';

/// The page above [controller] (none if null), at a phone size.
Future<void> pumpHomecomingPage(
  WidgetTester tester, {
  HomecomingController? controller,
  HomecomingActions actions = const HomecomingActions(),
  AppShellController? shell,
  Size size = const Size(393, 852),
  double ratio = 2,
  double textScale = 1,
  bool accessibleNavigation = false,
  ThemeData? theme,
  CoverArtworkInsights? insights,
  Key? pageKey,
  Key? captureKey,
  double Function(double viewportHeight)? coverHeightRule,
}) async {
  setPhone(tester, size: size, ratio: ratio);
  Widget page = HomecomingPage(
    key: pageKey,
    debugCoverHeightRule: coverHeightRule,
    actions: actions,
    insights: insights,
    now: () => DateTime.utc(2026, 12, 4, 21),
    toLocal: (instant) => instant.toUtc(),
  );
  page = ChangeNotifierProvider<HomecomingController?>.value(
    value: controller,
    child: page,
  );
  if (shell != null) {
    page = ChangeNotifierProvider<AppShellController>.value(
      value: shell,
      child: page,
    );
  }
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? homecomingTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            accessibleNavigation: accessibleNavigation,
          ),
          child: RepaintBoundary(
            key: captureKey,
            child: Scaffold(body: page),
          ),
        ),
      ),
    ),
  );
}

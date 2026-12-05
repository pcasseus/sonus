// Home startup benchmark (App Update 1.4 performance pass, Agent A).
//
// Mounts the app's real HomeScope, ChartsScope and HomecomingScope (the
// order sonus_app.dart uses, HomecomingScope with autoLoad false) over a
// throwaway copy of a real library database and measures what each scope
// reads at startup:
// - Original Home shown: the Living Magazine is never asked to load.
// - Living Magazine shown: its page asks for the first load at once.
//
// Skipped unless a database is named:
//   flutter test test/features/homecoming/perf/home_startup_bench_test.dart \
//     --dart-define=SONUS_PERF_DB=<path to a library database copy>

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/application/services/listening_artist_attribution.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_session_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/moment_rules_activation.dart';
import 'package:sonus_next/features/charts/application/services/moments_last_seen_store.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/charts/presentation/scopes/charts_scope.dart';
import 'package:sonus_next/features/home/presentation/controllers/home_controller.dart';
import 'package:sonus_next/features/home/presentation/scopes/home_scope.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_dismissal_store.dart';
import 'package:sonus_next/features/homecoming/application/services/home_layout_preferences_store.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/scopes/homecoming_scope.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/library_organization_service.dart';

import 'perf_db.dart';

class _MemoryRulesStore implements MomentRulesActivationStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read() async => _values['start'];

  @override
  Future<void> write(String activatedAtUtc) async =>
      _values['start'] = activatedAtUtc;

  @override
  Future<String?> readCatalogStart(int version) async =>
      _values['catalog$version'];

  @override
  Future<void> writeCatalogStart(int version, String fromUtc) async =>
      _values['catalog$version'] = fromUtc;
}

class _MemoryLastSeen implements MomentsLastSeenStore {
  MomentsSeenMark? _mark;

  @override
  Future<MomentsSeenMark?> read() async => _mark;

  @override
  Future<void> write(MomentsSeenMark newestSeen) async => _mark = newestSeen;
}

class _Captured {
  HomeController? home;
  ChartsController? charts;
  HomecomingController? homecoming;
}

Widget _app(PerfLibrary perf, _Captured captured, LibraryChangeSignal changes) {
  final rules = _MemoryRulesStore();
  final prefs = <String, String>{};
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: perf.appDatabase),
        Provider<LibraryQueryRepository?>.value(value: perf.library),
        Provider<QualifiedPlayRepository?>.value(value: perf.qualifiedPlays),
        Provider<PlaybackSessionRepository?>.value(
          value: perf.playbackSessions,
        ),
        Provider<PlaybackListeningSegmentRepository?>.value(
          value: perf.listeningSegments,
        ),
        Provider<LibraryOrganizationService?>.value(value: perf.organization),
        Provider<ListeningArtistAttribution?>.value(value: perf.attribution),
      ],
      child: HomeScope(
        changes: changes,
        child: ChartsScope(
          changes: changes,
          momentsLastSeen: _MemoryLastSeen(),
          momentRulesActivation: MomentRulesActivation(store: rules),
          child: HomecomingScope(
            autoLoad: false,
            changes: changes,
            layoutStore: HomeLayoutPreferencesStore.forTesting(
              getString: (key) async => prefs[key],
              setString: (key, value) async => prefs[key] = value,
            ),
            dismissalStore: ContinueListeningDismissalStore.forTesting(
              getString: (key) async => prefs[key],
              setString: (key, value) async => prefs[key] = value,
            ),
            child: Builder(
              builder: (context) {
                captured
                  ..home = context.watch<HomeController?>()
                  ..charts = context.watch<ChartsController?>()
                  ..homecoming = context.watch<HomecomingController?>();
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    ),
  );
}

final StringBuffer _report = StringBuffer();

void _out(String line) {
  _report.writeln(line);
  // ignore: avoid_print
  print(line);
}

double _ms(Stopwatch sw) => sw.elapsedMicroseconds / 1000;

Future<void> _startup(
  WidgetTester tester,
  PerfLibrary perf, {
  required String name,
  required bool livingMagazine,
}) async {
  final captured = _Captured();
  final changes = LibraryChangeSignal();
  final times = <String, double>{};
  perf.counter
    ..reset()
    ..recording = true;
  final sw = Stopwatch()..start();
  await tester.pumpWidget(_app(perf, captured, changes));
  var magazineDone = false;
  var homecomingNotifications = 0;
  var chartsNotifications = 0;
  captured.homecoming?.addListener(() => homecomingNotifications++);
  captured.charts?.addListener(() => chartsNotifications++);
  if (livingMagazine) {
    // The page asks as soon as it is shown.
    unawaited(
      captured.homecoming!.ensureLoaded().then((_) => magazineDone = true),
    );
  }
  // Work begun in the test zone continues only when it is pumped; real
  // time passes in runAsync.
  while (true) {
    final home = captured.home;
    final charts = captured.charts;
    if (home != null && !home.isLoading) {
      times.putIfAbsent('original HomeController', () => _ms(sw));
    }
    if (charts != null && !charts.isLoading) {
      times.putIfAbsent('ChartsController (finalize + Moments)', () => _ms(sw));
    }
    if (magazineDone) {
      times.putIfAbsent(
        'Living Magazine sections (not Headlines)',
        () => _ms(sw),
      );
    }
    if (times.length >= (livingMagazine ? 3 : 2)) break;
    if (sw.elapsed > const Duration(minutes: 3)) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
    await tester.pump();
  }
  sw.stop();
  perf.counter.recording = false;
  _out('== $name');
  for (final MapEntry(:key, :value) in times.entries) {
    _out('  $key done at ${value.toStringAsFixed(1)} ms');
  }
  _out(
    '  statements ${perf.counter.calls.length}, exact duplicates '
    '${perf.counter.duplicates}',
  );
  _out(
    '  notifications: ChartsController $chartsNotifications, '
    'HomecomingController $homecomingNotifications',
  );
  _out(perf.counter.report(top: 15));
  await tester.pumpWidget(const SizedBox());
}

void main() {
  tearDownAll(() {
    if (perfSkip != null) return;
    // ignore: avoid_print
    print('\n----- REPORT -----\n$_report');
  });

  group('Home startup', skip: perfSkip, () {
    for (final livingMagazine in [false, true]) {
      final shown = livingMagazine ? 'Living Magazine' : 'Original Home';
      testWidgets('$shown shown', (tester) async {
        final perf = (await tester.runAsync(PerfLibrary.open))!;
        try {
          await _startup(
            tester,
            perf,
            name: 'startup, $shown shown: first start on the copy',
            livingMagazine: livingMagazine,
          );
          await _startup(
            tester,
            perf,
            name: 'startup, $shown shown: second start, same copy',
            livingMagazine: livingMagazine,
          );
        } finally {
          await tester.runAsync(perf.close);
        }
      });
    }
  });
}

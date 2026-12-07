// Home data benchmark (App Update 1.4 performance pass, Agent A).
//
// Measures, on a throwaway copy of a real library database, the original
// Home's load and the Living Magazine's first load and refresh: time per
// section, SQL statements run and exact duplicates.
//
// Skipped unless a database is named:
//   flutter test test/features/homecoming/perf/home_data_load_bench_test.dart \
//     --dart-define=SONUS_PERF_DB=<path to a library database copy>
//
// Real time throughout (plain `test`, no fake async).

import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/analytics/application/models/analytics_period.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_artist_listening_duration_service.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_entity_ranking_service.dart';
import 'package:sonus_next/features/charts/application/services/library_release_chart_eligibility.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_repository.dart';
import 'package:sonus_next/features/home/application/services/home_data_service.dart';
import 'package:sonus_next/features/home/presentation/controllers/home_controller.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_service.dart';
import 'package:sonus_next/features/homecoming/application/services/heavy_rotation_service.dart';
import 'package:sonus_next/features/homecoming/application/services/magazine_cover_service.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';

import 'perf_db.dart';

const int _warmUps = 1;
const int _runs = 7;

final DateTime _now = DateTime.now();
DateTime _clock() => _now;

HomeController _originalController(PerfLibrary perf) => HomeController(
  service: HomeDataService(
    library: perf.library,
    analyticsRankings: AnalyticsEntityRankingService(
      qualifiedPlays: perf.qualifiedPlays,
      artistAttribution: perf.attribution,
    ),
    artistListeningDurations: AnalyticsArtistListeningDurationService(
      playbackSessions: perf.playbackSessions,
      listeningSegments: perf.listeningSegments,
      artistAttribution: perf.attribution,
    ),
    playbackSessions: perf.playbackSessions,
  ),
  now: _clock,
);

MagazineCoverService _covers(PerfLibrary perf) => MagazineCoverService(
  library: perf.library,
  qualifiedPlays: perf.qualifiedPlays,
  playbackSessions: perf.playbackSessions,
  listeningSegments: perf.listeningSegments,
  releaseEligibility: LibraryReleaseChartEligibility(perf.organization),
  artistAttribution: perf.attribution,
  releaseFormats: perf.organization.releaseFormatsForDisplay,
);

RepositoryFinalizedChartWeeksReader _weeks(PerfLibrary perf) =>
    RepositoryFinalizedChartWeeksReader(
      SqliteChartRepository(perf.appDatabase),
      library: perf.library,
    );

HomecomingController _homecoming(PerfLibrary perf) =>
    HomecomingController.fromServices(
      covers: _covers(perf),
      continueListening: ContinueListeningService(
        playbackSessions: perf.playbackSessions,
        library: perf.library,
      ),
      heavyRotation: HeavyRotationService(
        library: perf.library,
        qualifiedPlays: perf.qualifiedPlays,
      ),
      chartWeeks: _weeks(perf),
      now: _clock,
    );

/// One measured run.
class _Run {
  _Run(this.totalMs, this.statements, this.duplicates, this.sections);

  final double totalMs;
  final int statements;
  final int duplicates;
  final Map<String, double> sections;
}

double _ms(Stopwatch sw) => sw.elapsedMicroseconds / 1000;

Future<_Run> _measure(
  PerfLibrary perf,
  Future<void> Function(void Function(String section) mark) body,
) async {
  perf.counter
    ..reset()
    ..recording = true;
  final sections = <String, double>{};
  final sw = Stopwatch()..start();
  await body((section) => sections.putIfAbsent(section, () => _ms(sw)));
  sw.stop();
  perf.counter.recording = false;
  return _Run(
    _ms(sw),
    perf.counter.calls.length,
    perf.counter.duplicates,
    sections,
  );
}

/// Marks each Living Magazine section the first time it leaves loading
/// (and is not merely refreshing).
void Function() _watchSections(
  HomecomingController controller,
  void Function(String) mark,
) {
  void check() {
    if (!controller.cover.isLoading && !controller.cover.refreshing) {
      mark('cover');
    }
    if (!controller.continueListening.isLoading &&
        !controller.continueListening.refreshing) {
      mark('continueListening');
    }
    if (!controller.bulletin.isLoading && !controller.bulletin.refreshing) {
      mark('bulletin');
    }
    if (!controller.heavyRotation.isLoading &&
        !controller.heavyRotation.refreshing) {
      mark('heavyRotation');
    }
  }

  controller.addListener(check);
  return () => controller.removeListener(check);
}

final StringBuffer _report = StringBuffer();

void _out(String line) {
  _report.writeln(line);
  // ignore: avoid_print
  print(line);
}

void _summarise(String name, List<_Run> runs, {String? sqlSummary}) {
  final measured = runs.skip(_warmUps).toList();
  final cold = runs.first;
  _out('== $name');
  _out(
    '  cold ${cold.totalMs.toStringAsFixed(1)} ms; warm median '
    '${median([for (final r in measured) r.totalMs]).toStringAsFixed(1)} ms '
    '(min ${measured.map((r) => r.totalMs).reduce((a, b) => a < b ? a : b).toStringAsFixed(1)}); '
    'statements ${measured.last.statements}, exact duplicates '
    '${measured.last.duplicates}',
  );
  final names = {for (final r in measured) ...r.sections.keys};
  for (final section in names) {
    final values = [
      for (final r in measured)
        if (r.sections[section] != null) r.sections[section]!,
    ];
    _out(
      '  $section: warm median ${median(values).toStringAsFixed(1)} ms '
      '(cold ${cold.sections[section]?.toStringAsFixed(1) ?? '-'} ms)',
    );
  }
  if (sqlSummary != null) _out(sqlSummary);
}

void main() {
  late PerfLibrary perf;

  setUpAll(() async {
    if (perfSkip != null) return;
    perf = await PerfLibrary.open();
  });

  tearDownAll(() async {
    if (perfSkip != null) return;
    await perf.close();
    // ignore: avoid_print
    print('\n----- REPORT -----\n$_report');
  });

  group('Home data load', skip: perfSkip, () {
    test('original Home controller load', () async {
      final runs = <_Run>[];
      String? sql;
      for (var i = 0; i < _warmUps + _runs; i++) {
        final controller = _originalController(perf);
        runs.add(
          await _measure(perf, (mark) async {
            await controller.load();
            mark('all');
          }),
        );
        sql = perf.counter.report();
        expect(controller.hasError, isFalse);
        controller.dispose();
      }
      _summarise('Original Home: HomeController.load', runs, sqlSummary: sql);
    });

    test('Living Magazine first load', () async {
      final runs = <_Run>[];
      String? sql;
      for (var i = 0; i < _warmUps + _runs; i++) {
        final controller = _homecoming(perf);
        runs.add(
          await _measure(perf, (mark) async {
            final stop = _watchSections(controller, mark);
            await controller.load();
            stop();
            mark('all');
          }),
        );
        sql = perf.counter.report();
        expect(controller.cover.value, isNotNull);
        controller.dispose();
      }
      _summarise('Living Magazine: first load', runs, sqlSummary: sql);
    });

    test('Living Magazine refresh', () async {
      final controller = _homecoming(perf);
      await controller.load();
      final runs = <_Run>[];
      for (var i = 0; i < _warmUps + _runs; i++) {
        runs.add(
          await _measure(perf, (mark) async {
            final stop = _watchSections(controller, mark);
            await controller.refresh();
            stop();
            mark('all');
          }),
        );
      }
      _summarise('Living Magazine: refresh()', runs);

      // A burst: three refresh signals while a refresh is in flight.
      final burst = await _measure(perf, (mark) async {
        await Future.wait([
          controller.refresh(),
          controller.refresh(),
          controller.refresh(),
          controller.refresh(),
        ]);
        mark('all');
      });
      _out(
        '== Living Magazine: 4 overlapping refresh() calls: '
        '${burst.totalMs.toStringAsFixed(1)} ms, statements '
        '${burst.statements}',
      );
      controller.dispose();
    });

    test('Living Magazine sources one by one', () async {
      final weeks = await _weeks(perf).read();
      final sources = <String, Future<Object?> Function()>{
        'finalized weeks + bulletin artwork': () => _weeks(perf).read(),
        'magazine covers (weeks given)': () =>
            _covers(perf).load(referenceLocal: _now, charts: weeks.forCovers),
        'continue listening': () => ContinueListeningService(
          playbackSessions: perf.playbackSessions,
          library: perf.library,
        ).load(referenceLocal: _now),
        'heavy rotation': () => HeavyRotationService(
          library: perf.library,
          qualifiedPlays: perf.qualifiedPlays,
        ).load(referenceLocal: _now),
        'month ranking (one month)': () => AnalyticsEntityRankingService(
          qualifiedPlays: perf.qualifiedPlays,
          artistAttribution: perf.attribution,
        ).load(period: AnalyticsPeriod.month, referenceLocal: _now),
        'month artist listening time': () =>
            AnalyticsArtistListeningDurationService(
              playbackSessions: perf.playbackSessions,
              listeningSegments: perf.listeningSegments,
              artistAttribution: perf.attribution,
            ).load(period: AnalyticsPeriod.month, referenceLocal: _now),
        'artist attribution load': () => perf.attribution.load(),
        'releaseFormatsForDisplay': () =>
            perf.organization.releaseFormatsForDisplay(),
      };
      for (final MapEntry(key: name, value: load) in sources.entries) {
        final runs = <_Run>[];
        String? sql;
        for (var i = 0; i < _warmUps + _runs; i++) {
          runs.add(
            await _measure(perf, (mark) async {
              await load();
            }),
          );
          sql = perf.counter.report(top: 12);
        }
        _summarise('source: $name', runs, sqlSummary: sql);
      }
    });
  });
}

// The shared read contract's two sources (Phase 3): finalized chart weeks
// read from the store, and the shared Moments list read from the Charts
// controller without driving it.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_finalization_service.dart';
import 'package:sonus_next/features/charts/domain/entities/all_time_chart.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_view_size.dart';
import 'package:sonus_next/features/charts/domain/models/chart_week.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/repositories/chart_moment_repository.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/homecoming/application/sources/charts_load_signal.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/application/sources/published_moments.dart';

import '../../../charts/support/all_time_chart_fakes.dart';
import '../../support/homecoming_chart_fixtures.dart';

void main() {
  group('finalized chart weeks', () {
    test(
      'finalized weeks of each chart, newest first; live weeks never',
      () async {
        final store = ReadOnlyChartStore([
          chartWeek(DateTime.utc(2026, 11, 15)),
          chartWeek(DateTime.utc(2026, 11, 29), live: true),
          chartWeek(DateTime.utc(2026, 11, 22)),
          chartWeek(DateTime.utc(2026, 11, 22), type: ChartType.albums),
        ]);
        final weeks = await RepositoryFinalizedChartWeeksReader(store).read();
        expect(
          [for (final w in weeks.hot100) w.weekStartUtc],
          [DateTime.utc(2026, 11, 22), DateTime.utc(2026, 11, 15)],
        );
        expect(weeks.albums.single.chartType, ChartType.albums);
        expect(weeks.forCovers.hot100, same(weeks.hot100));
        expect(weeks.forCovers.albums, same(weeks.albums));
        expect(
          () => weeks.hot100.add(weeks.albums.first),
          throwsUnsupportedError,
        );
      },
    );

    test(
      'reads a bounded number of weeks per chart and writes nothing',
      () async {
        final store = ReadOnlyChartStore([
          for (var i = 0; i < 20; i++)
            chartWeek(DateTime.utc(2026, 7, 5).add(Duration(days: 7 * i))),
        ]);
        final weeks = await RepositoryFinalizedChartWeeksReader(
          store,
          weeks: 4,
        ).read();
        expect(weeks.hot100, hasLength(4));
        expect(store.reads, [(ChartType.songs, 4), (ChartType.albums, 4)]);
      },
    );
  });

  group('published Moments', () {
    test('unavailable without a shared source', () {
      final reader = ChartsControllerMomentsReader(null);
      addTearDown(reader.dispose);
      expect(reader.read().status, PublishedMomentsStatus.unavailable);
    });

    test('loading until the first read of the feed, then ready', () async {
      final feed = _HeldFeed();
      final controller = _controller(feed);
      final reader = ChartsControllerMomentsReader(controller);
      addTearDown(reader.dispose);
      var told = 0;
      reader.addListener(() => told++);

      final loading = controller.load();
      await pumpEventQueue();
      expect(reader.read().status, PublishedMomentsStatus.loading);

      feed.release.complete();
      await loading;
      final ready = reader.read();
      expect(ready.status, PublishedMomentsStatus.ready);
      expect(ready.stories, same(controller.momentStories));
      expect(told, greaterThan(0), reason: 'controller changes are relayed');
    });

    test('failed when the feed cannot be read and nothing is kept', () async {
      final controller = _controller(_HeldFeed(fail: true));
      final reader = ChartsControllerMomentsReader(controller);
      addTearDown(reader.dispose);
      await controller.load();
      expect(reader.read().status, PublishedMomentsStatus.failed);
    });

    test('a disposed reader stops listening', () async {
      final feed = _HeldFeed()..release.complete();
      final controller = _controller(feed);
      final reader = ChartsControllerMomentsReader(controller);
      var told = 0;
      reader.addListener(() => told++);
      reader.dispose();
      await controller.load();
      expect(told, 0);
    });
  });

  test('the charts-loaded hint fires once per completed load', () async {
    final feed = _HeldFeed();
    final controller = _controller(feed);
    final signal = ChartsLoadCompletedSignal(controller);
    addTearDown(signal.dispose);
    var fired = 0;
    signal.addListener(() => fired++);

    final loading = controller.load();
    await pumpEventQueue();
    expect(fired, 0);
    feed.release.complete();
    await loading;
    expect(fired, 1);

    final none = ChartsLoadCompletedSignal(null);
    none.dispose();
  });
}

ChartsController _controller(ChartMomentRepository feed) {
  final controller = ChartsController(
    allTimeCharts: _EmptyAllTime(),
    finalization: _NoFinalization(),
    charts: ReadOnlyChartStore(const []),
    library: FakeChartLibrary(tracks: const [], albums: const []),
    moments: feed,
    now: () => DateTime.utc(2026, 12, 4, 12),
  );
  addTearDown(controller.dispose);
  return controller;
}

class _HeldFeed implements ChartMomentRepository {
  _HeldFeed({this.fail = false});

  final bool fail;
  final Completer<void> release = Completer<void>();

  @override
  Future<List<ChartMomentEvent>> getPage({
    ChartMomentPageCursor? before,
    required int limit,
  }) async {
    if (fail) throw StateError('feed');
    await release.future;
    return const [];
  }

  @override
  Future<List<ChartMomentEvent>> getRecent({int? limit}) async => const [];

  @override
  Future<ChartMomentEvent?> getById(String id) async => null;

  @override
  Future<void> saveAll(Iterable<ChartMomentEvent> events) async =>
      throw StateError('read only');

  @override
  Future<bool> publishFinalizedForWeek({
    required ChartType chartType,
    required DateTime weekStartUtc,
    required Iterable<ChartMomentEvent> events,
  }) async => throw StateError('read only');
}

class _EmptyAllTime implements AllTimeChartService {
  // B7: the lifetime history's inputs; unused by these fakes.
  @override
  Future<LifetimeChartInputs> inputs(ChartType chartType) =>
      throw UnimplementedError();

  @override
  Future<AllTimeChart> load({
    required ChartType chartType,
    required DateTime referenceLocal,
    ChartViewSize viewSize = ChartViewSize.top100,
    bool includeStats = true,
  }) async => AllTimeChart(
    chartType: chartType,
    comparisonStartUtc: DateTime.utc(2026, 11, 29),
    entries: const [],
  );
}

class _NoFinalization implements ChartFinalizationService {
  @override
  Future<List<ChartSnapshot>> finalizeCompletedWeeks({
    required DateTime referenceLocal,
  }) async => const [];

  @override
  Future<List<ChartSnapshot>> finalizePreviousCompletedWeek({
    required DateTime referenceLocal,
  }) => throw UnimplementedError();

  @override
  Future<List<ChartSnapshot>> reconcileCompletedWeek(ChartWeek week) =>
      throw UnimplementedError();
}

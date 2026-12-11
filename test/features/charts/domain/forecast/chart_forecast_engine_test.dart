// Sonus App Update 1.6: forecasts project the lifetime chart at the close,
// deterministically, with honest ranges and an insufficient-data state.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/forecast/chart_forecast.dart';
import 'package:sonus_next/features/charts/domain/forecast/chart_forecast_engine.dart';
import 'package:sonus_next/features/charts/domain/forecast/forecast_schedule.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sonus_next/features/charts/domain/services/chart_week_resolver.dart';

// Sunday 6 December 2026 starts a chart week (local time).
final _week = const ChartWeekResolver().resolve(DateTime(2026, 12, 9));

List<ChartRankingEvent> plays(String id, int count, DateTime from) => [
  for (var i = 0; i < count; i++)
    ChartRankingEvent(
      entityId: id,
      qualifiedAt: from.toUtc().add(Duration(minutes: 10 * i)),
    ),
];

Map<String, ChartEntitySnapshot> entities(Iterable<String> ids) => {
  for (final id in ids)
    id: ChartEntitySnapshot(
      entityId: id,
      title: 'Song $id',
      artistName: 'Artist $id',
      artistId: 'artist-$id',
    ),
};

ChartForecast project(
  List<ChartRankingEvent> events,
  Iterable<String> ids, {
  DateTime? nowLocal,
}) => const ChartForecastEngine().project(
  chartType: ChartType.songs,
  edition: ForecastEdition.midweek,
  week: _week,
  nowUtc: (nowLocal ?? DateTime(2026, 12, 9, 12)).toUtc(),
  events: events,
  entities: entities(ids),
);

void main() {
  final lastWeek = DateTime(2026, 11, 30, 9);
  final thisWeek = DateTime(2026, 12, 7, 9);
  final ids = [for (var i = 0; i < 12; i++) 's$i'];

  List<ChartRankingEvent> baseline() => [
    for (final (i, id) in ids.indexed) ...plays(id, 20 - i, lastWeek),
  ];

  test('a song streaming fast this week is projected past steadier ones', () {
    final forecast = project([
      ...baseline(),
      // s11 is last on lifetime streams but plays 40 times this week.
      ...plays('s11', 40, thisWeek),
    ], ids);
    expect(forecast.isReady, isTrue);
    expect(forecast.entries.first.entityId, 's11');
    final top = forecast.entries.first;
    expect(top.movement, ForecastMovement.up);
    expect(top.previousRank, 12);
    expect(top.weekStreams, 40);
    expect(top.projectedTotal, greaterThan(top.currentTotal));
    expect(top.lowTotal, lessThanOrEqualTo(top.projectedTotal));
    expect(top.highTotal, greaterThanOrEqualTo(top.projectedTotal));
    expect(top.bestRank, lessThanOrEqualTo(top.rank));
    expect(top.worstRank, greaterThanOrEqualTo(top.rank));
  });

  test('the same plays always give the same forecast', () {
    final events = [...baseline(), ...plays('s3', 5, thisWeek)];
    final a = project(events, ids);
    final b = project(events.reversed.toList(), ids);
    expect(
      a.entries.map((e) => (e.entityId, e.projectedTotal, e.bestRank)),
      b.entries.map((e) => (e.entityId, e.projectedTotal, e.bestRank)),
    );
  });

  test('a song never on the chart before is a possible debut', () {
    final forecast = project(
      [...baseline(), ...plays('new', 30, thisWeek)],
      [...ids, 'new'],
    );
    final debut = forecast.entries.firstWhere((e) => e.entityId == 'new');
    expect(debut.isPossibleDebut, isTrue);
    expect(debut.previousRank, isNull);
    expect(debut.peakRank, isNull);
  });

  test('too little listening is published as insufficient data', () {
    final forecast = project(plays('s0', 3, thisWeek), ['s0']);
    expect(forecast.status, ForecastStatus.insufficientData);
    expect(forecast.entries, isEmpty);
  });

  test('songs never projected beyond the chart size', () {
    final many = [for (var i = 0; i < 130; i++) 'm$i'];
    final forecast = project([
      for (final (i, id) in many.indexed) ...plays(id, 1 + i % 7, lastWeek),
    ], many);
    expect(forecast.entries, hasLength(100));
    expect(forecast.entries.last.rank, 100);
  });

  group('schedule', () {
    test('Monday, Wednesday and Saturday, the last day before close', () {
      expect(ForecastSchedule.daysIn(_week), 7);
      expect(
        ForecastSchedule.publishAtLocal(_week, ForecastEdition.early),
        DateTime(2026, 12, 7),
      );
      expect(
        ForecastSchedule.publishAtLocal(_week, ForecastEdition.midweek),
        DateTime(2026, 12, 9),
      );
      expect(
        ForecastSchedule.publishAtLocal(
          _week,
          ForecastEdition.finalPredictions,
        ),
        DateTime(2026, 12, 12),
      );
    });

    test('only the edition due now is published; none before Monday', () {
      expect(
        ForecastSchedule.dueEdition(_week, DateTime(2026, 12, 6, 20)),
        isNull,
      );
      expect(
        ForecastSchedule.dueEdition(_week, DateTime(2026, 12, 8, 8)),
        ForecastEdition.early,
      );
      expect(
        ForecastSchedule.dueEdition(_week, DateTime(2026, 12, 10, 8)),
        ForecastEdition.midweek,
      );
      expect(
        ForecastSchedule.dueEdition(_week, DateTime(2026, 12, 12, 23)),
        ForecastEdition.finalPredictions,
      );
      expect(
        ForecastSchedule.nextEdition(_week, DateTime(2026, 12, 8, 8)),
        ForecastEdition.midweek,
      );
    });
  });
}

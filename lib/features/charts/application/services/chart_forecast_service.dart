// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';

import '../../data/repositories/sqlite_chart_forecast_store.dart';
import '../../domain/forecast/chart_forecast.dart';
import '../../domain/forecast/chart_forecast_engine.dart';
import '../../domain/forecast/forecast_schedule.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/chart_week.dart';
import '../../domain/services/chart_week_resolver.dart';
import 'all_time_chart_service.dart';

typedef ForecastInputs = Future<LifetimeChartInputs> Function(ChartType type);

/// Sonus App Update 1.6: publishes each week's forecast editions and reads
/// them back.
///
/// Publishing runs when Sonus opens and when listening changes, at most
/// once per edition: an edition already published is never worked out
/// again, so ordinary navigation never replays the chart. Only the edition
/// due now is published; a day Sonus was not opened leaves that edition
/// missing rather than published late.
class ChartForecastService extends ChangeNotifier {
  ChartForecastService({
    required ChartForecastStore store,
    required ForecastInputs inputs,
    ChartForecastEngine engine = const ChartForecastEngine(),
    ChartWeekResolver weeks = const ChartWeekResolver(),
    DateTime Function()? now,
  }) : _store = store,
       _inputs = inputs,
       _engine = engine,
       _weeks = weeks,
       _now = now ?? DateTime.now;

  final ChartForecastStore _store;
  final ForecastInputs _inputs;
  final ChartForecastEngine _engine;
  final ChartWeekResolver _weeks;
  final DateTime Function() _now;
  Future<int>? _capturing;

  DateTime nowLocal() => _now();

  ChartWeek currentWeek() => _weeks.resolve(_now());

  /// Publishes the edition due now for both charts if it is not yet
  /// published. Returns how many editions were published.
  Future<int> captureDue() => _capturing ??= _capture().whenComplete(() {
    _capturing = null;
  });

  Future<int> _capture() async {
    final nowLocal = _now();
    final week = _weeks.resolve(nowLocal);
    final edition = ForecastSchedule.dueEdition(week, nowLocal);
    if (edition == null) return 0;
    var published = 0;
    for (final type in ChartType.values) {
      final existing = await _store.read(type, week.startUtc, edition);
      // An edition with positions stands. One published without enough
      // listening (a first launch before music or a restore) holds none,
      // so the first real projection takes its place.
      if (existing != null && existing.status == ForecastStatus.ready) {
        continue;
      }
      final inputs = await _inputs(type);
      final forecast = _engine.project(
        chartType: type,
        edition: edition,
        week: week,
        nowUtc: nowLocal.toUtc(),
        events: inputs.events,
        entities: inputs.entities,
      );
      if (existing != null && forecast.status != ForecastStatus.ready) {
        continue;
      }
      if (await _store.publish(forecast)) published++;
    }
    if (published > 0) notifyListeners();
    return published;
  }

  Future<List<ForecastEditionSummary>> editions(ChartType type) =>
      _store.editions(type);

  Future<ChartForecast?> read(
    ChartType type,
    DateTime weekStartUtc,
    ForecastEdition edition,
  ) => _store.read(type, weekStartUtc, edition);

  /// The newest published edition of [type] for the current week, if any.
  Future<ChartForecast?> latest(ChartType type) async {
    final week = currentWeek();
    for (final edition in ForecastEdition.values.reversed) {
      final forecast = await _store.read(type, week.startUtc, edition);
      if (forecast != null) return forecast;
    }
    return null;
  }
}

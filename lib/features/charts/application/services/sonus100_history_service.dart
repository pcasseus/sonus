// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:developer' as developer;

import '../../data/repositories/sqlite_sonus100_history_store.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/sonus100_week.dart';
import '../../domain/services/chart_week_resolver.dart';
import '../../domain/services/lifetime_week_replay.dart';
import 'all_time_chart_service.dart';

/// Whether a correction made after [recordedAtUtc] changed listening before
/// [weekEndUtc] (a session removal or its undo).
typedef Sonus100CorrectedSince =
    Future<bool> Function({
      required DateTime weekEndUtc,
      required DateTime recordedAtUtc,
    });

/// The lifetime Sonus 100's weekly history (App Update 1.5 Expression, B7).
///
/// - Records each week's lifetime standings once, after the week closes
///   (Sunday 00:00 local), from the first week in progress when the
///   history began. Weeks that closed earlier are never stored.
/// - Offers every completed week since the first qualified stream: recorded
///   weeks as stored, other weeks reconstructed from the listening record
///   and labelled so.
/// - Never changes a recorded week. When a later correction touched its
///   listening, the week says so and the corrected standings are offered
///   as a separate, reconstructed view.
class Sonus100HistoryService {
  Sonus100HistoryService({
    required Future<LifetimeChartInputs> Function(ChartType chartType) inputs,
    required Sonus100HistoryStore store,
    DateTime Function()? nowLocal,
    ChartWeekResolver weeks = const ChartWeekResolver(),
    Sonus100CorrectedSince? correctedSince,
    this.maxWeeksPerRun = 26,
  }) : _inputs = inputs,
       _store = store,
       _nowLocal = nowLocal ?? DateTime.now,
       _weeks = weeks,
       _replay = LifetimeWeekReplay(weeks: weeks),
       _correctedSince = correctedSince;

  /// The ranking and recording rules a week was stored under.
  static const int rulesVersion = 1;

  final Future<LifetimeChartInputs> Function(ChartType chartType) _inputs;
  final Sonus100HistoryStore _store;
  final DateTime Function() _nowLocal;
  final ChartWeekResolver _weeks;
  final LifetimeWeekReplay _replay;
  final Sonus100CorrectedSince? _correctedSince;

  /// The most weeks recorded in one pass; the rest follow in the next.
  final int maxWeeksPerRun;

  Future<int>? _recording;

  /// Records every week that has closed since the last one recorded. Safe
  /// to call repeatedly: one pass at a time, each week stored once.
  Future<int> recordDueWeeks() {
    return _recording ??= _record().whenComplete(() => _recording = null);
  }

  Future<int> _record() async {
    try {
      final nowLocal = _nowLocal();
      final now = nowLocal.toUtc();
      final state =
          await _store.readState() ??
          await _store.begin(
            nowUtc: now,
            firstWeekStartUtc: _weeks.resolve(nowLocal).startUtc,
          );
      final from = state.recordedThroughUtc ?? state.firstWeekStartUtc;
      final firstDue = _weeks.resolve(from.toLocal());
      if (firstDue.endUtc.isAfter(now)) return 0;

      final generation = _store.restoreGeneration;
      final closes = <ChartType, List<LifetimeWeekClose>>{};
      final inputs = <ChartType, LifetimeChartInputs>{};
      for (final type in ChartType.values) {
        final input = inputs[type] = await _inputs(type);
        closes[type] = [
          for (final close in _replay.run(
            events: input.events,
            throughUtc: now,
            eligibleEntityIds: input.entities.keys.toSet(),
          ))
            if (!close.week.startUtc.isBefore(firstDue.startUtc)) close,
        ];
      }

      // Every completed week from the first due, even one without any
      // listening yet (its record is empty).
      final records = <Sonus100WeekRecord>[];
      var week = firstDue;
      while (!week.endUtc.isAfter(now) && records.length < maxWeeksPerRun) {
        final start = week.startUtc;
        records.add(
          Sonus100WeekRecord(
            weekStartUtc: start,
            weekEndUtc: week.endUtc,
            charts: {
              for (final type in ChartType.values)
                type: _chartRecord(
                  closes[type]!.where((c) => c.week.startUtc == start),
                  inputs[type]!,
                ),
            },
          ),
        );
        week = _weeks.resolve(week.endUtc.toLocal());
      }
      return await _store.record(
        records,
        restoreGeneration: generation,
        recordedAtUtc: now,
        rulesVersion: rulesVersion,
      );
    } catch (error, stackTrace) {
      developer.log(
        'Sonus 100 weeks could not be recorded; retried later.',
        name: 'sonus.charts.history',
        error: error,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  static Sonus100ChartRecord _chartRecord(
    Iterable<LifetimeWeekClose> closes,
    LifetimeChartInputs inputs,
  ) {
    final close = closes.isEmpty ? null : closes.first;
    return Sonus100ChartRecord(
      entries: close == null ? const [] : _entries(close, inputs),
      sourcePlayCount: close?.playCount ?? 0,
      correctionCount: close?.correctionCount ?? 0,
    );
  }

  static List<Sonus100WeekEntry> _entries(
    LifetimeWeekClose close,
    LifetimeChartInputs inputs,
  ) => [
    for (final standing in close.standings)
      Sonus100WeekEntry(
        rank: standing.rank,
        entity: inputs.entities[standing.entityId]!,
        lifetimeStreams: standing.total,
        previousRank: standing.previousRank,
        movement: standing.movement,
        peakRank: standing.peakRank,
        weeksOnChart: standing.weeksOnChart,
      ),
  ];

  /// Every completed week, oldest first, as the history shows them: a
  /// recorded week as it was stored, every other week reconstructed. One
  /// replay for all of them (App Update 1.6: the Records Ledger, Living
  /// Playlists and Sonus Base read the Sonus 100's weeks from here).
  Future<List<Sonus100Week>> weeks(ChartType chartType) async {
    final input = await _inputs(chartType);
    final now = _nowLocal().toUtc();
    final closes = _replay.run(
      events: input.events,
      throughUtc: now,
      eligibleEntityIds: input.entities.keys.toSet(),
    );
    final recorded = {
      for (final week in await _store.recordedWeeks(chartType))
        week.weekStartUtc: week,
    };
    final out = <Sonus100Week>[];
    for (final close in closes) {
      if (close.week.endUtc.isAfter(now)) continue;
      final stored = recorded[close.week.startUtc];
      if (stored != null) {
        out.add(
          Sonus100Week(
            chartType: chartType,
            weekStartUtc: stored.weekStartUtc,
            weekEndUtc: stored.weekEndUtc,
            source: Sonus100WeekSource.recorded,
            entries: List.unmodifiable(
              await _store.entries(chartType, stored.weekStartUtc),
            ),
            recordedAtUtc: stored.recordedAtUtc,
          ),
        );
      } else {
        out.add(
          Sonus100Week(
            chartType: chartType,
            weekStartUtc: close.week.startUtc,
            weekEndUtc: close.week.endUtc,
            source: Sonus100WeekSource.reconstructed,
            entries: List.unmodifiable(_entries(close, input)),
          ),
        );
      }
    }
    return out;
  }

  /// The latest completed week, as recorded (or reconstructed when it was
  /// not), or null before any week has closed with listening.
  Future<Sonus100Week?> latestWeek(ChartType chartType) async {
    final weeks = (await calendar(chartType)).weeks;
    if (weeks.isEmpty) return null;
    return week(chartType, weeks.first.weekStartUtc);
  }

  /// Every completed week since the first qualified stream, newest first.
  Future<Sonus100Calendar> calendar(ChartType chartType) async {
    final input = await _inputs(chartType);
    DateTime? first;
    for (final event in input.events) {
      if (event.isCorrection) continue;
      final at = event.qualifiedAt.toUtc();
      if (first == null || at.isBefore(first)) first = at;
    }
    final state = await _store.readState();
    if (first == null) {
      return Sonus100Calendar(
        weeks: const [],
        historyStartUtc: state?.firstWeekStartUtc,
      );
    }
    final recorded = {
      for (final week in await _store.recordedWeeks(chartType))
        week.weekStartUtc,
    };
    final now = _nowLocal().toUtc();
    final weeks = <Sonus100CalendarWeek>[];
    var week = _weeks.resolve(first.toLocal());
    final firstWeek = week.startUtc;
    while (!week.endUtc.isAfter(now)) {
      weeks.add(
        Sonus100CalendarWeek(
          weekStartUtc: week.startUtc,
          weekEndUtc: week.endUtc,
          source: recorded.contains(week.startUtc)
              ? Sonus100WeekSource.recorded
              : Sonus100WeekSource.reconstructed,
        ),
      );
      week = _weeks.resolve(week.endUtc.toLocal());
    }
    return Sonus100Calendar(
      weeks: List.unmodifiable(weeks.reversed),
      historyStartUtc: state?.firstWeekStartUtc,
      firstListeningWeekStartUtc: firstWeek,
    );
  }

  /// The standings at [weekStartUtc]'s close: as recorded, unless
  /// [corrected] asks for the reconstruction with every correction made
  /// since, or the week was never recorded. Null for a week that has not
  /// closed or came before any listening.
  Future<Sonus100Week?> week(
    ChartType chartType,
    DateTime weekStartUtc, {
    bool corrected = false,
  }) async {
    final start = weekStartUtc.toUtc();
    final chartWeek = _weeks.resolve(start.toLocal());
    if (chartWeek.endUtc.isAfter(_nowLocal().toUtc())) return null;

    if (!corrected) {
      for (final recorded in await _store.recordedWeeks(chartType)) {
        if (recorded.weekStartUtc != start) continue;
        final changed =
            await _correctedSince?.call(
              weekEndUtc: recorded.weekEndUtc,
              recordedAtUtc: recorded.recordedAtUtc,
            ) ??
            false;
        final entries = await _store.entries(chartType, recorded.weekStartUtc);
        // Not corrected: is the week, rebuilt now, still what was recorded?
        // (Late listening heard before the close; B7 release hardening.)
        final revised =
            !changed &&
            !_sameStandings(
              entries,
              (await _rebuilt(chartType, chartWeek.endUtc))?.entries,
            );
        return Sonus100Week(
          chartType: chartType,
          weekStartUtc: recorded.weekStartUtc,
          weekEndUtc: recorded.weekEndUtc,
          source: Sonus100WeekSource.recorded,
          entries: List.unmodifiable(entries),
          recordedAtUtc: recorded.recordedAtUtc,
          correctedSinceRecorded: changed,
          revisedSinceRecorded: revised,
        );
      }
    }

    final rebuilt = await _rebuilt(chartType, chartWeek.endUtc);
    if (rebuilt == null || rebuilt.weekStartUtc != start) return null;
    return rebuilt;
  }

  /// The standings at the close [weekEndUtc], replayed now from the
  /// listening record and the corrections in force.
  Future<Sonus100Week?> _rebuilt(
    ChartType chartType,
    DateTime weekEndUtc,
  ) async {
    final input = await _inputs(chartType);
    final closes = _replay.run(
      events: input.events,
      throughUtc: weekEndUtc,
      eligibleEntityIds: input.entities.keys.toSet(),
    );
    if (closes.isEmpty) return null;
    final close = closes.last;
    if (close.week.endUtc != weekEndUtc) return null;
    return Sonus100Week(
      chartType: chartType,
      weekStartUtc: close.week.startUtc,
      weekEndUtc: close.week.endUtc,
      source: Sonus100WeekSource.reconstructed,
      entries: List.unmodifiable(_entries(close, input)),
    );
  }

  /// Same songs (or releases) at the same places with the same lifetime
  /// totals.
  static bool _sameStandings(
    List<Sonus100WeekEntry> recorded,
    List<Sonus100WeekEntry>? rebuilt,
  ) {
    if (rebuilt == null || rebuilt.length != recorded.length) return false;
    for (var i = 0; i < recorded.length; i++) {
      final (a, b) = (recorded[i], rebuilt[i]);
      if (a.rank != b.rank ||
          a.entity.entityId != b.entity.entityId ||
          a.lifetimeStreams != b.lifetimeStreams) {
        return false;
      }
    }
    return true;
  }
}

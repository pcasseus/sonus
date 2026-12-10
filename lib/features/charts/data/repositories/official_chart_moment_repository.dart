// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): corrected history is
// authoritative for Moments.
//
// The stored rows are never changed. What every surface reads through this
// repository is the OFFICIAL view: a Moment a correction retracted is left
// out (it lives on only in Chart Audit, as superseded), and a revised one
// is shown with its corrected facts. Writes pass straight through.

import '../../../../core/database/app_database.dart';
import '../../domain/corrections/correction_effect_store.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/chart_moment_scope.dart';
import '../../domain/moments/correction_effects.dart';
import '../../domain/moments/correction_moment_guard.dart';
import '../../domain/repositories/chart_moment_repository.dart';

/// The all-time Moments published on this device, read from the stored
/// rows (no schema change).
class SqlitePublishedAllTimeMoments implements PublishedAllTimeMoments {
  const SqlitePublishedAllTimeMoments(this._database);

  final AppDatabase _database;

  @override
  Future<List<PublishedMoment>> published() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT id, occurred_at, source_id, current_rank, previous_rank, '
      'qualified_stream_count, milestone_value, related_entity_id '
      'FROM chart_moment_events WHERE scope = ?',
      [ChartMomentScope.allTime.name],
    );
    return [
      for (final row in rows)
        PublishedMoment(
          id: row['id']! as String,
          fact: MomentFact(
            key: achievementKeyOf(row['id']! as String),
            occurredAtUtc: DateTime.parse(
              row['occurred_at']! as String,
            ).toUtc(),
            sourceId: row['source_id'] as String?,
            details: MomentFact.detailsOf(
              currentRank: row['current_rank'] as int?,
              previousRank: row['previous_rank'] as int?,
              streams: row['qualified_stream_count'] as int?,
              milestone: row['milestone_value'] as int?,
              relatedEntityId: row['related_entity_id'] as String?,
            ),
            currentRank: row['current_rank'] as int?,
            previousRank: row['previous_rank'] as int?,
            streams: row['qualified_stream_count'] as int?,
            milestone: row['milestone_value'] as int?,
            relatedEntityId: row['related_entity_id'] as String?,
          ),
        ),
    ];
  }
}

/// [ChartMomentRepository] as official surfaces must read it.
class OfficialChartMomentRepository implements ChartMomentRepository {
  OfficialChartMomentRepository(
    this._stored, {
    required Future<OfficialMomentState> Function() state,
  }) : _state = state; // ignore: prefer_initializing_formals

  final ChartMomentRepository _stored;
  final Future<OfficialMomentState> Function() _state;

  /// The official version of [event], or null when it is superseded.
  Future<ChartMomentEvent?> official(
    ChartMomentEvent event,
    OfficialMomentState state,
  ) async {
    if (event.scope != ChartMomentScope.allTime) return event;
    if (state.isRetracted(event.id)) return null;
    // CHART-ADMIN PHASE 3: an achievement is official once. A re-earned
    // row is superseded while its original is official: reinstated (here
    // or by an effect adopted from another device), or stored here and
    // never retracted. EXPR-1.5-FINAL (owner-approved integration
    // 2026-12-10): when the original row no longer exists (or this device
    // never had it) the genuinely re-earned Moment stays official.
    final key = achievementKeyOf(event.id);
    if (key != event.id &&
        (state.isReinstated(key) ||
            (!state.isRetracted(key) && await _stored.getById(key) != null))) {
      return null;
    }
    final revised = state.revisedFact(event.id);
    if (revised == null) return event;
    return event.withCorrectedFacts(
      occurredAt: revised.occurredAtUtc,
      sourceId: revised.sourceId,
      currentRank: revised.currentRank,
      previousRank: revised.previousRank,
      qualifiedStreamCount: revised.streams,
      milestoneValue: revised.milestone,
    );
  }

  @override
  Future<void> saveAll(Iterable<ChartMomentEvent> events) =>
      _stored.saveAll(events);

  @override
  Future<bool> publishFinalizedForWeek({
    required ChartType chartType,
    required DateTime weekStartUtc,
    required Iterable<ChartMomentEvent> events,
  }) => _stored.publishFinalizedForWeek(
    chartType: chartType,
    weekStartUtc: weekStartUtc,
    events: events,
  );

  @override
  Future<ChartMomentEvent?> getById(String id) async {
    final event = await _stored.getById(id);
    return event == null ? null : await official(event, await _state());
  }

  @override
  Future<List<ChartMomentEvent>> getRecent({int? limit}) async {
    final state = await _state();
    final all = await _stored.getRecent();
    final out = <ChartMomentEvent>[
      for (final event in all) ?await official(event, state),
    ];
    return List.unmodifiable(limit == null ? out : out.take(limit));
  }

  /// Pages by the stored order (a revised Moment's corrected instant does
  /// not move its place in paging), each page filled to [limit] so a
  /// superseded Moment never ends the feed early.
  @override
  Future<List<ChartMomentEvent>> getPage({
    ChartMomentPageCursor? before,
    required int limit,
  }) async {
    final state = await _state();
    var cursor = before;
    if (cursor != null) {
      // The caller's cursor may carry a corrected instant: page from the
      // stored row.
      final stored = await _stored.getById(cursor.id);
      if (stored != null) cursor = ChartMomentPageCursor.of(stored);
    }
    final out = <ChartMomentEvent>[];
    while (out.length < limit) {
      final page = await _stored.getPage(before: cursor, limit: limit);
      for (final event in page) {
        if (await official(event, state) case final kept?) out.add(kept);
        if (out.length == limit) break;
      }
      if (page.length < limit) break;
      cursor = ChartMomentPageCursor.of(page.last);
    }
    return List.unmodifiable(out);
  }
}

/// The official state from the effect store.
///
/// CHART-ADMIN PHASE 3: worked out again on every read. Adopting another
/// device's copy of an effect replaces one record with another, so the
/// count alone cannot tell that the state changed.
class OfficialMomentStateCache {
  OfficialMomentStateCache(this._store);

  final CorrectionEffectStore _store;

  Future<OfficialMomentState> read() async =>
      OfficialMomentState.of(await _store.effects());
}

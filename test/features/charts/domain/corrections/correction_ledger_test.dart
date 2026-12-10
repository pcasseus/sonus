// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): the ledger as this
// device received it, and the official Moments view. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/data/repositories/official_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_ledger.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';
import 'package:sonus_next/features/charts/domain/repositories/chart_moment_repository.dart';

CorrectionLedgerEntry _entry(
  String id, {
  required DateTime created,
  DateTime? received,
  ChartCorrectionKind kind = ChartCorrectionKind.removeSessions,
  String? reverses,
  List<String> plays = const [],
}) => CorrectionLedgerEntry(
  id: id,
  kind: kind,
  songId: 'song',
  createdAtUtc: created,
  receivedAtUtc: received,
  reversesId: reverses,
  removedPlayIds: plays,
);

ChartMomentEvent _moment(String id, DateTime at) => ChartMomentEvent(
  id: id,
  deduplicationKey: id,
  chartType: ChartType.songs,
  scope: ChartMomentScope.allTime,
  eventType: ChartMomentEventType.debut,
  entity: ChartEntitySnapshot(
    entityId: 'song-$id',
    title: 'Song $id',
    artistName: 'Artist',
  ),
  weekStartUtc: DateTime.utc(2026, 10, 18),
  weekEndUtc: DateTime.utc(2026, 10, 25),
  occurredAt: at,
  createdAt: at,
);

class _Stored implements ChartMomentRepository {
  _Stored(this.events);

  /// Newest first, as the database pages them.
  final List<ChartMomentEvent> events;

  @override
  Future<List<ChartMomentEvent>> getPage({
    ChartMomentPageCursor? before,
    required int limit,
  }) async {
    var start = 0;
    if (before != null) {
      start = events.indexWhere((e) => e.id == before.id) + 1;
      // The cursor must carry the stored instant.
      expect(events[start - 1].occurredAt.toUtc(), before.occurredAt.toUtc());
    }
    return events.skip(start).take(limit).toList();
  }

  @override
  Future<ChartMomentEvent?> getById(String id) async {
    for (final e in events) {
      if (e.id == id) return e;
    }
    return null;
  }

  @override
  Future<List<ChartMomentEvent>> getRecent({int? limit}) async => events;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

CorrectionEffect _effect(
  CorrectionEffectKind kind,
  String momentId, {
  MomentFact? corrected,
}) => CorrectionEffect(
  kind: kind,
  key: momentId,
  momentId: momentId,
  causeId: 'c1',
  causeKind: ChartCorrectionKind.removeSessions,
  causeCreatedAtUtc: DateTime.utc(2026, 10, 22),
  causeReceivedAtUtc: DateTime.utc(2026, 10, 22),
  recordedAtUtc: DateTime.utc(2026, 10, 22),
  corrected: corrected,
);

void main() {
  group('CorrectionLedger', () {
    test('orders by arrival here, not by creation', () {
      final ledger = CorrectionLedger([
        _entry(
          'made-first-arrived-last',
          created: DateTime.utc(2026, 10, 20),
          received: DateTime.utc(2026, 10, 23),
        ),
        _entry('made-here', created: DateTime.utc(2026, 10, 21)),
      ]);
      expect(ledger.entries.map((e) => e.id), [
        'made-here',
        'made-first-arrived-last',
      ]);
      expect(ledger.entries.last.arrivedLater, isTrue);
      expect(ledger.arrivedBy(DateTime.utc(2026, 10, 22)), 1);
      expect(
        ledger.asKnownAt(DateTime.utc(2026, 10, 22)).entries.single.id,
        'made-here',
      );
      expect(ledger.latestArrivalUtc, DateTime.utc(2026, 10, 23));
    });

    test('an undo in the ledger ends what it reverses; a prefix without '
        'the undo still applies it', () {
      final ledger = CorrectionLedger([
        _entry('c1', created: DateTime.utc(2026, 10, 20), plays: ['p1']),
        _entry(
          'u1',
          created: DateTime.utc(2026, 10, 21),
          kind: ChartCorrectionKind.undo,
          reverses: 'c1',
        ),
      ]);
      expect(ledger.removedPlayIds, isEmpty);
      expect(ledger.inForceIds, isEmpty);
      expect(ledger.prefix(1).removedPlayIds, {'p1'});
    });
  });

  group('OfficialChartMomentRepository', () {
    final at = DateTime.utc(2026, 10, 21, 12);
    final stored = _Stored([
      for (var i = 0; i < 6; i++)
        _moment('m$i', at.subtract(Duration(hours: i))),
    ]);
    final state = OfficialMomentState.of([
      _effect(CorrectionEffectKind.retracted, 'm1'),
      _effect(CorrectionEffectKind.retracted, 'm2'),
      _effect(
        CorrectionEffectKind.revised,
        'm3',
        corrected: MomentFact(
          key: 'm3',
          occurredAtUtc: DateTime.utc(2026, 10, 19),
          sourceId: 'play-9',
          currentRank: 1,
        ),
      ),
    ]);
    final official = OfficialChartMomentRepository(
      stored,
      state: () async => state,
    );

    test('a page is filled past superseded Moments, so the feed never ends '
        'early', () async {
      final page = await official.getPage(limit: 3);
      expect(page.map((e) => e.id), ['m0', 'm3', 'm4']);
    });

    test('a revised Moment shows its corrected facts, and paging after it '
        'continues from its stored place', () async {
      final first = await official.getPage(limit: 2);
      expect(first.last.id, 'm3');
      expect(first.last.occurredAt, DateTime.utc(2026, 10, 19));
      expect(first.last.sourceId, 'play-9');
      final next = await official.getPage(
        before: ChartMomentPageCursor.of(first.last),
        limit: 5,
      );
      expect(next.map((e) => e.id), ['m4', 'm5']);
    });

    test('a superseded Moment is not an official result', () async {
      expect(await official.getById('m1'), isNull);
      expect(await stored.getById('m1'), isNotNull);
    });
  });
}

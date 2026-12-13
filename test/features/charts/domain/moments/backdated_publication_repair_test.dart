// 1.6 production polish (owner-approved 2026-12-13): an all-time Moment
// published back-dated from recognised corrected history (the 18 of the
// Dec 12 cleanup) is retracted by the correction that recognised it, is
// never reinstated by a later correction, and is never told again.
//
// Pure rules on synthetic keys; the SQLite and sync paths are covered by
// test/features/charts/integration/removed_stream_moments_guard_test.dart.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/charts/domain/corrections/correction_ledger.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';

const _peak = 'alltime|songs|newPeak|song-baby|5';
const _return = 'alltime|songs|thresholdReturn|song-baby|10|play-7';
const _unrelated = 'alltime|songs|newPeak|song-fresh|1';

final _removalCreated = DateTime.utc(2026, 12, 10, 20, 2);
final _removalArrived = DateTime.utc(2026, 12, 10, 20, 2);
final _recorded = DateTime.utc(2026, 12, 13, 9);

MomentFact _fact(String key, DateTime at, {String? source}) =>
    MomentFact(key: key, occurredAtUtc: at, sourceId: source);

CorrectionEffect _recognition(
  MomentFact corrected, {
  String cause = 'r-doses',
  DateTime? arrived,
}) => CorrectionEffect(
  kind: CorrectionEffectKind.recognised,
  key: corrected.key,
  causeId: cause,
  causeKind: ChartCorrectionKind.removeSessions,
  causeCreatedAtUtc: _removalCreated,
  causeReceivedAtUtc: arrived ?? _removalArrived,
  recordedAtUtc: _removalArrived,
  corrected: corrected,
);

CorrectionLedgerEntry _entry(String id, DateTime at) => CorrectionLedgerEntry(
  id: id,
  kind: ChartCorrectionKind.removeSessions,
  songId: 'song-doses',
  createdAtUtc: at,
);

void main() {
  final peakAt = DateTime.utc(2026, 11, 30, 22, 23);
  final returnAt = DateTime.utc(2026, 11, 29, 23, 33);
  final peak = _fact(_peak, peakAt, source: 'play-5');
  final returned = _fact(_return, returnAt, source: 'play-7');

  group('BackdatedPublicationRepair', () {
    test('retracts exactly the rows that are recognised occurrences from '
        'before their correction arrived, by that correction', () {
      final state = OfficialMomentState.of([
        _recognition(peak),
        _recognition(returned),
      ]);
      final published = [
        PublishedMoment(id: _peak, fact: peak),
        PublishedMoment(id: _return, fact: returned),
        PublishedMoment(
          id: _unrelated,
          fact: _fact(_unrelated, DateTime.utc(2026, 11, 20), source: 'p-1'),
        ),
      ];

      final out = BackdatedPublicationRepair.retractions(
        published: published,
        state: state,
        recordedAtUtc: _recorded,
      );

      expect(out.map((e) => e.momentId), unorderedEquals([_peak, _return]));
      for (final e in out) {
        expect(e.kind, CorrectionEffectKind.retracted);
        expect(e.causeId, 'r-doses');
        expect(e.causeKind, ChartCorrectionKind.removeSessions);
        expect(e.causeCreatedAtUtc, _removalCreated);
        expect(
          e.previous!.sameAs(e.momentId == _peak ? peak : returned),
          isTrue,
        );
        expect(e.id, 'r-doses|m:${e.momentId}');
      }

      final after = OfficialMomentState.of([
        _recognition(peak),
        _recognition(returned),
        ...out,
      ]);
      expect(after.retractedIds, {_peak, _return});
      expect(
        after.recognition(_peak),
        isNotNull,
        reason:
            'stays official '
            'history, as recognised',
      );
      expect(
        BackdatedPublicationRepair.retractions(
          published: published,
          state: after,
          recordedAtUtc: _recorded,
        ),
        isEmpty,
        reason: 'idempotent once recorded',
      );
    });

    test('leaves every other row alone', () {
      final elsewhere = _fact(_peak, DateTime.utc(2026, 12, 1), source: 'p-9');
      final state = OfficialMomentState.of([
        _recognition(peak),
        _recognition(
          _fact(_return, DateTime.utc(2026, 12, 11), source: 'play-7'),
          arrived: DateTime.utc(2026, 12, 10),
        ),
      ]);
      final out = BackdatedPublicationRepair.retractions(
        published: [
          // The same achievement told at another occurrence.
          PublishedMoment(id: _peak, fact: elsewhere),
          // Re-earned by live listening after the correction arrived.
          PublishedMoment(id: reearnedMomentId(_peak, 'r-doses'), fact: peak),
          // Occurred after the recognising correction arrived.
          PublishedMoment(
            id: _return,
            fact: _fact(_return, DateTime.utc(2026, 12, 11), source: 'play-7'),
          ),
          // Nothing recognised for it.
          PublishedMoment(
            id: _unrelated,
            fact: _fact(_unrelated, DateTime.utc(2026, 11, 20), source: 'p'),
          ),
        ],
        state: state,
        recordedAtUtc: _recorded,
      );
      expect(out, isEmpty);
    });

    test('a row a correction already retracted is not retracted again', () {
      final state = OfficialMomentState.of([
        _recognition(peak),
        CorrectionEffect(
          kind: CorrectionEffectKind.retracted,
          key: _peak,
          momentId: _peak,
          causeId: 'r-other',
          causeKind: ChartCorrectionKind.adjust,
          causeCreatedAtUtc: DateTime.utc(2026, 12, 11),
          causeReceivedAtUtc: DateTime.utc(2026, 12, 11),
          recordedAtUtc: DateTime.utc(2026, 12, 11),
          previous: peak,
        ),
      ]);
      expect(
        BackdatedPublicationRepair.retractions(
          published: [PublishedMoment(id: _peak, fact: peak)],
          state: state,
          recordedAtUtc: _recorded,
        ),
        isEmpty,
      );
    });
  });

  test('a later correction that still implies the occurrence does not '
      'reinstate a retracted back-dated publication', () {
    final recognition = _recognition(peak);
    final row = PublishedMoment(id: _peak, fact: peak);
    final repair = BackdatedPublicationRepair.retractions(
      published: [row],
      state: OfficialMomentState.of([recognition]),
      recordedAtUtc: _recorded,
    );
    final state = OfficialMomentState.of([recognition, ...repair]);

    final later = _entry('r-later', DateTime.utc(2026, 12, 12, 18));
    final effects = CorrectionEffectEvaluator.evaluate(
      entry: later,
      published: [row],
      state: state,
      before: {_peak: peak},
      after: {_peak: peak},
      recordedAtUtc: DateTime.utc(2026, 12, 12, 18, 1),
    );

    expect(
      effects.where((e) => e.kind == CorrectionEffectKind.reinstated),
      isEmpty,
    );
    final folded = OfficialMomentState.of([recognition, ...repair, ...effects]);
    expect(folded.isRetracted(_peak), isTrue);
    expect(folded.recognition(_peak), isNotNull);
  });

  test('a retraction by an ordinary correction is still reinstated when the '
      'ledger supports the told occurrence again', () {
    final told = _fact(_unrelated, DateTime.utc(2026, 12, 1), source: 'p-1');
    final row = PublishedMoment(id: _unrelated, fact: told);
    final state = OfficialMomentState.of([
      CorrectionEffect(
        kind: CorrectionEffectKind.retracted,
        key: _unrelated,
        momentId: _unrelated,
        causeId: 'a-1',
        causeKind: ChartCorrectionKind.adjust,
        causeCreatedAtUtc: DateTime.utc(2026, 12, 2),
        causeReceivedAtUtc: DateTime.utc(2026, 12, 2),
        recordedAtUtc: DateTime.utc(2026, 12, 2),
        previous: told,
      ),
    ]);
    final effects = CorrectionEffectEvaluator.evaluate(
      entry: _entry('undo-1', DateTime.utc(2026, 12, 3)),
      published: [row],
      state: state,
      before: const {},
      after: {_unrelated: told},
      recordedAtUtc: DateTime.utc(2026, 12, 3),
    );
    expect(
      effects.where((e) => e.kind == CorrectionEffectKind.reinstated),
      hasLength(1),
    );
  });

  group('ProvenanceMomentGuard', () {
    final ledger = CorrectionLedger([_entry('r-doses', _removalCreated)]);

    test('never tells a recognised occurrence, even when a replay of the '
        'past finds it (a deleted play that could not be rebuilt)', () async {
      final guard = ProvenanceMomentGuard(
        ledger: ledger,
        state: OfficialMomentState.of([_recognition(peak)]),
        published: const [],
      );
      final verdicts = await guard.decide([
        peak,
      ], asKnown: (_) async => {_peak: peak});
      expect(verdicts[_peak]!.decision, ProvenanceDecision.correctedHistory);
      expect(verdicts[_peak]!.causeId, 'r-doses');
    });

    test('never re-earns a retracted back-dated publication', () async {
      final recognition = _recognition(peak);
      final row = PublishedMoment(id: _peak, fact: peak);
      final repair = BackdatedPublicationRepair.retractions(
        published: [row],
        state: OfficialMomentState.of([recognition]),
        recordedAtUtc: _recorded,
      );
      final guard = ProvenanceMomentGuard(
        ledger: ledger,
        state: OfficialMomentState.of([recognition, ...repair]),
        published: [row],
      );
      final verdicts = await guard.decide([
        peak,
      ], asKnown: (_) async => {_peak: peak});
      expect(verdicts[_peak]!.decision, ProvenanceDecision.correctedHistory);
    });

    test('still tells genuine listening after the correction', () async {
      final live = _fact(
        _unrelated,
        DateTime.utc(2026, 12, 12, 14),
        source: 'play-live',
      );
      final guard = ProvenanceMomentGuard(
        ledger: ledger,
        state: OfficialMomentState.of([_recognition(peak)]),
        published: const [],
      );
      final verdicts = await guard.decide([
        live,
      ], asKnown: (_) async => const {});
      expect(verdicts[_unrelated]!.decision, ProvenanceDecision.tell);
    });
  });
}

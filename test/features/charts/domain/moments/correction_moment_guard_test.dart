// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): the pure classification
// of all-time Moments after a correction (classes 1-4) and the publishing
// gate. No database; synthetic facts only.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';

final _applied = DateTime.utc(2026, 12, 9, 13);

MomentFact _fact(String key, DateTime at, [String? source]) =>
    MomentFact(key: key, occurredAtUtc: at, sourceId: source ?? 'play-$key');

void main() {
  final guard = CorrectionMomentGuard([
    ChartCorrectionStamp(
      id: 'earlier',
      kind: ChartCorrectionKind.adjust,
      appliedAtUtc: DateTime.utc(2026, 12, 1),
    ),
    ChartCorrectionStamp(
      id: 'flo',
      kind: ChartCorrectionKind.removeSessions,
      appliedAtUtc: _applied,
    ),
  ]);
  final before = _applied.subtract(const Duration(hours: 5));
  final after = _applied.add(const Duration(hours: 1));

  CorrectionMomentClass classOf(List<ClassifiedMoment> out, String key) =>
      out.singleWhere((moment) => moment.key == key).momentClass;

  test('the latest correction (by applied instant) sets the cutoff', () {
    expect(guard.cutoffUtc, _applied);
    expect(guard.latest!.id, 'flo');
    expect(guard.isRecalculatedHistory(before), isTrue);
    expect(guard.isRecalculatedHistory(_applied), isFalse);
    expect(guard.isRecalculatedHistory(after), isFalse);
    expect(CorrectionMomentGuard.none.cutoffUtc, isNull);
    expect(CorrectionMomentGuard.none.isRecalculatedHistory(before), isFalse);
  });

  test('an undo is a recalculation too: it moves the cutoff', () {
    final undone = CorrectionMomentGuard([
      ChartCorrectionStamp(
        id: 'flo',
        kind: ChartCorrectionKind.removeSessions,
        appliedAtUtc: _applied,
      ),
      ChartCorrectionStamp(
        id: 'undo',
        kind: ChartCorrectionKind.undo,
        appliedAtUtc: after,
      ),
    ]);
    expect(undone.cutoffUtc, after);
    expect(undone.latest!.id, 'undo');
  });

  test('classes 1 to 4', () {
    final out = guard.classify(
      published: [
        _fact('kept', before),
        _fact('gone', before),
        _fact('moved', before, 'play-1'),
      ],
      recalculated: [
        _fact('kept', before),
        _fact('moved', before, 'play-2'),
        _fact('implied', before),
        _fact('earned', after),
      ],
    );
    expect(classOf(out, 'kept'), CorrectionMomentClass.observedKept);
    expect(classOf(out, 'gone'), CorrectionMomentClass.invalid);
    expect(classOf(out, 'moved'), CorrectionMomentClass.invalid);
    expect(classOf(out, 'implied'), CorrectionMomentClass.correctedHistory);
    expect(classOf(out, 'earned'), CorrectionMomentClass.earnedLater);
    expect(
      [for (final moment in out) moment.momentClass.number]..sort(),
      [1, 2, 2, 3, 4],
    );
  });

  test('class 3 carries the correction as provenance, never an observed '
      'time', () {
    final implied = guard
        .classify(published: const [], recalculated: [_fact('x', before)])
        .single;
    expect(implied.momentClass.number, 3);
    expect(implied.correctionId, 'flo');
    expect(implied.correctionAppliedAtUtc, _applied);
    expect(implied.published, isNull);
    expect(implied.recalculated!.occurredAtUtc, before);
    expect(implied.publishable, isFalse);
  });

  test('a revised Moment: class 2 with its corrected details, and their '
      'provenance only when they lie before the correction', () {
    final out = guard.classify(
      published: [_fact('in-history', before, 'p1'), _fact('later', before)],
      recalculated: [
        _fact('in-history', before.add(const Duration(hours: 1)), 'p2'),
        _fact('later', after, 'p3'),
      ],
    );
    final inHistory = out.singleWhere((m) => m.key == 'in-history');
    expect(inHistory.revised, isTrue);
    expect(inHistory.correctionId, 'flo');
    final later = out.singleWhere((m) => m.key == 'later');
    expect(later.revised, isTrue);
    expect(later.correctionId, isNull);
    expect(later.publishable, isFalse, reason: 'its key is told already');
  });

  test('same play and instant, other figures (rank, streams): revised '
      'details, class 2', () {
    MomentFact told(String details) => MomentFact(
      key: 'peak',
      occurredAtUtc: before,
      sourceId: 'p1',
      details: details,
    );
    final out = guard.classify(
      published: [told(MomentFact.detailsOf(currentRank: 5, streams: 120))],
      recalculated: [told(MomentFact.detailsOf(currentRank: 5, streams: 118))],
    ).single;
    expect(out.momentClass, CorrectionMomentClass.invalid);
    expect(out.revised, isTrue);
    expect(out.correctionId, 'flo');

    // Figures unknown on one side are not compared.
    final unknown = guard.classify(
      published: [MomentFact(key: 'peak', occurredAtUtc: before, sourceId: 'p1')],
      recalculated: [told(MomentFact.detailsOf(currentRank: 5))],
    ).single;
    expect(unknown.momentClass, CorrectionMomentClass.observedKept);
  });

  test('with a baseline, figures told under earlier rules that the '
      'uncorrected history already differs from are not caused by the '
      'correction: kept', () {
    final told = MomentFact(
      key: 'peak',
      occurredAtUtc: before,
      sourceId: 'p1',
      details: MomentFact.detailsOf(currentRank: 4),
    );
    final now = MomentFact(
      key: 'peak',
      occurredAtUtc: before,
      sourceId: 'p1',
      details: MomentFact.detailsOf(currentRank: 5),
    );
    final out = guard.classify(
      published: [told],
      baseline: [now],
      recalculated: [now],
    ).single;
    expect(out.momentClass, CorrectionMomentClass.observedKept);
  });

  test('only class 4 never told is publishable', () {
    final out = guard.classify(
      published: [_fact('told', before)],
      recalculated: [
        _fact('told', before),
        _fact('implied', before),
        _fact('earned', after),
      ],
    );
    expect(
      [
        for (final moment in out)
          if (moment.publishable) moment.key,
      ],
      ['earned'],
    );
  });

  test('the publishing gate drops recalculated history whatever its type',
      () {
    final candidates = [
      _fact('a', before),
      _fact('b', _applied),
      _fact('c', after),
    ];
    expect(
      guard
          .publishable(candidates, occurredAtUtc: (f) => f.occurredAtUtc)
          .map((f) => f.key),
      ['b', 'c'],
    );
    expect(
      CorrectionMomentGuard.none
          .publishable(candidates, occurredAtUtc: (f) => f.occurredAtUtc)
          .map((f) => f.key),
      ['a', 'b', 'c'],
    );
  });

  group('with a baseline (a preview)', () {
    test('only what the correction changes is classified', () {
      final out = guard.classify(
        published: [_fact('same', before), _fact('retracted', before)],
        baseline: [
          _fact('same', before),
          _fact('retracted', before),
          _fact('pending', before),
        ],
        recalculated: [
          _fact('same', before),
          _fact('pending', before),
          _fact('new', before),
        ],
      );
      expect({for (final m in out) m.key: m.momentClass.number}, {
        'same': 1,
        'retracted': 2,
        'new': 3,
      });
    });

    test('a Moment told under earlier rules that today\'s replay never '
        'implied is not judged', () {
      final out = guard.classify(
        published: [_fact('legacy', before)],
        baseline: const [],
        recalculated: const [],
      );
      expect(out, isEmpty);
    });
  });

  test('duplicates in the input are one Moment; the order is by instant',
      () {
    final out = guard.classify(
      published: const [],
      recalculated: [
        _fact('z', after),
        _fact('y', before),
        _fact('y', before),
      ],
    );
    expect([for (final m in out) m.key], ['y', 'z']);
  });

  test('classifying is idempotent', () {
    List<(String, int, String?)> run() => [
      for (final m in guard.classify(
        published: [_fact('a', before), _fact('b', before)],
        recalculated: [_fact('a', before), _fact('c', before)],
      ))
        (m.key, m.momentClass.number, m.correctionId),
    ];
    expect(run(), run());
  });
}

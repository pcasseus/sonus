// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): Chart Audit's
// records come from the ledger, the recorded correction effects and the
// standings kept at review time. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/application/services/chart_audit_service.dart';
import 'package:sonus_next/features/charts/domain/corrections/chart_audit.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_effect_store.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_ledger.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/charts/presentation/widgets/chart_receipts_card.dart';

ChartCorrection _c(
  String id,
  ChartCorrectionKind kind,
  DateTime at, {
  int previous = 30,
  int resulting = 1,
  String? reverses,
  String? reversedBy,
}) => ChartCorrection(
  id: id,
  songId: 'song-a',
  kind: kind,
  countDelta: resulting - previous,
  playCount: 0,
  previousTotal: previous,
  resultingTotal: resulting,
  songTitle: 'Synthetic Song A',
  artistName: 'Synthetic Artist',
  createdAtUtc: at,
  reversesId: reverses,
  reversedById: reversedBy,
);

void main() {
  final made = DateTime.utc(2026, 12, 1, 10);
  final undone = DateTime.utc(2026, 12, 2, 10);
  final synced = DateTime.utc(2026, 11, 20, 10);
  final history = [
    _c('a', ChartCorrectionKind.adjust, made, reversedBy: 'u'),
    _c(
      'u',
      ChartCorrectionKind.undo,
      undone,
      previous: 1,
      resulting: 30,
      reverses: 'a',
    ),
    _c('s', ChartCorrectionKind.adjust, synced, previous: 9, resulting: 8),
  ];

  Future<ChartAuditService> service() async {
    final effects = InMemoryCorrectionEffectStore();
    await effects.record('a', [
      CorrectionEffect(
        kind: CorrectionEffectKind.retracted,
        key: 'k1',
        momentId: 'k1',
        causeId: 'a',
        causeKind: ChartCorrectionKind.adjust,
        causeCreatedAtUtc: made,
        causeReceivedAtUtc: made,
        recordedAtUtc: made,
      ),
    ]);
    final standings = InMemoryChartAuditStandingStore();
    await standings.record(
      'a',
      const ChartAuditStanding(
        rankBefore: 3,
        rankAfter: 97,
        peakBefore: 1,
        peakAfter: 60,
      ),
    );
    return ChartAuditService(
      history: () async => history,
      ledger: () async => CorrectionLedger([
        for (final c in history)
          CorrectionLedgerEntry(
            id: c.id,
            kind: c.kind,
            songId: c.songId,
            createdAtUtc: c.createdAtUtc,
            receivedAtUtc: c.id == 's' ? DateTime.utc(2026, 11, 25) : null,
          ),
      ]),
      effects: effects,
      standings: standings,
    );
  }

  test('records: newest first, undo linked both ways, a synced arrival, '
      'effects and standing', () async {
    final records = await (await service()).records();
    expect(records.map((r) => r.correction.id), ['u', 'a', 's']);
    final a = records[1];
    expect(a.isUndone, isTrue);
    expect(a.undoneBy?.id, 'u');
    expect(records[0].reverses?.id, 'a');
    expect(a.countOf(CorrectionEffectKind.retracted), 1);
    expect(a.standing?.placesMoved, 94);
    expect(a.streamDelta, -29);
    // Undone, so no longer in force: the audit list only, no RECEIPTS.
    expect(a.significant, isFalse);
    expect(records[2].arrivedLater, isTrue);
    expect(records[2].receivedAtUtc, DateTime.utc(2026, 11, 25));
    expect(records[2].significant, isFalse);
  });

  test('wording: a true minus sign, places as "#", never a decline', () async {
    final a = (await (await service()).records())[1];
    expect(
      chartAuditHeadline(a),
      '−29 streams · Previously #3 → Corrected #97',
    );
    expect(chartAuditStreamDelta(-1), '−1 stream');
    expect(chartAuditStreamDelta(5), '+5 streams');
    expect(chartAuditStanding(4, null), 'Previously #4 → Corrected not ranked');
    expect(chartAuditStandingSpoken(3, 97), 'Previously #3, corrected to #97');
  });
}

// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): Chart Audit's records,
// read-only, from the ledger, its arrival instants, the correction effects
// and the standings the review worked out.

import '../../domain/corrections/chart_audit.dart';
import '../../domain/corrections/correction_effect_store.dart';
import '../../domain/corrections/correction_ledger.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/moments/chart_moment_event.dart';

// ignore_for_file: prefer_initializing_formals
class ChartAuditService {
  ChartAuditService({
    required Future<List<ChartCorrection>> Function() history,
    required Future<CorrectionLedger> Function() ledger,
    required CorrectionEffectStore effects,
    ChartAuditStandingStore? standings,
    Future<ChartMomentEvent?> Function(String id)? storedMoment,
    Future<String?> Function(String entityId)? entityTitle,
  }) : _entityTitle = entityTitle,
       _history = history,
       _ledger = ledger,
       _effects = effects,
       _standings = standings,
       _storedMoment = storedMoment;

  final Future<List<ChartCorrection>> Function() _history;
  final Future<CorrectionLedger> Function() _ledger;
  final CorrectionEffectStore _effects;
  final ChartAuditStandingStore? _standings;
  final Future<ChartMomentEvent?> Function(String id)? _storedMoment;
  final Future<String?> Function(String entityId)? _entityTitle;

  /// The title of the song, release or artist an achievement key names.
  Future<String?> entityTitle(String entityId) async =>
      _entityTitle?.call(entityId);

  /// Every correction and undo, newest first.
  Future<List<ChartAuditRecord>> records() async {
    final corrections = await _history();
    final ledger = await _ledger();
    final effects = await _effects.effects();
    final byId = {for (final c in corrections) c.id: c};
    final records = <ChartAuditRecord>[];
    for (final correction in corrections) {
      records.add(
        ChartAuditRecord(
          correction: correction,
          receivedAtUtc:
              ledger.byId(correction.id)?.receivedAtUtc ??
              correction.createdAtUtc,
          undoneBy: correction.reversedById == null
              ? null
              : byId[correction.reversedById],
          reverses: correction.reversesId == null
              ? null
              : byId[correction.reversesId],
          effects: [
            for (final e in effects)
              if (e.causeId == correction.id) e,
          ],
          standing: await _standings?.standing(correction.id),
        ),
      );
    }
    records.sort(
      (a, b) => b.correction.createdAtUtc.compareTo(a.correction.createdAtUtc),
    );
    return records;
  }

  /// A superseded Moment as it was told (the stored row, never changed).
  Future<ChartMomentEvent?> asTold(String momentId) async =>
      _storedMoment?.call(momentId);
}

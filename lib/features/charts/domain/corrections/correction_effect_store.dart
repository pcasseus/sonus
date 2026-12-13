// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): where the correction
// effects live. The interfaces and the in-memory store are schema-free;
// the durable SQLite store needs local schema v53, which awaits the
// owner's approval of the upgrade path (SCHEMA_STRATEGY.md).

import '../models/chart_correction.dart';
import '../moments/correction_effects.dart';
import 'correction_ledger.dart';

/// The ledger with arrival instants, and every count correction.
abstract interface class CorrectionLedgerSource {
  Future<CorrectionLedger> ledger();

  /// Every adjustment and reset, undone or not, oldest first, each reset
  /// worked out at its instant: a ledger prefix picks those in force.
  Future<List<ChartCountCorrection>> everyCountCorrection();
}

/// The all-time Moments published on this device, as told.
abstract interface class PublishedAllTimeMoments {
  Future<List<PublishedMoment>> published();
}

/// Append-only effect records. Recording an entry's effects marks it
/// processed in the same step; recording it again changes nothing.
abstract interface class CorrectionEffectStore {
  Future<Set<String>> processedEntryIds();

  /// Every effect, in ledger order (CHART-ADMIN PHASE 3: when each
  /// correction was made, then its id; the order every device folds them
  /// in, whatever order they were worked out or arrived in).
  Future<List<CorrectionEffect>> effects();

  Future<void> record(String entryId, List<CorrectionEffect> effects);

  /// 1.6 production polish (owner-approved 2026-12-13): records [effects]
  /// worked out after their correction's own (a back-dated publication's
  /// retraction, [BackdatedPublicationRepair]). An id already recorded is
  /// kept as it is; no correction's processed mark changes.
  Future<void> add(List<CorrectionEffect> effects);
}

/// Holds the effects for the life of the app session. Effects are a
/// deterministic function of the ledger, its arrival instants and the
/// published Moments, so a new session derives the same official state
/// again; only the audit trail's recorded-at instants are not kept.
class InMemoryCorrectionEffectStore implements CorrectionEffectStore {
  final List<CorrectionEffect> _effects = [];
  final Set<String> _processed = {};
  final Set<String> _ids = {};

  @override
  Future<Set<String>> processedEntryIds() async => {..._processed};

  @override
  Future<List<CorrectionEffect>> effects() async =>
      List.unmodifiable(inLedgerOrder(_effects));

  @override
  Future<void> record(String entryId, List<CorrectionEffect> effects) async {
    if (!_processed.add(entryId)) return;
    for (final effect in effects) {
      if (_ids.add(effect.id)) _effects.add(effect);
    }
  }

  @override
  Future<void> add(List<CorrectionEffect> effects) async {
    for (final effect in effects) {
      if (_ids.add(effect.id)) _effects.add(effect);
    }
  }
}

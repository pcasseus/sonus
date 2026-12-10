// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): Chart Audit, the
// formal history of corrections. Each record is a ledger entry with what
// it changed: its stream adjustment, the song's standing before and after
// (when the review worked it out), and its effects on Moments. Corrected
// history is official everywhere else; what was reported before lives here,
// marked superseded. Pure: no I/O.

import '../models/chart_correction.dart';
import '../moments/correction_effects.dart';

/// The song's Sonus 100 standing just before and after a correction, as
/// the review worked it out on a copy (never estimated afterwards).
class ChartAuditStanding {
  const ChartAuditStanding({
    this.rankBefore,
    this.rankAfter,
    this.peakBefore,
    this.peakAfter,
  });

  final int? rankBefore;
  final int? rankAfter;
  final int? peakBefore;
  final int? peakAfter;

  bool get rankChanges => rankBefore != rankAfter;
  bool get peakChanges => peakBefore != peakAfter;

  /// Places lost (positive) or gained (negative); null when either side is
  /// not ranked.
  int? get placesMoved =>
      rankBefore == null || rankAfter == null ? null : rankAfter! - rankBefore!;
}

/// Where the standings live. In memory until local schema v53 (pending
/// approval) records them with the ledger.
abstract interface class ChartAuditStandingStore {
  Future<ChartAuditStanding?> standing(String correctionId);
  Future<void> record(String correctionId, ChartAuditStanding standing);
}

class InMemoryChartAuditStandingStore implements ChartAuditStandingStore {
  final Map<String, ChartAuditStanding> _standings = {};

  @override
  Future<ChartAuditStanding?> standing(String correctionId) async =>
      _standings[correctionId];

  @override
  Future<void> record(String correctionId, ChartAuditStanding standing) async =>
      _standings.putIfAbsent(correctionId, () => standing);
}

/// One Chart Audit record.
class ChartAuditRecord {
  const ChartAuditRecord({
    required this.correction,
    required this.receivedAtUtc,
    this.undoneBy,
    this.reverses,
    this.effects = const [],
    this.standing,
  });

  final ChartCorrection correction;

  /// When this device had it (later than made, when it arrived by sync).
  final DateTime receivedAtUtc;

  /// The undo that ended it, if any.
  final ChartCorrection? undoneBy;

  /// For an undo: the correction it reversed.
  final ChartCorrection? reverses;

  /// What it did to Moments, in the order recorded.
  final List<CorrectionEffect> effects;

  final ChartAuditStanding? standing;

  bool get isUndo => correction.isUndo;
  bool get isUndone => undoneBy != null;
  bool get arrivedLater => receivedAtUtc.isAfter(correction.createdAtUtc);

  /// The calculated change to the song's lifetime streams (negative for a
  /// correction; the reversal for an undo).
  int get streamDelta => correction.resultingTotal - correction.previousTotal;

  Iterable<CorrectionEffect> effectsOf(CorrectionEffectKind kind) =>
      effects.where((e) => e.kind == kind);

  int countOf(CorrectionEffectKind kind) => effectsOf(kind).length;

  /// Worth THE RECEIPTS, the optional editorial card: a correction that
  /// moved the song ten or more places, changed its peak, or superseded a
  /// published Moment. Undos, undone corrections and small fixes stay in the
  /// audit list only.
  bool get significant {
    if (isUndo || isUndone) return false;
    final s = standing;
    final moved = s?.placesMoved;
    return (moved != null && moved.abs() >= 10) ||
        (s?.rankBefore != null && s?.rankAfter == null) ||
        (s?.peakChanges ?? false) ||
        countOf(CorrectionEffectKind.retracted) > 0;
  }
}

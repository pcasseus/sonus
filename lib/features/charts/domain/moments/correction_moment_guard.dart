// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): "Correct the past.
// Preserve the record of the correction."
//
// A correction recalculates history. It never fabricates listening, and
// nothing it newly implies about the past may be told as if Sonus had
// observed it then. This file is pure: it classifies what a recalculation
// means for all-time Moments and decides what may be published now. It
// persists nothing; Phase 2 (schema v53) records corrected-history
// provenance and retractions.

import '../models/chart_correction.dart';
import 'chart_moment_event.dart';

/// One Chart Administration ledger entry, as the Moments guard sees it:
/// any kind (an undo recalculates history too), at the instant it was
/// applied.
class ChartCorrectionStamp {
  const ChartCorrectionStamp({
    required this.id,
    required this.kind,
    required this.appliedAtUtc,
  });

  final String id;
  final ChartCorrectionKind kind;
  final DateTime appliedAtUtc;
}

/// What a recalculation means for one all-time Moment.
enum CorrectionMomentClass {
  /// 1. Published as observed, and the corrected history still supports
  /// it exactly: kept as it is.
  observedKept,

  /// 2. Published, but the corrected history no longer supports it (or
  /// supports it only with different details): to be retracted (Phase 2).
  /// In Phase 1 it stays as published.
  invalid,

  /// 3. Newly established by the historical recalculation: an
  /// achievement the corrected history implies at an instant before the
  /// correction was applied. Never published as an ordinary story; its
  /// provenance is the correction (id and applied-at), not a fabricated
  /// observation time.
  correctedHistory,

  /// 4. Genuinely earned through listening after the latest correction:
  /// an ordinary story, observed as it happened.
  earnedLater;

  /// The owner's numbering, 1 to 4.
  int get number => index + 1;
}

/// A Moment by the facts that identify it: the stored one, or what a
/// replay would record.
class MomentFact {
  const MomentFact({
    required this.key,
    required this.occurredAtUtc,
    this.sourceId,
    this.details,
    this.currentRank,
    this.previousRank,
    this.streams,
    this.milestone,
    this.relatedEntityId,
  });

  MomentFact.ofEvent(ChartMomentEvent event)
    : this(
        key: event.deduplicationKey,
        occurredAtUtc: event.occurredAt.toUtc(),
        sourceId: event.sourceId,
        details: detailsOf(
          currentRank: event.currentRank,
          previousRank: event.previousRank,
          streams: event.qualifiedStreamCount,
          milestone: event.milestoneValue,
          relatedEntityId: event.relatedEntity?.entityId,
        ),
        currentRank: event.currentRank,
        previousRank: event.previousRank,
        streams: event.qualifiedStreamCount,
        milestone: event.milestoneValue,
        relatedEntityId: event.relatedEntity?.entityId,
      );

  /// CHART-ADMIN PHASE 2: the figures, when known (a revised Moment is
  /// shown with them).
  final int? currentRank;
  final int? previousRank;
  final int? streams;
  final int? milestone;
  final String? relatedEntityId;

  /// The figures a Moment tells (its rank, the rank before, its streams,
  /// its milestone, whom it passed), as one comparable signature.
  static String detailsOf({
    int? currentRank,
    int? previousRank,
    int? streams,
    int? milestone,
    String? relatedEntityId,
  }) =>
      '$currentRank|$previousRank|$streams|$milestone|${relatedEntityId ?? ''}';

  /// The deduplication key (an all-time Moment's id).
  final String key;
  final DateTime occurredAtUtc;

  /// The qualified play (or other source) it was told from.
  final String? sourceId;

  /// [detailsOf], when known; compared only when both sides know it.
  final String? details;

  /// Same achievement, same play, same instant (figures aside).
  bool sameOccurrence(MomentFact other) =>
      key == other.key &&
      sourceId == other.sourceId &&
      occurredAtUtc.isAtSameMomentAs(other.occurredAtUtc);

  /// Same achievement, same play, same instant, same figures.
  bool sameAs(MomentFact other) =>
      key == other.key &&
      sourceId == other.sourceId &&
      occurredAtUtc.isAtSameMomentAs(other.occurredAtUtc) &&
      (details == null || other.details == null || details == other.details);
}

/// One classified Moment.
class ClassifiedMoment {
  const ClassifiedMoment({
    required this.key,
    required this.momentClass,
    this.published,
    this.recalculated,
    this.correctionId,
    this.correctionAppliedAtUtc,
  });

  final String key;
  final CorrectionMomentClass momentClass;

  /// As published (class 1 and 2).
  final MomentFact? published;

  /// As the corrected history has it (class 1, 3, 4, and a revised 2).
  final MomentFact? recalculated;

  /// Corrected-history provenance (class 3, and a revised class 2 whose
  /// new details lie before the correction): the correction whose
  /// recalculation established it, and when that was applied.
  final String? correctionId;
  final DateTime? correctionAppliedAtUtc;

  /// A published Moment the corrected history still has, with different
  /// details (another play, another instant, other figures).
  bool get revised =>
      momentClass == CorrectionMomentClass.invalid && recalculated != null;

  /// May be published now as an ordinary story: only a class 4 Moment
  /// that is not already published under its key (saving never replaces a
  /// published Moment, so a key in use is never told twice).
  bool get publishable =>
      momentClass == CorrectionMomentClass.earnedLater && published == null;
}

/// What one all-time Moments pass held back because it lies before the
/// latest correction: each classified (class 1, already told; a revised
/// class 2; or class 3, corrected history, with its provenance).
class CorrectionGuardReport {
  const CorrectionGuardReport({
    required this.cutoffUtc,
    required this.latestCorrectionId,
    required this.withheld,
  });

  final DateTime cutoffUtc;
  final String latestCorrectionId;
  final List<ClassifiedMoment> withheld;

  Iterable<ClassifiedMoment> get correctedHistory => withheld.where(
    (moment) => moment.momentClass == CorrectionMomentClass.correctedHistory,
  );
}

/// Decides, from the correction ledger, which recalculated Moments may be
/// told as ordinary stories.
///
/// The rule (the permanent-deletion cutoff of App Update 1.2, D5, applied
/// to corrections): no achievement before the latest correction's applied
/// instant becomes a new story. Anything after it was observed live, on a
/// history the correction had already shaped.
class CorrectionMomentGuard {
  CorrectionMomentGuard(Iterable<ChartCorrectionStamp> stamps)
    : _stamps = [...stamps]
        ..sort((a, b) {
          final byTime = a.appliedAtUtc.compareTo(b.appliedAtUtc);
          return byTime != 0 ? byTime : a.id.compareTo(b.id);
        });

  final List<ChartCorrectionStamp> _stamps;

  /// No correction: nothing is guarded.
  static final CorrectionMomentGuard none = CorrectionMomentGuard(const []);

  bool get isEmpty => _stamps.isEmpty;

  /// The latest correction, whose recalculation the current history is.
  ChartCorrectionStamp? get latest => _stamps.isEmpty ? null : _stamps.last;

  /// Stories start here: the latest correction's applied instant.
  DateTime? get cutoffUtc => latest?.appliedAtUtc.toUtc();

  /// Whether an achievement at [occurredAtUtc] lies in the history a
  /// correction recalculated (strictly before the latest correction).
  bool isRecalculatedHistory(DateTime occurredAtUtc) {
    final cutoff = cutoffUtc;
    return cutoff != null && occurredAtUtc.isBefore(cutoff);
  }

  /// Classifies [recalculated] (what the corrected history implies)
  /// against [published] (the Moments already told).
  ///
  /// When [baseline] is given (the same replay without the correction, as
  /// a preview has it), only what the correction changes is classified:
  /// a key the baseline already implied, unpublished, is not the
  /// correction's doing and is left out. Published keys the corrected
  /// history no longer implies are class 2 only when the baseline
  /// implied them (Moments told under earlier rules are not judged by
  /// today's replay).
  List<ClassifiedMoment> classify({
    required Iterable<MomentFact> published,
    required Iterable<MomentFact> recalculated,
    Iterable<MomentFact>? baseline,
  }) {
    final told = {for (final fact in published) fact.key: fact};
    final now = {for (final fact in recalculated) fact.key: fact};
    final before = baseline == null
        ? null
        : {for (final fact in baseline) fact.key: fact};
    final latest = this.latest;

    ClassifiedMoment newOne(MomentFact fact) {
      if (isRecalculatedHistory(fact.occurredAtUtc)) {
        return ClassifiedMoment(
          key: fact.key,
          momentClass: CorrectionMomentClass.correctedHistory,
          recalculated: fact,
          correctionId: latest!.id,
          correctionAppliedAtUtc: latest.appliedAtUtc.toUtc(),
        );
      }
      return ClassifiedMoment(
        key: fact.key,
        momentClass: CorrectionMomentClass.earnedLater,
        recalculated: fact,
      );
    }

    final out = <ClassifiedMoment>[];
    for (final key in {...told.keys, ...now.keys}) {
      final p = told[key];
      final r = now[key];
      if (p == null) {
        // Implied, never told.
        if (before != null) {
          final b = before[key];
          if (b != null && b.sameAs(r!)) continue;
        }
        out.add(newOne(r!));
        continue;
      }
      if (before != null && !before.containsKey(key) && r == null) {
        // Told under earlier rules; this replay never implied it.
        continue;
      }
      if (r == null) {
        out.add(
          ClassifiedMoment(
            key: key,
            momentClass: CorrectionMomentClass.invalid,
            published: p,
          ),
        );
      } else if (p.sameAs(r) || (before?[key]?.sameAs(r) ?? false)) {
        // As told, or as the uncorrected history already had it (a figure
        // told under earlier rules is not this correction's doing).
        out.add(
          ClassifiedMoment(
            key: key,
            momentClass: CorrectionMomentClass.observedKept,
            published: p,
            recalculated: r,
          ),
        );
      } else {
        final inHistory = isRecalculatedHistory(r.occurredAtUtc);
        out.add(
          ClassifiedMoment(
            key: key,
            momentClass: CorrectionMomentClass.invalid,
            published: p,
            recalculated: r,
            correctionId: inHistory ? latest!.id : null,
            correctionAppliedAtUtc: inHistory
                ? latest!.appliedAtUtc.toUtc()
                : null,
          ),
        );
      }
    }
    out.sort((a, b) {
      final at = (a.recalculated ?? a.published)!.occurredAtUtc.compareTo(
        (b.recalculated ?? b.published)!.occurredAtUtc,
      );
      return at != 0 ? at : a.key.compareTo(b.key);
    });
    return out;
  }

  /// Of [candidates] (what a recorder pass would save), those it may save
  /// now: never one that lies in recalculated history (class 3).
  List<T> publishable<T>(
    Iterable<T> candidates, {
    required DateTime Function(T) occurredAtUtc,
  }) => [
    for (final candidate in candidates)
      if (!isRecalculatedHistory(occurredAtUtc(candidate))) candidate,
  ];
}

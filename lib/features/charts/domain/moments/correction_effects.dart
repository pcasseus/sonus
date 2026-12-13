// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): what each correction
// did to the all-time Moments, as durable, append-only records.
//
// Corrected history is authoritative: a Moment the corrected history no
// longer supports stops being an official result, and what was reported
// before lives on only here, as a superseded record. Nothing is fabricated:
// an achievement the recalculation implies before the correction reached
// this device is RECOGNISED (official history, with its provenance), never
// told as a story; only listening observed after the correction arrived is
// told, as it happens. Pure: no I/O.

import '../corrections/correction_ledger.dart';
import '../models/chart_correction.dart';
import 'correction_moment_guard.dart';

/// What a correction did to one Moment.
enum CorrectionEffectKind {
  /// A published Moment the corrected history no longer supports. It stops
  /// being an official result; the original stays in the audit trail as
  /// superseded.
  retracted,

  /// A published Moment the corrected history still has, with corrected
  /// facts (another play, instant or figure) from before the correction
  /// arrived. Official surfaces use the corrected facts.
  revised,

  /// An achievement the corrected history implies before the correction
  /// arrived here, never published. Part of official history, with the
  /// correction as its provenance; never told as a new story.
  recognised,

  /// A recognised achievement a later ledger no longer implies.
  withdrawn,

  /// A retracted Moment the ledger supports again (usually an Undo).
  reinstated,

  /// The same achievement genuinely reached again by listening after the
  /// correction that retracted it arrived: published as a new Moment.
  reearned;

  static CorrectionEffectKind fromWire(String name) =>
      values.firstWhere((kind) => kind.name == name);
}

/// CHART-ADMIN PHASE 3: an effect's slot id (see [CorrectionEffect.id]).
String effectSlot(String causeId, {String? momentId, required String key}) =>
    momentId != null ? '$causeId|m:$momentId' : '$causeId|k:$key';

/// CHART-ADMIN PHASE 3: [effects] in ledger order (the order every device
/// folds them in), each correction's own effects by slot.
List<CorrectionEffect> inLedgerOrder(Iterable<CorrectionEffect> effects) =>
    [...effects]..sort((a, b) {
      final at = a.causeCreatedAtUtc.compareTo(b.causeCreatedAtUtc);
      if (at != 0) return at;
      final cause = a.causeId.compareTo(b.causeId);
      return cause != 0 ? cause : a.id.compareTo(b.id);
    });

/// The suffix that gives a re-earned Moment its own stable identity, so
/// insert-or-ignore never blocks it and a replay never duplicates it.
String reearnedMomentId(String key, String retractingCorrectionId) =>
    '$key|reearned|$retractingCorrectionId';

/// The achievement key of a published Moment id (a re-earned id ends in
/// [reearnedMomentId]'s suffix).
String achievementKeyOf(String momentId) {
  final at = momentId.indexOf('|reearned|');
  return at < 0 ? momentId : momentId.substring(0, at);
}

/// A published all-time Moment, as the effects see it.
class PublishedMoment {
  const PublishedMoment({required this.id, required this.fact});

  /// The stored row's id (= its deduplication key).
  final String id;

  /// As it was told.
  final MomentFact fact;

  /// The achievement it tells.
  String get key => achievementKeyOf(id);

  bool get isReearned => id != key;
}

/// One durable record: what [causeId] did to one Moment.
class CorrectionEffect {
  CorrectionEffect({
    required this.kind,
    required this.key,
    required this.causeId,
    required this.causeKind,
    required DateTime causeCreatedAtUtc,
    required DateTime causeReceivedAtUtc,
    required DateTime recordedAtUtc,
    this.momentId,
    this.previous,
    this.corrected,
  }) : causeCreatedAtUtc = causeCreatedAtUtc.toUtc(),
       causeReceivedAtUtc = causeReceivedAtUtc.toUtc(),
       recordedAtUtc = recordedAtUtc.toUtc();

  /// Stable: the same cause, kind and Moment always give the same id, so
  /// re-deriving or syncing it again never duplicates it.
  /// CHART-ADMIN PHASE 3: the slot this effect fills, the same on every
  /// device: one per correction and published row, or per correction and
  /// achievement when no row is involved. Two devices that classify the
  /// same slot differently collide on it, and the first cloud copy stands.
  String get id => effectSlot(causeId, momentId: momentId, key: key);

  /// Ledger order, the same on every device: when the correction was
  /// made, then its id.
  bool causedBefore(String otherCauseId, DateTime otherCreatedAtUtc) =>
      causeCreatedAtUtc.isBefore(otherCreatedAtUtc) ||
      (causeCreatedAtUtc.isAtSameMomentAs(otherCreatedAtUtc) &&
          causeId.compareTo(otherCauseId) < 0);

  final CorrectionEffectKind kind;

  /// The achievement (an all-time Moment's deduplication key).
  final String key;

  /// The published row concerned (none for recognised and withdrawn).
  final String? momentId;

  final String causeId;
  final ChartCorrectionKind causeKind;
  final DateTime causeCreatedAtUtc;
  final DateTime causeReceivedAtUtc;

  /// When this device worked the effect out.
  final DateTime recordedAtUtc;

  /// As previously reported (retracted, revised, withdrawn), or as
  /// restored (reinstated).
  final MomentFact? previous;

  /// As the corrected history has it (revised, recognised, reinstated,
  /// re-earned).
  final MomentFact? corrected;
}

/// The official standing of every all-time Moment, from the effects in the
/// order they were recorded.
class OfficialMomentState {
  OfficialMomentState._(
    this._retractedBy,
    this._revised,
    this._recognised,
    this._reinstated,
  );

  factory OfficialMomentState.of(Iterable<CorrectionEffect> effects) {
    final retractedBy = <String, CorrectionEffect>{};
    final revised = <String, MomentFact>{};
    final recognised = <String, CorrectionEffect>{};
    final reinstated = <String>{};
    for (final effect in effects) {
      final row = effect.momentId;
      switch (effect.kind) {
        case CorrectionEffectKind.retracted:
          if (row != null) {
            retractedBy[row] = effect;
            revised.remove(row);
            reinstated.remove(row);
          }
        case CorrectionEffectKind.revised:
          if (row != null && effect.corrected != null) {
            revised[row] = effect.corrected!;
          }
        case CorrectionEffectKind.reinstated:
          if (row != null) {
            retractedBy.remove(row);
            reinstated.add(row);
            if (effect.corrected != null) revised[row] = effect.corrected!;
          }
        case CorrectionEffectKind.recognised:
          recognised[effect.key] = effect;
        case CorrectionEffectKind.withdrawn:
          recognised.remove(effect.key);
        case CorrectionEffectKind.reearned:
          break;
      }
    }
    return OfficialMomentState._(retractedBy, revised, recognised, reinstated);
  }

  static final OfficialMomentState none = OfficialMomentState.of(const []);

  final Map<String, CorrectionEffect> _retractedBy;
  final Map<String, MomentFact> _revised;
  final Map<String, CorrectionEffect> _recognised;
  final Set<String> _reinstated;

  /// EXPR-1.5-FINAL (owner-approved integration 2026-12-10): the published
  /// row was retracted and then reinstated (official again).
  bool isReinstated(String momentId) => _reinstated.contains(momentId);

  /// The published row is superseded (not an official result).
  bool isRetracted(String momentId) => _retractedBy.containsKey(momentId);

  /// The effect that retracted it.
  CorrectionEffect? retraction(String momentId) => _retractedBy[momentId];

  /// The corrected facts official surfaces show for the row, if revised.
  MomentFact? revisedFact(String momentId) => _revised[momentId];

  /// Achievements recognised in corrected history (never told as stories).
  Iterable<CorrectionEffect> get recognised => _recognised.values;

  CorrectionEffect? recognition(String key) => _recognised[key];

  /// 1.6 production polish (owner-approved 2026-12-13): [fact] is exactly
  /// an occurrence the corrected history recognises (implied before its
  /// correction arrived, so never observable live and never a story).
  bool isRecognisedOccurrence(MomentFact fact) =>
      _recognised[fact.key]?.corrected?.sameOccurrence(fact) ?? false;

  Set<String> get retractedIds => _retractedBy.keys.toSet();

  /// The row's official fact, or null when it is retracted.
  MomentFact? officialFact(PublishedMoment row) =>
      isRetracted(row.id) ? null : (_revised[row.id] ?? row.fact);
}

/// Works out what one ledger entry did, from the all-time history before
/// it ([before], the ledger without it) and after it ([after]), each the
/// achievements by key at their first occurrence.
abstract final class CorrectionEffectEvaluator {
  static List<CorrectionEffect> evaluate({
    required CorrectionLedgerEntry entry,
    required Iterable<PublishedMoment> published,
    required OfficialMomentState state,
    required Map<String, MomentFact> before,
    required Map<String, MomentFact> after,
    required DateTime recordedAtUtc,
  }) {
    final arrived = entry.receivedAtUtc;
    CorrectionEffect effect(
      CorrectionEffectKind kind,
      String key, {
      String? momentId,
      MomentFact? previous,
      MomentFact? corrected,
    }) => CorrectionEffect(
      kind: kind,
      key: key,
      momentId: momentId,
      causeId: entry.id,
      causeKind: entry.kind,
      causeCreatedAtUtc: entry.createdAtUtc,
      causeReceivedAtUtc: arrived,
      recordedAtUtc: recordedAtUtc,
      previous: previous,
      corrected: corrected,
    );

    final out = <CorrectionEffect>[];
    final rowsByKey = <String, List<PublishedMoment>>{};
    for (final row in published) {
      (rowsByKey[row.key] ??= []).add(row);
    }
    // Keys with an official row once this entry's effects apply.
    final officialAfter = <String>{};

    for (final MapEntry(key: key, value: rows) in rowsByKey.entries) {
      final corrected = after[key];
      for (final row in rows) {
        final official = state.officialFact(row);
        if (official != null) {
          if (corrected != null && corrected.sameAs(official)) {
            officialAfter.add(key);
            continue;
          }
          // Drift that was there before this entry is not its doing.
          final was = before[key];
          if (was != null && corrected != null && corrected.sameAs(was)) {
            officialAfter.add(key);
            continue;
          }
          if (corrected != null &&
              corrected.occurredAtUtc.isBefore(arrived) &&
              !row.isReearned) {
            out.add(
              effect(
                CorrectionEffectKind.revised,
                key,
                momentId: row.id,
                previous: official,
                corrected: corrected,
              ),
            );
            officialAfter.add(key);
          } else {
            out.add(
              effect(
                CorrectionEffectKind.retracted,
                key,
                momentId: row.id,
                previous: official,
              ),
            );
          }
        } else {
          // Retracted earlier: reinstated when the ledger supports it again
          // exactly as it was told (or as it was last revised). Never a
          // back-dated publication of recognised corrected history
          // ([BackdatedPublicationRepair]): that occurrence was never
          // observable live, so no later correction makes it a story.
          final told = state.retraction(row.id)?.previous ?? row.fact;
          if (corrected != null &&
              corrected.sameOccurrence(told) &&
              !officialAfter.contains(key) &&
              !state.isRecognisedOccurrence(told)) {
            out.add(
              effect(
                CorrectionEffectKind.reinstated,
                key,
                momentId: row.id,
                previous: told,
                corrected: corrected,
              ),
            );
            officialAfter.add(key);
          }
        }
      }
    }

    // A re-earned row and a reinstated original for the same achievement:
    // the original is the official one; the re-earned row is superseded.
    final reinstated = {
      for (final e in out)
        if (e.kind == CorrectionEffectKind.reinstated) e.key,
    };
    for (final key in reinstated) {
      for (final row in rowsByKey[key]!) {
        if (!row.isReearned) continue;
        final official = state.officialFact(row);
        final alreadyRetracted = out.any(
          (e) =>
              e.momentId == row.id && e.kind == CorrectionEffectKind.retracted,
        );
        if (official != null && !alreadyRetracted) {
          out.removeWhere(
            (e) =>
                e.momentId == row.id && e.kind == CorrectionEffectKind.revised,
          );
          out.add(
            effect(
              CorrectionEffectKind.retracted,
              key,
              momentId: row.id,
              previous: official,
            ),
          );
        }
      }
    }

    // Recognised: implied before the entry arrived, never published.
    final keys = {...after.keys, ...state.recognised.map((e) => e.key)};
    for (final key in keys) {
      final corrected = after[key];
      final active = state.recognition(key);
      final hasRow = officialAfter.contains(key);
      final impliedHere =
          corrected != null &&
          corrected.occurredAtUtc.isBefore(arrived) &&
          !hasRow;
      if (impliedHere) {
        if (active != null && active.corrected!.sameAs(corrected)) continue;
        final was = before[key];
        final unchanged = was != null && was.sameAs(corrected);
        // Unchanged and never published: ordinary unrecorded listening,
        // not this entry's doing (the recorder may still tell it).
        if (unchanged && active == null) continue;
        out.add(
          effect(CorrectionEffectKind.recognised, key, corrected: corrected),
        );
      } else if (active != null) {
        out.add(
          effect(
            CorrectionEffectKind.withdrawn,
            key,
            previous: active.corrected,
          ),
        );
      }
    }
    return out;
  }
}

/// 1.6 production polish (owner-approved 2026-12-13): retracts all-time
/// Moments published back-dated from recognised corrected history.
///
/// The evaluator recognises an achievement only when no official row has
/// it, and a recognised occurrence is never told. An official row that is
/// exactly a recognised occurrence, from before its correction arrived, is
/// therefore a back-dated publication: the 18 Moments the Dec 12 cleanup
/// published once the removed plays were deleted and the guard could no
/// longer replay the history before the removals.
///
/// Each is retracted by the correction that recognised it, with the told
/// facts kept as superseded; the stored row and the recognition stay.
/// Effect ids are stable ([CorrectionEffect.id]), so every device and every
/// re-derivation after a restore records the same retraction, and sync
/// never duplicates it. A re-earned row is never touched: it was told from
/// live listening after its correction arrived. Pure: no I/O.
abstract final class BackdatedPublicationRepair {
  static List<CorrectionEffect> retractions({
    required Iterable<PublishedMoment> published,
    required OfficialMomentState state,
    required DateTime recordedAtUtc,
  }) => [
    for (final row in published)
      if (!row.isReearned)
        if (state.officialFact(row) case final official?)
          if (state.recognition(row.key) case final recognition?)
            if (state.isRecognisedOccurrence(row.fact) &&
                row.fact.occurredAtUtc.isBefore(recognition.causeReceivedAtUtc))
              CorrectionEffect(
                kind: CorrectionEffectKind.retracted,
                key: row.key,
                momentId: row.id,
                causeId: recognition.causeId,
                causeKind: recognition.causeKind,
                causeCreatedAtUtc: recognition.causeCreatedAtUtc,
                causeReceivedAtUtc: recognition.causeReceivedAtUtc,
                recordedAtUtc: recordedAtUtc,
                previous: official,
              ),
  ];
}

/// What the all-time Moments recorder may do with one recalculated
/// achievement.
enum ProvenanceDecision {
  /// Observed as it happened, on the ledger this device had then: told.
  tell,

  /// Reached again by live listening after the correction that retracted
  /// it arrived: told under its own re-earned identity.
  tellReearned,

  /// Already an official result: nothing to tell.
  alreadyTold,

  /// Only the corrected history implies it, at an instant before the
  /// correction arrived: recognised, never told.
  correctedHistory,
}

class ProvenanceVerdict {
  const ProvenanceVerdict(this.decision, {this.momentId, this.causeId});

  final ProvenanceDecision decision;

  /// For [ProvenanceDecision.tell] and [ProvenanceDecision.tellReearned]:
  /// the id to publish it under.
  final String? momentId;

  /// For a re-earned or corrected-history achievement: the ledger entry
  /// responsible.
  final String? causeId;
}

/// Phase 2's guard: replaces Phase 1's global cutoff.
///
/// An achievement may be told only if this device could have observed it
/// live: it is in the history as the device knew it at that instant (the
/// ledger entries that had ARRIVED by then). So genuine listening keeps its
/// stories however late the recorder runs, even after a correction; and a
/// recalculation never produces a back-dated publication.
class ProvenanceMomentGuard {
  ProvenanceMomentGuard({
    required this.ledger,
    required this.state,
    required Iterable<PublishedMoment> published,
  }) : _rowsByKey = _group(published);

  final CorrectionLedger ledger;
  final OfficialMomentState state;
  final Map<String, List<PublishedMoment>> _rowsByKey;

  static Map<String, List<PublishedMoment>> _group(
    Iterable<PublishedMoment> rows,
  ) {
    final out = <String, List<PublishedMoment>>{};
    for (final row in rows) {
      (out[row.key] ??= []).add(row);
    }
    return out;
  }

  /// [asKnown] gives the achievements (by key) of the history under a
  /// ledger prefix; each prefix is asked for at most once.
  Future<Map<String, ProvenanceVerdict>> decide(
    Iterable<MomentFact> candidates, {
    required Future<Map<String, MomentFact>> Function(CorrectionLedger prefix)
    asKnown,
  }) async {
    final verdicts = <String, ProvenanceVerdict>{};
    final replays = <int, Map<String, MomentFact>>{};
    for (final candidate in candidates) {
      final key = candidate.key;
      final rows = _rowsByKey[key] ?? const <PublishedMoment>[];
      if (rows.any((row) => !state.isRetracted(row.id))) {
        verdicts[key] = const ProvenanceVerdict(ProvenanceDecision.alreadyTold);
        continue;
      }
      // 1.6 production polish (owner-approved 2026-12-13): a recognised
      // occurrence is corrected history, whatever a replay of the past
      // finds; it is never told, nor re-earned from a retracted row.
      if (state.isRecognisedOccurrence(candidate)) {
        verdicts[key] = ProvenanceVerdict(
          ProvenanceDecision.correctedHistory,
          causeId: state.recognition(key)!.causeId,
        );
        continue;
      }
      final known = ledger.arrivedBy(candidate.occurredAtUtc);
      if (known < ledger.entries.length) {
        final replay = replays[known] ??= await asKnown(ledger.prefix(known));
        final then = replay[key];
        if (then == null || !then.sameOccurrence(candidate)) {
          verdicts[key] = ProvenanceVerdict(
            ProvenanceDecision.correctedHistory,
            causeId: ledger.entries[known].id,
          );
          continue;
        }
      }
      if (rows.isEmpty) {
        verdicts[key] = ProvenanceVerdict(
          ProvenanceDecision.tell,
          momentId: key,
        );
        continue;
      }
      // Every row retracted: the latest retraction's cause, in ledger
      // order (CHART-ADMIN PHASE 3: the same on every device, so a
      // re-earned Moment has the same identity everywhere).
      final cause = rows
          .map((row) => state.retraction(row.id))
          .whereType<CorrectionEffect>()
          .fold<CorrectionEffect?>(
            null,
            (latest, e) =>
                latest == null ||
                    latest.causedBefore(e.causeId, e.causeCreatedAtUtc)
                ? e
                : latest,
          );
      if (cause == null) {
        verdicts[key] = const ProvenanceVerdict(ProvenanceDecision.alreadyTold);
        continue;
      }
      final id = reearnedMomentId(key, cause.causeId);
      verdicts[key] = rows.any((row) => row.id == id)
          ? const ProvenanceVerdict(ProvenanceDecision.alreadyTold)
          : ProvenanceVerdict(
              ProvenanceDecision.tellReearned,
              momentId: id,
              causeId: cause.causeId,
            );
    }
    return verdicts;
  }
}

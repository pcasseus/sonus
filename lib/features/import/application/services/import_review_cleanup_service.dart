import '../../../../core/database/app_database.dart';
import '../../data/daos/import_review_evidence_dao.dart';
import '../../data/daos/song_import_review_dao.dart';
import '../../data/repositories/sqlite_song_import_review_repository.dart';
import '../../domain/entities/song_import_review.dart';
import '../../domain/models/import_review_evidence.dart';
import '../../domain/repositories/song_import_review_repository.dart';
import '../../../library/domain/repositories/song_repository.dart';
import 'import_review_reconciliation_rules.dart';

typedef ImportReviewCleanupClock = DateTime Function();

class ImportReviewCleanupSummary {
  const ImportReviewCleanupSummary({
    required this.examined,
    required this.updated,
    required this.resolved,
    required this.skipped,
    this.clearedReasons = const {},
  });

  final int examined;

  /// Reviews that lost some reasons and still need review.
  final int updated;

  /// Reviews that lost their last reason.
  final int resolved;
  final int skipped;

  /// How many times each reason was cleared.
  final Map<ImportReviewReason, int> clearedReasons;
}

enum _CandidateOutcome { updated, resolved, skipped }

typedef _CandidateResult = (_CandidateOutcome, Iterable<ImportReviewReason>);

/// Keeps Import Review in step with the library (EXPR-1.5-ACCEPTANCE item
/// 13, generalising the startup duration cleanup).
///
/// Each unresolved review is judged against the song, artist and album as
/// they are now and the provenance in metadata_field_states, by
/// [ImportReviewReconciliationRules]. Only the reasons that no longer apply
/// are removed; the others stay. A review is resolved only when it has no
/// reason left. Every cleared reason is recorded in the review's payload
/// with when and why. Review rows are never deleted, and no song, artist,
/// album or metadata value is changed.
class ImportReviewCleanupService {
  ImportReviewCleanupService({
    required SongImportReviewRepository reviewRepository,
    required SongRepository songRepository,
    AppDatabase? appDatabase,
    ImportReviewCleanupClock? now,
  }) : this._(
         reviewRepository,
         songRepository,
         appDatabase,
         now ?? DateTime.now,
       );

  ImportReviewCleanupService._(
    this._reviewRepository,
    this._songRepository,
    this._appDatabase,
    this._now,
  );

  final SongImportReviewRepository _reviewRepository;
  final SongRepository _songRepository;

  /// When set, each candidate is decided and written in its own short
  /// transaction that participates in restore admission, and the full
  /// evidence (artist, album, provenance) is read from it. Without it only
  /// the song's own values are known, so only track number and duration
  /// reasons can clear.
  final AppDatabase? _appDatabase;
  final ImportReviewCleanupClock _now;

  Future<ImportReviewCleanupSummary>? _queued;
  Future<void> _tail = Future<void>.value();

  /// Removes missing duration from reviews whose song now has a duration.
  /// Other reasons are left as they are.
  ///
  /// The listing only nominates candidates. Each one is re-read before it is
  /// written, so a review resolved, edited, or removed after the listing
  /// (including by a restore) is never overwritten from the stale snapshot.
  /// A restore rejection stops the pass; the post-restore restart runs it
  /// again.
  Future<ImportReviewCleanupSummary> cleanupStaleDurationReasons({
    DateTime? now,
  }) {
    return _pass(const {ImportReviewReason.missingDuration}, now ?? _now());
  }

  /// Re-evaluates every reason of every unresolved review, with the same
  /// per-candidate guarantees as [cleanupStaleDurationReasons]. Idempotent:
  /// a second pass over an unchanged library writes nothing.
  ///
  /// Calls made while a pass is waiting to start share it; a call made
  /// while a pass runs queues one more, so a change committed during a
  /// pass is always looked at.
  Future<ImportReviewCleanupSummary> reconcile() {
    final queued = _queued;

    if (queued != null) {
      return queued;
    }

    final next = _tail.then((_) {
      _queued = null;
      return _pass(null, _now());
    });

    _queued = next;
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<ImportReviewCleanupSummary> _pass(
    Set<ImportReviewReason>? scope,
    DateTime timestamp,
  ) async {
    final reviews = await _reviewRepository.getUnresolved();
    final listingEvidence = await _listingEvidence();

    var updated = 0;
    var resolved = 0;
    var skipped = 0;
    final cleared = <ImportReviewReason, int>{};

    for (final review in reviews) {
      final evidence = listingEvidence == null
          ? await _songEvidence(review.songId)
          : listingEvidence[review.songId];

      // Nomination only: nothing is written from the listing.
      if (evidence == null ||
          ImportReviewReconciliationRules.clearable(
            review,
            evidence,
            scope: scope,
          ).isEmpty) {
        skipped++;
        continue;
      }

      final (outcome, reasons) = await _reconcileCandidate(
        review.songId,
        scope,
        timestamp,
      );

      for (final reason in reasons) {
        cleared[reason] = (cleared[reason] ?? 0) + 1;
      }

      switch (outcome) {
        case _CandidateOutcome.updated:
          updated++;
        case _CandidateOutcome.resolved:
          resolved++;
        case _CandidateOutcome.skipped:
          skipped++;
      }
    }

    return ImportReviewCleanupSummary(
      examined: reviews.length,
      updated: updated,
      resolved: resolved,
      skipped: skipped,
      clearedReasons: Map.unmodifiable(cleared),
    );
  }

  /// The whole queue's evidence in a few reads, or null without a database.
  /// A review missing from it (resolved or removed since the listing) is
  /// skipped.
  Future<Map<String, ImportReviewEvidence>?> _listingEvidence() async {
    final database = _appDatabase;

    if (database == null) {
      return null;
    }

    return ImportReviewEvidenceDao(
      await database.database,
    ).findForUnresolvedReviews();
  }

  Future<ImportReviewEvidence?> _songEvidence(String songId) async {
    final song = await _songRepository.getById(songId);

    if (song == null) {
      return null;
    }

    return ImportReviewEvidence(
      trackNumber: song.trackNumber,
      durationSeconds: song.durationSeconds,
    );
  }

  Future<_CandidateResult> _reconcileCandidate(
    String songId,
    Set<ImportReviewReason>? scope,
    DateTime timestamp,
  ) {
    final database = _appDatabase;
    if (database == null) {
      return _reconcile(
        songId,
        scope,
        timestamp,
        _reviewRepository,
        _songEvidence,
      );
    }

    // Repositories scoped to this transaction. The admission-wrapped review
    // repository must not be used here: it would open a nested transaction.
    return database.transaction(
      (transaction) => _reconcile(
        songId,
        scope,
        timestamp,
        SqliteSongImportReviewRepository(SongImportReviewDao(transaction)),
        ImportReviewEvidenceDao(transaction).findBySongId,
      ),
    );
  }

  /// Decides one review from its current row and current evidence, and
  /// writes only the reasons that no longer apply.
  static Future<_CandidateResult> _reconcile(
    String songId,
    Set<ImportReviewReason>? scope,
    DateTime timestamp,
    SongImportReviewRepository reviews,
    Future<ImportReviewEvidence?> Function(String songId) loadEvidence,
  ) async {
    const _CandidateResult skipped = (_CandidateOutcome.skipped, []);
    final review = await reviews.getBySongId(songId);

    if (review == null || review.isResolved) {
      return skipped;
    }

    final evidence = await loadEvidence(songId);

    if (evidence == null) {
      return skipped;
    }

    final cleared = ImportReviewReconciliationRules.clearable(
      review,
      evidence,
      scope: scope,
    );

    if (cleared.isEmpty) {
      return skipped;
    }

    final remainingReasons = review.reasons
        .where((reason) => !cleared.containsKey(reason))
        .toList(growable: false);
    final payload = (review.payload ?? const ImportReviewPayload())
        .withClearances([
          for (final MapEntry(key: reason, value: basis) in cleared.entries)
            ImportReviewClearance(
              reason: reason,
              clearedAt: timestamp,
              basis: basis,
            ),
        ]);

    if (remainingReasons.isEmpty) {
      await reviews.save(
        review.copyWith(
          reasons: const [],
          payload: payload,
          resolvedAt: timestamp,
          updatedAt: timestamp,
        ),
      );
      return (_CandidateOutcome.resolved, cleared.keys);
    }

    await reviews.save(
      review.copyWith(
        reasons: List.unmodifiable(remainingReasons),
        payload: payload,
        updatedAt: timestamp,
      ),
    );
    return (_CandidateOutcome.updated, cleared.keys);
  }
}

import '../models/resolved_metadata.dart';

enum ImportReviewReason {
  fallbackMetadata,
  unknownArtist,
  unknownAlbum,
  missingTrackNumber,
  missingDuration,
  looseFolder,
  ambiguousArtistCredit,

  /// Same artist, title and album as an existing song, but the duration or
  /// featured artists show a different recording. Imported as its own song;
  /// the user confirms or merges it.
  alternateRecording,

  /// App Update 1.2, BUG-09: the song's file was edited outside Sonus and
  /// its tags now name another artist, album or edition, but the song was
  /// not moved there automatically (ambiguous, not in the library yet, or a
  /// value set or confirmed in Sonus).
  tagsNameAnotherRelease,
}

/// Why a review reason was cleared without the review page.
enum ImportReviewClearanceBasis {
  /// The missing value is present now (an artist other than Unknown
  /// Artist, an album other than Unknown Album, a track number, a
  /// duration).
  fieldPresent,

  /// The uncertain value was explicitly set or confirmed by the user (Track
  /// Studio, Release Studio or the review page), after the song was flagged.
  userConfirmed,
}

/// A review reason that reconciliation cleared, kept so the review's
/// history stays readable (EXPR-1.5-ACCEPTANCE item 13).
class ImportReviewClearance {
  const ImportReviewClearance({
    required this.reason,
    required this.clearedAt,
    required this.basis,
  });

  final ImportReviewReason reason;
  final DateTime clearedAt;
  final ImportReviewClearanceBasis basis;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ImportReviewClearance &&
            other.reason == reason &&
            other.clearedAt == clearedAt &&
            other.basis == basis;
  }

  @override
  int get hashCode => Object.hash(reason, clearedAt, basis);
}

class ImportReviewPayload {
  const ImportReviewPayload({this.rawArtistCredit, this.clearances = const []});

  final String? rawArtistCredit;

  /// Reasons reconciliation cleared, oldest first. Stored in the review's
  /// payload JSON, so no schema change is needed.
  final List<ImportReviewClearance> clearances;

  bool get isEmpty {
    final value = rawArtistCredit?.trim();
    return (value == null || value.isEmpty) && clearances.isEmpty;
  }

  /// This payload with [added] appended to its clearances.
  ImportReviewPayload withClearances(Iterable<ImportReviewClearance> added) {
    return ImportReviewPayload(
      rawArtistCredit: rawArtistCredit,
      clearances: List.unmodifiable([...clearances, ...added]),
    );
  }
}

class SongImportReview {
  static const Object _unset = Object();

  const SongImportReview({
    required this.songId,
    required this.metadataSource,
    required this.reasons,
    required this.createdAt,
    required this.updatedAt,
    this.payload,
    this.resolvedAt,
  });

  final String songId;
  final MetadataSource metadataSource;
  final List<ImportReviewReason> reasons;
  final ImportReviewPayload? payload;
  final DateTime? resolvedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isResolved => resolvedAt != null;

  bool get needsReview => !isResolved && reasons.isNotEmpty;

  SongImportReview copyWith({
    String? songId,
    MetadataSource? metadataSource,
    List<ImportReviewReason>? reasons,
    Object? payload = _unset,
    Object? resolvedAt = _unset,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SongImportReview(
      songId: songId ?? this.songId,
      metadataSource: metadataSource ?? this.metadataSource,
      reasons: reasons ?? this.reasons,
      payload: identical(payload, _unset)
          ? this.payload
          : payload as ImportReviewPayload?,
      resolvedAt: identical(resolvedAt, _unset)
          ? this.resolvedAt
          : resolvedAt as DateTime?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SongImportReview && other.songId == songId;
  }

  @override
  int get hashCode => songId.hashCode;
}

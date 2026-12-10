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

  /// The user marked the song's release as reviewed, confirming its artist
  /// and album (EXPR-1.5-ACCEPTANCE-CLOSURE, imports). Older versions skip
  /// clearances with this basis when they read the history.
  releaseReviewed,
}

/// What the user confirmed by marking a song's release as reviewed: the
/// song's artist and album identity as they were shown, and, only when the
/// user chose so, its title (EXPR-1.5-ACCEPTANCE-CLOSURE, imports).
///
/// Kept in the review's payload JSON, so no schema change is needed. It
/// answers the review only while the song is still by [artistId] on
/// [albumId]; names are kept for the history.
class ImportReviewIdentityConfirmation {
  const ImportReviewIdentityConfirmation({
    required this.confirmedAt,
    required this.albumId,
    required this.albumTitle,
    required this.albumArtistId,
    required this.albumArtistName,
    required this.artistId,
    required this.artistName,
    this.title,
  });

  final DateTime confirmedAt;
  final String albumId;
  final String albumTitle;
  final String albumArtistId;
  final String albumArtistName;

  /// The song's primary artist.
  final String artistId;
  final String artistName;

  /// The song title the user confirmed, or null when only the artist and
  /// album were confirmed.
  final String? title;

  /// Whether this records the same confirmation as [other], apart from
  /// when it was made.
  bool sameAs(ImportReviewIdentityConfirmation other) {
    return other.albumId == albumId &&
        other.albumTitle == albumTitle &&
        other.albumArtistId == albumArtistId &&
        other.albumArtistName == albumArtistName &&
        other.artistId == artistId &&
        other.artistName == artistName &&
        other.title == title;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ImportReviewIdentityConfirmation &&
            other.confirmedAt == confirmedAt &&
            sameAs(other);
  }

  @override
  int get hashCode => Object.hash(
    confirmedAt,
    albumId,
    albumTitle,
    albumArtistId,
    albumArtistName,
    artistId,
    artistName,
    title,
  );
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
  const ImportReviewPayload({
    this.rawArtistCredit,
    this.clearances = const [],
    this.identityConfirmation,
  });

  final String? rawArtistCredit;

  /// Reasons reconciliation cleared, oldest first. Stored in the review's
  /// payload JSON, so no schema change is needed.
  final List<ImportReviewClearance> clearances;

  /// The latest release confirmation that included this song, if any.
  final ImportReviewIdentityConfirmation? identityConfirmation;

  bool get isEmpty {
    final value = rawArtistCredit?.trim();
    return (value == null || value.isEmpty) &&
        clearances.isEmpty &&
        identityConfirmation == null;
  }

  /// This payload with [added] appended to its clearances.
  ImportReviewPayload withClearances(Iterable<ImportReviewClearance> added) {
    return ImportReviewPayload(
      rawArtistCredit: rawArtistCredit,
      clearances: List.unmodifiable([...clearances, ...added]),
      identityConfirmation: identityConfirmation,
    );
  }

  /// This payload recording [confirmation] as the latest release
  /// confirmation.
  ImportReviewPayload withIdentityConfirmation(
    ImportReviewIdentityConfirmation confirmation,
  ) {
    return ImportReviewPayload(
      rawArtistCredit: rawArtistCredit,
      clearances: clearances,
      identityConfirmation: confirmation,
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

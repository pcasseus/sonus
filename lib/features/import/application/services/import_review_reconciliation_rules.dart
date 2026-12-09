import '../../../../core/identity/text_normalizer.dart';
import '../../../library/domain/metadata/metadata_field_state.dart';
import '../../../library/domain/metadata/metadata_fields.dart';
import '../../domain/entities/song_import_review.dart';
import '../../domain/models/import_review_evidence.dart';

/// Re-evaluates import review reasons against the library as it is now
/// (EXPR-1.5-ACCEPTANCE item 13).
///
/// Two kinds of reason:
/// - missing data ([ImportReviewReason.unknownArtist],
///   [ImportReviewReason.unknownAlbum],
///   [ImportReviewReason.missingTrackNumber],
///   [ImportReviewReason.missingDuration]) clears as soon as the value is
///   present, whoever supplied it;
/// - uncertain data ([ImportReviewReason.fallbackMetadata],
///   [ImportReviewReason.ambiguousArtistCredit],
///   [ImportReviewReason.looseFolder]) clears only when the fields it is
///   about were explicitly set or confirmed by the user (manual or
///   confirmed provenance) after the song was flagged. Any other edit,
///   such as lyrics or genre, leaves it.
///
/// [ImportReviewReason.alternateRecording] and
/// [ImportReviewReason.tagsNameAnotherRelease] are never cleared here: the
/// library holds no field that records the user's decision about them
/// (see docs/expression/design/IMPORTS_REVIEW.md). The review page
/// resolves them.
abstract final class ImportReviewReconciliationRules {
  static const String _unknownArtist = 'unknown artist';
  static const String _unknownAlbum = 'unknown album';

  /// The reasons of [review] that [evidence] shows are no longer needed,
  /// with why. Reasons outside [scope] are not considered.
  static Map<ImportReviewReason, ImportReviewClearanceBasis> clearable(
    SongImportReview review,
    ImportReviewEvidence evidence, {
    Set<ImportReviewReason>? scope,
  }) {
    final cleared = <ImportReviewReason, ImportReviewClearanceBasis>{};

    for (final reason in review.reasons) {
      if (scope != null && !scope.contains(reason)) {
        continue;
      }

      final basis = _basisFor(reason, review, evidence);

      if (basis != null) {
        cleared[reason] = basis;
      }
    }

    return Map.unmodifiable(cleared);
  }

  static ImportReviewClearanceBasis? _basisFor(
    ImportReviewReason reason,
    SongImportReview review,
    ImportReviewEvidence evidence,
  ) {
    const present = ImportReviewClearanceBasis.fieldPresent;
    const confirmed = ImportReviewClearanceBasis.userConfirmed;

    bool userConfirmed(MetadataFieldState? state) =>
        _userConfirmed(state, flaggedAt: review.createdAt);
    bool songConfirmed(String field) =>
        userConfirmed(evidence.songFieldStates[field]);
    bool songFromTags(String field) =>
        _readFromTags(evidence.songFieldStates[field]);

    switch (reason) {
      case ImportReviewReason.unknownArtist:
        return _isPresent(evidence.artistName, _unknownArtist) ? present : null;
      case ImportReviewReason.unknownAlbum:
        return _isPresent(evidence.albumTitle, _unknownAlbum) ? present : null;
      case ImportReviewReason.missingTrackNumber:
        final trackNumber = evidence.trackNumber;
        return trackNumber != null && trackNumber > 0 ? present : null;
      case ImportReviewReason.missingDuration:
        final duration = evidence.durationSeconds;
        return duration != null && duration > 0 ? present : null;
      case ImportReviewReason.fallbackMetadata:
        // Title, artist and album were (partly) guessed from the file or
        // folder name. Each must be confirmed by the user, unless its own
        // provenance shows it was read from the file's tags (only the
        // guessed fields of a mixed import need confirming). At least one
        // user confirmation is always required. The album and the artist
        // also count as confirmed when the user renamed them in Release
        // or Artist Studio after the song was flagged.
        final title = songConfirmed(MetadataFields.songTitle);
        final artist =
            songConfirmed(MetadataFields.songArtist) ||
            userConfirmed(evidence.artistNameState);
        final album =
            songConfirmed(MetadataFields.songAlbum) ||
            userConfirmed(evidence.albumTitleState);
        final settled =
            (title || songFromTags(MetadataFields.songTitle)) &&
            (artist || songFromTags(MetadataFields.songArtist)) &&
            (album || songFromTags(MetadataFields.songAlbum));
        return settled && (title || artist || album) ? confirmed : null;
      case ImportReviewReason.ambiguousArtistCredit:
        // The user saved the song's credits or chose its primary artist.
        return songConfirmed(MetadataFields.songArtistCredits) ||
                songConfirmed(MetadataFields.songArtist)
            ? confirmed
            : null;
      case ImportReviewReason.looseFolder:
        // The album came from a folder outside the Artist/Album structure;
        // the user placing the song on an album or edition settles it.
        return songConfirmed(MetadataFields.songAlbum) ||
                songConfirmed(MetadataFields.songAlbumEdition)
            ? confirmed
            : null;
      case ImportReviewReason.alternateRecording:
      case ImportReviewReason.tagsNameAnotherRelease:
        return null;
    }
  }

  static bool _isPresent(String? value, String placeholder) {
    if (value == null) {
      return false;
    }

    final canonical = TextNormalizer.canonicalize(value);
    return canonical.isNotEmpty && canonical != placeholder;
  }

  /// Manual or confirmed provenance recorded no earlier than [flaggedAt]:
  /// a confirmation that predates the review cannot answer it.
  static bool _userConfirmed(
    MetadataFieldState? state, {
    required DateTime flaggedAt,
  }) {
    if (state == null) {
      return false;
    }

    final byUser =
        state.authority == MetadataAuthority.manual ||
        state.authority == MetadataAuthority.confirmed;

    return byUser && !state.updatedAt.isBefore(flaggedAt);
  }

  static bool _readFromTags(MetadataFieldState? state) {
    return state != null &&
        state.authority == MetadataAuthority.imported &&
        state.source == MetadataProvenanceSource.embeddedTag;
  }
}

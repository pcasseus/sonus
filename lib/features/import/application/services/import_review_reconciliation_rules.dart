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
///
/// Two more signals settle the artist and album of a guessed song
/// (EXPR-1.5-ACCEPTANCE-CLOSURE, imports):
/// - "Mark release as reviewed": the user confirmed the song's artist and
///   album (and, if chosen, its title) for its release. It counts as a
///   user confirmation while the song is still by that artist on that
///   album.
/// - an accepted MusicBrainz match: the user applied a MusicBrainz artist,
///   release group or recording in Artist, Release or Track Studio, the
///   provenance names its identifier, and it was applied after the song was
///   flagged. It settles that field but is not itself a user confirmation
///   of the song, so it never resolves a review on its own.
abstract final class ImportReviewReconciliationRules {
  static const String _unknownArtist = 'unknown artist';
  static const String _unknownAlbum = 'unknown album';

  /// The reasons a release confirmation is about: the song's artist and
  /// album were guessed from folder names, or its album came from a loose
  /// folder. Every other reason is unrelated and is left as it is.
  static const Set<ImportReviewReason> releaseIdentityReasons = {
    ImportReviewReason.fallbackMetadata,
    ImportReviewReason.looseFolder,
  };

  /// Whether [name] is the Unknown Artist or Unknown Album placeholder (or
  /// empty), which a release confirmation must never confirm.
  static bool isPlaceholderArtist(String name) =>
      !_isPresent(name, _unknownArtist);

  static bool isPlaceholderAlbum(String title) =>
      !_isPresent(title, _unknownAlbum);

  /// The release confirmation recorded on [review] when it still describes
  /// the song as [evidence] shows it: the same primary artist and album,
  /// confirmed no earlier than the song was flagged. Otherwise null.
  static ImportReviewIdentityConfirmation? currentReleaseConfirmation(
    SongImportReview review,
    ImportReviewEvidence evidence,
  ) {
    final confirmation = review.payload?.identityConfirmation;

    if (confirmation == null ||
        evidence.albumId == null ||
        evidence.artistId == null ||
        confirmation.albumId != evidence.albumId ||
        confirmation.artistId != evidence.artistId ||
        confirmation.confirmedAt.isBefore(review.createdAt)) {
      return null;
    }

    return confirmation;
  }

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
    const releaseReviewed = ImportReviewClearanceBasis.releaseReviewed;

    bool userConfirmed(MetadataFieldState? state) =>
        _userConfirmed(state, flaggedAt: review.createdAt);
    bool songConfirmed(String field) =>
        userConfirmed(evidence.songFieldStates[field]);
    bool songFromTags(String field) =>
        _readFromTags(evidence.songFieldStates[field]);
    bool musicBrainz(MetadataFieldState? state, RegExp reference) =>
        _acceptedMusicBrainzMatch(
          state,
          reference,
          flaggedAt: review.createdAt,
        );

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
        //
        // A release confirmation confirms the artist and the album (and
        // the title only if the user included titles and it is unchanged).
        // An accepted MusicBrainz match settles its field without being a
        // user confirmation.
        final release = currentReleaseConfirmation(review, evidence);
        final releaseTitle =
            release?.title != null && release!.title == evidence.songTitle;
        final title = songConfirmed(MetadataFields.songTitle) || releaseTitle;
        final artist =
            songConfirmed(MetadataFields.songArtist) ||
            userConfirmed(evidence.artistNameState) ||
            release != null;
        final album =
            songConfirmed(MetadataFields.songAlbum) ||
            userConfirmed(evidence.albumTitleState) ||
            release != null;
        final settled =
            (title ||
                songFromTags(MetadataFields.songTitle) ||
                musicBrainz(
                  evidence.songFieldStates[MetadataFields.songTitle],
                  _musicBrainzRecording,
                )) &&
            (artist ||
                songFromTags(MetadataFields.songArtist) ||
                musicBrainz(evidence.artistNameState, _musicBrainzArtist)) &&
            (album ||
                songFromTags(MetadataFields.songAlbum) ||
                musicBrainz(evidence.albumTitleState, _musicBrainzAlbum));
        if (!settled || !(title || artist || album)) {
          return null;
        }
        return release != null ? releaseReviewed : confirmed;
      case ImportReviewReason.ambiguousArtistCredit:
        // The user saved the song's credits or chose its primary artist.
        return songConfirmed(MetadataFields.songArtistCredits) ||
                songConfirmed(MetadataFields.songArtist)
            ? confirmed
            : null;
      case ImportReviewReason.looseFolder:
        // The album came from a folder outside the Artist/Album structure;
        // the user placing the song on an album or edition settles it.
        // Marking the release as reviewed confirms that placement too.
        if (songConfirmed(MetadataFields.songAlbum) ||
            songConfirmed(MetadataFields.songAlbumEdition)) {
          return confirmed;
        }
        return currentReleaseConfirmation(review, evidence) != null
            ? releaseReviewed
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

  static final RegExp _musicBrainzArtist = _musicBrainzReference('artist');
  static final RegExp _musicBrainzAlbum = _musicBrainzReference(
    'release-group',
  );
  static final RegExp _musicBrainzRecording = _musicBrainzReference(
    'recording',
  );

  static RegExp _musicBrainzReference(String kind) => RegExp(
    '^musicbrainz:$kind:'
    r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  /// A MusicBrainz value the user applied from a Studio search (external
  /// authority is written only there), naming the MusicBrainz identifier,
  /// after the song was flagged. Confirmed MusicBrainz values (a reviewed
  /// match) already count as user confirmations.
  static bool _acceptedMusicBrainzMatch(
    MetadataFieldState? state,
    RegExp reference, {
    required DateTime flaggedAt,
  }) {
    final sourceReference = state?.sourceReference;

    return state != null &&
        state.authority == MetadataAuthority.external &&
        state.source == MetadataProvenanceSource.musicBrainz &&
        sourceReference != null &&
        reference.hasMatch(sourceReference) &&
        !state.updatedAt.isBefore(flaggedAt);
  }

  static bool _readFromTags(MetadataFieldState? state) {
    return state != null &&
        state.authority == MetadataAuthority.imported &&
        state.source == MetadataProvenanceSource.embeddedTag;
  }
}

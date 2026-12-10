import '../../application/models/import_review_queue_item.dart';
import '../../domain/entities/song_import_review.dart';

/// How Import Review names a review reason.
String importReviewReasonLabel(ImportReviewReason reason) {
  switch (reason) {
    case ImportReviewReason.fallbackMetadata:
      return 'Metadata guessed from file or folder';
    case ImportReviewReason.unknownArtist:
      return 'Unknown artist';
    case ImportReviewReason.unknownAlbum:
      return 'Unknown album';
    case ImportReviewReason.missingTrackNumber:
      return 'Missing track number';
    case ImportReviewReason.missingDuration:
      return 'Missing duration';
    case ImportReviewReason.looseFolder:
      return 'Loose folder structure';
    case ImportReviewReason.ambiguousArtistCredit:
      return 'Artist credit needs confirmation';
    case ImportReviewReason.alternateRecording:
      return 'Possibly a different recording of an existing song';
    case ImportReviewReason.tagsNameAnotherRelease:
      return "The file's tags now name another artist or release";
  }
}

/// The guessed-metadata reason once the song's artist and album were
/// confirmed with "Mark release as reviewed": only the title is left
/// (EXPR-1.5-ACCEPTANCE-CLOSURE, imports).
const String importReviewTitleGuessedLabel =
    'Song title guessed from file name';

/// The label of [reason] for [item], saying what is actually left of the
/// guessed-metadata reason after a release confirmation.
String importReviewReasonLabelFor(
  ImportReviewReason reason,
  ImportReviewQueueItem item,
) {
  final confirmation = item.review.payload?.identityConfirmation;

  if (reason == ImportReviewReason.fallbackMetadata &&
      confirmation != null &&
      confirmation.title == null &&
      confirmation.albumId == item.track.albumId &&
      confirmation.artistId == item.track.artistId) {
    return importReviewTitleGuessedLabel;
  }

  return importReviewReasonLabel(reason);
}

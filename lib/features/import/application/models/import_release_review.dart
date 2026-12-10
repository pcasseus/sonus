import '../../domain/entities/song_import_review.dart';
import '../services/import_review_reconciliation_rules.dart';

/// One song of a release in Import Review, as "Mark release as reviewed"
/// would leave it (EXPR-1.5-ACCEPTANCE-CLOSURE, imports).
class ImportReleaseReviewTrack {
  const ImportReleaseReviewTrack({
    required this.songId,
    required this.title,
    required this.trackNumber,
    required this.discNumber,
    required this.artistId,
    required this.artistName,
    required this.reasons,
    required this.clearedWithoutTitles,
    required this.clearedWithTitles,
  });

  final String songId;
  final String title;
  final int trackNumber;
  final int discNumber;

  /// The song's primary artist.
  final String artistId;
  final String artistName;

  /// Why the song is in review now.
  final List<ImportReviewReason> reasons;

  /// The reasons that clear when the artist and album are confirmed.
  final Set<ImportReviewReason> clearedWithoutTitles;

  /// The reasons that clear when the song title is confirmed as well.
  final Set<ImportReviewReason> clearedWithTitles;

  /// Whether the song has a reason a release confirmation is about. Songs
  /// without one are shown but never changed.
  bool get isAffected => reasons.any(
    ImportReviewReconciliationRules.releaseIdentityReasons.contains,
  );

  Set<ImportReviewReason> cleared({required bool includeTitles}) =>
      includeTitles ? clearedWithTitles : clearedWithoutTitles;

  /// The reasons the song keeps after the confirmation, in their order.
  List<ImportReviewReason> remaining({required bool includeTitles}) {
    final cleared = this.cleared(includeTitles: includeTitles);
    return [
      for (final reason in reasons)
        if (!cleared.contains(reason)) reason,
    ];
  }

  bool leavesReview({required bool includeTitles}) =>
      remaining(includeTitles: includeTitles).isEmpty;

  /// Whether the guessed-metadata reason stays only because the song title
  /// is still a guess from the file name.
  bool titleStillGuessed({required bool includeTitles}) =>
      !includeTitles &&
      !clearedWithoutTitles.contains(ImportReviewReason.fallbackMetadata) &&
      clearedWithTitles.contains(ImportReviewReason.fallbackMetadata);
}

/// A release (an album, every edition) with songs in Import Review: the
/// values a confirmation would record and what it would do to each song.
class ImportReleaseReviewPreview {
  const ImportReleaseReviewPreview({
    required this.albumId,
    required this.albumTitle,
    required this.albumArtistId,
    required this.albumArtistName,
    required this.tracks,
  });

  final String albumId;
  final String albumTitle;
  final String albumArtistId;
  final String albumArtistName;

  /// Every song of the release still in review, by disc, track and title.
  final List<ImportReleaseReviewTrack> tracks;

  /// Unknown Album or Unknown Artist: nothing to confirm until it is named.
  bool get isPlaceholder =>
      ImportReviewReconciliationRules.isPlaceholderAlbum(albumTitle) ||
      ImportReviewReconciliationRules.isPlaceholderArtist(albumArtistName) ||
      affectedTracks.any(
        (track) => ImportReviewReconciliationRules.isPlaceholderArtist(
          track.artistName,
        ),
      );

  List<ImportReleaseReviewTrack> get affectedTracks => [
    for (final track in tracks)
      if (track.isAffected) track,
  ];

  bool get canConfirm => !isPlaceholder && affectedTracks.isNotEmpty;

  /// The primary artists of the affected songs, first appearance first.
  List<String> get artistNames {
    final names = <String>[];
    for (final track in affectedTracks) {
      if (!names.contains(track.artistName)) {
        names.add(track.artistName);
      }
    }
    return names;
  }

  /// Whether any song's title is still a guess that confirming titles too
  /// would settle.
  bool get hasGuessedTitles => affectedTracks.any(
    (track) => track.titleStillGuessed(includeTitles: false),
  );

  /// How many songs' titles are still a guess that confirming titles too
  /// would settle (the songs the titles switch speaks for).
  int get guessedTitleCount => affectedTracks
      .where((track) => track.titleStillGuessed(includeTitles: false))
      .length;

  int leavingCount({required bool includeTitles}) => tracks
      .where((track) => track.leavesReview(includeTitles: includeTitles))
      .length;

  int stayingCount({required bool includeTitles}) =>
      tracks.length - leavingCount(includeTitles: includeTitles);
}

/// What a confirmation did.
class ImportReleaseReviewResult {
  const ImportReleaseReviewResult({
    required this.resolved,
    required this.stillInReview,
  });

  /// Songs that left Import Review.
  final int resolved;

  /// Songs of the release still in review for other reasons.
  final int stillInReview;
}

/// The release, or its songs in review, changed between the preview the
/// user confirmed and the confirmation. Nothing was written.
class ImportReleaseReviewChangedException implements Exception {
  const ImportReleaseReviewChangedException(this.albumId);

  final String albumId;

  @override
  String toString() => 'ImportReleaseReviewChangedException($albumId)';
}

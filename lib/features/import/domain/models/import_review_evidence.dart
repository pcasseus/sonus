import '../../../library/domain/metadata/metadata_field_state.dart';

/// What the library holds now for one song in Import Review: its current
/// values and the provenance of the fields its review reasons are about.
///
/// A value left null is unknown, and an unknown value never clears a
/// reason, so partial evidence is always safe.
class ImportReviewEvidence {
  const ImportReviewEvidence({
    this.songTitle,
    this.artistId,
    this.albumId,
    this.trackNumber,
    this.durationSeconds,
    this.artistName,
    this.albumTitle,
    this.songFieldStates = const {},
    this.artistNameState,
    this.albumTitleState,
  });

  final String? songTitle;

  /// The song's primary artist and album, as they are now.
  final String? artistId;
  final String? albumId;

  final int? trackNumber;
  final int? durationSeconds;

  /// The name of the song's primary artist.
  final String? artistName;

  /// The title of the song's album.
  final String? albumTitle;

  /// The song's field provenance, by song field name (MetadataFields).
  final Map<String, MetadataFieldState> songFieldStates;

  /// The provenance of the primary artist's name.
  final MetadataFieldState? artistNameState;

  /// The provenance of the album's title.
  final MetadataFieldState? albumTitleState;
}

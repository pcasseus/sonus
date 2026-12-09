// An in-memory Import Review with as many songs as the owner's device had
// (354), so the pager reads "Song 1 of 354", and the device's appearance
// (Y2K Replay, Editorial typography, Bold text) drawn in real faces: the
// bundled role fonts and the real Roboto for text without a family.
// Used by the pager layout regression test and its evidence render.
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/features/import/application/services/import_review_service.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/domain/models/resolved_metadata.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/artist_creation_service.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/repositories/song_artist_credit_repository.dart';

export '../../../support/device_faithful_theme.dart';
import 'release_review_fixture.dart' show InMemoryReviewRepository;

final DateTime _imported = DateTime.utc(2026, 11, 20, 9);

/// The owner's appearance on the device where the pager wrapped.
SonusAppearanceSpec deviceReviewSpec({
  bool boldText = true,
  bool highContrast = false,
}) => SonusAppearanceSpec(
  themeId: SonusThemeId.y2kReplay,
  typography: SonusTypographyPreset.editorial,
  boldText: boldText,
  highContrast: highContrast,
);

/// [count] songs in review, all on one release, each for [reasons].
/// With [artistAndAlbumConfirmed], the release was marked as reviewed
/// without the titles, so a guessed-metadata reason reads as the title
/// alone.
ImportReviewService manySongsReviewService({
  int count = 354,
  List<ImportReviewReason> reasons = const [
    ImportReviewReason.fallbackMetadata,
  ],
  bool artistAndAlbumConfirmed = false,
}) {
  final reviews = InMemoryReviewRepository();
  for (var i = 1; i <= count; i++) {
    final id = 'song-$i';
    reviews.byId[id] = SongImportReview(
      songId: id,
      metadataSource: MetadataSource.fallback,
      reasons: reasons,
      payload: artistAndAlbumConfirmed
          ? ImportReviewPayload(
              identityConfirmation: ImportReviewIdentityConfirmation(
                confirmedAt: _imported,
                albumId: 'album-1',
                albumTitle: 'Revival',
                albumArtistId: 'artist-1',
                albumArtistName: 'Mara Vale',
                artistId: 'artist-1',
                artistName: 'Mara Vale',
              ),
            )
          : null,
      createdAt: _imported,
      updatedAt: _imported,
    );
  }
  return ImportReviewService(
    reviewRepository: reviews,
    libraryQueryRepository: _Library(),
    trackProfileEditingService: _UnusedEditing(),
    artistCreationService: _UnusedArtists(),
    songArtistCreditRepository: _UnusedCredits(),
  );
}

class _Library implements LibraryQueryRepository {
  @override
  Future<LibraryTrack?> getTrackById(String songId) async {
    final n = int.parse(songId.substring('song-'.length));
    return LibraryTrack(
      songId: songId,
      title: n == 1 ? 'Revival' : 'Imported Song $n',
      artistId: 'artist-1',
      artistName: 'Mara Vale',
      albumId: 'album-1',
      albumTitle: 'Revival',
      albumEditionId: 'album-1-standard',
      albumEditionTitle: 'Revival',
      albumEditionType: AlbumEditionType.standard,
      trackNumber: n,
      durationSeconds: 214,
      isSingle: false,
      featuredArtists: const [],
      dateAdded: _imported,
      isAvailable: true,
    );
  }

  @override
  Future<List<LibraryAlbum>> getAlbums() async => const [];

  @override
  Future<List<LibraryArtist>> getArtists() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the pager fixture.');
}

class _UnusedEditing implements TrackProfileEditingService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the pager fixture.');
}

class _UnusedArtists implements ArtistCreationService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the pager fixture.');
}

class _UnusedCredits implements SongArtistCreditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the pager fixture.');
}

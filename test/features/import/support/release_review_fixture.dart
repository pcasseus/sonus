// EXPR-1.5-ACCEPTANCE-CLOSURE (imports): an in-memory Import Review with
// one release ("Night Bloom", five songs in review) and one other release
// ("Tidal"), for widget tests and evidence renders. The release review
// decisions are the real planner's (the same rules as the SQLite service).
import 'package:sonus_next/features/import/application/models/import_release_review.dart';
import 'package:sonus_next/features/import/application/services/import_release_review_service.dart';
import 'package:sonus_next/features/import/application/services/import_review_service.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/domain/models/import_review_evidence.dart';
import 'package:sonus_next/features/import/domain/models/resolved_metadata.dart';
import 'package:sonus_next/features/import/domain/repositories/song_import_review_repository.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/artist_creation_service.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/metadata/metadata_field_state.dart';
import 'package:sonus_next/features/library/domain/metadata/metadata_fields.dart';
import 'package:sonus_next/features/library/domain/repositories/song_artist_credit_repository.dart';

final DateTime releaseFixtureImported = DateTime.utc(2026, 11, 20, 9);
final DateTime releaseFixtureConfirmed = DateTime.utc(2026, 12, 9, 10);

class _Song {
  const _Song(
    this.id,
    this.title,
    this.trackNumber,
    this.reasons, {
    this.titleFromTags = true,
    this.albumId = 'night-bloom',
    this.albumTitle = 'Night Bloom',
  });

  final String id;
  final String title;
  final int trackNumber;
  final List<ImportReviewReason> reasons;
  final bool titleFromTags;
  final String albumId;
  final String albumTitle;
}

const List<_Song> _songs = [
  _Song('glasshouse', 'Glasshouse', 1, [ImportReviewReason.fallbackMetadata]),
  _Song('northern-line', 'Northern Line', 2, [
    ImportReviewReason.fallbackMetadata,
  ], titleFromTags: false),
  _Song('paper-moons', 'Paper Moons', 0, [
    ImportReviewReason.fallbackMetadata,
    ImportReviewReason.missingTrackNumber,
  ]),
  _Song('slow-weather', 'Slow Weather', 4, [
    ImportReviewReason.fallbackMetadata,
    ImportReviewReason.looseFolder,
  ]),
  _Song('undertow', 'Undertow', 5, [ImportReviewReason.alternateRecording]),
  _Song(
    'harbour',
    'Harbour Lights',
    1,
    [ImportReviewReason.fallbackMetadata],
    albumId: 'tidal',
    albumTitle: 'Tidal',
  ),
];

/// The fixture's library and queue, shared by the services it builds.
class ReleaseReviewFixture {
  ReleaseReviewFixture({this.albumArtistName = 'Mara Vale'}) {
    for (final song in _songs) {
      reviews.byId[song.id] = SongImportReview(
        songId: song.id,
        metadataSource: MetadataSource.mixed,
        reasons: song.reasons,
        createdAt: releaseFixtureImported,
        updatedAt: releaseFixtureImported,
      );
    }
  }

  final String albumArtistName;
  final InMemoryReviewRepository reviews = InMemoryReviewRepository();

  /// Set to make the next confirmation fail as if the release changed.
  bool releaseChanged = false;

  LibraryTrack track(String id) {
    final song = _songs.firstWhere((song) => song.id == id);
    return LibraryTrack(
      songId: song.id,
      title: song.title,
      artistId: 'mara-vale',
      artistName: albumArtistName,
      albumId: song.albumId,
      albumTitle: song.albumTitle,
      albumEditionId: '${song.albumId}-standard',
      albumEditionTitle: song.albumTitle,
      albumEditionType: AlbumEditionType.standard,
      trackNumber: song.trackNumber,
      durationSeconds: 214,
      isSingle: false,
      featuredArtists: const [],
      dateAdded: releaseFixtureImported,
      isAvailable: true,
    );
  }

  ImportReviewEvidence evidence(String id) {
    final song = _songs.firstWhere((song) => song.id == id);
    MetadataFieldState state(String field, {bool fromTags = false}) =>
        MetadataFieldState(
          entityType: MetadataEntityType.song,
          entityId: id,
          fieldName: field,
          authority: fromTags
              ? MetadataAuthority.imported
              : MetadataAuthority.inferred,
          source: fromTags
              ? MetadataProvenanceSource.embeddedTag
              : MetadataProvenanceSource.filename,
          updatedAt: releaseFixtureImported,
        );
    return ImportReviewEvidence(
      songTitle: song.title,
      artistId: 'mara-vale',
      albumId: song.albumId,
      trackNumber: song.trackNumber,
      durationSeconds: 214,
      artistName: albumArtistName,
      albumTitle: song.albumTitle,
      songFieldStates: {
        MetadataFields.songTitle: state(
          MetadataFields.songTitle,
          fromTags: song.titleFromTags,
        ),
        MetadataFields.songArtist: state(MetadataFields.songArtist),
        MetadataFields.songAlbum: state(MetadataFields.songAlbum),
      },
    );
  }

  List<LibraryAlbum> get albums => [
    for (final (id, title, count) in const [
      ('night-bloom', 'Night Bloom', 5),
      ('tidal', 'Tidal', 1),
    ])
      LibraryAlbum(
        albumId: id,
        title: title,
        artistId: 'mara-vale',
        artistName: albumArtistName,
        primaryEditionId: '$id-standard',
        primaryEditionTitle: title,
        primaryEditionType: AlbumEditionType.standard,
        trackCount: count,
        dateAdded: releaseFixtureImported,
      ),
  ];

  ImportReleaseIdentity _release(String albumId) {
    final album = albums.firstWhere((album) => album.albumId == albumId);
    return (
      albumId: album.albumId,
      albumTitle: album.title,
      albumArtistId: album.artistId,
      albumArtistName: album.artistName,
    );
  }

  ImportReviewService service({bool withReleaseReview = true}) =>
      ImportReviewService(
        reviewRepository: reviews,
        libraryQueryRepository: _Library(this),
        trackProfileEditingService: _UnusedTrackEditing(),
        artistCreationService: _UnusedArtists(),
        songArtistCreditRepository: _UnusedCredits(),
        releaseReview: withReleaseReview ? _ReleaseReview(this) : null,
      );
}

class InMemoryReviewRepository implements SongImportReviewRepository {
  final Map<String, SongImportReview> byId = {};

  @override
  Future<void> create(SongImportReview review) async =>
      byId[review.songId] = review;

  @override
  Future<void> save(SongImportReview review) async =>
      byId[review.songId] = review;

  @override
  Future<SongImportReview?> getBySongId(String songId) async => byId[songId];

  @override
  Future<List<SongImportReview>> getUnresolved() async =>
      byId.values.where((review) => review.needsReview).toList();

  @override
  Future<int> countUnresolved() async =>
      byId.values.where((review) => review.needsReview).length;
}

class _ReleaseReview implements ImportReleaseReviewService {
  _ReleaseReview(this.fixture);

  final ReleaseReviewFixture fixture;

  List<SongImportReview> _onRelease(String albumId) => [
    for (final review in fixture.reviews.byId.values)
      if (review.needsReview &&
          fixture.evidence(review.songId).albumId == albumId)
        review,
  ];

  @override
  Future<ImportReleaseReviewPreview?> preview(String albumId) async {
    final release = fixture._release(albumId);
    final tracks = [
      for (final review in _onRelease(albumId))
        ImportReleaseReviewPlanner.track(
          release: release,
          review: review,
          evidence: fixture.evidence(review.songId),
          discNumber: 1,
          at: releaseFixtureConfirmed,
        ),
    ]..sort(compareReleaseTracks);
    return ImportReleaseReviewPreview(
      albumId: release.albumId,
      albumTitle: release.albumTitle,
      albumArtistId: release.albumArtistId,
      albumArtistName: release.albumArtistName,
      tracks: tracks,
    );
  }

  @override
  Future<ImportReleaseReviewResult> confirm(
    ImportReleaseReviewPreview preview, {
    required bool includeTitles,
  }) async {
    if (fixture.releaseChanged || !preview.canConfirm) {
      throw ImportReleaseReviewChangedException(preview.albumId);
    }
    final release = fixture._release(preview.albumId);
    final songs = _onRelease(preview.albumId);
    var resolved = 0;
    for (final review in songs) {
      final updated = ImportReleaseReviewPlanner.apply(
        release: release,
        review: review,
        evidence: fixture.evidence(review.songId),
        includeTitles: includeTitles,
        at: releaseFixtureConfirmed,
      );
      if (updated == null) continue;
      await fixture.reviews.save(updated);
      if (updated.isResolved) resolved++;
    }
    return ImportReleaseReviewResult(
      resolved: resolved,
      stillInReview: songs.length - resolved,
    );
  }
}

class _Library implements LibraryQueryRepository {
  _Library(this.fixture);

  final ReleaseReviewFixture fixture;

  @override
  Future<LibraryTrack?> getTrackById(String songId) async =>
      fixture.track(songId);

  @override
  Future<List<LibraryAlbum>> getAlbums() async => fixture.albums;

  @override
  Future<List<LibraryArtist>> getArtists() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the release review fixture.');
}

class _UnusedTrackEditing implements TrackProfileEditingService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the release review fixture.');
}

class _UnusedArtists implements ArtistCreationService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the release review fixture.');
}

class _UnusedCredits implements SongArtistCreditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the release review fixture.');
}

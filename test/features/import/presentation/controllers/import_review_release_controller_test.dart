// EXPR-1.5-ACCEPTANCE-CLOSURE (imports): the review page's controller and
// "Mark release as reviewed". Real SQLite and real services, so the count
// shown is the count stored.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/import/application/models/import_release_review.dart';
import 'package:sonus_next/features/import/application/services/import_release_review_service.dart';
import 'package:sonus_next/features/import/application/services/import_review_cleanup_service.dart';
import 'package:sonus_next/features/import/application/services/import_review_service.dart';
import 'package:sonus_next/features/import/data/daos/song_import_review_dao.dart';
import 'package:sonus_next/features/import/data/repositories/sqlite_song_import_review_repository.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/domain/models/resolved_metadata.dart';
import 'package:sonus_next/features/import/presentation/controllers/import_review_controller.dart';
import 'package:sonus_next/features/library/application/services/artist_creation_service.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/daos/song_artist_credit_dao.dart';
import 'package:sonus_next/features/library/data/daos/song_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_song_artist_credit_repository.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_song_repository.dart';
import 'package:sonus_next/features/sync/data/repositories/sync_mutation_transaction_runner.dart';

final _imported = DateTime.utc(2026, 11, 1, 9);

void main() {
  sqfliteFfiInit();

  late AppDatabase appDatabase;
  late Database db;
  late SqliteSongImportReviewRepository reviews;

  setUp(() async {
    appDatabase = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await appDatabase.database;
    reviews = SqliteSongImportReviewRepository(
      SongImportReviewDao(db),
      appDatabase: appDatabase,
    );
  });

  tearDown(() async => appDatabase.close());

  Future<void> insert(String table, Map<String, Object?> values) =>
      db.insert(table, {
        ...values,
        'created_at': _imported.toIso8601String(),
        'updated_at': _imported.toIso8601String(),
      });

  Future<void> release(String albumId, String title) async {
    await insert(DatabaseTables.albums, {
      'id': albumId,
      'artist_id': 'artist',
      'title': title,
      'canonical_title': title.toLowerCase(),
    });
    await insert(DatabaseTables.albumEditions, {
      'id': '${albumId}_edition',
      'album_id': albumId,
      'title': title,
      'type': 'standard',
      'is_primary': 1,
    });
  }

  Future<void> song(
    String id,
    String albumId,
    int trackNumber,
    List<ImportReviewReason> reasons, {
    bool titleFromTags = true,
  }) async {
    await insert(DatabaseTables.songs, {
      'id': id,
      'artist_id': 'artist',
      'album_id': albumId,
      'album_edition_id': '${albumId}_edition',
      'title': 'Song $id',
      'canonical_title': 'song $id',
      'track_number': trackNumber,
      'disc_number': 1,
      'duration_seconds': 200,
      'is_single': 0,
      'is_blocked': 0,
      'featured_artists': '[]',
    });
    for (final (field, fromTags) in [
      ('title', titleFromTags),
      ('artistId', false),
      ('albumId', false),
    ]) {
      await db.insert(DatabaseTables.metadataFieldStates, {
        'entity_type': 'song',
        'entity_id': id,
        'field_name': field,
        'authority': fromTags ? 'imported' : 'inferred',
        'source': fromTags ? 'embeddedTag' : 'filename',
        'updated_at': _imported.toIso8601String(),
      });
    }
    await reviews.create(
      SongImportReview(
        songId: id,
        metadataSource: MetadataSource.mixed,
        reasons: reasons,
        createdAt: _imported,
        updatedAt: _imported,
      ),
    );
  }

  ImportReviewController controller({bool withReleaseReview = true}) {
    final runner = SyncMutationTransactionRunner(appDatabase: appDatabase);
    return ImportReviewController(
      service: ImportReviewService(
        reviewRepository: reviews,
        libraryQueryRepository: SqliteLibraryQueryRepository(
          LibraryQueryDao(db),
        ),
        trackProfileEditingService: TrackProfileEditingService(
          mutationRunner: runner,
        ),
        artistCreationService: ArtistCreationService(mutationRunner: runner),
        songArtistCreditRepository: SqliteSongArtistCreditRepository(
          SongArtistCreditDao(db),
        ),
        reconcile: () => ImportReviewCleanupService(
          reviewRepository: reviews,
          songRepository: SqliteSongRepository(SongDao(db)),
          appDatabase: appDatabase,
        ).reconcile(),
        releaseReview: withReleaseReview
            ? ImportReleaseReviewService(appDatabase: appDatabase)
            : null,
      ),
      userId: null,
    );
  }

  Future<void> fixture() async {
    await insert(DatabaseTables.artists, {
      'id': 'artist',
      'name': 'Mara Vale',
      'canonical_name': 'mara vale',
      'is_blacklisted': 0,
    });
    await release('night', 'Night Bloom');
    await release('tidal', 'Tidal');
    await song('a', 'night', 1, const [ImportReviewReason.fallbackMetadata]);
    await song('b', 'night', 2, const [ImportReviewReason.fallbackMetadata]);
    await song('c', 'night', 0, const [
      ImportReviewReason.fallbackMetadata,
      ImportReviewReason.missingTrackNumber,
    ]);
    await song('d', 'tidal', 1, const [ImportReviewReason.fallbackMetadata]);
  }

  test('the current release counts its songs in the queue', () async {
    await fixture();
    final review = controller();
    addTearDown(review.dispose);

    await review.load();

    expect(review.remainingCount, 4);
    final release = review.currentRelease!;
    expect(release.albumTitle, 'Night Bloom');
    expect(release.albumArtistName, 'Mara Vale');
    expect(release.songsInReview, 3);
    expect(release.isPlaceholder, isFalse);
  });

  test('marking the release as reviewed updates the count at once and '
      'leaves other releases in the queue', () async {
    await fixture();
    final review = controller();
    addTearDown(review.dispose);
    await review.load();
    var notified = 0;
    review.addListener(() => notified++);

    final preview = (await review.previewCurrentRelease())!;
    final result = (await review.markReleaseReviewed(
      preview,
      includeTitles: false,
    ))!;

    expect(result.resolved, 2);
    expect(result.stillInReview, 1);
    expect(review.remainingCount, 2);
    expect(review.isMarkingRelease, isFalse);
    expect(notified, greaterThanOrEqualTo(2));
    expect({for (final item in review.items) item.track.songId}, {'c', 'd'});
    expect(await reviews.countUnresolved(), 2);
    // Song c stays for its missing track number only.
    final c = review.items.firstWhere((item) => item.track.songId == 'c');
    expect(c.review.reasons, const [ImportReviewReason.missingTrackNumber]);
  });

  test(
    'a release that changed meanwhile is refused and the queue reloads',
    () async {
      await fixture();
      final review = controller();
      addTearDown(review.dispose);
      await review.load();
      final preview = (await review.previewCurrentRelease())!;

      await db.update(
        DatabaseTables.albums,
        {'title': 'Night Bloom (Deluxe)'},
        where: 'id = ?',
        whereArgs: ['night'],
      );

      await expectLater(
        review.markReleaseReviewed(preview, includeTitles: false),
        throwsA(isA<ImportReleaseReviewChangedException>()),
      );
      expect(review.remainingCount, 4);
      expect(review.isMarkingRelease, isFalse);
    },
  );

  test('without the action, or without an identity reason, there is no '
      'release to mark', () async {
    await fixture();
    final none = controller(withReleaseReview: false);
    addTearDown(none.dispose);
    await none.load();
    expect(none.currentRelease, isNull);

    await db.delete(DatabaseTables.songImportReviews);
    await song('e', 'tidal', 0, const [ImportReviewReason.missingTrackNumber]);
    final review = controller();
    addTearDown(review.dispose);
    await review.load();
    expect(review.currentRelease, isNull);
  });
}

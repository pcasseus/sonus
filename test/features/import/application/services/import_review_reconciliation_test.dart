// EXPR-1.5-ACCEPTANCE item 13: Import Review follows the library. Real
// SQLite, the real Track Studio and Release Studio save paths, the real
// reconciler.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/import/application/models/import_review_queue_item.dart';
import 'package:sonus_next/features/import/application/services/import_review_cleanup_service.dart';
import 'package:sonus_next/features/import/application/services/import_review_reconciliation_trigger.dart';
import 'package:sonus_next/features/import/application/services/import_review_service.dart';
import 'package:sonus_next/features/import/data/daos/song_import_review_dao.dart';
import 'package:sonus_next/features/import/data/mappers/song_import_review_row_mapper.dart';
import 'package:sonus_next/features/import/data/repositories/sqlite_song_import_review_repository.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/domain/models/resolved_metadata.dart';
import 'package:sonus_next/features/import/presentation/scopes/import_scope.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/album_profile_editing_service.dart';
import 'package:sonus_next/features/library/application/services/artist_creation_service.dart';
import 'package:sonus_next/features/library/application/services/song_artist_credit_service.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/data/daos/song_artist_credit_dao.dart';
import 'package:sonus_next/features/library/data/daos/song_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_song_artist_credit_repository.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_song_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/entities/song_artist_credit.dart';
import 'package:sonus_next/features/sync/data/repositories/sync_mutation_transaction_runner.dart';

final _imported = DateTime.utc(2026, 11, 1, 9);
final _edited = DateTime.utc(2026, 11, 2, 10);
final _reconciled = DateTime.utc(2026, 11, 2, 11);
final _later = DateTime.utc(2026, 11, 3, 8);

void main() {
  sqfliteFfiInit();

  late AppDatabase appDatabase;
  late Database db;
  late LibraryChangeSignal changes;
  late TrackProfileEditingService trackStudio;
  late AlbumProfileEditingService releaseStudio;
  late SqliteSongImportReviewRepository reviews;
  late DateTime reconcileTime;

  setUp(() async {
    appDatabase = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await appDatabase.database;
    changes = LibraryChangeSignal();
    var nextId = 0;
    final runner = SyncMutationTransactionRunner(
      appDatabase: appDatabase,
      generateId: () => 'outbox_${++nextId}',
      now: () => _edited,
      changes: changes,
    );
    trackStudio = TrackProfileEditingService(mutationRunner: runner);
    releaseStudio = AlbumProfileEditingService(mutationRunner: runner);
    reviews = SqliteSongImportReviewRepository(
      SongImportReviewDao(db),
      appDatabase: appDatabase,
    );
    reconcileTime = _reconciled;
  });

  tearDown(() async => appDatabase.close());

  ImportReviewCleanupService reconciler() => ImportReviewCleanupService(
    reviewRepository: reviews,
    songRepository: SqliteSongRepository(SongDao(db)),
    appDatabase: appDatabase,
    now: () => reconcileTime,
  );

  Future<void> artist(String id, String name) =>
      db.insert(DatabaseTables.artists, {
        'id': id,
        'name': name,
        'canonical_name': name.toLowerCase(),
        'is_blacklisted': 0,
        'created_at': _imported.toIso8601String(),
        'updated_at': _imported.toIso8601String(),
      });

  Future<void> album(String id, String title, {String artistId = 'artist'}) =>
      db.insert(DatabaseTables.albums, {
        'id': id,
        'artist_id': artistId,
        'title': title,
        'canonical_title': title.toLowerCase(),
        'created_at': _imported.toIso8601String(),
        'updated_at': _imported.toIso8601String(),
      });

  Future<void> edition(String id, String albumId, String title) =>
      db.insert(DatabaseTables.albumEditions, {
        'id': id,
        'album_id': albumId,
        'title': title,
        'type': 'standard',
        'is_primary': 1,
        'created_at': _imported.toIso8601String(),
        'updated_at': _imported.toIso8601String(),
      });

  Future<void> provenance(
    String type,
    String entityId,
    String field, {
    String authority = 'inferred',
    String source = 'filename',
    DateTime? at,
  }) => db.insert(DatabaseTables.metadataFieldStates, {
    'entity_type': type,
    'entity_id': entityId,
    'field_name': field,
    'authority': authority,
    'source': source,
    'updated_at': (at ?? _imported).toIso8601String(),
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// A song as an import leaves it: values, a primary credit, provenance
  /// for its guessed fields, and a review with [reasons].
  Future<void> importedSong(
    String id, {
    required List<ImportReviewReason> reasons,
    String artistId = 'artist',
    String artistName = 'Folder Artist',
    String albumId = 'album',
    String editionId = 'edition',
    int trackNumber = 0,
    int durationSeconds = 200,
    String origin = 'filename',
  }) async {
    await db.insert(DatabaseTables.songs, {
      'id': id,
      'artist_id': artistId,
      'album_id': albumId,
      'album_edition_id': editionId,
      'title': 'Title $id',
      'canonical_title': 'title $id',
      'track_number': trackNumber,
      'disc_number': 1,
      'duration_seconds': durationSeconds,
      'is_single': 0,
      'is_blocked': 0,
      'featured_artists': '[]',
      'created_at': _imported.toIso8601String(),
      'updated_at': _imported.toIso8601String(),
    });
    await db.insert(DatabaseTables.songArtistCredits, {
      'id': 'credit_$id',
      'song_id': id,
      'artist_id': artistId,
      'credited_name': artistName,
      'canonical_credited_name': artistName.toLowerCase(),
      'role': 'primary',
      'position': 0,
      'created_at': _imported.toIso8601String(),
      'updated_at': _imported.toIso8601String(),
    });
    final authority = origin == 'filename' ? 'inferred' : 'imported';
    for (final field in ['title', 'artistId', 'albumId', 'trackNumber']) {
      await provenance('song', id, field, authority: authority, source: origin);
    }
    await reviews.create(
      SongImportReview(
        songId: id,
        metadataSource: origin == 'filename'
            ? MetadataSource.fallback
            : MetadataSource.mixed,
        reasons: List.unmodifiable(reasons),
        createdAt: _imported,
        updatedAt: _imported,
      ),
    );
  }

  Future<void> library({String albumTitle = 'Folder Album'}) async {
    await artist('artist', 'Folder Artist');
    await album('album', albumTitle);
    await edition('edition', 'album', albumTitle);
  }

  Future<SongImportReview> review(String id) async =>
      (await reviews.getBySongId(id))!;

  Future<Map<String, Object?>> row(String id) async => (await db.query(
    DatabaseTables.songImportReviews,
    where: 'song_id = ?',
    whereArgs: [id],
  )).single;

  /// Saves [songId] through Track Studio, changing only what is given.
  Future<void> trackStudioSave(
    String songId, {
    String? title,
    int? trackNumber,
    int? discNumber,
    String? artistId,
    String? albumId,
    String? editionId,
  }) async {
    final song = (await db.query(
      DatabaseTables.songs,
      where: 'id = ?',
      whereArgs: [songId],
    )).single;
    await trackStudio.updateTrackWithCredits(
      userId: null,
      songId: songId,
      title: title ?? song['title']! as String,
      trackNumber: trackNumber ?? song['track_number']! as int,
      discNumber: discNumber ?? song['disc_number']! as int,
      additionalCredits: const [],
      isSingle: false,
      artistId: artistId,
      albumId: albumId,
      albumEditionId: editionId,
      now: _edited,
    );
  }

  Future<void> releaseStudioSave({
    String albumId = 'album',
    String editionId = 'edition',
    String? title,
    String? genre,
  }) async {
    final album = (await db.query(
      DatabaseTables.albums,
      where: 'id = ?',
      whereArgs: [albumId],
    )).single;
    await releaseStudio.updateProfile(
      userId: null,
      albumId: albumId,
      primaryEditionId: editionId,
      title: title ?? album['title']! as String,
      editionTitle: title ?? album['title']! as String,
      editionType: AlbumEditionType.standard,
      releaseDate: null,
      genre: genre,
      now: _edited,
    );
  }

  group('missing data', () {
    test(
      'a Track Studio track number clears missing track number only',
      () async {
        await library();
        await importedSong(
          'song_1',
          reasons: const [
            ImportReviewReason.fallbackMetadata,
            ImportReviewReason.missingTrackNumber,
          ],
        );

        await trackStudioSave('song_1', trackNumber: 7);
        final summary = await reconciler().reconcile();

        expect(summary.updated, 1);
        expect(summary.resolved, 0);
        expect(summary.clearedReasons, {
          ImportReviewReason.missingTrackNumber: 1,
        });
        final stored = await review('song_1');
        expect(stored.reasons, const [ImportReviewReason.fallbackMetadata]);
        expect(stored.resolvedAt, isNull);
        expect(stored.updatedAt, _reconciled);
        expect(stored.payload!.clearances, [
          ImportReviewClearance(
            reason: ImportReviewReason.missingTrackNumber,
            clearedAt: _reconciled,
            basis: ImportReviewClearanceBasis.fieldPresent,
          ),
        ]);
        // Partial resolution keeps the song in the count.
        expect(await reviews.countUnresolved(), 1);
      },
    );

    test('a Release Studio rename of Unknown Album reaches every song of '
        'the release', () async {
      await library(albumTitle: 'Unknown Album');
      await importedSong(
        'song_1',
        trackNumber: 1,
        reasons: const [ImportReviewReason.unknownAlbum],
      );
      await importedSong(
        'song_2',
        trackNumber: 2,
        durationSeconds: 0,
        reasons: const [
          ImportReviewReason.unknownAlbum,
          ImportReviewReason.missingDuration,
        ],
      );
      await importedSong(
        'song_3',
        trackNumber: 3,
        reasons: const [
          ImportReviewReason.unknownAlbum,
          ImportReviewReason.fallbackMetadata,
        ],
      );
      expect(await reviews.countUnresolved(), 3);

      await releaseStudioSave(title: 'Night Drive');
      final summary = await reconciler().reconcile();

      expect(summary.examined, 3);
      expect(summary.resolved, 1);
      expect(summary.updated, 2);
      expect(summary.clearedReasons, {ImportReviewReason.unknownAlbum: 3});

      final first = await review('song_1');
      expect(first.reasons, isEmpty);
      expect(first.resolvedAt, _reconciled);
      expect(
        first.payload!.clearances.single.reason,
        ImportReviewReason.unknownAlbum,
      );
      expect((await review('song_2')).reasons, const [
        ImportReviewReason.missingDuration,
      ]);
      expect((await review('song_2')).resolvedAt, isNull);
      // The album rename is not a confirmation of the guessed title and
      // artist, so the uncertain reason stays.
      expect((await review('song_3')).reasons, const [
        ImportReviewReason.fallbackMetadata,
      ]);
      expect(await reviews.countUnresolved(), 2);
    });

    test('an Artist renamed away from Unknown Artist clears unknown artist '
        'without touching identities or values', () async {
      await artist('artist', 'Unknown Artist');
      await album('album', 'Album');
      await edition('edition', 'album', 'Album');
      await importedSong(
        'song_1',
        trackNumber: 1,
        artistName: 'Unknown Artist',
        reasons: const [ImportReviewReason.unknownArtist],
      );
      final songBefore = (await db.query(DatabaseTables.songs)).single;

      await db.update(
        DatabaseTables.artists,
        {'name': 'Real Name', 'canonical_name': 'real name'},
        where: 'id = ?',
        whereArgs: ['artist'],
      );
      await reconciler().reconcile();

      expect((await review('song_1')).resolvedAt, _reconciled);
      expect((await db.query(DatabaseTables.songs)).single, songBefore);
    });
  });

  group('uncertain data', () {
    test('an unrelated Track Studio or Release Studio edit never clears '
        'it', () async {
      await library();
      await importedSong(
        'song_1',
        trackNumber: 1,
        reasons: const [
          ImportReviewReason.fallbackMetadata,
          ImportReviewReason.ambiguousArtistCredit,
          ImportReviewReason.looseFolder,
        ],
      );
      final before = await row('song_1');

      await trackStudioSave('song_1', discNumber: 2);
      await releaseStudioSave(genre: 'Ambient');
      final summary = await reconciler().reconcile();

      expect(summary.skipped, 1);
      expect(summary.updated + summary.resolved, 0);
      expect(await row('song_1'), before);
    });

    test('guessed title, artist and album clear when all three are '
        'confirmed in Track Studio', () async {
      await library();
      await artist('artist_real', 'Real Artist');
      await album('album_real', 'Real Album', artistId: 'artist_real');
      await edition('edition_real', 'album_real', 'Real Album');
      await importedSong(
        'song_1',
        reasons: const [
          ImportReviewReason.fallbackMetadata,
          ImportReviewReason.missingTrackNumber,
        ],
      );

      await trackStudioSave('song_1', title: 'Real Title');
      await reconciler().reconcile();
      expect((await review('song_1')).reasons, const [
        ImportReviewReason.fallbackMetadata,
        ImportReviewReason.missingTrackNumber,
      ], reason: 'the artist and album are still guesses');

      await trackStudioSave(
        'song_1',
        artistId: 'artist_real',
        albumId: 'album_real',
        editionId: 'edition_real',
      );
      reconcileTime = _later;
      await reconciler().reconcile();

      final stored = await review('song_1');
      expect(stored.reasons, const [ImportReviewReason.missingTrackNumber]);
      expect(stored.resolvedAt, isNull, reason: 'a reason is still left');
      expect(
        stored.payload!.clearances.single.basis,
        ImportReviewClearanceBasis.userConfirmed,
      );

      await trackStudioSave('song_1', trackNumber: 4);
      await reconciler().reconcile();
      expect((await review('song_1')).reasons, isEmpty);
      expect((await review('song_1')).resolvedAt, _later);
      expect(await reviews.countUnresolved(), 0);
    });

    test('in a mixed import only the guessed field needs confirming', () async {
      await library();
      await importedSong(
        'song_1',
        trackNumber: 1,
        origin: 'embeddedTag',
        reasons: const [ImportReviewReason.fallbackMetadata],
      );
      // The title was the guessed field.
      await provenance('song', 'song_1', 'title');

      await trackStudioSave('song_1', title: 'Confirmed Title');
      await reconciler().reconcile();

      expect((await review('song_1')).resolvedAt, _reconciled);
    });

    test('values read from tags alone never clear it', () async {
      await library();
      await importedSong(
        'song_1',
        trackNumber: 1,
        origin: 'embeddedTag',
        reasons: const [ImportReviewReason.fallbackMetadata],
      );

      await reconciler().reconcile();

      expect((await review('song_1')).reasons, const [
        ImportReviewReason.fallbackMetadata,
      ]);
    });

    test('a Release Studio album rename confirms the album, but only after '
        'the song was flagged', () async {
      await library();
      await importedSong(
        'song_1',
        trackNumber: 1,
        origin: 'embeddedTag',
        reasons: const [ImportReviewReason.fallbackMetadata],
      );
      await provenance('song', 'song_1', 'albumId');
      // A confirmation from before the import cannot answer the review.
      await provenance(
        'album',
        'album',
        'title',
        authority: 'manual',
        source: 'user',
        at: _imported.subtract(const Duration(days: 1)),
      );

      await reconciler().reconcile();
      expect((await review('song_1')).isResolved, isFalse);

      await releaseStudioSave(title: 'Renamed Album');
      await reconciler().reconcile();
      expect((await review('song_1')).resolvedAt, _reconciled);
    });

    test('an ambiguous credit clears when the credits are saved', () async {
      await library();
      await importedSong(
        'song_1',
        trackNumber: 1,
        reasons: const [ImportReviewReason.ambiguousArtistCredit],
      );

      await trackStudioSave('song_1', title: 'Only The Title');
      await reconciler().reconcile();
      expect((await review('song_1')).isResolved, isFalse);

      await trackStudio.updateTrackCredits(
        userId: null,
        songId: 'song_1',
        expectedPrimaryArtistId: 'artist',
        additionalCredits: const [
          SongArtistCreditInput(
            creditedName: 'Guest',
            role: SongArtistCreditRole.featured,
            linkByName: false,
          ),
        ],
        now: _edited,
      );
      await reconciler().reconcile();
      expect((await review('song_1')).resolvedAt, _reconciled);
    });

    test('a loose folder clears when the user places the song on an '
        'album', () async {
      await library();
      await album('album_2', 'Other Album');
      await edition('edition_2', 'album_2', 'Other Album');
      await importedSong(
        'song_1',
        trackNumber: 1,
        reasons: const [ImportReviewReason.looseFolder],
      );

      await trackStudioSave(
        'song_1',
        albumId: 'album_2',
        editionId: 'edition_2',
      );
      await reconciler().reconcile();

      expect((await review('song_1')).resolvedAt, _reconciled);
    });

    test('alternate recordings and retagged releases are left for the '
        'review page, whatever was confirmed', () async {
      await library();
      await importedSong(
        'song_1',
        trackNumber: 1,
        reasons: const [
          ImportReviewReason.alternateRecording,
          ImportReviewReason.tagsNameAnotherRelease,
        ],
      );
      for (final field in ['title', 'artistId', 'albumId', 'artistCredits']) {
        await provenance(
          'song',
          'song_1',
          field,
          authority: 'manual',
          source: 'user',
          at: _edited,
        );
      }
      final before = await row('song_1');

      await reconciler().reconcile();

      expect(await row('song_1'), before);
    });
  });

  test('a second pass over an unchanged library writes nothing', () async {
    await library(albumTitle: 'Unknown Album');
    await importedSong(
      'song_1',
      reasons: const [
        ImportReviewReason.unknownAlbum,
        ImportReviewReason.missingTrackNumber,
        ImportReviewReason.fallbackMetadata,
      ],
    );
    await releaseStudioSave(title: 'Named');
    final service = reconciler();
    await service.reconcile();
    final afterFirst = await row('song_1');

    reconcileTime = _later;
    final second = await service.reconcile();

    expect(second.updated + second.resolved, 0);
    expect(second.skipped, 1);
    expect(await row('song_1'), afterFirst);
    expect((await review('song_1')).payload!.clearances, hasLength(1));
  });

  test('calls made while a pass waits share it', () async {
    await library(albumTitle: 'Unknown Album');
    await importedSong(
      'song_1',
      trackNumber: 1,
      reasons: const [ImportReviewReason.unknownAlbum],
    );
    await releaseStudioSave(title: 'Named');
    final service = reconciler();

    final first = service.reconcile();
    final second = service.reconcile();

    expect(identical(first, second), isTrue);
    expect((await first).resolved, 1);
    expect((await service.reconcile()).skipped, 0);
    expect((await review('song_1')).payload!.clearances, hasLength(1));
  });

  test('a library edit signal reconciles once after a burst', () async {
    await library(albumTitle: 'Unknown Album');
    await importedSong(
      'song_1',
      trackNumber: 1,
      reasons: const [ImportReviewReason.unknownAlbum],
    );
    final service = reconciler();
    var passes = 0;
    final errors = <Object>[];
    final trigger = ImportReviewReconciliationTrigger(
      signal: changes,
      reconcile: () {
        passes++;
        return service.reconcile();
      },
      onError: (error, _) => errors.add(error),
      settle: const Duration(milliseconds: 5),
    );
    addTearDown(trigger.dispose);

    // The save itself sends libraryEdited through the mutation runner.
    await releaseStudioSave(title: 'Named');
    changes.notify(LibraryChangeKind.libraryEdited);
    changes.notify(LibraryChangeKind.listeningRecorded);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await service.reconcile();

    expect(passes, 1);
    expect(errors, isEmpty);
    expect((await review('song_1')).resolvedAt, _reconciled);
  });

  test('startup maintenance reconciles every reason', () async {
    await library(albumTitle: 'Unknown Album');
    await importedSong(
      'song_1',
      trackNumber: 3,
      durationSeconds: 0,
      reasons: const [
        ImportReviewReason.missingTrackNumber,
        ImportReviewReason.missingDuration,
      ],
    );
    await db.update(
      DatabaseTables.songs,
      {'duration_seconds': 180},
      where: 'id = ?',
      whereArgs: ['song_1'],
    );

    await runStartupDurationMaintenance(
      repairDurations: () async {},
      cleanupReviews: reconciler().reconcile,
      log: (message, {required level, stackTrace}) => fail(message),
    );

    expect((await review('song_1')).resolvedAt, _reconciled);
  });

  group('the review service', () {
    ImportReviewService service() => ImportReviewService(
      reviewRepository: reviews,
      libraryQueryRepository: _Tracks(),
      trackProfileEditingService: trackStudio,
      artistCreationService: ArtistCreationService(
        mutationRunner: SyncMutationTransactionRunner(appDatabase: appDatabase),
      ),
      songArtistCreditRepository: SqliteSongArtistCreditRepository(
        SongArtistCreditDao(db),
      ),
      reconcile: reconciler().reconcile,
      now: () => _later,
    );

    test('counts the queue as the library is now', () async {
      await library(albumTitle: 'Unknown Album');
      await importedSong(
        'song_1',
        trackNumber: 1,
        reasons: const [ImportReviewReason.unknownAlbum],
      );
      await importedSong(
        'song_2',
        reasons: const [ImportReviewReason.missingTrackNumber],
      );
      expect(await service().countUnresolved(), 2);

      await releaseStudioSave(title: 'Named');

      expect(await service().countUnresolved(), 1);
    });

    test(
      'a save of a song reconciliation resolved meanwhile still applies',
      () async {
        await library(albumTitle: 'Unknown Album');
        await importedSong(
          'song_1',
          trackNumber: 1,
          reasons: const [ImportReviewReason.unknownAlbum],
        );
        final listed = await review('song_1');
        await releaseStudioSave(title: 'Named');
        await reconciler().reconcile();
        expect((await review('song_1')).isResolved, isTrue);

        await service().updateTrackAndResolve(
          userId: null,
          item: ImportReviewQueueItem(review: listed, track: _track('song_1')),
          title: 'Saved Anyway',
          trackNumber: 1,
          discNumber: 1,
          additionalCredits: const [],
          isSingle: false,
          artistId: 'artist',
          albumId: 'album',
        );

        final song = (await db.query(DatabaseTables.songs)).single;
        expect(song['title'], 'Saved Anyway');
        expect((await review('song_1')).resolvedAt, _reconciled);
      },
    );
  });

  test('cleared reasons survive a round trip; unknown entries are '
      'skipped', () {
    final review = SongImportReview(
      songId: 'song_1',
      metadataSource: MetadataSource.mixed,
      reasons: const [ImportReviewReason.fallbackMetadata],
      payload: ImportReviewPayload(
        rawArtistCredit: 'A & B',
        clearances: [
          ImportReviewClearance(
            reason: ImportReviewReason.unknownAlbum,
            clearedAt: _reconciled,
            basis: ImportReviewClearanceBasis.fieldPresent,
          ),
        ],
      ),
      createdAt: _imported,
      updatedAt: _reconciled,
    );

    final row = SongImportReviewRowMapper.toRow(review);
    final decoded = SongImportReviewRowMapper.fromRow(row);
    expect(decoded.payload!.rawArtistCredit, 'A & B');
    expect(decoded.payload!.clearances, review.payload!.clearances);

    final future = SongImportReviewRowMapper.fromRow({
      ...row,
      'review_payload':
          '{"clearedReasons":[{"reason":"someLaterReason","basis":"x",'
          '"clearedAt":"2026-11-02T11:00:00.000Z"}]}',
    });
    expect(future.payload, isNull);
  });
}

LibraryTrack _track(String id) => LibraryTrack(
  songId: id,
  title: 'Title $id',
  artistId: 'artist',
  artistName: 'Folder Artist',
  albumId: 'album',
  albumTitle: 'Named',
  albumEditionId: 'edition',
  albumEditionTitle: 'Named',
  albumEditionType: AlbumEditionType.standard,
  trackNumber: 1,
  durationSeconds: 200,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: _imported,
  filePath: '/music/$id.mp3',
  isAvailable: true,
);

class _Tracks implements LibraryQueryRepository {
  @override
  Future<LibraryTrack?> getTrackById(String songId) async => _track(songId);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used here.');
}

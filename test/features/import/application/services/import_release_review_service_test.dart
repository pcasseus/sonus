// EXPR-1.5-ACCEPTANCE-CLOSURE (imports): "Mark release as reviewed". Real
// SQLite, the real Track Studio save path, the real reconciler.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/import/application/models/import_release_review.dart';
import 'package:sonus_next/features/import/application/services/import_release_review_service.dart';
import 'package:sonus_next/features/import/application/services/import_review_cleanup_service.dart';
import 'package:sonus_next/features/import/application/services/import_review_reconciliation_rules.dart';
import 'package:sonus_next/features/import/data/daos/song_import_review_dao.dart';
import 'package:sonus_next/features/import/data/mappers/song_import_review_row_mapper.dart';
import 'package:sonus_next/features/import/data/repositories/sqlite_song_import_review_repository.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/domain/models/import_review_evidence.dart';
import 'package:sonus_next/features/import/domain/models/resolved_metadata.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/data/daos/song_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_song_repository.dart';
import 'package:sonus_next/features/library/domain/metadata/metadata_field_state.dart';
import 'package:sonus_next/features/library/domain/metadata/metadata_fields.dart';
import 'package:sonus_next/features/sync/data/repositories/sync_mutation_transaction_runner.dart';

final _imported = DateTime.utc(2026, 11, 1, 9);
final _edited = DateTime.utc(2026, 11, 2, 10);
final _confirmed = DateTime.utc(2026, 11, 2, 12);
final _later = DateTime.utc(2026, 11, 3, 8);

const _guessed = ImportReviewReason.fallbackMetadata;
const _noTrack = ImportReviewReason.missingTrackNumber;

void main() {
  sqfliteFfiInit();

  late AppDatabase appDatabase;
  late Database db;
  late TrackProfileEditingService trackStudio;
  late SqliteSongImportReviewRepository reviews;
  late DateTime now;

  setUp(() async {
    appDatabase = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await appDatabase.database;
    var nextId = 0;
    trackStudio = TrackProfileEditingService(
      mutationRunner: SyncMutationTransactionRunner(
        appDatabase: appDatabase,
        generateId: () => 'outbox_${++nextId}',
        now: () => _edited,
      ),
    );
    reviews = SqliteSongImportReviewRepository(
      SongImportReviewDao(db),
      appDatabase: appDatabase,
    );
    now = _confirmed;
  });

  tearDown(() async => appDatabase.close());

  ImportReleaseReviewService service() =>
      ImportReleaseReviewService(appDatabase: appDatabase, now: () => now);

  ImportReviewCleanupService reconciler() => ImportReviewCleanupService(
    reviewRepository: reviews,
    songRepository: SqliteSongRepository(SongDao(db)),
    appDatabase: appDatabase,
    now: () => _later,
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
    String? reference,
    DateTime? at,
  }) => db.insert(DatabaseTables.metadataFieldStates, {
    'entity_type': type,
    'entity_id': entityId,
    'field_name': field,
    'authority': authority,
    'source': source,
    'source_reference': reference,
    'updated_at': (at ?? _imported).toIso8601String(),
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// A song as a folder import leaves it: artist, album and track number
  /// guessed from folder and file names; the title too unless
  /// [titleFromTags].
  Future<void> importedSong(
    String id, {
    required List<ImportReviewReason> reasons,
    String artistId = 'artist',
    String artistName = 'Mara Vale',
    String albumId = 'album',
    String editionId = 'edition',
    int trackNumber = 1,
    bool titleFromTags = false,
    ImportReviewPayload? payload,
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
      'duration_seconds': 200,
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
    for (final field in ['artistId', 'albumId', 'trackNumber']) {
      await provenance('song', id, field);
    }
    await provenance(
      'song',
      id,
      'title',
      authority: titleFromTags ? 'imported' : 'inferred',
      source: titleFromTags ? 'embeddedTag' : 'filename',
    );
    await reviews.create(
      SongImportReview(
        songId: id,
        metadataSource: MetadataSource.mixed,
        reasons: List.unmodifiable(reasons),
        payload: payload,
        createdAt: _imported,
        updatedAt: _imported,
      ),
    );
  }

  Future<void> library() async {
    await artist('artist', 'Mara Vale');
    await album('album', 'Night Bloom');
    await edition('edition', 'album', 'Night Bloom');
  }

  Future<SongImportReview> review(String id) async =>
      (await reviews.getBySongId(id))!;

  Future<Map<String, Object?>> row(String id) async => (await db.query(
    DatabaseTables.songImportReviews,
    where: 'song_id = ?',
    whereArgs: [id],
  )).single;

  /// Every table a confirmation must never touch.
  Future<Map<String, List<Map<String, Object?>>>> library_() async => {
    for (final table in [
      DatabaseTables.songs,
      DatabaseTables.albums,
      DatabaseTables.albumEditions,
      DatabaseTables.artists,
      DatabaseTables.songArtistCredits,
      DatabaseTables.metadataFieldStates,
      DatabaseTables.qualifiedPlays,
      DatabaseTables.syncOutbox,
    ])
      table: await db.query(table, orderBy: 'rowid'),
  };

  Future<ImportReleaseReviewResult> confirm({
    String albumId = 'album',
    bool includeTitles = false,
  }) async {
    final preview = (await service().preview(albumId))!;
    return service().confirm(preview, includeTitles: includeTitles);
  }

  group('the preview', () {
    test('lists the release, the values and what happens to every song of '
        'it in review', () async {
      await library();
      await importedSong(
        'tags',
        trackNumber: 1,
        titleFromTags: true,
        reasons: const [_guessed],
      );
      await importedSong('guess', trackNumber: 2, reasons: const [_guessed]);
      await importedSong(
        'number',
        trackNumber: 0,
        titleFromTags: true,
        reasons: const [_guessed, _noTrack],
      );
      await importedSong(
        'other',
        trackNumber: 4,
        reasons: const [ImportReviewReason.alternateRecording],
      );

      final preview = (await service().preview('album'))!;

      expect(preview.albumTitle, 'Night Bloom');
      expect(preview.albumArtistName, 'Mara Vale');
      expect(preview.artistNames, ['Mara Vale']);
      expect(preview.canConfirm, isTrue);
      expect(preview.hasGuessedTitles, isTrue);
      expect(
        [for (final t in preview.tracks) t.songId],
        ['tags', 'guess', 'other', 'number'],
        reason: 'by track number, songs without one last',
      );

      final byId = {for (final t in preview.tracks) t.songId: t};
      expect(byId['tags']!.leavesReview(includeTitles: false), isTrue);
      expect(byId['guess']!.leavesReview(includeTitles: false), isFalse);
      expect(byId['guess']!.titleStillGuessed(includeTitles: false), isTrue);
      expect(byId['guess']!.leavesReview(includeTitles: true), isTrue);
      expect(byId['number']!.remaining(includeTitles: true), const [_noTrack]);
      expect(byId['other']!.isAffected, isFalse);
      expect(byId['other']!.remaining(includeTitles: true), const [
        ImportReviewReason.alternateRecording,
      ]);
      expect(preview.leavingCount(includeTitles: false), 1);
      expect(preview.stayingCount(includeTitles: false), 3);
      expect(preview.leavingCount(includeTitles: true), 2);
    });

    test('a placeholder release cannot be confirmed', () async {
      await artist('artist', 'Mara Vale');
      await album('album', 'Unknown Album');
      await edition('edition', 'album', 'Unknown Album');
      await importedSong(
        'song_1',
        reasons: const [_guessed, ImportReviewReason.unknownAlbum],
      );

      final preview = (await service().preview('album'))!;

      expect(preview.isPlaceholder, isTrue);
      expect(preview.canConfirm, isFalse);
      expect(
        () => service().confirm(preview, includeTitles: true),
        throwsA(isA<ImportReleaseReviewChangedException>()),
      );
      expect((await review('song_1')).reasons, hasLength(2));
    });
  });

  group('confirming', () {
    test('resolves only the artist and album reasons, keeps unrelated ones '
        'and records what was confirmed', () async {
      await library();
      await importedSong(
        'tags',
        titleFromTags: true,
        reasons: const [_guessed, ImportReviewReason.looseFolder],
      );
      await importedSong('guess', reasons: const [_guessed]);
      await importedSong(
        'number',
        trackNumber: 0,
        titleFromTags: true,
        reasons: const [_guessed, _noTrack],
      );
      await importedSong(
        'credit',
        titleFromTags: true,
        reasons: const [_guessed, ImportReviewReason.ambiguousArtistCredit],
      );
      await importedSong(
        'retagged',
        titleFromTags: true,
        reasons: const [_guessed, ImportReviewReason.tagsNameAnotherRelease],
      );
      await importedSong(
        'alternate',
        reasons: const [ImportReviewReason.alternateRecording],
      );
      final untouched = await row('alternate');
      final before = await library_();

      final result = await confirm();

      expect(result.resolved, 1);
      expect(result.stillInReview, 5);

      final tags = await review('tags');
      expect(tags.reasons, isEmpty);
      expect(tags.resolvedAt, _confirmed);
      expect(
        tags.payload!.clearances,
        unorderedEquals([
          ImportReviewClearance(
            reason: _guessed,
            clearedAt: _confirmed,
            basis: ImportReviewClearanceBasis.releaseReviewed,
          ),
          ImportReviewClearance(
            reason: ImportReviewReason.looseFolder,
            clearedAt: _confirmed,
            basis: ImportReviewClearanceBasis.releaseReviewed,
          ),
        ]),
      );
      expect(
        tags.payload!.identityConfirmation,
        ImportReviewIdentityConfirmation(
          confirmedAt: _confirmed,
          albumId: 'album',
          albumTitle: 'Night Bloom',
          albumArtistId: 'artist',
          albumArtistName: 'Mara Vale',
          artistId: 'artist',
          artistName: 'Mara Vale',
        ),
      );

      // The title is still a guess: the reason stays, the confirmation is
      // kept for when the title is confirmed.
      final guess = await review('guess');
      expect(guess.reasons, const [_guessed]);
      expect(guess.resolvedAt, isNull);
      expect(guess.payload!.identityConfirmation, isNotNull);
      expect(guess.payload!.clearances, isEmpty);

      expect((await review('number')).reasons, const [_noTrack]);
      expect((await review('credit')).reasons, const [
        ImportReviewReason.ambiguousArtistCredit,
      ]);
      expect((await review('retagged')).reasons, const [
        ImportReviewReason.tagsNameAnotherRelease,
      ]);
      expect(await row('alternate'), untouched);
      expect(await reviews.countUnresolved(), 5);

      // Only review rows changed: no value, identity, provenance, play or
      // sync record.
      expect(await library_(), before);
    });

    test('with titles included, guessed titles resolve too', () async {
      await library();
      await importedSong('guess', reasons: const [_guessed]);

      final result = await confirm(includeTitles: true);

      expect(result.resolved, 1);
      final stored = await review('guess');
      expect(stored.resolvedAt, _confirmed);
      expect(stored.payload!.identityConfirmation!.title, 'Title guess');
    });

    test('never touches another release, even by the same artist', () async {
      await library();
      await album('second', 'Tidal');
      await edition('second_edition', 'second', 'Tidal');
      await importedSong(
        'mine',
        titleFromTags: true,
        reasons: const [_guessed],
      );
      await importedSong(
        'theirs',
        albumId: 'second',
        editionId: 'second_edition',
        titleFromTags: true,
        reasons: const [_guessed],
      );
      final theirs = await row('theirs');

      await confirm();
      await reconciler().reconcile();

      expect((await review('mine')).isResolved, isTrue);
      expect(await row('theirs'), theirs);
    });

    test('is idempotent', () async {
      await library();
      await importedSong(
        'tags',
        titleFromTags: true,
        reasons: const [_guessed],
      );
      await importedSong('guess', reasons: const [_guessed]);
      await importedSong(
        'number',
        trackNumber: 0,
        titleFromTags: true,
        reasons: const [_guessed, _noTrack],
      );

      await confirm();
      final rows = [
        for (final id in ['tags', 'guess', 'number']) await row(id),
      ];

      now = _later;
      final again = await confirm();

      expect(again.resolved, 0);
      expect([
        for (final id in ['tags', 'guess', 'number']) await row(id),
      ], rows);
    });

    test('refuses a release that changed since it was shown and writes '
        'nothing', () async {
      await library();
      await importedSong('one', titleFromTags: true, reasons: const [_guessed]);
      final preview = (await service().preview('album'))!;
      final before = await row('one');

      await db.update(
        DatabaseTables.albums,
        {'title': 'Night Bloom (Deluxe)'},
        where: 'id = ?',
        whereArgs: ['album'],
      );

      await expectLater(
        service().confirm(preview, includeTitles: false),
        throwsA(isA<ImportReleaseReviewChangedException>()),
      );
      expect(await row('one'), before);
    });

    test('refuses when a song joined the release after it was shown', () async {
      await library();
      await importedSong('one', titleFromTags: true, reasons: const [_guessed]);
      final preview = (await service().preview('album'))!;
      await importedSong('two', titleFromTags: true, reasons: const [_guessed]);

      await expectLater(
        service().confirm(preview, includeTitles: false),
        throwsA(isA<ImportReleaseReviewChangedException>()),
      );
      expect((await review('one')).isResolved, isFalse);
      expect((await review('two')).isResolved, isFalse);
    });
  });

  group('later reconciliation', () {
    test('a confirmed release finishes when the guessed title is fixed in '
        'Track Studio', () async {
      await library();
      await importedSong('guess', reasons: const [_guessed]);
      await confirm();

      await trackStudio.updateTrackWithCredits(
        userId: null,
        songId: 'guess',
        title: 'Real Title',
        trackNumber: 1,
        discNumber: 1,
        additionalCredits: const [],
        isSingle: false,
        now: _edited.add(const Duration(days: 1)),
      );
      await reconciler().reconcile();

      final stored = await review('guess');
      expect(stored.isResolved, isTrue);
      expect(
        stored.payload!.clearances.single.basis,
        ImportReviewClearanceBasis.releaseReviewed,
      );
    });

    test('the confirmation no longer counts once the song is moved to '
        'another album', () async {
      await library();
      await album('second', 'Tidal');
      await edition('second_edition', 'second', 'Tidal');
      await importedSong('guess', reasons: const [_guessed]);
      await confirm();

      await db.update(
        DatabaseTables.songs,
        {'album_id': 'second', 'album_edition_id': 'second_edition'},
        where: 'id = ?',
        whereArgs: ['guess'],
      );
      await provenance(
        'song',
        'guess',
        'title',
        authority: 'manual',
        source: 'user',
        at: _later,
      );
      await reconciler().reconcile();

      expect((await review('guess')).reasons, const [_guessed]);
    });

    test(
      'a Track Studio save that changes nothing is not a confirmation',
      () async {
        await library();
        await importedSong(
          'tags',
          titleFromTags: true,
          reasons: const [_guessed],
        );

        await trackStudio.updateTrackWithCredits(
          userId: null,
          songId: 'tags',
          title: 'Title tags',
          trackNumber: 1,
          discNumber: 1,
          additionalCredits: const [],
          isSingle: false,
          now: _edited,
        );
        await reconciler().reconcile();

        expect((await review('tags')).reasons, const [_guessed]);
      },
    );
  });

  group('accepted MusicBrainz matches', () {
    const releaseGroup =
        'musicbrainz:release-group:2a0f5b5e-1d0c-4a4c-9a39-7b1b2f6e2c11';
    const artistRef = 'musicbrainz:artist:7d0f2b9e-3c57-4c6e-8f43-0a8f7e2c9a10';

    SongImportReview flagged(List<ImportReviewReason> reasons) =>
        SongImportReview(
          songId: 'song',
          metadataSource: MetadataSource.mixed,
          reasons: reasons,
          createdAt: _imported,
          updatedAt: _imported,
        );

    MetadataFieldState state(
      MetadataEntityType type,
      String field,
      MetadataAuthority authority,
      MetadataProvenanceSource source, {
      String? reference,
      DateTime? at,
    }) => MetadataFieldState(
      entityType: type,
      entityId: 'id',
      fieldName: field,
      authority: authority,
      source: source,
      sourceReference: reference,
      updatedAt: at ?? _edited,
    );

    final tagsTitle = state(
      MetadataEntityType.song,
      MetadataFields.songTitle,
      MetadataAuthority.imported,
      MetadataProvenanceSource.embeddedTag,
    );
    MetadataFieldState musicBrainzAlbum({
      String ref = releaseGroup,
      DateTime? at,
    }) => state(
      MetadataEntityType.album,
      MetadataFields.albumTitle,
      MetadataAuthority.external,
      MetadataProvenanceSource.musicBrainz,
      reference: ref,
      at: at,
    );
    final musicBrainzArtist = state(
      MetadataEntityType.artist,
      MetadataFields.artistName,
      MetadataAuthority.external,
      MetadataProvenanceSource.musicBrainz,
      reference: artistRef,
    );
    final userArtist = state(
      MetadataEntityType.song,
      MetadataFields.songArtist,
      MetadataAuthority.manual,
      MetadataProvenanceSource.user,
    );

    Set<ImportReviewReason> clears(ImportReviewEvidence evidence) =>
        ImportReviewReconciliationRules.clearable(
          flagged(const [_guessed]),
          evidence,
        ).keys.toSet();

    test('settle the album alongside a user confirmation', () {
      expect(
        clears(
          ImportReviewEvidence(
            songFieldStates: {
              MetadataFields.songTitle: tagsTitle,
              MetadataFields.songArtist: userArtist,
            },
            albumTitleState: musicBrainzAlbum(),
          ),
        ),
        {_guessed},
      );
    });

    test('never resolve a review on their own', () {
      expect(
        clears(
          ImportReviewEvidence(
            songFieldStates: {MetadataFields.songTitle: tagsTitle},
            artistNameState: musicBrainzArtist,
            albumTitleState: musicBrainzAlbum(),
          ),
        ),
        isEmpty,
      );
    });

    test('need the MusicBrainz identifier and a match made after the song '
        'was flagged', () {
      for (final album in [
        musicBrainzAlbum(ref: 'musicbrainz:release-group:'),
        musicBrainzAlbum(
          ref: 'musicbrainz:recording:2a0f5b5e-1d0c-4a4c-9a39-7b1b2f6e2c11',
        ),
        musicBrainzAlbum(at: _imported.subtract(const Duration(days: 1))),
      ]) {
        expect(
          clears(
            ImportReviewEvidence(
              songFieldStates: {
                MetadataFields.songTitle: tagsTitle,
                MetadataFields.songArtist: userArtist,
              },
              albumTitleState: album,
            ),
          ),
          isEmpty,
          reason: album.sourceReference,
        );
      }
    });
  });

  test('the confirmation survives the review row round trip', () {
    final review = SongImportReview(
      songId: 'song',
      metadataSource: MetadataSource.mixed,
      reasons: const [_guessed],
      payload: ImportReviewPayload(
        rawArtistCredit: 'A & B',
        identityConfirmation: ImportReviewIdentityConfirmation(
          confirmedAt: _confirmed,
          albumId: 'album',
          albumTitle: 'Night Bloom',
          albumArtistId: 'artist',
          albumArtistName: 'Mara Vale',
          artistId: 'artist',
          artistName: 'Mara Vale',
          title: 'Glasshouse',
        ),
      ),
      createdAt: _imported,
      updatedAt: _imported,
    );

    final read = SongImportReviewRowMapper.fromRow(
      SongImportReviewRowMapper.toRow(review),
    );

    expect(read.payload!.rawArtistCredit, 'A & B');
    expect(
      read.payload!.identityConfirmation,
      review.payload!.identityConfirmation,
    );

    // An incomplete confirmation is ignored, never fatal.
    final partial = SongImportReviewRowMapper.fromRow({
      ...SongImportReviewRowMapper.toRow(review),
      'review_payload': '{"identityConfirmation":{"albumId":"album"}}',
    });
    expect(partial.payload, isNull);
  });
}

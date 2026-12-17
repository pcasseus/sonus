import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../identity/entity_id.dart';
import '../identity/text_normalizer.dart';
import 'database_tables.dart';
import 'schema/sonus100_schema.dart';
import 'schema/profile_title_typography_schema.dart';
import 'schema/moment_records_schema.dart';
import 'schema/album_edition_disc_label_schema.dart';
import 'schema/magazine_cover_archive_schema.dart';
import 'schema/new_release_publication_schema.dart';
import 'schema/song_single_presentation_schema.dart';
import 'schema/lyrics_provenance_schema.dart';
import 'schema/artwork_crop_schema.dart';
import 'schema/cloud_archive_schema.dart';
import 'schema/deletion_schema.dart';
import 'schema/account_schema.dart';
import 'schema/analytics_schema.dart';
import 'schema/chart_schema.dart';
import 'schema/import_schema.dart';
import 'schema/library_schema.dart';
import 'schema/lyrics_schema.dart';
import 'schema/playlist_schema.dart';
import 'schema/sync_schema.dart';
import 'schema/organization_schema.dart';
import 'schema/release_date_precision_backfill.dart';
import 'schema/media_file_signature_schema.dart';
import 'schema/chart_correction_effects_schema.dart';
import 'schema/intelligence_schema.dart';
import 'schema/audio_analysis_schema.dart';
import 'schema/studio_schema.dart';
import 'schema/auto_lyrics_schema.dart';
import 'schema/playback_session_ending_schema.dart';

abstract final class DatabaseMigrations {
  static Future<void> migrate(
    Database db, {
    required int oldVersion,
    required int newVersion,
  }) async {
    if (oldVersion >= newVersion) {
      return;
    }

    for (
      var targetVersion = oldVersion + 1;
      targetVersion <= newVersion;
      targetVersion++
    ) {
      await _migrateTo(db, targetVersion);
    }
  }

  static Future<bool> _columnExists(
    Database db,
    String table,
    String column,
  ) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');

    return rows.any((row) => row['name'] == column);
  }

  static Future<void> _migrateTo(Database db, int targetVersion) async {
    switch (targetVersion) {
      case 1:
        return;

      case 2:
        await ImportSchema.createImportBatches(db);
        return;

      case 3:
        await LibrarySchema.createArtworkAssets(db);

        await db.execute(
          'ALTER TABLE ${DatabaseTables.artists} '
          'ADD COLUMN header_artwork_id TEXT '
          'REFERENCES ${DatabaseTables.artworkAssets}(id) '
          'ON UPDATE CASCADE ON DELETE SET NULL',
        );

        await db.execute(
          'ALTER TABLE ${DatabaseTables.artists} '
          'ADD COLUMN top_artists_artwork_id TEXT '
          'REFERENCES ${DatabaseTables.artworkAssets}(id) '
          'ON UPDATE CASCADE ON DELETE SET NULL',
        );

        await db.execute(
          'ALTER TABLE ${DatabaseTables.albumEditions} '
          'ADD COLUMN artwork_id TEXT '
          'REFERENCES ${DatabaseTables.artworkAssets}(id) '
          'ON UPDATE CASCADE ON DELETE SET NULL',
        );

        await db.execute(
          'ALTER TABLE ${DatabaseTables.songs} '
          'ADD COLUMN artwork_id TEXT '
          'REFERENCES ${DatabaseTables.artworkAssets}(id) '
          'ON UPDATE CASCADE ON DELETE SET NULL',
        );

        await db.execute('''
          CREATE INDEX idx_artists_header_artwork_id
          ON ${DatabaseTables.artists}(header_artwork_id)
        ''');

        await db.execute('''
          CREATE INDEX idx_artists_top_artists_artwork_id
          ON ${DatabaseTables.artists}(top_artists_artwork_id)
        ''');

        await db.execute('''
          CREATE INDEX idx_album_editions_artwork_id
          ON ${DatabaseTables.albumEditions}(artwork_id)
        ''');

        await db.execute('''
          CREATE INDEX idx_songs_artwork_id
          ON ${DatabaseTables.songs}(artwork_id)
        ''');

        return;

      case 4:
        await SyncSchema.create(db);
        return;

      case 5:
        await db.execute(
          'ALTER TABLE ${DatabaseTables.artists} '
          'ADD COLUMN is_blacklisted INTEGER NOT NULL DEFAULT 0 '
          'CHECK (is_blacklisted IN (0, 1))',
        );
        return;

      case 6:
        await ImportSchema.createImportSources(db);
        return;

      case 7:
        await db.execute(
          'ALTER TABLE ${DatabaseTables.mediaFileBindings} '
          'ADD COLUMN source_id TEXT '
          'REFERENCES ${DatabaseTables.importSources}(id) '
          'ON UPDATE CASCADE ON DELETE SET NULL',
        );

        await db.execute('''
          CREATE INDEX idx_media_file_bindings_source_id
          ON ${DatabaseTables.mediaFileBindings}(source_id)
        ''');

        return;

      case 8:
        await ImportSchema.createSongImportReviews(db);
        return;

      case 9:
        await db.execute(
          'ALTER TABLE ${DatabaseTables.songs} '
          'ADD COLUMN disc_number INTEGER NOT NULL DEFAULT 1 '
          'CHECK (disc_number >= 0)',
        );
        return;

      case 10:
        const legacyTable = 'song_import_reviews_v9';

        await db.execute(
          'ALTER TABLE ${DatabaseTables.songImportReviews} '
          'RENAME TO $legacyTable',
        );

        await db.execute('DROP INDEX idx_song_import_reviews_resolved_at');

        await ImportSchema.createSongImportReviews(db);

        await db.execute('''
          INSERT INTO ${DatabaseTables.songImportReviews} (
            song_id,
            metadata_source,
            review_reasons,
            resolved_at,
            created_at,
            updated_at
          )
          SELECT
            song_id,
            metadata_source,
            review_reasons,
            resolved_at,
            created_at,
            updated_at
          FROM $legacyTable
        ''');

        await db.execute('DROP TABLE $legacyTable');
        return;

      case 11:
        await LyricsSchema.create(db);
        return;

      case 12:
        await AnalyticsSchema.create(db);
        return;

      case 13:
        await db.execute(
          'ALTER TABLE ${DatabaseTables.songs} '
          'ADD COLUMN is_blocked INTEGER NOT NULL DEFAULT 0 '
          'CHECK (is_blocked IN (0, 1))',
        );
        return;

      case 14:
        await db.execute('''
          CREATE UNIQUE INDEX IF NOT EXISTS idx_playback_listening_segments_one_open_per_session
          ON ${DatabaseTables.playbackListeningSegments}(playback_session_id)
          WHERE ended_at IS NULL
        ''');
        return;

      case 15:
        await db.update(
          DatabaseTables.artists,
          const {'is_blacklisted': 0},
          where: 'is_blacklisted != ?',
          whereArgs: [0],
        );
        return;

      case 16:
        await ChartSchema.createChartSnapshots(db);
        await ChartSchema.createChartEntries(db);
        await ChartSchema.createChartIndexes(db);
        return;

      case 17:
        await ChartSchema.createChartMomentEvents(db);
        await ChartSchema.createChartMomentIndexes(db);
        return;

      case 18:
        if (!await _columnExists(
          db,
          DatabaseTables.chartEntries,
          'artist_id',
        )) {
          await db.execute(
            'ALTER TABLE ${DatabaseTables.chartEntries} '
            'ADD COLUMN artist_id TEXT',
          );
        }

        if (!await _columnExists(
          db,
          DatabaseTables.chartMomentEvents,
          'entity_artist_id',
        )) {
          await db.execute(
            'ALTER TABLE ${DatabaseTables.chartMomentEvents} '
            'ADD COLUMN entity_artist_id TEXT',
          );
        }

        if (!await _columnExists(
          db,
          DatabaseTables.chartMomentEvents,
          'related_entity_artist_id',
        )) {
          await db.execute(
            'ALTER TABLE ${DatabaseTables.chartMomentEvents} '
            'ADD COLUMN related_entity_artist_id TEXT',
          );
        }

        await db.execute('''
          UPDATE ${DatabaseTables.chartEntries}
          SET artist_id = (
            SELECT playback.artist_id
            FROM ${DatabaseTables.playbackSessions} AS playback
            WHERE playback.song_id =
                ${DatabaseTables.chartEntries}.entity_id
            ORDER BY playback.started_at ASC, playback.id ASC
            LIMIT 1
          )
          WHERE artist_id IS NULL
            AND chart_snapshot_id IN (
              SELECT id
              FROM ${DatabaseTables.chartSnapshots}
              WHERE chart_type = 'songs'
            )
        ''');

        await db.execute('''
          UPDATE ${DatabaseTables.chartEntries}
          SET artist_id = (
            SELECT playback.artist_id
            FROM ${DatabaseTables.playbackSessions} AS playback
            WHERE playback.album_id =
                ${DatabaseTables.chartEntries}.entity_id
            ORDER BY playback.started_at ASC, playback.id ASC
            LIMIT 1
          )
          WHERE artist_id IS NULL
            AND chart_snapshot_id IN (
              SELECT id
              FROM ${DatabaseTables.chartSnapshots}
              WHERE chart_type = 'albums'
            )
        ''');

        return;
      case 19:
        await PlaylistSchema.create(db);
        return;

      case 20:
        const legacyOutbox = 'sync_outbox_v19';

        await db.execute('DROP INDEX IF EXISTS idx_sync_outbox_user_created');

        await db.execute(
          'ALTER TABLE ${DatabaseTables.syncOutbox} '
          'RENAME TO $legacyOutbox',
        );

        await SyncSchema.createSyncOutbox(db);

        await db.execute('''
          INSERT INTO ${DatabaseTables.syncOutbox} (
            id,
            user_id,
            entity_type,
            entity_id,
            operation,
            created_at,
            updated_at
          )
          SELECT
            id,
            user_id,
            entity_type,
            entity_id,
            operation,
            created_at,
            updated_at
          FROM $legacyOutbox
        ''');

        await db.execute('DROP TABLE $legacyOutbox');

        return;
      case 21:
        await LibrarySchema.createSongArtistCredits(db);
        await _backfillSongArtistCredits(db);
        return;

      case 22:
        await db.execute(
          'ALTER TABLE ${DatabaseTables.songImportReviews} '
          'ADD COLUMN review_payload TEXT',
        );
        return;
      case 23:
        await LibrarySchema.createAlbumEditionTracks(db);
        await _backfillAlbumEditionTracks(db);
        return;

      case 24:
        await _addColumnIfMissing(
          db,
          table: DatabaseTables.albumEditionTracks,
          columnName: 'numbering_authority',
          definition:
              "TEXT NOT NULL DEFAULT 'inferred' "
              "CHECK (numbering_authority IN ('inferred', 'manual'))",
        );

        await _addColumnIfMissing(
          db,
          table: DatabaseTables.albumEditionTracks,
          columnName: 'ordering_authority',
          definition:
              "TEXT NOT NULL DEFAULT 'inferred' "
              "CHECK (ordering_authority IN ('inferred', 'manual'))",
        );

        return;
      case 25:
        await db.execute(
          "ALTER TABLE ${DatabaseTables.songs} "
          "ADD COLUMN version_label TEXT",
        );

        await db.execute(
          "ALTER TABLE ${DatabaseTables.songs} "
          "ADD COLUMN version_characteristics TEXT NOT NULL DEFAULT '[]'",
        );

        await db.execute(
          "ALTER TABLE ${DatabaseTables.songs} "
          "ADD COLUMN release_status TEXT NOT NULL DEFAULT 'released' "
          "CHECK (release_status IN ('released', 'unreleased'))",
        );

        await db.execute(
          "ALTER TABLE ${DatabaseTables.songs} "
          "ADD COLUMN is_leak INTEGER NOT NULL DEFAULT 0 "
          "CHECK (is_leak IN (0, 1))",
        );

        return;
      case 26:
        await AccountSchema.create(db);
        return;

      case 27:
        await LibrarySchema.createMetadataFieldStates(db);
        return;

      case 28:
        await _addColumnIfMissing(
          db,
          table: DatabaseTables.syncOutbox,
          columnName: 'mutation_revision',
          definition:
              'INTEGER NOT NULL DEFAULT 1 '
              'CHECK (mutation_revision >= 1)',
        );
        return;

      case 29:
        await SyncSchema.createCloudRevisionBaselines(db);

        return;

      case 30:
        await SyncSchema.createArtistWriteJournal(db);
        return;

      case 31:
        await SyncSchema.createArtistDependencyJournal(db);
        return;

      case 32:
        await SyncSchema.createInboundDeferredRecords(db);
        return;

      case 33:
        await SyncSchema.rebuildInboundDeferredRecords(db);
        await SyncSchema.createOutboundConflicts(db);
        return;

      case 34:
        // Two new device-local tables; no existing row is touched.
        await OrganizationSchema.createAlbumReleaseClassifications(db);
        await OrganizationSchema.createArtistProjectAssignments(db);
        return;

      case 35:
        // SN-45: one new device-local table; no existing row is touched.
        await ArtworkCropSchema.create(db);
        return;

      case 36:
        await ChartSchema.rebuildChartMomentEvents(db);
        return;

      case 37:
        // One new internal sync table; no existing row is touched.
        await CloudArchiveSchema.create(db);
        return;

      case 38:
        // SN-45: release format (Single, EP, Album) beside the release
        // classification. Every classification row is kept as it was.
        await OrganizationSchema.addReleaseFormats(db);
        return;

      case 39:
        // SN-49: how much of each release date is known. Existing dates
        // keep their value; only dates read from file tags, which hold a
        // year alone, are marked as year-only.
        if (!await _tableExists(db, DatabaseTables.albumEditions)) return;
        await _addColumnIfMissing(
          db,
          table: DatabaseTables.albumEditions,
          columnName: 'release_date_precision',
          definition:
              "TEXT CHECK (release_date_precision IS NULL OR "
              "release_date_precision IN ('year', 'month', 'day'))",
        );
        await ReleaseDatePrecisionBackfill.run(db);
        return;

      case 40:
        // SN-49: Live beside the format and the kind. Every classification
        // row is kept as it was.
        await OrganizationSchema.addLiveClassification(db);
        return;

      case 41:
        // SN-50: Leaked, set only by the user, beside the other release
        // facts. Every classification row is kept as it was.
        await OrganizationSchema.addLeakedClassification(db);
        return;

      case 42:
        // App Update 1.2: the deletion ledger and journal. Two new tables;
        // every existing row is untouched.
        await DeletionSchema.create(db);
        return;

      case 43:
        // App Update 1.2, BUG-09: the audio identity of each file binding
        // (three nullable columns, filled by later scans) and the audio of
        // deleted files. Device-local; every existing row is untouched.
        await DeletedAudioSignatureSchema.create(db);
        if (!await _tableExists(db, DatabaseTables.mediaFileBindings)) return;
        for (final (name, definition) in MediaFileSignatureColumns.columns) {
          await _addColumnIfMissing(
            db,
            table: DatabaseTables.mediaFileBindings,
            columnName: name,
            definition: definition,
          );
        }
        await MediaFileSignatureColumns.createIndex(db);
        return;

      case 44:
        // App Update 1.2, BUG-09 Refinement B: a fingerprint of each file's
        // tags (one nullable column, filled by later scans), so an edit that
        // keeps the size and time is noticed. Device-local; no row changes.
        if (!await _tableExists(db, DatabaseTables.mediaFileBindings)) return;
        await _addColumnIfMissing(
          db,
          table: DatabaseTables.mediaFileBindings,
          columnName: MediaFileTagFingerprintColumn.name,
          definition: MediaFileTagFingerprintColumn.definition,
        );
        return;

      case 45:
        // App Update 1.2, REF-13c: optional names for an edition's discs.
        // One new table; every existing row is untouched.
        await AlbumEditionDiscLabelSchema.create(db);
        return;

      case 46:
        // App Update 1.2, REF-19: where each finalized chart week came from,
        // so historical claims rest only on weeks known to be original.
        // Every stored week keeps its values and is left unknown (null);
        // the chart history starts now.
        if (await _tableExists(db, DatabaseTables.chartSnapshots)) {
          await _addColumnIfMissing(
            db,
            table: DatabaseTables.chartSnapshots,
            columnName: ChartSchema.provenanceColumn,
            definition: ChartSchema.provenanceDefinition,
          );
        }
        await ChartSchema.createChartHistoryOrigin(db);
        return;

      case 47:
        // App Update 1.3, REF-1.3-04: a song's own Single presentation
        // (release date and dedicated cover). One new table; every existing
        // row is untouched and no song has a presentation yet.
        await SongSinglePresentationSchema.create(db);
        return;

      case 48:
        // App Update 1.3: published new-release debut stories, one per
        // song (user decision 2026-11-16). A new, empty table; nothing has
        // been published before it.
        await NewReleasePublicationSchema.create(db);
        // App Update 1.3: where each lyrics text came from. Nullable
        // columns only; every stored text is kept and left legacy (source
        // not recorded, never assumed to be the listener's edit).
        if (!await _tableExists(db, DatabaseTables.trackLyrics)) return;
        await LyricsProvenanceSchema.addColumns(db);
        return;

      case 49:
        // App Update 1.4: the Sonus Cover Archive. Two new, empty tables
        // (and the trigger that keeps issues unchanged); every existing
        // row is untouched. The archive begins when it is first used:
        // earlier weeks are never backfilled.
        await MagazineCoverArchiveSchema.create(db);
        return;

      case 50:
        // App Update 1.5 Expression (B7): the lifetime Sonus 100's recorded
        // weeks and the chart correction ledger. Five new, empty tables
        // (and the triggers that keep them unchanged); every existing row
        // is untouched. The history begins when it is first used: weeks
        // that closed before are never backfilled.
        await Sonus100Schema.create(db);
        return;

      case 51:
        // Profile Title Typography (owner-approved Schema Option A,
        // 2026-12-09): per-entity hero title styles and the fonts and PNG
        // wordmarks the listener imports. Two new, empty tables
        // (`CREATE TABLE IF NOT EXISTS`); every existing row is untouched.
        // No downgrade handler: a version 51 database opened by a version
        // 50 build is unsupported (install-device.ps1 refuses downgrades).
        // Stage 2's Moments records, which also claimed 51 on their own
        // branch, became `case 52` on chart-admin-phase3.
        await ProfileTitleTypographySchema.create(db);
        return;

      case 52:
        // Stage 2 (Moments compatibility migration), renumbered from its
        // own branch's 51 to 52 on chart-admin-phase3 (CHART-ADMIN PHASE 3,
        // owner-approved order: 51 Expression baseline, 52 Stage 2, 53
        // chart correction effects). Where each Moments
        // rule started, and the words each published story was first told
        // with. Two new, empty tables; every existing row is untouched.
        // Starts are mirrored from preferences on the next Moments load;
        // a story's words are kept when it is next shown.
        await MomentRecordsSchema.create(db);

      case 53:
        // CHART-ADMIN PHASE 2 design, taken in by CHART-ADMIN PHASE 3:
        // correction effects, their marks and the audit standings, three new, empty tables, and
        // chart_corrections.received_at_utc (null for every existing entry,
        // which arrived when it was made). No existing row is rewritten.
        // No downgrade handler: a version 53 database opened by an older
        // build is unsupported (install-device.ps1 refuses downgrades).
        await ChartCorrectionEffectsSchema.create(db);
        return;

      case 54:
        // Sonus App Update 1.6 (Intelligence, Playlists & Records): Living
        // Playlist definitions, hand exclusions, vinyl sleeve presentations,
        // the published chart forecast editions and Sonus Base's published
        // Moments. Six new, empty tables; every existing row and table is
        // untouched (playlists keeps its columns, so older clients'
        // playlist sync is unaffected).
        // No downgrade handler: a version 54 database opened by an older
        // build is unsupported (install-device.ps1 refuses downgrades).
        await IntelligenceSchema.create(db);
        return;

      case 55:
        // Sonus App Update 1.7 Audio Lab, F1-1: the analysis cache. One
        // new, empty, device-local table keyed by audio content; every
        // existing row and table is untouched. Never backed up or synced.
        // No downgrade handler: a version 55 database opened by an older
        // build is unsupported (install-device.ps1 refuses downgrades).
        await AudioAnalysisSchema.create(db);
        return;

      case 56:
        // Sonus App Update 1.7 Audio Lab, S1: Audio Edits and Song
        // Highlights (`audio_edits`, `song_marks`). Two new, empty tables
        // and their indexes; every existing row and table is untouched.
        // Portable in local backups, never synced. No downgrade handler: a
        // version 56 database opened by an older build is unsupported
        // (install-device.ps1 refuses downgrades).
        await StudioSchema.create(db);
        return;

      case 57:
        // Sonus 1.7 AutoLyrics, AL1: the per-song AutoLyrics status
        // (`auto_lyrics_status`). One new, empty, device-local table and
        // its index; every existing row and table is untouched. Never
        // backed up or synced. No downgrade handler: a version 57 database
        // opened by an older build is unsupported (install-device.ps1
        // refuses downgrades).
        await AutoLyricsSchema.create(db);
        return;

      case 58:
        // Sonus 1.7 D3: listening-session ending records
        // (`playback_session_endings`). One new, empty, device-local table
        // and its index; every existing row and table is untouched
        // (`playback_sessions` and its cloud payload are unchanged, and no
        // history is backfilled). Never backed up or synced. No downgrade
        // handler: a version 58 database opened by an older build is
        // unsupported (install-device.ps1 refuses downgrades).
        await PlaybackSessionEndingSchema.create(db);
        return;

      case 59:
        // Sonus 1.7 Fusion key analysis: one nullable column on the
        // device-local analysis cache (`audio_analysis.harmony_profile`).
        // Every existing row keeps its values (the new column is NULL:
        // unknown, so those recordings are analysed again when queued, by
        // the analysis version, not by this migration). Never backed up or
        // synced. No downgrade handler: a version 59 database opened by an
        // older build is unsupported (install-device.ps1 refuses
        // downgrades).
        await AudioAnalysisSchema.addHarmonyProfile(db);
        return;

      default:
        throw UnsupportedError(
          'No Sonus database migration exists for version $targetVersion.',
        );
    }
  }

  static Future<bool> _tableExists(Database db, String table) async =>
      (await db.rawQuery(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
        [table],
      )).isNotEmpty;

  static Future<void> _addColumnIfMissing(
    Database db, {
    required String table,
    required String columnName,
    required String definition,
  }) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');

    final alreadyExists = columns.any((row) => row['name'] == columnName);

    if (alreadyExists) {
      return;
    }

    await db.execute('ALTER TABLE $table ADD COLUMN $columnName $definition');
  }

  static Future<void> _backfillAlbumEditionTracks(Database db) async {
    final songs = await db.query(
      DatabaseTables.songs,
      columns: [
        'id',
        'album_edition_id',
        'disc_number',
        'track_number',
        'created_at',
        'updated_at',
      ],
      orderBy:
          'album_edition_id ASC, '
          'disc_number ASC, '
          'track_number ASC, '
          'title COLLATE NOCASE ASC, '
          'id ASC',
    );

    String? currentEditionId;
    var sortPosition = 0;

    for (final row in songs) {
      final editionId = row['album_edition_id'] as String;

      if (editionId != currentEditionId) {
        currentEditionId = editionId;
        sortPosition = 0;
      }

      await db.insert(DatabaseTables.albumEditionTracks, {
        'album_edition_id': editionId,
        'song_id': row['id'] as String,
        'disc_number': row['disc_number'] as int? ?? 1,
        'track_number': row['track_number'] as int? ?? 0,
        'sort_position': sortPosition++,
        'created_at': row['created_at'] as String,
        'updated_at': row['updated_at'] as String,
      });
    }
  }

  static Future<void> _backfillSongArtistCredits(Database db) async {
    final songs = await db.rawQuery('''
      SELECT
        s.id AS song_id,
        s.artist_id AS artist_id,
        s.featured_artists AS featured_artists,
        s.created_at AS created_at,
        s.updated_at AS updated_at,
        a.name AS artist_name,
        a.canonical_name AS artist_canonical_name
      FROM ${DatabaseTables.songs} AS s
      INNER JOIN ${DatabaseTables.artists} AS a
        ON a.id = s.artist_id
      ORDER BY s.created_at ASC, s.id ASC
    ''');

    for (final row in songs) {
      final songId = row['song_id'] as String;
      final artistId = row['artist_id'] as String;
      final artistName = row['artist_name'] as String;
      final canonicalArtistName = row['artist_canonical_name'] as String;
      final createdAt = row['created_at'] as String;
      final updatedAt = row['updated_at'] as String;

      var position = 0;

      await db.insert(DatabaseTables.songArtistCredits, {
        'id': EntityId.songArtistCredit(),
        'song_id': songId,
        'artist_id': artistId,
        'credited_name': artistName,
        'canonical_credited_name': canonicalArtistName,
        'role': 'primary',
        'position': position++,
        'created_at': createdAt,
        'updated_at': updatedAt,
      });

      final encodedFeatures = row['featured_artists'] as String? ?? '[]';

      dynamic decoded;

      try {
        decoded = jsonDecode(encodedFeatures);
      } catch (_) {
        decoded = const <dynamic>[];
      }

      if (decoded is! List) {
        continue;
      }

      final seen = <String>{canonicalArtistName};

      for (final value in decoded) {
        if (value is! String) {
          continue;
        }

        final creditedName = value.trim();

        if (creditedName.isEmpty) {
          continue;
        }

        final canonicalName = TextNormalizer.canonicalize(creditedName);

        if (canonicalName.isEmpty || !seen.add(canonicalName)) {
          continue;
        }

        final matchingArtists = await db.query(
          DatabaseTables.artists,
          columns: ['id'],
          where: 'canonical_name = ?',
          whereArgs: [canonicalName],
          limit: 2,
        );

        final linkedArtistId = matchingArtists.length == 1
            ? matchingArtists.single['id'] as String
            : null;

        await db.insert(DatabaseTables.songArtistCredits, {
          'id': EntityId.songArtistCredit(),
          'song_id': songId,
          'artist_id': linkedArtistId,
          'credited_name': creditedName,
          'canonical_credited_name': canonicalName,
          'role': 'featured',
          'position': position++,
          'created_at': createdAt,
          'updated_at': updatedAt,
        });
      }
    }
  }
}

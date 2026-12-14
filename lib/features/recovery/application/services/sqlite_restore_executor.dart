import 'dart:convert';

import 'restore_ledger_filter.dart';

import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/database/schema/chart_schema.dart';
import '../../../../core/database/schema/release_date_precision_backfill.dart';
import '../../../../core/identity/text_normalizer.dart';
import '../../../../core/lyrics/lyrics_provenance.dart';
import '../../../../core/lyrics/sqlite_lyrics_provenance_store.dart';
import '../../../library/domain/profile_title/profile_title_style.dart';
import '../../../library/domain/profile_title/typography_asset.dart';
import '../models/backup_table_coverage.dart';
import 'backup_json_codec.dart';
import 'restore_planner.dart';

enum RestorePhase {
  clearDependentTables,
  removeReplacedArtwork,
  upsertAnchors,
  removeAnchorsNotInBackup,
  insertDependentTables,
  verifyIntegrity,
}

class RestoreIntegrityFailure implements Exception {
  const RestoreIntegrityFailure(this.message);

  final String message;

  @override
  String toString() => 'RestoreIntegrityFailure: $message';
}

/// Replaces local portable data with a decoded backup.
///
/// Must run inside a single transaction supplied by the caller; any
/// exception rolls every change back.
///
/// * Anchor tables (artwork, artists, albums, editions, songs) are updated
///   in place by primary key, so device-local rows that depend on a
///   surviving song (audio bindings, import reviews) are never cascaded
///   away.
/// * Dependent portable tables are cleared and reinserted verbatim, which
///   preserves every identity and value.
/// * Device-local and sync tables are never written, except removing the
///   audio bindings of songs that are not in the backup (required by the
///   RESTRICT foreign key), and moving the chart history origin to the
///   restore.
class SqliteRestoreExecutor {
  const SqliteRestoreExecutor({this.afterPhase});

  /// Test seam invoked after each phase, inside the transaction.
  final Future<void> Function(RestorePhase phase)? afterPhase;

  /// Parents first.
  static const anchorTables = [
    DatabaseTables.artworkAssets,
    DatabaseTables.artists,
    DatabaseTables.albums,
    DatabaseTables.albumEditions,
    DatabaseTables.songs,
  ];

  /// Parents first; deletion runs in reverse.
  static const dependentTables = [
    DatabaseTables.metadataFieldStates,
    DatabaseTables.albumEditionTracks,
    DatabaseTables.songArtistCredits,
    DatabaseTables.trackLyrics,
    DatabaseTables.playbackSessions,
    DatabaseTables.playbackListeningSegments,
    DatabaseTables.qualifiedPlays,
    DatabaseTables.chartSnapshots,
    DatabaseTables.chartEntries,
    DatabaseTables.chartMomentEvents,
    DatabaseTables.playlists,
    DatabaseTables.playlistItems,
  ];

  /// Portable tables older backups may lack. Restored like dependent tables
  /// when the backup has them; otherwise their local rows are untouched.
  static const optionalTables = [
    DatabaseTables.albumReleaseClassifications,
    DatabaseTables.artistProjectAssignments,
    DatabaseTables.artworkCrops,
    // Disc names (database version 45); a backup made before has none.
    DatabaseTables.albumEditionDiscLabels,
    // Singles' presentations (database version 47).
    DatabaseTables.songSinglePresentations,
    // Published new-release debut stories (database version 48).
    DatabaseTables.newReleaseDebutPublications,
    // The Sonus Cover Archive's issues (database version 49).
    DatabaseTables.magazineCoverIssues,
    // The Sonus 100's recorded weeks and the chart correction ledger
    // (database version 50), parents first.
    DatabaseTables.sonus100WeekSnapshots,
    DatabaseTables.sonus100WeekEntries,
    DatabaseTables.chartCorrections,
    DatabaseTables.chartCorrectionPlays,
    // Moments starting points and published wording (database version
    // 52, Stage 2; 51 on its own branch).
    DatabaseTables.momentRuleStarts,
    DatabaseTables.momentStoryWordings,
    // CHART-ADMIN PHASE 2 (database version 53), after the
    // ledger they belong to.
    DatabaseTables.chartCorrectionEffects,
    DatabaseTables.chartCorrectionEffectMarks,
    DatabaseTables.chartAuditStandings,
    // Sonus App Update 1.6 (database version 54), parents first.
    DatabaseTables.livingPlaylists,
    DatabaseTables.playlistExclusions,
    DatabaseTables.playlistPresentations,
    DatabaseTables.chartForecastSnapshots,
    DatabaseTables.chartForecastEntries,
    DatabaseTables.editorialPosts,
    // Sonus App Update 1.7 Audio Lab, S1 (database version 56): Audio
    // Edits and Song Highlights, after the songs they belong to.
    DatabaseTables.audioEdits,
    DatabaseTables.songMarks,
  ];

  /// Profile Title Typography (database version 51), optional and merged
  /// rather than replaced ([_restoreTypography]): imported fonts and
  /// wordmarks are joined by content with this device's own (never
  /// deleted, never duplicated); the backup's title styles replace this
  /// device's, for the entities that exist after the restore. A backup
  /// without these tables leaves both as they are.
  static const typographyTables = [
    DatabaseTables.typographyAssets,
    DatabaseTables.entityTitleStyles,
  ];

  /// Optional tables cleared when the backup lacks them: corrections made
  /// here apply to this device's plays, and a backup made before the
  /// ledger existed restores plays that no correction has touched.
  ///
  /// Published wording is about the Moments it tells; a backup made before
  /// it was kept replaces those Moments, so this device's words go too and
  /// each restored story keeps its words from when it is next shown.
  /// Starting points are not cleared: they mirror this device's own
  /// preferences, which a restore never touches.
  static const clearedWhenAbsentTables = [
    DatabaseTables.chartCorrections,
    DatabaseTables.chartCorrectionPlays,
    DatabaseTables.momentStoryWordings,
    // CHART-ADMIN PHASE 2 (v53): effects and marks are worked out
    // again from the restored ledger; standings belong to its entries.
    DatabaseTables.chartCorrectionEffects,
    DatabaseTables.chartCorrectionEffectMarks,
    DatabaseTables.chartAuditStandings,
  ];

  Future<void> apply({
    required Transaction transaction,
    required DecodedBackup backup,
    required Map<String, String> artworkPaths,
  }) async {
    _assertCoverage();

    // App Update 1.2: what this device deleted or merged stays gone.
    final ledgerFilter = await RestoreLedgerFilter.load(transaction);
    final filtered = ledgerFilter.apply(
      _withLaterColumns(backup.payload.tables),
    );
    final (:tables, :droppedLyricsRows) = _withoutDeviceLocalLyrics(
      filtered.tables,
    );
    final expectedCounts = {
      for (final MapEntry(:key, :value) in backup.manifest.rowCounts.entries)
        if (!typographyTables.contains(key))
          key: value - (filtered.removed[key] ?? 0),
    };
    if (droppedLyricsRows > 0) {
      expectedCounts[DatabaseTables.trackLyrics] =
          (expectedCounts[DatabaseTables.trackLyrics] ?? 0) - droppedLyricsRows;
    }
    final keys = <String, List<String>>{
      for (final coverage in BackupCoverageContract.portableTables)
        coverage.table: await RestorePlanner.primaryKeyColumns(
          transaction,
          coverage.table,
        ),
    };

    final artworkRows = [
      for (final row in tables[DatabaseTables.artworkAssets]!)
        _remapArtwork(row, artworkPaths),
    ];

    final restoredOptional = [
      for (final table in optionalTables)
        if (tables.containsKey(table)) table,
    ];

    // App Update 1.3: the listener's lyrics edits made here survive a
    // restore unless the backup holds a more recent edit of the same text.
    // Sonus 1.7 (O5): so does text generated here, where the backup has no
    // text of that kind (generated text ranks lowest).
    final lyricsToKeep = await _localLyricsToKeep(transaction);

    // 1. Dependent tables reference anchors; clear them children first.
    for (final table in [...dependentTables, ...restoredOptional].reversed) {
      await transaction.delete(table);
    }
    for (final table in clearedWhenAbsentTables.reversed) {
      if (!restoredOptional.contains(table)) {
        await transaction.delete(table);
      }
    }
    await afterPhase?.call(RestorePhase.clearDependentTables);

    // 2. Artwork not in the backup. References become NULL and are
    // rewritten by step 3; removing first also frees unique paths.
    await _deleteMissing(
      transaction,
      DatabaseTables.artworkAssets,
      keys[DatabaseTables.artworkAssets]!,
      artworkRows,
    );
    await afterPhase?.call(RestorePhase.removeReplacedArtwork);

    // 3. Update or insert anchors, parents first.
    for (final table in anchorTables) {
      final rows = table == DatabaseTables.artworkAssets
          ? artworkRows
          : tables[table]!;

      for (final row in rows) {
        await _updateOrInsert(transaction, table, keys[table]!, row);
      }
    }
    await afterPhase?.call(RestorePhase.upsertAnchors);

    // 4. Anchors not in the backup, children first. Audio bindings of
    // departing songs must go first because of ON DELETE RESTRICT.
    final departingSongs = await _missingKeys(
      transaction,
      DatabaseTables.songs,
      keys[DatabaseTables.songs]!,
      tables[DatabaseTables.songs]!,
    );

    for (final songKey in departingSongs) {
      await transaction.delete(
        DatabaseTables.mediaFileBindings,
        where: 'song_id = ?',
        whereArgs: [songKey.single],
      );
    }

    for (final table in anchorTables.reversed) {
      if (table == DatabaseTables.artworkAssets) continue;

      await _deleteMissing(transaction, table, keys[table]!, tables[table]!);
    }
    await afterPhase?.call(RestorePhase.removeAnchorsNotInBackup);

    // 5. Dependent rows, verbatim, parents first.
    for (final table in [...dependentTables, ...restoredOptional]) {
      final batch = transaction.batch();

      for (final row in tables[table]!) {
        batch.insert(table, row, conflictAlgorithm: ConflictAlgorithm.abort);
      }

      await batch.commit(noResult: true);
    }
    await _restoreTypography(transaction, tables);
    final keptLyricsRows = await _keepLocalLyrics(transaction, lyricsToKeep);
    expectedCounts[DatabaseTables.trackLyrics] =
        (expectedCounts[DatabaseTables.trackLyrics] ?? 0) + keptLyricsRows;
    await afterPhase?.call(RestorePhase.insertDependentTables);

    // Dates restored from a backup made before their precision was
    // recorded are marked year-only where their provenance shows it.
    await ReleaseDatePrecisionBackfill.run(transaction);

    // App Update 1.2 (REF-19): the chart history now continues from the
    // backup, so weeks this device finalizes for time before the restore
    // are built from restored plays and never count as original.
    await ChartSchema.resetChartHistoryOrigin(transaction, DateTime.now());

    // 6. Verify before the transaction may commit.
    await _verify(transaction, expectedCounts, artworkRows);
    await afterPhase?.call(RestorePhase.verifyIntegrity);
  }

  /// The backup's lyrics without device-local text
  /// ([LyricsRows.isDeviceLocal]): a backup made by an earlier build may
  /// hold generated text, which is never restored (Sonus 1.7, O5). A row
  /// with nothing else is left out and counted.
  static ({
    Map<String, List<Map<String, Object?>>> tables,
    int droppedLyricsRows,
  })
  _withoutDeviceLocalLyrics(Map<String, List<Map<String, Object?>>> tables) {
    final rows = tables[DatabaseTables.trackLyrics];
    if (rows == null || !rows.any(LyricsRows.hasDeviceLocal)) {
      return (tables: tables, droppedLyricsRows: 0);
    }
    final kept = [
      for (final row in rows)
        if (!LyricsRows.hasDeviceLocal(row)) row else ?LyricsRows.portable(row),
    ];
    return (
      tables: {...tables, DatabaseTables.trackLyrics: kept},
      droppedLyricsRows: rows.length - kept.length,
    );
  }

  static Future<List<Map<String, Object?>>> _localLyricsToKeep(
    Transaction transaction,
  ) async => [
    for (final row in await transaction.query(
      DatabaseTables.trackLyrics,
      where:
          'plain_user_edited_at IS NOT NULL OR '
          'synced_user_edited_at IS NOT NULL OR '
          'offset_user_edited_at IS NOT NULL OR '
          'plain_source = ? OR synced_source = ?',
      whereArgs: [LyricsSource.generated.name, LyricsSource.generated.name],
    ))
      {...row},
  ];

  /// Puts each local listener edit, and each text generated here, back
  /// over the restored row, text by text ([LyricsPrecedence.replaces]):
  /// an edit wins unless the backup holds a more recent one; generated
  /// text only fills a text the backup lacks. Returns how many rows it
  /// added for songs the backup has no lyrics for.
  static Future<int> _keepLocalLyrics(
    Transaction transaction,
    List<Map<String, Object?>> edits,
  ) async {
    var added = 0;
    for (final local in edits) {
      final songId = local['song_id']! as String;
      final song = await transaction.query(
        DatabaseTables.songs,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [songId],
        limit: 1,
      );
      if (song.isEmpty) continue;
      final edited = <String, Object?>{
        'created_at': local['created_at'],
        for (final kind in LyricsTextKind.values)
          if (LyricsText.fromRow(local, kind).isUserEdit ||
              LyricsRows.isGenerated(local, kind))
            for (final column in kind.columns) column: local[column],
        if (local[LyricsColumns.offsetUserEditedAt] != null) ...{
          LyricsColumns.offsetMs: local[LyricsColumns.offsetMs],
          LyricsColumns.offsetUserEditedAt:
              local[LyricsColumns.offsetUserEditedAt],
        },
      };
      final restored = await SqliteLyricsProvenanceStore.readIn(
        transaction,
        songId,
      );
      final merged = LyricsRows.merge(
        songId: songId,
        existing: restored,
        incoming: edited,
        stamp: local['updated_at']! as String,
      );
      if (merged == null) continue;
      await SqliteLyricsProvenanceStore.writeIn(
        transaction,
        merged,
        exists: restored != null,
      );
      if (restored == null) added++;
    }
    return added;
  }

  void _assertCoverage() {
    final handled = {
      ...anchorTables,
      ...dependentTables,
      ...optionalTables,
      ...typographyTables,
    };
    final portable = {
      for (final coverage in BackupCoverageContract.portableTables)
        coverage.table,
    };

    if (handled.length != portable.length || !handled.containsAll(portable)) {
      throw StateError('Restore does not cover every portable table.');
    }
  }

  /// Profile Title Typography. Assets: a backup asset whose content (and,
  /// for a wordmark, exact title) is already here is the same asset (its
  /// styles are pointed at this device's id); any other is added, even when
  /// its file did not come back (its titles then fall back to the default
  /// until it is removed or imported again). This device's assets are never
  /// removed. Styles: when the backup has them they replace this device's,
  /// keeping only those whose artist, release, edition or song exists after
  /// the restore.
  static Future<void> _restoreTypography(
    Transaction transaction,
    Map<String, List<Map<String, Object?>>> tables,
  ) async {
    final ids = <String, String>{};
    final assetRows = tables[DatabaseTables.typographyAssets];
    if (assetRows != null) {
      String contentKey(Object? kind, Object? sha, Object? title) =>
          '$kind|$sha|${title ?? ''}';
      final local = await transaction.query(DatabaseTables.typographyAssets);
      final byContent = {
        for (final row in local)
          contentKey(row['kind'], row['sha256'], row['title_snapshot']):
              row['id']! as String,
      };
      final localIds = {for (final row in local) row['id']! as String};
      for (final row in assetRows) {
        final asset = TypographyAsset.fromRow(row);
        if (asset == null) continue;
        final key = contentKey(
          asset.kind.storageName,
          asset.sha256,
          asset.titleSnapshot,
        );
        final same = byContent[key];
        if (same != null) {
          if (same != asset.id) ids[asset.id] = same;
          continue;
        }
        // An id already used here for other content: a stable new id.
        final id = localIds.contains(asset.id)
            ? 'r${asset.sha256.substring(0, 31)}${asset.kind.index}'
            : asset.id;
        if (localIds.contains(id)) continue;
        await transaction.insert(DatabaseTables.typographyAssets, {
          ...row,
          'id': id,
        }, conflictAlgorithm: ConflictAlgorithm.abort);
        byContent[key] = id;
        localIds.add(id);
        if (id != asset.id) ids[asset.id] = id;
      }
    }

    final styleRows = tables[DatabaseTables.entityTitleStyles];
    if (styleRows == null) return;
    await transaction.delete(DatabaseTables.entityTitleStyles);
    for (final row in styleRows) {
      final table = switch (row['entity_kind']) {
        'artist' => DatabaseTables.artists,
        'album' => DatabaseTables.albums,
        'album_edition' => DatabaseTables.albumEditions,
        'song' => DatabaseTables.songs,
        _ => null,
      };
      final entityId = row['entity_id'];
      if (table == null || entityId is! String) continue;
      final exists = await transaction.query(
        table,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [entityId],
        limit: 1,
      );
      if (exists.isEmpty) continue;
      var json = row['style_json'];
      if (ids.isNotEmpty && json is String) {
        try {
          final decoded = jsonDecode(json);
          if (decoded is Map<String, Object?>) {
            final style = ProfileTitleStyle.fromJson(decoded);
            final renamed = style.withAssetIds(ids);
            if (renamed != style) json = jsonEncode(renamed.toJson());
          }
        } on FormatException {
          // Kept as it is: a damaged style draws the default title.
        }
      }
      await transaction.insert(DatabaseTables.entityTitleStyles, {
        ...row,
        'style_json': json,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Map<String, Object?> _remapArtwork(
    Map<String, Object?> row,
    Map<String, String> artworkPaths,
  ) {
    final id = row['id'] as String;
    final devicePath = artworkPaths[id];

    if (devicePath == null) {
      throw RestoreIntegrityFailure('No installed file for artwork $id.');
    }

    return {
      ...row,
      'file_path': devicePath,
      'normalized_path': TextNormalizer.normalizePath(devicePath),
    };
  }

  Future<void> _updateOrInsert(
    Transaction transaction,
    String table,
    List<String> keyColumns,
    Map<String, Object?> row,
  ) async {
    final where = keyColumns.map((column) => '"$column" = ?').join(' AND ');
    final whereArgs = [for (final column in keyColumns) row[column]];
    final values = {
      for (final entry in row.entries)
        if (!keyColumns.contains(entry.key)) entry.key: entry.value,
    };

    // UPDATE never cascades on non-key columns; INSERT handles new rows.
    final updated = values.isEmpty
        ? (await transaction.query(
            table,
            where: where,
            whereArgs: whereArgs,
          )).length
        : await transaction.update(
            table,
            values,
            where: where,
            whereArgs: whereArgs,
          );

    if (updated == 0) {
      await transaction.insert(
        table,
        row,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    }
  }

  /// Rows from older backups lack columns added since. They are restored
  /// as null rather than left out: an anchor row is updated in place, and
  /// a column it does not name would otherwise keep this device's value
  /// beside the backup's (for example a release date's precision beside a
  /// different date).
  static Map<String, List<Map<String, Object?>>> _withLaterColumns(
    Map<String, List<Map<String, Object?>>> tables,
  ) => {
    for (final MapEntry(key: table, value: rows) in tables.entries)
      table: switch (BackupCoverageContract.tables
          .where((coverage) => coverage.table == table)
          .firstOrNull
          ?.columnsAddedLater) {
        final later? when later.isNotEmpty => [
          for (final row in rows)
            {
              for (final column in later)
                if (!row.containsKey(column)) column: null,
              ...row,
            },
        ],
        _ => rows,
      },
  };

  Future<List<List<Object?>>> _missingKeys(
    Transaction transaction,
    String table,
    List<String> keyColumns,
    List<Map<String, Object?>> backupRows,
  ) async {
    final wanted = {
      for (final row in backupRows) RestorePlanner.rowKey(row, keyColumns),
    };

    final local = await transaction.query(table, columns: keyColumns);

    return [
      for (final row in local)
        if (!wanted.contains(RestorePlanner.rowKey(row, keyColumns)))
          [for (final column in keyColumns) row[column]],
    ];
  }

  Future<void> _deleteMissing(
    Transaction transaction,
    String table,
    List<String> keyColumns,
    List<Map<String, Object?>> backupRows,
  ) async {
    final where = keyColumns.map((column) => '"$column" = ?').join(' AND ');

    for (final key in await _missingKeys(
      transaction,
      table,
      keyColumns,
      backupRows,
    )) {
      await transaction.delete(table, where: where, whereArgs: key);
    }
  }

  Future<void> _verify(
    Transaction transaction,
    Map<String, int> expectedCounts,
    List<Map<String, Object?>> artworkRows,
  ) async {
    for (final entry in expectedCounts.entries) {
      final rows = await transaction.rawQuery(
        'SELECT COUNT(*) AS c FROM "${entry.key}"',
      );

      if (rows.single['c'] != entry.value) {
        throw RestoreIntegrityFailure('Row count mismatch in ${entry.key}.');
      }
    }

    final foreignKeyViolations = await transaction.rawQuery(
      'PRAGMA foreign_key_check',
    );

    if (foreignKeyViolations.isNotEmpty) {
      throw const RestoreIntegrityFailure('Foreign key violations found.');
    }

    final integrity = await transaction.rawQuery('PRAGMA quick_check');

    if (integrity.length != 1 || integrity.single.values.single != 'ok') {
      throw const RestoreIntegrityFailure('SQLite integrity check failed.');
    }

    final version = await transaction.rawQuery('PRAGMA user_version');

    if (version.single['user_version'] != AppDatabase.databaseVersion) {
      throw const RestoreIntegrityFailure('Database version changed.');
    }

    for (final row in artworkRows) {
      final stored = await transaction.query(
        DatabaseTables.artworkAssets,
        columns: ['file_path'],
        where: 'id = ?',
        whereArgs: [row['id']],
      );

      if (stored.length != 1 ||
          stored.single['file_path'] != row['file_path']) {
        throw const RestoreIntegrityFailure('Artwork path remapping failed.');
      }
    }
  }
}

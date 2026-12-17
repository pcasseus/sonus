import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/schema/lyrics_provenance_schema.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/sync_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';

/// A real database written by the SN-42 release (database version 31).
final _v31Fixture = File(
  path.join('test', 'fixtures', 'recovery', 'sonus_v31.db'),
);

void main() {
  sqfliteFfiInit();

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_portable_schema_');
  });

  tearDown(() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  /// A private copy, so the committed fixture is never migrated.
  Future<String> copyOfV31(String name) async {
    final copy = path.join(root.path, name);
    await _v31Fixture.copy(copy);
    return copy;
  }

  Future<Database> openWithoutMigrating(String file) => databaseFactoryFfi
      .openDatabase(file, options: OpenDatabaseOptions(readOnly: true));

  /// Opens [file] and runs the real migrations up to [version].
  Future<Database> migrateTo(String file, int version) =>
      databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: version,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onUpgrade: (db, oldVersion, newVersion) => DatabaseMigrations.migrate(
            db,
            oldVersion: oldVersion,
            newVersion: newVersion,
          ),
        ),
      );

  Future<int> userVersion(DatabaseExecutor db) async =>
      (await db.rawQuery('PRAGMA user_version')).single['user_version']! as int;

  Future<Set<String>> tableNames(DatabaseExecutor db) async => {
    for (final row in await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%'",
    ))
      row['name']! as String,
  };

  test('only versions proven by this file are restorable', () {
    // Adding a version requires extending the migration proof below.
    expect(BackupCompatibility.restorableDatabaseVersions, {
      31,
      32,
      33,
      34,
      35,
      36,
      37,
      38,
      39,
      40,
      41,
      42,
      43,
      44,
      45,
      46,
      47,
      48,
      49,
      50,
      51,
      52,
      // Chart Administration Phase 3: correction effects.
      53,
      // App Update 1.6: six optional tables (Living Playlists, sleeves,
      // exclusions, forecasts, Sonus Base posts), proven below.
      54,
      // App Update 1.7 F1-1: the device-local analysis cache only.
      55,
      // App Update 1.7 S1: two optional tables (Audio Edits, Song
      // Highlights), proven below.
      56,
      // Sonus 1.7 AutoLyrics AL1: the device-local AutoLyrics status only.
      57,
      // Sonus 1.7 D3: the device-local listening-session endings only.
      58,
      // Sonus 1.7 Fusion key analysis: a column of the device-local
      // analysis cache only.
      59,
    });
    expect(AppDatabase.databaseVersion, 59);
  });

  test('the fixture is a real version 31 database', () async {
    final db = await openWithoutMigrating(await copyOfV31('v31.db'));

    try {
      expect(await userVersion(db), 31);
      final tables = await tableNames(db);
      expect(tables, contains(SyncSchema.artistDependencyJournalTable));
      expect(tables, isNot(contains(SyncSchema.inboundDeferredRecordsTable)));
      expect(tables, isNot(contains(SyncSchema.outboundConflictsTable)));
    } finally {
      await db.close();
    }
  });

  test('portable tables are identical at every supported version', () async {
    final v31 = await openWithoutMigrating(await copyOfV31('v31.db'));
    final v32 = await migrateTo(await copyOfV31('v32.db'), 32);
    final v33 = await migrateTo(await copyOfV31('v33.db'), 33);
    final v34 = await migrateTo(await copyOfV31('v34.db'), 34);
    final v35 = await migrateTo(await copyOfV31('v35.db'), 35);
    final v36 = await migrateTo(await copyOfV31('v36.db'), 36);
    final v37 = await migrateTo(await copyOfV31('v37.db'), 37);
    final v38 = await migrateTo(await copyOfV31('v38.db'), 38);
    final v39 = await migrateTo(await copyOfV31('v39.db'), 39);
    final v40 = await migrateTo(await copyOfV31('v40.db'), 40);
    final v41 = await migrateTo(await copyOfV31('v41.db'), 41);
    final v42 = await migrateTo(await copyOfV31('v42.db'), 42);
    final v43 = await migrateTo(await copyOfV31('v43.db'), 43);
    final v44 = await migrateTo(await copyOfV31('v44.db'), 44);
    final v45 = await migrateTo(await copyOfV31('v45.db'), 45);
    final v46 = await migrateTo(await copyOfV31('v46.db'), 46);
    final v47 = await migrateTo(await copyOfV31('v47.db'), 47);
    final v48 = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: await copyOfV31('v48.db'),
    );
    final fresh = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(root.path, 'fresh.db'),
    );

    try {
      final reference = await _portableSchema(await fresh.database);

      expect(await userVersion(v32), 32);
      expect(await userVersion(v33), 33);
      expect(await userVersion(v34), 34);
      expect(await userVersion(v35), 35);
      expect(await userVersion(v36), 36);
      expect(await userVersion(v37), 37);
      expect(await userVersion(v38), 38);
      expect(await userVersion(v39), 39);
      expect(await userVersion(v40), 40);
      expect(await userVersion(v41), 41);
      expect(await userVersion(v42), 42);
      expect(await userVersion(v43), 43);
      expect(await userVersion(v44), 44);
      expect(await userVersion(v45), 45);
      expect(await userVersion(v46), 46);
      expect(await userVersion(v47), 47);
      expect(await userVersion(await v48.database), 59);
      // Required tables are identical everywhere; an optional table is
      // identical wherever the version has it, apart from nullable columns
      // added later, which older backups may lack.
      void expectCompatible(Map<String, Object> schema) {
        expect(
          schema.keys,
          containsAll(BackupCoverageContract.requiredPortableTableNames),
        );
        expect(
          {for (final t in schema.keys) t: _withoutLaterColumns(t, schema[t]!)},
          {
            for (final t in schema.keys)
              t: _withoutLaterColumns(t, reference[t]!),
          },
        );
      }

      expectCompatible(await _portableSchema(v31));
      expectCompatible(await _portableSchema(v32));
      expectCompatible(await _portableSchema(v33));
      expectCompatible(await _portableSchema(v34));
      expectCompatible(await _portableSchema(v35));
      expectCompatible(await _portableSchema(v36));
      expectCompatible(await _portableSchema(v37));
      expectCompatible(await _portableSchema(v38));
      expectCompatible(await _portableSchema(v39));
      expectCompatible(await _portableSchema(v40));
      // 42, 43 and 44 only changed device-local tables, 45 added the
      // optional disc names table, 46 the nullable chart provenance column
      // 47 the optional Single presentations table and 48 the nullable
      // lyrics provenance columns: the older ones are compatible, and the
      // current version is identical.
      expectCompatible(await _portableSchema(v41));
      expectCompatible(await _portableSchema(v42));
      expectCompatible(await _portableSchema(v43));
      expectCompatible(await _portableSchema(v44));
      expectCompatible(await _portableSchema(v45));
      expectCompatible(await _portableSchema(v46));
      expectCompatible(await _portableSchema(v47));
      expect(await _portableSchema(await v48.database), reference);
    } finally {
      await v31.close();
      await v32.close();
      await v33.close();
      await v34.close();
      await v35.close();
      await v36.close();
      await v37.close();
      await v38.close();
      await v39.close();
      await v40.close();
      await v41.close();
      await v42.close();
      await v43.close();
      await v44.close();
      await v45.close();
      await v46.close();
      await v47.close();
      await v48.close();
      await fresh.close();
    }
  });

  test('migrating version 31 keeps every row and adds empty ledgers', () async {
    final file = await copyOfV31('upgrade.db');

    final before = await openWithoutMigrating(file);
    final Map<String, List<Map<String, Object?>>> rowsBefore;
    try {
      rowsBefore = await _allRows(before);
    } finally {
      await before.close();
    }

    final upgraded = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: file,
    );

    try {
      final db = await upgraded.database;
      final rowsAfter = await _allRows(db);

      expect(await userVersion(db), 59);
      expect(rowsAfter[DatabaseTables.albumEditionDiscLabels], isEmpty);
      // Migration 47 adds the Single presentations table, empty.
      expect(rowsAfter[DatabaseTables.songSinglePresentations], isEmpty);
      // Migration 48 adds the new-release publications table, empty.
      expect(rowsAfter[DatabaseTables.newReleaseDebutPublications], isEmpty);
      // Migration 49 adds the Sonus Cover Archive, empty and not begun.
      expect(rowsAfter[DatabaseTables.magazineCoverIssues], isEmpty);
      expect(rowsAfter[DatabaseTables.magazineCoverArchiveState], isEmpty);
      // Migration 50 adds the Sonus 100's history and the correction
      // ledger, empty and not begun.
      for (final table in [
        DatabaseTables.sonus100WeekSnapshots,
        DatabaseTables.sonus100WeekEntries,
        DatabaseTables.sonus100HistoryState,
        DatabaseTables.chartCorrections,
        DatabaseTables.chartCorrectionPlays,
        // Migration 51 adds Profile Title Typography, empty.
        DatabaseTables.typographyAssets,
        DatabaseTables.entityTitleStyles,
        // Migration 52 (Stage 2) adds the Moments starts and published
        // wording, empty.
        DatabaseTables.momentRuleStarts,
        DatabaseTables.momentStoryWordings,
        // Migration 53 (proposed) adds the correction effects, empty.
        DatabaseTables.chartCorrectionEffects,
        DatabaseTables.chartCorrectionEffectMarks,
        DatabaseTables.chartAuditStandings,
        // Migration 54 (App Update 1.6) adds intelligence, empty.
        DatabaseTables.livingPlaylists,
        DatabaseTables.playlistExclusions,
        DatabaseTables.playlistPresentations,
        DatabaseTables.chartForecastSnapshots,
        DatabaseTables.chartForecastEntries,
        DatabaseTables.editorialPosts,
        // Migration 55 (App Update 1.7 F1-1) adds the analysis cache, empty.
        DatabaseTables.audioAnalysis,
        // Migration 56 (App Update 1.7 S1) adds Audio Edits and Song
        // Highlights, empty.
        DatabaseTables.audioEdits,
        DatabaseTables.songMarks,
        // Migration 57 (Sonus 1.7 AutoLyrics AL1) adds the AutoLyrics
        // status, empty.
        DatabaseTables.autoLyricsStatus,
        // Migration 58 (Sonus 1.7 D3) adds the listening-session endings,
        // empty.
        DatabaseTables.playbackSessionEndings,
      ]) {
        expect(rowsAfter[table], isEmpty, reason: table);
      }
      // Migration 48 keeps every lyrics text and records no provenance.
      for (final row in rowsAfter[DatabaseTables.trackLyrics]!) {
        for (final column in LyricsProvenanceSchema.columnNames) {
          expect(row[column], isNull, reason: column);
        }
      }
      rowsAfter[DatabaseTables.trackLyrics] = [
        for (final row in rowsAfter[DatabaseTables.trackLyrics]!)
          {...row}..removeWhere(
            (key, _) => LyricsProvenanceSchema.columnNames.contains(key),
          ),
      ];
      // Migration 46 starts the chart history at the upgrade, and leaves
      // every stored week's provenance unknown.
      expect(rowsAfter[DatabaseTables.chartHistoryOrigin], hasLength(1));
      for (final row in rowsAfter[DatabaseTables.chartSnapshots]!) {
        expect(row['provenance'], isNull);
      }
      rowsAfter[DatabaseTables.chartSnapshots] = [
        for (final row in rowsAfter[DatabaseTables.chartSnapshots]!)
          {...row}..remove('provenance'),
      ];
      expect(rowsAfter[DatabaseTables.libraryDeletionLedger], isEmpty);
      expect(rowsAfter[DatabaseTables.deletedAudioSignatures], isEmpty);
      expect(rowsAfter[DatabaseTables.libraryDeletionJournal], isEmpty);
      expect(
        rowsAfter[DatabaseTables.artworkCrops],
        isEmpty,
        reason: 'migration 35 must not invent crops',
      );
      expect(
        rowsAfter[DatabaseTables.albumReleaseClassifications],
        isEmpty,
        reason: 'migration 34 must not classify anything by itself',
      );
      expect(rowsAfter[DatabaseTables.artistProjectAssignments], isEmpty);
      expect(
        rowsAfter[SyncSchema.inboundDeferredRecordsTable],
        isEmpty,
        reason: 'migration 32 must not invent replay obligations',
      );
      expect(rowsAfter[SyncSchema.outboundConflictsTable], isEmpty);
      expect(
        rowsAfter[DatabaseTables.cloudArchiveState],
        isEmpty,
        reason: 'migration 37 must not claim any archive agreement',
      );
      rowsAfter
        ..remove(DatabaseTables.cloudArchiveState)
        ..remove(SyncSchema.inboundDeferredRecordsTable)
        ..remove(SyncSchema.outboundConflictsTable)
        ..remove(DatabaseTables.albumReleaseClassifications)
        ..remove(DatabaseTables.artistProjectAssignments)
        ..remove(DatabaseTables.artworkCrops)
        ..remove(DatabaseTables.albumEditionDiscLabels)
        ..remove(DatabaseTables.songSinglePresentations)
        ..remove(DatabaseTables.newReleaseDebutPublications)
        ..remove(DatabaseTables.magazineCoverIssues)
        ..remove(DatabaseTables.magazineCoverArchiveState)
        ..remove(DatabaseTables.sonus100WeekSnapshots)
        ..remove(DatabaseTables.sonus100WeekEntries)
        ..remove(DatabaseTables.sonus100HistoryState)
        ..remove(DatabaseTables.chartCorrections)
        ..remove(DatabaseTables.chartCorrectionPlays)
        ..remove(DatabaseTables.typographyAssets)
        ..remove(DatabaseTables.entityTitleStyles)
        ..remove(DatabaseTables.momentRuleStarts)
        ..remove(DatabaseTables.momentStoryWordings)
        ..remove(DatabaseTables.chartCorrectionEffects)
        ..remove(DatabaseTables.chartCorrectionEffectMarks)
        ..remove(DatabaseTables.chartAuditStandings)
        ..remove(DatabaseTables.livingPlaylists)
        ..remove(DatabaseTables.playlistExclusions)
        ..remove(DatabaseTables.playlistPresentations)
        ..remove(DatabaseTables.chartForecastSnapshots)
        ..remove(DatabaseTables.chartForecastEntries)
        ..remove(DatabaseTables.editorialPosts)
        ..remove(DatabaseTables.audioAnalysis)
        ..remove(DatabaseTables.audioEdits)
        ..remove(DatabaseTables.songMarks)
        ..remove(DatabaseTables.autoLyricsStatus)
        ..remove(DatabaseTables.playbackSessionEndings)
        ..remove(DatabaseTables.chartHistoryOrigin)
        ..remove(DatabaseTables.libraryDeletionLedger)
        ..remove(DatabaseTables.libraryDeletionJournal)
        ..remove(DatabaseTables.deletedAudioSignatures);
      // Migration 43 adds each binding's audio identity; no file has been
      // read yet, so all three stay null.
      for (final row in rowsAfter[DatabaseTables.mediaFileBindings]!) {
        expect(row['audio_signature'], isNull);
        expect(row['audio_full_hash'], isNull);
        expect(row['signature_version'], isNull);
        expect(row['tag_fingerprint'], isNull);
      }
      rowsAfter[DatabaseTables.mediaFileBindings] = [
        for (final row in rowsAfter[DatabaseTables.mediaFileBindings]!)
          {...row}
            ..remove('audio_signature')
            ..remove('audio_full_hash')
            ..remove('signature_version')
            ..remove('tag_fingerprint'),
      ];
      // Migration 39 adds each edition's date precision; the fixture's
      // editions have no date, so it stays null.
      rowsAfter[DatabaseTables.albumEditions] = [
        for (final row in rowsAfter[DatabaseTables.albumEditions]!)
          {...row}..remove('release_date_precision'),
      ];
      expect(
        rowsAfter[DatabaseTables.albumEditions]!.length,
        rowsBefore[DatabaseTables.albumEditions]!.length,
      );
      expect(rowsAfter, rowsBefore);

      // The fixture carries real library, ownership, and sync rows.
      expect(rowsBefore[DatabaseTables.songs], hasLength(2));
      expect(rowsBefore[DatabaseTables.localAccountBinding], hasLength(1));
      expect(rowsBefore[SyncSchema.cloudRevisionBaselinesTable], hasLength(1));
      expect(rowsBefore[DatabaseTables.mediaFileBindings], hasLength(1));

      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok',
      );
    } finally {
      await upgraded.close();
    }
  });
}

/// [table]'s schema without the columns added after older backups were
/// made. Those columns are nullable, so `kind` (nullable since 38, always
/// set in older rows) is compared by name and type only.
Object _withoutLaterColumns(String table, Object schema) {
  final later = BackupCoverageContract.tables
      .firstWhere((coverage) => coverage.table == table)
      .columnsAddedLater;
  if (later.isEmpty) return schema;
  final map = schema as Map<String, Object>;
  return {
    ...map,
    'columns': [
      for (final column in map['columns']! as List<Map<String, Object?>>)
        if (!later.contains(column['name']))
          {'name': column['name'], 'type': column['type'], 'pk': column['pk']},
    ],
  };
}

/// Columns, foreign keys, and indexes of every portable table.
Future<Map<String, Object>> _portableSchema(DatabaseExecutor db) async {
  final schema = <String, Object>{};

  for (final coverage in BackupCoverageContract.portableTables) {
    // Table names come from the backup coverage contract.
    final table = coverage.table;
    final columns = await db.rawQuery('PRAGMA table_info("$table")');

    // Optional portable tables may predate this version.
    if (columns.isEmpty && !coverage.requiredInEveryBackup) continue;

    final indexes = <Object>[];

    for (final index in await db.rawQuery('PRAGMA index_list("$table")')) {
      indexes.add({
        'name': index['name'],
        'unique': index['unique'],
        'origin': index['origin'],
        'partial': index['partial'],
        'columns': await db.rawQuery('PRAGMA index_info("${index['name']}")'),
      });
    }

    indexes.sort((a, b) => '$a'.compareTo('$b'));

    schema[table] = {
      'columns': columns,
      'foreignKeys': await db.rawQuery('PRAGMA foreign_key_list("$table")'),
      'indexes': indexes,
    };
  }

  return schema;
}

Future<Map<String, List<Map<String, Object?>>>> _allRows(
  DatabaseExecutor db,
) async {
  final tables = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );

  return {
    for (final row in tables)
      row['name']! as String: await db.rawQuery(
        'SELECT * FROM "${row['name']}" ORDER BY rowid',
      ),
  };
}

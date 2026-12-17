// App Update 1.7 Audio Lab, S1, local schema v56: Audio Edits
// (`audio_edits`) and Song Highlights (`song_marks`). Disposable in-memory
// and temporary databases only.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/studio_schema.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_deletion_ledger.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_fingerprint_service.dart';
import 'package:sonus_next/features/recovery/application/services/restore_ledger_filter.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';
import 'package:sonus_next/features/settings/domain/models/settings_data_coverage.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

import '../../support/recovery_fixtures.dart';

const _edits = DatabaseTables.audioEdits;
const _marks = DatabaseTables.songMarks;
const _tables = [_edits, _marks];
const _stamp = '2026-12-14T09:00:00.000Z';

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await db.execute('PRAGMA foreign_keys = ON');
  return db;
}

/// The v56 objects' definitions, whitespace folded.
Future<List<String>> _schema(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    "SELECT type, name, sql FROM sqlite_master "
    "WHERE tbl_name IN (?, ?) AND sql IS NOT NULL ORDER BY name",
    _tables,
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

Map<String, Object?> _edit(
  String id, {
  String song = 'song-one',
  Map<String, Object?> extra = const {},
}) => {
  'id': id,
  'song_id': song,
  'name': 'Radio cut',
  'start_ms': 1200,
  'end_ms': 181000,
  'fade_in_ms': 500,
  'fade_out_ms': 3000,
  'fade_in_curve': 'linear',
  'fade_out_curve': 'equalPower',
  'gain_db': -1.5,
  'source_signature': 'v1:5000:aaa',
  'is_default': 0,
  'created_at': _stamp,
  'updated_at': _stamp,
  ...extra,
};

Map<String, Object?> _mark(
  String id, {
  String song = 'song-one',
  Map<String, Object?> extra = const {},
}) => {
  'id': id,
  'song_id': song,
  'start_ms': 62000,
  'end_ms': 90500,
  'title': 'The bridge',
  'note': 'Goosebumps',
  'is_preferred_preview': 0,
  'created_at': _stamp,
  'updated_at': _stamp,
  ...extra,
};

/// Drops what versions after [version] added, so a current database looks
/// like an older one.
Future<void> _rollBackTo(Database db, int version) async {
  // Version 58 (Sonus 1.7 D3).
  await db.execute('DROP TABLE ${DatabaseTables.playbackSessionEndings}');
  // Version 57 (Sonus 1.7 AutoLyrics AL1).
  await db.execute('DROP TABLE ${DatabaseTables.autoLyricsStatus}');
  for (final table in _tables) {
    await db.execute('DROP TABLE $table');
  }
  if (version < 55) {
    await db.execute('DROP TABLE ${DatabaseTables.audioAnalysis}');
  }
  await db.execute('PRAGMA user_version = $version');
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('a fresh version 56 database has both tables and their indexes, '
      'empty', () async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      final db = await app.database;
      expect(AppDatabase.databaseVersion, 59);
      expect(
        (await db.rawQuery('PRAGMA user_version')).single['user_version'],
        59,
      );
      for (final table in _tables) {
        expect(await db.query(table), isEmpty, reason: table);
      }
      expect(
        await _schema(db),
        hasLength(6),
        reason: 'two tables, two song indexes, two one-per-song indexes',
      );
    } finally {
      await app.close();
    }
  });

  test('55 to 56 adds exactly what a fresh install has, and running it '
      'again changes nothing', () async {
    final upgraded = await _open();
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      await DatabaseMigrations.migrate(
        upgraded,
        oldVersion: 55,
        newVersion: 56,
      );
      expect(await _schema(upgraded), await _schema(await app.database));
      await StudioSchema.create(upgraded);
      expect(await _schema(upgraded), await _schema(await app.database));
    } finally {
      await upgraded.close();
      await app.close();
    }
  });

  for (final from in [54, 55]) {
    test('upgrading a populated version $from database keeps every existing '
        'row and table identical and adds the new tables empty', () async {
      final dir = await Directory.systemTemp.createTemp('sonus_s1_');
      final file = path.join(dir.path, 'v$from.db');
      try {
        final seeded = AppDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: file,
        );
        final db = await seeded.database;
        await seedConnectedLibrary(db, key: 'one');
        await seedMediaBinding(db, key: 'one');
        await _rollBackTo(db, from);
        final before = await snapshotDatabase(db);
        expect(before[DatabaseTables.songs], isNotEmpty);
        expect(before[DatabaseTables.playbackSessions], isNotEmpty);
        await seeded.close();

        final upgraded = AppDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: file,
        );
        try {
          final udb = await upgraded.database;
          expect(
            (await udb.rawQuery('PRAGMA user_version')).single['user_version'],
            59,
          );
          final after = await snapshotDatabase(udb);
          for (final table in _tables) {
            expect(after.remove(table), isEmpty, reason: table);
          }
          if (from < 55) {
            expect(after.remove(DatabaseTables.audioAnalysis), isEmpty);
          }
          expect(after.remove(DatabaseTables.autoLyricsStatus), isEmpty);
          expect(after.remove(DatabaseTables.playbackSessionEndings), isEmpty);
          expect(after, before);
          final fresh = AppDatabase(
            databaseFactory: databaseFactoryFfi,
            databasePath: inMemoryDatabasePath,
          );
          try {
            expect(await _schema(udb), await _schema(await fresh.database));
          } finally {
            await fresh.close();
          }
        } finally {
          await upgraded.close();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });
  }

  group('constraints', () {
    late Database db;

    setUp(() async {
      // The v56 tables on a minimal songs table this group owns.
      db = await _open();
      await db.execute(
        'CREATE TABLE ${DatabaseTables.songs} (id TEXT PRIMARY KEY NOT NULL)',
      );
      await db.insert(DatabaseTables.songs, {'id': 'song-one'});
      await db.insert(DatabaseTables.songs, {'id': 'song-two'});
      await StudioSchema.create(db);
    });

    tearDown(() => db.close());

    Future<void> refused(String table, Map<String, Object?> row) =>
        expectLater(db.insert(table, row), throwsA(isA<DatabaseException>()));

    test('well-formed rows are accepted, with the plan\'s defaults', () async {
      await db.insert(_edits, _edit('edit_1'));
      await db.insert(_edits, {
        'id': 'edit_2',
        'song_id': 'song-one',
        'name': 'Whole song',
        'created_at': _stamp,
        'updated_at': _stamp,
      });
      await db.insert(_marks, _mark('mark_1'));
      await db.insert(_marks, {
        'id': 'mark_2',
        'song_id': 'song-one',
        'start_ms': 0,
        'created_at': _stamp,
        'updated_at': _stamp,
      });
      final defaults = (await db.query(
        _edits,
        where: 'id = ?',
        whereArgs: ['edit_2'],
      )).single;
      expect(defaults['start_ms'], 0);
      expect(defaults['end_ms'], isNull);
      expect(defaults['fade_in_ms'], 0);
      expect(defaults['fade_out_ms'], 0);
      expect(defaults['gain_db'], 0);
      expect(defaults['is_default'], 0);
      final point = (await db.query(
        _marks,
        where: 'id = ?',
        whereArgs: ['mark_2'],
      )).single;
      expect(point['end_ms'], isNull, reason: 'a point marker');
      expect(point['is_preferred_preview'], 0);
    });

    test('an end that is not after the start', () async {
      await refused(_edits, _edit('e', extra: {'end_ms': 1200}));
      await refused(_edits, _edit('e', extra: {'end_ms': 100}));
      await refused(_marks, _mark('m', extra: {'end_ms': 62000}));
    });

    test('negative times, unknown curves, empty names and odd flags', () async {
      await refused(_edits, _edit('e', extra: {'start_ms': -1}));
      await refused(_edits, _edit('e', extra: {'fade_in_ms': -1}));
      await refused(_edits, _edit('e', extra: {'fade_out_curve': 'cosine'}));
      await refused(_edits, _edit('e', extra: {'name': '  '}));
      await refused(_edits, _edit('e', extra: {'is_default': 2}));
      await refused(_edits, _edit('e', extra: {'gain_db': 40}));
      await refused(_edits, _edit('e', extra: {'source_signature': ''}));
      await refused(_marks, _mark('m', extra: {'start_ms': -5}));
      await refused(_marks, _mark('m', extra: {'is_preferred_preview': 3}));
    });

    test('every permanent curve key is accepted', () async {
      for (final (index, key) in StudioSchema.fadeCurveKeys.indexed) {
        await db.insert(
          _edits,
          _edit(
            'edit_$index',
            extra: {'fade_in_curve': key, 'fade_out_curve': key},
          ),
        );
      }
      expect(await db.query(_edits), hasLength(3));
    });

    test('a row needs an existing song, and goes with it', () async {
      await refused(_edits, _edit('e', song: 'missing'));
      await refused(_marks, _mark('m', song: 'missing'));
      await db.insert(_edits, _edit('edit_1'));
      await db.insert(_marks, _mark('mark_1'));
      await db.insert(_edits, _edit('edit_2', song: 'song-two'));
      await db.delete(
        DatabaseTables.songs,
        where: 'id = ?',
        whereArgs: ['song-one'],
      );
      expect(await db.query(_marks), isEmpty);
      expect([for (final r in await db.query(_edits)) r['id']], ['edit_2']);
    });

    test('one live default edit and one live preferred preview per song; '
        'removed rows do not count', () async {
      await db.insert(_edits, _edit('edit_1', extra: {'is_default': 1}));
      await refused(_edits, _edit('edit_2', extra: {'is_default': 1}));
      await db.insert(
        _edits,
        _edit('edit_3', song: 'song-two', extra: {'is_default': 1}),
      );
      await db.insert(
        _edits,
        _edit('edit_4', extra: {'is_default': 1, 'deleted_at': _stamp}),
      );
      await db.insert(
        _marks,
        _mark('mark_1', extra: {'is_preferred_preview': 1}),
      );
      await refused(
        _marks,
        _mark('mark_2', extra: {'is_preferred_preview': 1}),
      );
      await db.insert(
        _marks,
        _mark(
          'mark_3',
          extra: {'is_preferred_preview': 1, 'deleted_at': _stamp},
        ),
      );
    });
  });

  group('backup, restore and sync', () {
    test('both tables are portable and optional: in backups, restored when '
        'a backup has them, kept when an older one has not, never synced', () {
      for (final table in _tables) {
        final coverage = BackupCoverageContract.tables.singleWhere(
          (entry) => entry.table == table,
        );
        expect(coverage.policy, BackupTablePolicy.portableData);
        expect(coverage.requiredInEveryBackup, isFalse);
        expect(SqliteRestoreExecutor.optionalTables, contains(table));
        expect(
          SqliteRestoreExecutor.clearedWhenAbsentTables,
          isNot(contains(table)),
        );
        expect(
          RecoveryFingerprintService.cloudRepresentedTables,
          isNot(contains(table)),
        );
        expect(
          RecoveryFingerprintService.syncStateTables,
          isNot(contains(table)),
        );
        final label = SettingsDataCoverage.backupTableLabels[table];
        expect(label, 'Song Highlights and Audio Edits');
        expect(SettingsDataCoverage.inBackups, contains(label));
        expect(SettingsDataCoverage.neverSynced, contains(label));
        expect(SettingsDataCoverage.cloudSynced, isNot(contains(label)));
      }
      // The restore lists them after the songs they belong to.
      final order = SqliteRestoreExecutor.optionalTables;
      expect(order.indexOf(_edits), greaterThan(-1));
      expect(BackupCompatibility.restorableDatabaseVersions, contains(56));
      // No cloud archive kind can carry them, and none says "moment" about
      // them (D2: Song Highlights are not Sonus Moments).
      for (final kind in CloudArchiveKind.values) {
        for (final word in ['audio_edit', 'song_mark', 'highlight']) {
          expect(kind.wireName.toLowerCase(), isNot(contains(word)));
        }
      }
      for (final name in [..._tables, StudioSchema.songMarksSongIndex]) {
        expect(name, isNot(contains('moment')));
      }
    });

    test('the sync code never mentions Audio Edits or Song Highlights', () {
      for (final file in Directory(
        'lib/features/sync',
      ).listSync(recursive: true).whereType<File>()) {
        final source = file.readAsStringSync();
        for (final word in [
          'audio_edits',
          'song_marks',
          'audioEdits',
          'songMarks',
          'Song Highlight',
          'Audio Edit',
        ]) {
          expect(source, isNot(contains(word)), reason: '${file.path}: $word');
        }
      }
    });

    test('a real backup carries both tables, and restoring it brings every '
        'row back exactly, replacing what this device had', () async {
      final dir = await Directory.systemTemp.createTemp('sonus_s1_restore_');
      final target = fileAppDatabase(dir, 'target.db');
      try {
        final contents = await verifiedFixtureContents(
          directory: dir,
          seed: (db) async {
            await seedConnectedLibrary(db, key: 'src');
            await db.insert(
              _edits,
              _edit('edit_src', song: 'song-src', extra: {'is_default': 1}),
            );
            await db.insert(
              _edits,
              _edit(
                'edit_gone',
                song: 'song-src',
                extra: {'deleted_at': _stamp},
              ),
            );
            await db.insert(
              _marks,
              _mark(
                'mark_src',
                song: 'song-src',
                extra: {'is_preferred_preview': 1},
              ),
            );
            await db.insert(
              _marks,
              _mark(
                'mark_point',
                song: 'song-src',
                extra: {'end_ms': null, 'title': null, 'note': null},
              ),
            );
          },
        );
        expect(contents.backup.manifest.rowCounts[_edits], 2);
        expect(contents.backup.manifest.rowCounts[_marks], 2);
        final backedUp = {
          for (final table in _tables)
            table: [
              for (final row in contents.backup.payload.tables[table]!)
                {...row},
            ]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}')),
        };

        final db = await target.database;
        await seedConnectedLibrary(db, key: 'local', week: 1);
        await db.insert(_edits, _edit('edit_local', song: 'song-local'));
        await db.transaction(
          (transaction) => const SqliteRestoreExecutor().apply(
            transaction: transaction,
            backup: contents.backup,
            artworkPaths: const {},
          ),
        );
        for (final table in _tables) {
          final rows = await db.query(table, orderBy: 'id');
          expect(rows, backedUp[table], reason: table);
          expect(rows, hasLength(2), reason: table);
        }
      } finally {
        await target.close();
        await dir.delete(recursive: true);
      }
    });

    test('a restore follows merges and leaves what was deleted here: rows of '
        'a merged duplicate move to the kept song (its own flags win), rows '
        'of a deleted song stay out', () async {
      final dir = await Directory.systemTemp.createTemp('sonus_s1_ledger_');
      final target = fileAppDatabase(dir, 'target.db');
      try {
        final db = await target.database;
        await seedConnectedLibrary(db, key: 'keep');
        // This device merged "dup" into "keep" and deleted "gone".
        await db.insert(DatabaseTables.libraryDeletionJournal, {
          'id': 'op_merge',
          'operation': 'duplicateMerge',
          'target_type': 'album',
          'target_id': 'album-dup',
          'summary': jsonEncode({
            'songs': {'song-dup': 'song-keep'},
            'editions': {'edition-dup': 'edition-keep'},
            'albums': {'album-dup': 'album-keep'},
            'movedPlays': 0,
          }),
          'committed_at': _stamp,
        });
        final ledger = SqliteLibraryDeletionLedger(db);
        await ledger.record(
          DeletionLedgerEntity.song,
          ['song-dup'],
          reason: DeletionLedgerReason.duplicateMerge,
          operationId: 'op_merge',
          at: DateTime.parse(_stamp),
        );
        await ledger.record(
          DeletionLedgerEntity.song,
          ['song-gone'],
          reason: DeletionLedgerReason.userDeletion,
          operationId: 'op_delete',
          at: DateTime.parse(_stamp),
        );

        final filter = await RestoreLedgerFilter.load(db);
        final result = filter.apply({
          DatabaseTables.songs: [
            {'id': 'song-keep'},
            {'id': 'song-dup'},
            {'id': 'song-gone'},
          ],
          _edits: [
            _edit('edit_dup', song: 'song-dup', extra: {'is_default': 1}),
            _edit('edit_keep', song: 'song-keep', extra: {'is_default': 1}),
            _edit('edit_gone', song: 'song-gone'),
          ],
          _marks: [
            _mark(
              'mark_dup',
              song: 'song-dup',
              extra: {'is_preferred_preview': 1},
            ),
            _mark('mark_gone', song: 'song-gone'),
          ],
        });
        final edits = {
          for (final row in result.tables[_edits]!)
            row['id']: (row['song_id'], row['is_default']),
        };
        expect(edits, {
          'edit_dup': ('song-keep', 0),
          'edit_keep': ('song-keep', 1),
        });
        final marks = {
          for (final row in result.tables[_marks]!)
            row['id']: (row['song_id'], row['is_preferred_preview']),
        };
        expect(marks, {'mark_dup': ('song-keep', 1)});
        expect(result.removed[_edits], 1);
        expect(result.removed[_marks], 1);
      } finally {
        await target.close();
        await dir.delete(recursive: true);
      }
    });
  });
}

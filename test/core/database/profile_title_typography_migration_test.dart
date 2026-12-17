// Profile Title Typography (owner-approved Schema Option A, 2026-12-09):
// version 51 adds entity_title_styles and typography_assets. A clean 50 to
// 51 upgrade of a realistic version 50 database keeps every existing row
// byte for byte (row counts and checksums of every table), a fresh install
// and an upgrade are identical, repeated startups change nothing, and the
// tables are optional portable backup tables (version 51 restorable, a
// version 50 build refuses a version 51 backup).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_migrations.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/database/schema/profile_title_typography_schema.dart';
import 'package:sonus_next/features/recovery/application/models/backup_compatibility.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';
import 'package:sonus_next/features/settings/domain/models/settings_data_coverage.dart';

/// A real database written by the SN-42 release (database version 31).
final _v31Fixture = File(
  path.join('test', 'fixtures', 'recovery', 'sonus_v31.db'),
);

const _newTables = [
  DatabaseTables.typographyAssets,
  DatabaseTables.entityTitleStyles,
];

Future<int> _userVersion(DatabaseExecutor db) async =>
    (await db.rawQuery('PRAGMA user_version')).single['user_version']! as int;

Object? _portable(Object? value) =>
    value is Uint8List ? base64Encode(value) : value;

/// Every table's row count and a checksum of its rows (order independent).
Future<Map<String, (int, String)>> _checksums(DatabaseExecutor db) async {
  final out = <String, (int, String)>{};
  for (final table in await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%' ORDER BY name",
  )) {
    final name = table['name']! as String;
    final rows = [
      for (final row in await db.query('"$name"'))
        jsonEncode({
          for (final key in row.keys.toList()..sort()) key: _portable(row[key]),
        }),
    ]..sort();
    out[name] = (
      rows.length,
      sha256.convert(utf8.encode(rows.join('\n'))).toString(),
    );
  }
  return out;
}

Future<List<String>> _schema(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    "SELECT type, name, sql FROM sqlite_master "
    "WHERE tbl_name IN ('entity_title_styles', 'typography_assets') "
    "AND sql IS NOT NULL ORDER BY name",
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql']! as String).replaceAll(RegExp(r'\s+'), ' ')}',
];

Map<String, Object?> _font({
  String id = 'font-1',
  String sha = 'a',
  String? family = 'Lettering',
}) => {
  'id': id,
  'kind': 'font',
  'file_name': '${sha.padRight(64, '0')}.ttf',
  'sha256': sha.padRight(64, '0'),
  'byte_size': 1200,
  'family_name': family,
  'full_name': 'Lettering Regular',
  'permission_confirmed_at': '2026-12-09T10:00:00.000Z',
  'created_at': '2026-12-09T10:00:00.000Z',
};

Map<String, Object?> _wordmark({
  String id = 'mark-1',
  String sha = 'b',
  String title = 'Locket',
  int? width = 800,
}) => {
  'id': id,
  'kind': 'wordmark',
  'file_name': '${sha.padRight(64, '0')}.png',
  'sha256': sha.padRight(64, '0'),
  'byte_size': 4000,
  'pixel_width': width,
  'pixel_height': 200,
  'title_snapshot': title,
  'permission_confirmed_at': '2026-12-09T10:00:00.000Z',
  'created_at': '2026-12-09T10:00:00.000Z',
};

void main() {
  sqfliteFfiInit();

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_typography_v51_');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  /// A realistic version 50 database: the real v31 release database run
  /// through the real migrations to 50, never through 51.
  Future<String> realisticV50() async {
    final file = path.join(root.path, 'v50.db');
    await _v31Fixture.copy(file);
    final db = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: 50,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onUpgrade: (db, oldVersion, newVersion) => DatabaseMigrations.migrate(
          db,
          oldVersion: oldVersion,
          newVersion: newVersion,
        ),
      ),
    );
    try {
      expect(await _userVersion(db), 50);
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE name IN "
        "('entity_title_styles', 'typography_assets')",
      );
      expect(tables, isEmpty, reason: 'a version 50 database has neither');
    } finally {
      await db.close();
    }
    return file;
  }

  test('a fresh database is version 51 with both tables empty', () async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(root.path, 'fresh.db'),
    );
    try {
      final db = await app.database;
      expect(AppDatabase.databaseVersion, 59);
      expect(await _userVersion(db), 59);
      for (final table in _newTables) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    } finally {
      await app.close();
    }
  });

  test('50 to 51 on a realistic database keeps every existing table '
      'identical (row counts and checksums), adds exactly what a fresh '
      'install has, and repeated startups change nothing', () async {
    final file = await realisticV50();

    final before = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(readOnly: true),
    );
    final Map<String, (int, String)> checksumsBefore;
    try {
      checksumsBefore = await _checksums(before);
    } finally {
      await before.close();
    }
    // The fixture really holds a library and listening history.
    expect(checksumsBefore[DatabaseTables.songs]!.$1, greaterThan(0));
    expect(checksumsBefore[DatabaseTables.qualifiedPlays]!.$1, greaterThan(0));

    final fresh = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(root.path, 'fresh.db'),
    );
    var upgraded = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: file,
    );
    try {
      final db = await upgraded.database;
      expect(await _userVersion(db), 59);
      final after = await _checksums(db);
      for (final table in [
        ..._newTables,
        // Version 52 (Stage 2): the Moments starts and wording, empty.
        DatabaseTables.momentRuleStarts,
        DatabaseTables.momentStoryWordings,
        // Version 53 (proposed): the correction effects, empty.
        DatabaseTables.chartCorrectionEffects,
        DatabaseTables.chartCorrectionEffectMarks,
        DatabaseTables.chartAuditStandings,
        // Version 54 (App Update 1.6): intelligence, empty.
        DatabaseTables.livingPlaylists,
        DatabaseTables.playlistExclusions,
        DatabaseTables.playlistPresentations,
        DatabaseTables.chartForecastSnapshots,
        DatabaseTables.chartForecastEntries,
        DatabaseTables.editorialPosts,
        // Version 55 (App Update 1.7 F1-1): the analysis cache, empty.
        DatabaseTables.audioAnalysis,
        // Version 56 (App Update 1.7 S1): Audio Edits and Song
        // Highlights, empty.
        DatabaseTables.audioEdits,
        DatabaseTables.songMarks,
        // Version 57 (Sonus 1.7 AutoLyrics AL1): the AutoLyrics status,
        // empty.
        DatabaseTables.autoLyricsStatus,
        // Version 58 (Sonus 1.7 D3): the listening-session endings, empty.
        DatabaseTables.playbackSessionEndings,
      ]) {
        expect(after.remove(table)!.$1, 0, reason: table);
      }
      expect(after, checksumsBefore);
      expect(await _schema(db), await _schema(await fresh.database));
      expect(await _schema(db), hasLength(2));

      // Typography rows, then a second and a third startup.
      await db.insert(DatabaseTables.typographyAssets, _font());
      await db.insert(DatabaseTables.entityTitleStyles, {
        'entity_kind': 'artist',
        'entity_id': 'artist-1',
        'style_json': '{"v":1,"source":"imported_font","fontAssetId":"font-1"}',
        'updated_at': '2026-12-09T10:00:00.000Z',
      });
      final withStyles = await _checksums(db);
      await upgraded.close();

      for (var startup = 0; startup < 2; startup++) {
        upgraded = AppDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: file,
        );
        final reopened = await upgraded.database;
        expect(await _userVersion(reopened), 59);
        expect(await _checksums(reopened), withStyles);
        await upgraded.close();
      }

      // Running the step again (a re-upgrade after a forbidden downgrade
      // rewrote user_version) is harmless too.
      final again = await databaseFactoryFfi.openDatabase(file);
      try {
        await DatabaseMigrations.migrate(again, oldVersion: 50, newVersion: 51);
        await ProfileTitleTypographySchema.create(again);
        expect(await _checksums(again), withStyles);
      } finally {
        await again.close();
      }
    } finally {
      await upgraded.close();
      await fresh.close();
    }
  });

  group('constraints', () {
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await ProfileTitleTypographySchema.create(db);
    });
    tearDown(() => db.close());

    final rejected = throwsA(isA<DatabaseException>());

    test('a font needs a family and no title; a wordmark needs its exact '
        'title and its size', () async {
      await db.insert(DatabaseTables.typographyAssets, _font());
      await db.insert(DatabaseTables.typographyAssets, _wordmark());
      await expectLater(
        db.insert(
          DatabaseTables.typographyAssets,
          _font(id: 'f2', sha: 'c', family: null),
        ),
        rejected,
      );
      await expectLater(
        db.insert(DatabaseTables.typographyAssets, {
          ..._font(id: 'f3', sha: 'd'),
          'title_snapshot': 'Locket',
        }),
        rejected,
      );
      await expectLater(
        db.insert(
          DatabaseTables.typographyAssets,
          _wordmark(id: 'm2', sha: 'e', title: ''),
        ),
        rejected,
      );
      await expectLater(
        db.insert(
          DatabaseTables.typographyAssets,
          _wordmark(id: 'm3', sha: 'f', width: null),
        ),
        rejected,
      );
      await expectLater(
        db.insert(DatabaseTables.typographyAssets, {
          ..._font(id: 'f4', sha: '9'),
          'kind': 'svg',
        }),
        rejected,
      );
      await expectLater(
        db.insert(DatabaseTables.typographyAssets, {
          ..._font(id: 'f5', sha: '8'),
          'permission_confirmed_at': '',
        }),
        rejected,
      );
    });

    test('one asset per content and title; the same picture may letter '
        'another title', () async {
      await db.insert(DatabaseTables.typographyAssets, _font());
      await expectLater(
        db.insert(DatabaseTables.typographyAssets, _font(id: 'font-2')),
        rejected,
      );
      await db.insert(DatabaseTables.typographyAssets, _wordmark());
      await expectLater(
        db.insert(DatabaseTables.typographyAssets, _wordmark(id: 'mark-2')),
        rejected,
      );
      await db.insert(
        DatabaseTables.typographyAssets,
        _wordmark(id: 'mark-3', title: 'Locket (Deluxe)'),
      );
    });

    test('one style per entity, of the four kinds only', () async {
      Map<String, Object?> style(String kind, String id) => {
        'entity_kind': kind,
        'entity_id': id,
        'style_json': '{"v":1}',
        'updated_at': '2026-12-09T10:00:00.000Z',
      };
      for (final kind in ProfileTitleTypographySchema.entityKinds) {
        await db.insert(DatabaseTables.entityTitleStyles, style(kind, 'x'));
      }
      await expectLater(
        db.insert(DatabaseTables.entityTitleStyles, style('artist', 'x')),
        rejected,
      );
      await expectLater(
        db.insert(DatabaseTables.entityTitleStyles, style('playlist', 'y')),
        rejected,
      );
    });
  });

  test('backups carry both tables, optional, assets before styles; version '
      '51 is restorable and a version 50 build refuses it; never synced', () {
    expect(BackupCompatibility.restorableDatabaseVersions, contains(51));
    for (final table in _newTables) {
      expect(BackupCoverageContract.portableTableNames, contains(table));
      expect(
        BackupCoverageContract.requiredPortableTableNames,
        isNot(contains(table)),
      );
      expect(
        SettingsDataCoverage.backupTableLabels[table],
        'Title styles, fonts and wordmarks',
      );
    }
    expect(
      SettingsDataCoverage.neverSynced,
      contains('Title styles, fonts and wordmarks'),
    );
    expect(
      SqliteRestoreExecutor.clearedWhenAbsentTables,
      isNot(contains(DatabaseTables.typographyAssets)),
    );
    expect(
      SqliteRestoreExecutor.clearedWhenAbsentTables,
      isNot(contains(DatabaseTables.entityTitleStyles)),
    );
    // A version 50 build's set ends at 50: its preview says the backup
    // cannot be restored, and nothing is written.
    final version50Build = {
      for (final v in BackupCompatibility.restorableDatabaseVersions)
        if (v <= 50) v,
    };
    expect(version50Build.contains(51), isFalse);
  });
}

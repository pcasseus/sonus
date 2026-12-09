// Profile Title Typography in local backups (owner decision 3, 2026-12-09):
// a dedicated typography/ folder carries imported fonts and wordmarks;
// restores verify and place them by content (no duplicates however often a
// backup is restored), join them with this device's own (never deleted),
// keep styles only for entities that exist, restore everything else when a
// typography file is missing or damaged (those titles fall back), restore
// old backups without typography, and never touch artwork.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/artwork/data/services/file_system_artwork_managed_storage.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_asset_library.dart';
import 'package:sonus_next/features/library/data/profile_title/sqlite_profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/recovery/application/models/backup_data_payload.dart';
import 'package:sonus_next/features/recovery/application/models/backup_manifest.dart';
import 'package:sonus_next/features/recovery/application/services/backup_archive_verifier.dart';
import 'package:sonus_next/features/recovery/application/services/backup_json_codec.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_sync_gate.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_sync_hold_store.dart';
import 'package:sonus_next/features/recovery/application/services/restored_artwork_installer.dart';
import 'package:sonus_next/features/recovery/application/services/sonus_backup_orchestrator.dart';
import 'package:sonus_next/features/recovery/application/services/sonus_restore_orchestrator.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_backup_exporter.dart';
import 'package:sonus_next/features/recovery/application/services/sqlite_restore_executor.dart';
import 'package:sonus_next/features/recovery/application/services/verified_backup_publisher.dart';

import '../../support/recovery_fixtures.dart';
import '../../support/test_only_backup_publication.dart';
import '../../support/typography_fixtures.dart';

const _stamp = '2026-12-09T10:00:00.000Z';

void main() {
  sqfliteFfiInit();

  late Directory root;
  late Directory sourceDir;
  late Directory sourceTypography;
  late Directory support;
  late Directory artworkDir;
  late Directory typographyDir;
  late Directory recoveryDir;
  late AppDatabase target;
  late Uint8List anton;
  late Uint8List mark;
  var session = 0;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_typography_restore_');
    sourceDir = Directory(path.join(root.path, 'old-device'));
    sourceTypography = Directory(path.join(sourceDir.path, 'typography'));
    support = Directory(path.join(root.path, 'support'));
    artworkDir = Directory(path.join(support.path, 'sonus', 'artwork'));
    typographyDir = Directory(path.join(support.path, 'sonus', 'typography'));
    recoveryDir = Directory(path.join(support.path, 'sonus', 'recovery'));
    await artworkDir.create(recursive: true);
    await sourceTypography.create(recursive: true);
    target = fileAppDatabase(root, 'target.db');
    anton = await bundledFontBytes();
    mark = testPng();
  });

  tearDown(() async {
    await target.close();
    if (await root.exists()) await root.delete(recursive: true);
  });

  String sha(List<int> bytes) => sha256.convert(bytes).toString();

  Map<String, Object?> fontRow(String id, Uint8List bytes) => {
    'id': id,
    'kind': 'font',
    'file_name': '${sha(bytes)}.ttf',
    'sha256': sha(bytes),
    'byte_size': bytes.length,
    'family_name': 'Anton',
    'full_name': 'Anton Regular',
    'pixel_width': null,
    'pixel_height': null,
    'title_snapshot': '',
    'permission_confirmed_at': _stamp,
    'created_at': _stamp,
  };

  Map<String, Object?> markRow(String id, Uint8List bytes, String title) => {
    'id': id,
    'kind': 'wordmark',
    'file_name': '${sha(bytes)}.png',
    'sha256': sha(bytes),
    'byte_size': bytes.length,
    'family_name': null,
    'full_name': null,
    'pixel_width': 320,
    'pixel_height': 96,
    'title_snapshot': title,
    'permission_confirmed_at': _stamp,
    'created_at': _stamp,
  };

  Map<String, Object?> styleRow(String kind, String id, ProfileTitleStyle s) =>
      {
        'entity_kind': kind,
        'entity_id': id,
        'style_json': jsonEncode(s.toJson()),
        'updated_at': _stamp,
      };

  final fontStyle = ProfileTitleStyle(
    source: ProfileTitleSource.importedFont,
    fontAssetId: 'font-1',
  );
  final markStyle = ProfileTitleStyle(
    source: ProfileTitleSource.importedFont,
    fontAssetId: 'font-1',
    wordmarkAssetId: 'mark-1',
  );

  /// The old device: a library, an imported font and a wordmark, styles
  /// on an artist, a release, an edition and a song, and one for an
  /// artist that no longer exists.
  Future<void> seedTypography(DatabaseExecutor db) async {
    await db.insert(DatabaseTables.typographyAssets, fontRow('font-1', anton));
    await db.insert(
      DatabaseTables.typographyAssets,
      markRow('mark-1', mark, 'Album a'),
    );
    await File(
      path.join(sourceTypography.path, '${sha(anton)}.ttf'),
    ).writeAsBytes(anton);
    await File(
      path.join(sourceTypography.path, '${sha(mark)}.png'),
    ).writeAsBytes(mark);
    await db.insert(
      DatabaseTables.entityTitleStyles,
      styleRow('artist', 'artist-a', fontStyle),
    );
    await db.insert(
      DatabaseTables.entityTitleStyles,
      styleRow('album', 'album-a', markStyle),
    );
    await db.insert(
      DatabaseTables.entityTitleStyles,
      styleRow('album_edition', 'edition-a', ProfileTitleStyle.sonusDefault),
    );
    await db.insert(
      DatabaseTables.entityTitleStyles,
      styleRow(
        'song',
        'song-b',
        ProfileTitleStyle(
          source: ProfileTitleSource.bundledFamily,
          family: 'Anton',
        ),
      ),
    );
    await db.insert(
      DatabaseTables.entityTitleStyles,
      styleRow('artist', 'artist-gone', fontStyle),
    );
  }

  Future<File> backupOf(
    String id,
    Future<void> Function(DatabaseExecutor db) seed,
  ) async {
    final source = fileAppDatabase(sourceDir, '$id.db');
    try {
      await seed(await source.database);
      return await SonusBackupOrchestrator(
        exporter: SqliteBackupExporter(
          appDatabase: source,
          generateId: () => id,
          now: () => DateTime.utc(2026, 12, 9),
        ),
        publisher: const VerifiedBackupPublisher(
          publication: TestOnlyBackupPublication(),
        ),
        typographyDirectory: () async => sourceTypography,
      ).createBackup(
        destination: File(path.join(sourceDir.path, '$id.sonusbackup')),
      );
    } finally {
      await source.close();
    }
  }

  SonusRestoreOrchestrator orchestrator() => SonusRestoreOrchestrator(
    appDatabase: target,
    gate: RecoverySyncGate(
      holdStore: RecoverySyncHoldStore(directory: () async => recoveryDir),
    ),
    recoveryDirectory: () async => recoveryDir,
    artworkDirectory: () async => artworkDir,
    typographyDirectory: () async => typographyDir,
    storageProbe: null,
    installer: RestoredArtworkInstaller(
      storageFactory: (fileId) => FileSystemArtworkManagedStorage(
        applicationSupportDirectoryProvider: () async => support,
        fileIdGenerator: fileId,
      ),
    ),
    safetyBackupWriter: (destination) => SonusBackupOrchestrator(
      exporter: SqliteBackupExporter(appDatabase: target),
      publisher: const VerifiedBackupPublisher(
        publication: TestOnlyBackupPublication(),
      ),
      typographyDirectory: () async => typographyDir,
    ).createBackup(destination: destination),
    now: () => DateTime.utc(2026, 12, 9, 12),
    generateSessionId: () => 'session${session++}',
  );

  Future<List<Map<String, Object?>>> rows(String table) async =>
      (await target.database).query(table, orderBy: 'rowid');

  Set<String> files(Directory dir) => dir.existsSync()
      ? {for (final f in dir.listSync()) path.basename(f.path)}
      : {};

  Future<Map<String, String>> fileDigests(Directory dir) async => {
    for (final f in dir.listSync().whereType<File>())
      path.basename(f.path): sha(await f.readAsBytes()),
  };

  /// [backup] rewritten with [change] applied to its entries.
  Future<File> rewritten(
    File backup,
    String name,
    void Function(Map<String, List<int>> entries) change,
  ) async {
    final archive = ZipDecoder().decodeBytes(await backup.readAsBytes());
    final entries = <String, List<int>>{
      for (final file in archive.files)
        if (file.isFile) file.name: file.content as List<int>,
    };
    change(entries);
    final out = Archive();
    for (final MapEntry(:key, :value) in entries.entries) {
      out.addFile(ArchiveFile(key, value.length, value));
    }
    final file = File(path.join(sourceDir.path, name));
    await file.writeAsBytes(ZipEncoder().encode(out));
    return file;
  }

  test('a backup carries both files in typography/ with a third manifest '
      'list; without typography the manifest keeps its two keys', () async {
    final backup = await backupOf('with', (db) async {
      await seedConnectedLibrary(db, key: 'a');
      await seedTypography(db);
    });
    final archive = ZipDecoder().decodeBytes(await backup.readAsBytes());
    final names = {
      for (final f in archive.files)
        if (f.isFile) f.name,
    };
    expect(
      names,
      containsAll([
        'typography/${sha(anton)}.ttf',
        'typography/${sha(mark)}.png',
      ]),
    );
    expect(names.where((n) => n.startsWith('artwork/')), isEmpty);
    final manifest =
        jsonDecode(utf8.decode(archive.findFile('manifest.json')!.content))
            as Map<String, dynamic>;
    expect(manifest.keys, {'manifest', 'artwork', 'typography'});
    expect(manifest['typography'], hasLength(2));

    final plain = await backupOf('without', (db) async {
      await seedConnectedLibrary(db, key: 'a');
    });
    final plainManifest =
        jsonDecode(
              utf8.decode(
                ZipDecoder()
                    .decodeBytes(await plain.readAsBytes())
                    .findFile('manifest.json')!
                    .content,
              ),
            )
            as Map<String, dynamic>;
    expect(plainManifest.keys, {'manifest', 'artwork'});
  });

  test('round trip: fonts and wordmarks come back by content in '
      'sonus/typography/, styles for existing entities only, and the '
      'titles draw with them', () async {
    final backup = await backupOf('round-trip', (db) async {
      await seedConnectedLibrary(db, key: 'a');
      await seedConnectedLibrary(db, key: 'b', week: 1);
      await seedTypography(db);
    });

    await orchestrator().restore(backup);

    expect(await rows(DatabaseTables.typographyAssets), [
      fontRow('font-1', anton),
      markRow('mark-1', mark, 'Album a'),
    ]);
    final styled = {
      for (final row in await rows(DatabaseTables.entityTitleStyles))
        '${row['entity_kind']}:${row['entity_id']}': row['style_json'],
    };
    expect(styled.keys, {
      'artist:artist-a',
      'album:album-a',
      'album_edition:edition-a',
      'song:song-b',
    }, reason: 'artist-gone does not exist here');
    expect(await fileDigests(typographyDir), {
      '${sha(anton)}.ttf': sha(anton),
      '${sha(mark)}.png': sha(mark),
    });
    expect(files(artworkDir).where((f) => f.contains(sha(anton))), isEmpty);

    // The restored styles draw with the restored files.
    final styles = SqliteProfileTitleStyleRepository(
      target,
      assets: TypographyAssetLibrary(
        SqliteTypographyAssetStore(
          target,
          directory: () async => typographyDir,
        ),
        registerFont: (_, _) async {},
      ),
    );
    await styles.load();
    await styles.assets.prepare('font-1');
    await styles.assets.prepare('mark-1');
    expect(styles.assets.status('font-1'), TypographyAssetStatus.ready);
    expect(styles.assets.wordmarkBytes('mark-1'), mark);
    expect(
      styles.stored(const ProfileTitleStyleKey.album('album-a')),
      markStyle,
    );
    styles.dispose();
  });

  test('restoring the same backup twice creates no duplicate rows or files, '
      'and leaves artwork exactly as the first restore did', () async {
    final cover = File(path.join(sourceDir.path, 'cover.jpg'));
    await cover.writeAsBytes([1, 2, 3, 4]);
    final backup = await backupOf('twice', (db) async {
      await seedConnectedLibrary(db, key: 'a', artworkPath: cover.path);
      await seedTypography(db);
    });

    await orchestrator().restore(backup);
    final assets = await rows(DatabaseTables.typographyAssets);
    final styles = await rows(DatabaseTables.entityTitleStyles);
    final artwork = await rows(DatabaseTables.artworkAssets);
    final artworkFiles = await fileDigests(artworkDir);
    final typography = await fileDigests(typographyDir);

    await orchestrator().restore(backup);
    expect(await rows(DatabaseTables.typographyAssets), assets);
    expect(await rows(DatabaseTables.entityTitleStyles), styles);
    expect(await rows(DatabaseTables.artworkAssets), artwork);
    expect(await fileDigests(artworkDir), artworkFiles);
    expect(await fileDigests(typographyDir), typography);
    expect(typography, hasLength(2));
  });

  test("this device's own fonts and wordmarks stay; the same file under "
      "another id is joined, and styles follow this device's id", () async {
    final db = await target.database;
    await typographyDir.create(recursive: true);
    await File(
      path.join(typographyDir.path, '${sha(anton)}.ttf'),
    ).writeAsBytes(anton);
    await db.insert(DatabaseTables.typographyAssets, fontRow('mine', anton));
    final caveat = await bundledFontBytes('caveat', 'Caveat-VF.ttf');
    await File(
      path.join(typographyDir.path, '${sha(caveat)}.ttf'),
    ).writeAsBytes(caveat);
    await db.insert(DatabaseTables.typographyAssets, {
      ...fontRow('only-here', caveat),
      'family_name': 'Caveat',
    });

    final backup = await backupOf('joined', (db) async {
      await seedConnectedLibrary(db, key: 'a');
      await seedTypography(db);
    });
    await orchestrator().restore(backup);

    expect(
      [
        for (final row in await rows(DatabaseTables.typographyAssets))
          row['id'],
      ],
      ['mine', 'only-here', 'mark-1'],
    );
    final artistStyle = (await db.query(
      DatabaseTables.entityTitleStyles,
      where: "entity_kind = 'artist' AND entity_id = 'artist-a'",
    )).single;
    expect(
      ProfileTitleStyle.fromJson(
        jsonDecode(artistStyle['style_json']! as String)
            as Map<String, Object?>,
      ).fontAssetId,
      'mine',
    );
    expect(files(typographyDir), hasLength(3));
  });

  test('a damaged or missing typography file: everything else restores, '
      'its row stays, and the titles using it fall back', () async {
    final backup = await backupOf('damaged', (db) async {
      await seedConnectedLibrary(db, key: 'a');
      await seedTypography(db);
    });
    final damaged = await rewritten(backup, 'damaged-2.sonusbackup', (entries) {
      final font = entries['typography/${sha(anton)}.ttf']!;
      entries['typography/${sha(anton)}.ttf'] = [
        for (final (i, b) in font.indexed) i == 5000 ? b ^ 0xFF : b,
      ];
      entries.remove('typography/${sha(mark)}.png');
    });

    final contents = await const BackupArchiveVerifier().verifyAndExtract(
      backupFile: damaged,
      targetDirectory: Directory(path.join(root.path, 'check')),
    );
    expect(contents.typography, isEmpty);
    expect(contents.skippedTypographyFiles, {
      '${sha(anton)}.ttf',
      '${sha(mark)}.png',
    });

    await orchestrator().restore(damaged);
    expect(await rows(DatabaseTables.songs), isNotEmpty);
    expect(await rows(DatabaseTables.typographyAssets), hasLength(2));
    expect(files(typographyDir), isEmpty);

    final styles = SqliteProfileTitleStyleRepository(
      target,
      assets: TypographyAssetLibrary(
        SqliteTypographyAssetStore(
          target,
          directory: () async => typographyDir,
        ),
        registerFont: (_, _) async {},
      ),
    );
    await styles.load();
    await styles.assets.prepare('font-1');
    expect(styles.assets.status('font-1'), TypographyAssetStatus.unavailable);
    styles.dispose();
  });

  test('an unlisted or unsafe typography entry refuses the whole backup '
      'before anything is written', () async {
    final backup = await backupOf('unsafe', (db) async {
      await seedConnectedLibrary(db, key: 'a');
      await seedTypography(db);
    });
    final unlisted = await rewritten(backup, 'unlisted.sonusbackup', (entries) {
      entries['typography/${'0' * 64}.ttf'] = anton;
    });
    final traversal = await rewritten(backup, 'traversal.sonusbackup', (
      entries,
    ) {
      entries['typography/../evil.ttf'] = anton;
    });
    final svg = await rewritten(backup, 'svg.sonusbackup', (entries) {
      entries['typography/${'1' * 64}.svg'] = utf8.encode('<svg/>');
    });
    for (final file in [unlisted, traversal, svg]) {
      await expectLater(
        const BackupArchiveVerifier().verify(file),
        throwsA(isA<FormatException>()),
        reason: path.basename(file.path),
      );
    }
  });

  test('an old backup without typography restores and leaves this '
      "device's styles and assets as they are", () async {
    final db = await target.database;
    await seedConnectedLibrary(db, key: 'a');
    await typographyDir.create(recursive: true);
    await File(
      path.join(typographyDir.path, '${sha(anton)}.ttf'),
    ).writeAsBytes(anton);
    await db.insert(DatabaseTables.typographyAssets, fontRow('font-1', anton));
    await db.insert(
      DatabaseTables.entityTitleStyles,
      styleRow('artist', 'artist-a', fontStyle),
    );
    final assets = await rows(DatabaseTables.typographyAssets);
    final styles = await rows(DatabaseTables.entityTitleStyles);

    final contents = await verifiedFixtureContents(
      directory: root,
      seed: (db) => seedConnectedLibrary(db, key: 'a', songTitle: 'Restored'),
    );
    // As a version 50 build wrote it: no typography tables at all.
    final payload = contents.backup.payload;
    final old = DecodedBackup(
      manifest: BackupManifest(
        backupId: 'v50',
        databaseVersion: 50,
        formatVersion: BackupManifest.currentFormatVersion,
        createdAtUtc: contents.backup.manifest.createdAtUtc,
        rowCounts: {
          for (final MapEntry(:key, :value)
              in contents.backup.manifest.rowCounts.entries)
            if (!SqliteRestoreExecutor.typographyTables.contains(key))
              key: value,
        },
      ),
      payload: BackupDataPayload(
        tables: {
          for (final MapEntry(:key, :value) in payload.tables.entries)
            if (!SqliteRestoreExecutor.typographyTables.contains(key))
              key: value,
        },
      ),
    );
    await db.transaction(
      (transaction) => const SqliteRestoreExecutor().apply(
        transaction: transaction,
        backup: old,
        artworkPaths: const {},
      ),
    );

    expect((await rows(DatabaseTables.songs)).single['title'], 'Restored');
    expect(await rows(DatabaseTables.typographyAssets), assets);
    expect(await rows(DatabaseTables.entityTitleStyles), styles);
    expect(files(typographyDir), {'${sha(anton)}.ttf'});
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../application/profile_title/profile_title_style_repository.dart';
import '../../application/profile_title/typography_asset_library.dart';
import '../../domain/profile_title/profile_title_style.dart';
import '../../domain/profile_title/typography_asset.dart';

/// The typography folder: `<app support>/sonus/typography/`, beside (never
/// inside) `sonus/artwork/`, which is synced.
Future<Directory> applicationTypographyDirectory() async {
  final support = await getApplicationSupportDirectory();
  return Directory(path.join(support.path, 'sonus', 'typography'));
}

/// Imported fonts and wordmarks in `typography_assets`, with their files in
/// the typography folder. Local only: nothing here touches the artwork
/// store, the sync outbox or any synced table.
class SqliteTypographyAssetStore implements TypographyAssetStore {
  SqliteTypographyAssetStore(
    this._database, {
    Future<Directory> Function()? directory,
  }) : _directory = directory ?? applicationTypographyDirectory;

  final AppDatabase _database;
  final Future<Directory> Function() _directory;

  @override
  Future<List<TypographyAsset>> loadAll() async {
    final db = await _database.database;
    return [
      for (final row in await db.query(DatabaseTables.typographyAssets))
        ?TypographyAsset.fromRow(row),
    ];
  }

  Future<File> _file(String fileName) async {
    if (!TypographyAsset.fileNamePattern.hasMatch(fileName)) {
      throw ArgumentError.value(fileName, 'fileName', 'Not a typography file');
    }
    return File(path.join((await _directory()).path, fileName));
  }

  @override
  Future<Uint8List?> readFile(TypographyAsset asset) async {
    try {
      final file = await _file(asset.fileName);
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length != asset.byteSize ||
          crypto.sha256.convert(bytes).toString() != asset.sha256) {
        return null;
      }
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> writeFile(String fileName, Uint8List bytes) =>
      writeTypographyFile(_directory, fileName, bytes);

  @override
  Future<void> insert(TypographyAsset asset) async {
    final db = await _database.database;
    await db.insert(DatabaseTables.typographyAssets, asset.toRow());
  }

  @override
  Future<void> delete(TypographyAsset asset, {required bool deleteFile}) async {
    final db = await _database.database;
    await db.delete(
      DatabaseTables.typographyAssets,
      where: 'id = ?',
      whereArgs: [asset.id],
    );
    if (!deleteFile) return;
    final file = await _file(asset.fileName);
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await file.delete();
    }
  }
}

/// Writes [bytes] as [fileName] in the typography folder: through a
/// temporary file renamed into place, so a file is either whole or absent.
/// A file already there with the same content is kept as it is (content
/// addressing: no duplicates). Returns whether a new file was created.
Future<bool> writeTypographyFile(
  Future<Directory> Function() directory,
  String fileName,
  Uint8List bytes,
) async {
  if (!TypographyAsset.fileNamePattern.hasMatch(fileName)) {
    throw ArgumentError.value(fileName, 'fileName', 'Not a typography file');
  }
  final folder = await directory();
  await folder.create(recursive: true);
  final target = File(path.join(folder.path, fileName));
  final sha = crypto.sha256.convert(bytes).toString();
  if (await FileSystemEntity.type(target.path, followLinks: false) ==
      FileSystemEntityType.file) {
    final existing = await target.readAsBytes();
    if (crypto.sha256.convert(existing).toString() == sha) return false;
    // Damaged: replaced below by the right content.
  }
  final temporary = File(
    '${target.path}.part${DateTime.now().microsecondsSinceEpoch}',
  );
  await temporary.writeAsBytes(bytes, flush: true);
  await temporary.rename(target.path);
  return true;
}

/// Title styles in `entity_title_styles`, loaded once into memory and
/// written through. A save touches only this table: never the entity's
/// row, its `updated_at`, the sync outbox or the cloud archive.
class SqliteProfileTitleStyleRepository extends ProfileTitleStyleRepository {
  SqliteProfileTitleStyleRepository(
    this._database, {
    TypographyAssetLibrary? assets,
    Future<Directory> Function()? typographyDirectory,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super(
         assets ??
             TypographyAssetLibrary(
               SqliteTypographyAssetStore(
                 _database,
                 directory: typographyDirectory,
               ),
             ),
       );

  final AppDatabase _database;
  final DateTime Function() _now;
  final Map<ProfileTitleStyleKey, ProfileTitleStyle> _styles = {};
  bool _loaded = false;
  bool _disposed = false;

  bool get isLoaded => _loaded;

  @override
  Map<ProfileTitleStyleKey, ProfileTitleStyle> get styles =>
      Map.unmodifiable(_styles);

  /// Loads every style and asset row (once), then starts registering the
  /// fonts and reading the wordmarks that stored styles use.
  Future<void> load() async {
    if (_loaded) return;
    final db = await _database.database;
    for (final row in await db.query(DatabaseTables.entityTitleStyles)) {
      final kind = ProfileTitleEntityKind.fromStorage(row['entity_kind']);
      final id = row['entity_id'];
      if (kind == null || id is! String) continue;
      _styles[ProfileTitleStyleKey(kind, id)] = _decode(row['style_json']);
    }
    await assets.load();
    _loaded = true;
    prepareAssetsInUse();
    if (!_disposed) notifyListeners();
  }

  static ProfileTitleStyle _decode(Object? json) {
    try {
      final decoded = jsonDecode(json is String ? json : '');
      if (decoded is Map<String, Object?>) {
        return ProfileTitleStyle.fromJson(decoded);
      }
    } on FormatException {
      // A damaged row draws the default title.
    }
    return ProfileTitleStyle.sonusDefault;
  }

  @override
  Future<void> save(ProfileTitleStyleKey key, ProfileTitleStyle style) async {
    if (_styles[key] == style) return;
    final db = await _database.database;
    await db.insert(DatabaseTables.entityTitleStyles, {
      'entity_kind': key.kind.storageName,
      'entity_id': key.id,
      'style_json': jsonEncode(style.toJson()),
      'updated_at': _now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    _styles[key] = style;
    for (final id in style.assetIds) {
      unawaited(assets.prepare(id));
    }
    notifyListeners();
  }

  @override
  Future<void> remove(ProfileTitleStyleKey key) async {
    final db = await _database.database;
    await db.delete(
      DatabaseTables.entityTitleStyles,
      where: 'entity_kind = ? AND entity_id = ?',
      whereArgs: [key.kind.storageName, key.id],
    );
    if (_styles.remove(key) != null) notifyListeners();
  }

  @override
  Future<List<String>> titlesUsing(String id) async {
    final db = await _database.database;
    final titles = <String>[];
    for (final key in keysUsing(id)) {
      final (table, column) = switch (key.kind) {
        ProfileTitleEntityKind.artist => (DatabaseTables.artists, 'name'),
        ProfileTitleEntityKind.album => (DatabaseTables.albums, 'title'),
        ProfileTitleEntityKind.albumEdition => (
          DatabaseTables.albumEditions,
          'title',
        ),
        ProfileTitleEntityKind.song => (DatabaseTables.songs, 'title'),
      };
      final rows = await db.query(
        table,
        columns: [column],
        where: 'id = ?',
        whereArgs: [key.id],
        limit: 1,
      );
      final name = rows.isEmpty ? null : rows.single[column];
      if (name is String && name.trim().isNotEmpty) titles.add(name.trim());
    }
    titles.sort();
    return titles;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
    assets.dispose();
  }
}

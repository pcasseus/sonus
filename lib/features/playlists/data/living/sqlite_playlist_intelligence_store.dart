import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../domain/living/living_playlist.dart';
import '../../domain/living/living_playlist_rules.dart';
import '../../domain/presentation/playlist_sleeve_style.dart';

/// What the Living Playlists and sleeve features keep, so the service can
/// be tested without SQLite.
abstract interface class PlaylistIntelligenceStore {
  Future<List<LivingPlaylist>> livingPlaylists();
  Future<void> saveLivingPlaylist(LivingPlaylist playlist);

  /// Removes the playlist and everything kept under its key.
  Future<void> deleteLivingPlaylist(String id);

  Future<Map<String, Set<String>>> exclusions();
  Future<void> exclude(String playlistKey, String songId, DateTime at);
  Future<void> include(String playlistKey, String songId);

  Future<Map<String, PlaylistSleeveStyle>> sleeveStyles();
  Future<void> saveSleeveStyle(
    String playlistKey,
    PlaylistSleeveStyle style,
    DateTime at,
  );
  Future<void> removeSleeveStyle(String playlistKey);
}

/// Sonus App Update 1.6 (database version 54). Every write is one short
/// transaction through [AppDatabase.transaction], so it waits for a
/// restore like every other write.
class SqlitePlaylistIntelligenceStore implements PlaylistIntelligenceStore {
  SqlitePlaylistIntelligenceStore(this._database);

  final AppDatabase _database;

  static const _living = DatabaseTables.livingPlaylists;
  static const _exclusions = DatabaseTables.playlistExclusions;
  static const _styles = DatabaseTables.playlistPresentations;

  @override
  Future<List<LivingPlaylist>> livingPlaylists() async {
    final db = await _database.database;
    final rows = await db.query(
      _living,
      orderBy: 'name COLLATE NOCASE ASC, id ASC',
    );
    return [
      for (final row in rows)
        LivingPlaylist(
          id: row['id']! as String,
          name: row['name']! as String,
          rules: LivingPlaylistRules.decode(row['rules_json']! as String),
          createdAt: DateTime.parse(row['created_at']! as String).toUtc(),
          updatedAt: DateTime.parse(row['updated_at']! as String).toUtc(),
        ),
    ];
  }

  @override
  Future<void> saveLivingPlaylist(LivingPlaylist playlist) =>
      _database.transaction((txn) async {
        await txn.insert(_living, {
          'id': playlist.id,
          'name': playlist.name.trim(),
          'rules_json': playlist.rules.encode(),
          'created_at': playlist.createdAt.toUtc().toIso8601String(),
          'updated_at': playlist.updatedAt.toUtc().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });

  @override
  Future<void> deleteLivingPlaylist(String id) => _database.transaction((
    txn,
  ) async {
    await txn.delete(_living, where: 'id = ?', whereArgs: [id]);
    await txn.delete(_exclusions, where: 'playlist_key = ?', whereArgs: [id]);
    await txn.delete(_styles, where: 'playlist_key = ?', whereArgs: [id]);
  });

  @override
  Future<Map<String, Set<String>>> exclusions() async {
    final db = await _database.database;
    final out = <String, Set<String>>{};
    for (final row in await db.query(_exclusions)) {
      out
          .putIfAbsent(row['playlist_key']! as String, () => <String>{})
          .add(row['song_id']! as String);
    }
    return out;
  }

  @override
  Future<void> exclude(String playlistKey, String songId, DateTime at) =>
      _database.transaction((txn) async {
        await txn.insert(_exclusions, {
          'playlist_key': playlistKey,
          'song_id': songId,
          'created_at': at.toUtc().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      });

  @override
  Future<void> include(String playlistKey, String songId) =>
      _database.transaction((txn) async {
        await txn.delete(
          _exclusions,
          where: 'playlist_key = ? AND song_id = ?',
          whereArgs: [playlistKey, songId],
        );
      });

  @override
  Future<Map<String, PlaylistSleeveStyle>> sleeveStyles() async {
    final db = await _database.database;
    return {
      for (final row in await db.query(_styles))
        row['playlist_key']! as String: PlaylistSleeveStyle.decode(
          row['style_json']! as String,
        ),
    };
  }

  @override
  Future<void> saveSleeveStyle(
    String playlistKey,
    PlaylistSleeveStyle style,
    DateTime at,
  ) => _database.transaction((txn) async {
    await txn.insert(_styles, {
      'playlist_key': playlistKey,
      'style_json': style.encode(),
      'updated_at': at.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  @override
  Future<void> removeSleeveStyle(String playlistKey) =>
      _database.transaction((txn) async {
        await txn.delete(
          _styles,
          where: 'playlist_key = ?',
          whereArgs: [playlistKey],
        );
      });
}

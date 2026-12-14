import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_tables.dart';
import '../../domain/deletion/merge_chain.dart';

export '../../domain/deletion/merge_chain.dart'
    show MergeChainException, MergeChains;

/// App Update 1.2: listening that belonged to a merged duplicate follows the
/// record that stayed, wherever it comes from: this device's history when a
/// merge arrives from another device, or a listening session downloaded
/// from the cloud archive after the merge.
class MergeHistoryRemap {
  MergeHistoryRemap._(this.chains);

  /// Every merge this device knows, each resolved to the end of its chain
  /// (A merged into B, later B into C, resolves A to C).
  final MergeChains chains;

  /// Every merge this device knows (its own and other devices'), oldest
  /// first, so a later merge of the same id wins deterministically.
  static Future<MergeHistoryRemap> load(DatabaseExecutor db) async {
    final maps = {
      for (final kind in MergeChains.kinds) kind: <String, String>{},
    };
    for (final row in await db.query(
      DatabaseTables.libraryDeletionJournal,
      columns: ['summary'],
      where: 'operation = ?',
      whereArgs: ['duplicateMerge'],
      orderBy: 'committed_at, id',
    )) {
      final summary = jsonDecode(row['summary']! as String) as Map;
      for (final kind in MergeChains.kinds) {
        maps[kind]!.addAll(
          (summary[kind] as Map? ?? const {}).cast<String, String>(),
        );
      }
    }
    return MergeHistoryRemap._(
      MergeChains(
        songs: maps['songs']!,
        editions: maps['editions']!,
        albums: maps['albums']!,
      ),
    );
  }

  bool get isEmpty => chains.isEmpty;

  /// [row] (a playback session or qualified play) with its song, release and
  /// edition following every merge to the record that stayed.
  ///
  /// Throws [MergeChainException] when a chain loops.
  Map<String, Object?> follow(Map<String, Object?> row) {
    if (isEmpty) return row;
    return {
      ...row,
      if (row.containsKey('song_id'))
        'song_id': chains.resolveValue('songs', row['song_id']),
      if (row.containsKey('album_id'))
        'album_id': chains.resolveValue('albums', row['album_id']),
      if (row.containsKey('album_edition_id'))
        'album_edition_id': chains.resolveValue(
          'editions',
          row['album_edition_id'],
        ),
    };
  }

  /// Sonus App Update 1.7 S1: moves a merged duplicate's Audio Edits and
  /// Song Highlights to the song that stayed ([songs]: duplicate → kept),
  /// before the duplicate is removed. Nothing is copied or lost. The kept
  /// song's own default edit and preferred preview stay; a moved one gives
  /// its flag up when the kept song already has one (one per song).
  static Future<void> repointStudio(
    DatabaseExecutor db, {
    required Map<String, String> songs,
    required String stamp,
  }) async {
    for (final (table, flag) in [
      (DatabaseTables.audioEdits, 'is_default'),
      (DatabaseTables.songMarks, 'is_preferred_preview'),
    ]) {
      for (final MapEntry(key: merged, value: kept) in songs.entries) {
        if (merged == kept) continue;
        final keptFlag = await db.query(
          table,
          columns: ['id'],
          where: 'song_id = ? AND $flag = 1 AND deleted_at IS NULL',
          whereArgs: [kept],
          limit: 1,
        );
        if (keptFlag.isNotEmpty) {
          await db.update(
            table,
            {flag: 0, 'updated_at': stamp},
            where: 'song_id = ? AND $flag = 1',
            whereArgs: [merged],
          );
        }
        await db.update(
          table,
          {'song_id': kept},
          where: 'song_id = ?',
          whereArgs: [merged],
        );
      }
    }
  }

  /// Sonus 1.7 AutoLyrics (AL1): moves a merged duplicate's AutoLyrics
  /// status (device-local) to the song that stayed ([songs]: duplicate →
  /// kept), before the duplicate is removed. The kept song's own status
  /// wins; the duplicate's is then dropped. Detection runs again on the
  /// next import or library pass, so a moved status that no longer fits is
  /// corrected there (an outcome records the audio and text it used).
  static Future<void> repointAutoLyrics(
    DatabaseExecutor db, {
    required Map<String, String> songs,
  }) async {
    for (final MapEntry(key: merged, value: kept) in songs.entries) {
      if (merged == kept) continue;
      final keptRow = await db.query(
        DatabaseTables.autoLyricsStatus,
        columns: ['song_id'],
        where: 'song_id = ?',
        whereArgs: [kept],
        limit: 1,
      );
      if (keptRow.isNotEmpty) {
        await db.delete(
          DatabaseTables.autoLyricsStatus,
          where: 'song_id = ?',
          whereArgs: [merged],
        );
      } else {
        await db.update(
          DatabaseTables.autoLyricsStatus,
          {'song_id': kept},
          where: 'song_id = ?',
          whereArgs: [merged],
        );
      }
    }
  }

  /// Moves this device's listening from the merged ids to the kept ones.
  static Future<void> repointHistory(
    DatabaseExecutor db, {
    required Map<String, String> songs,
    required Map<String, String> editions,
    required Map<String, String> albums,
  }) async {
    for (final table in [
      DatabaseTables.playbackSessions,
      DatabaseTables.qualifiedPlays,
    ]) {
      for (final (column, map) in [
        ('song_id', songs),
        ('album_edition_id', editions),
        ('album_id', albums),
      ]) {
        for (final MapEntry(key: merged, value: kept) in map.entries) {
          await db.update(
            table,
            {column: kept},
            where: '$column = ?',
            whereArgs: [merged],
          );
        }
      }
    }
  }
}

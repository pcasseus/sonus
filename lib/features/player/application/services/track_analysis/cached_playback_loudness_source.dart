import 'dart:developer' as developer;

import '../../../../../core/audio/analysis_cache/analysis_cache_repository.dart';
import '../../../../../core/database/app_database.dart';
import '../../../../../core/database/database_tables.dart';
import '../../../domain/models/audio_effects.dart';
import '../../../domain/services/playback_loudness_source.dart';
import 'track_analysis_result.dart';
import 'track_source_resolver.dart';

/// [PlaybackLoudnessSource] over the F1-1 analysis cache: a song's file
/// is found through its library binding and checked with the F1-2
/// resolver, exactly as the waveform is, so a changed file is never
/// levelled with an old measurement.
class CachedPlaybackLoudnessSource implements PlaybackLoudnessSource {
  CachedPlaybackLoudnessSource({
    required this._database,
    required this._resolver,
    required this._cache,
  });

  final AppDatabase _database;
  final TrackSourceResolver _resolver;
  final AnalysisCacheRepository _cache;

  /// Albums are measured once per edition while the app runs.
  final Map<String, Future<List<MeasuredLoudness>>> _albums = {};

  @override
  Future<MeasuredLoudness?> trackLoudness(String songId) async {
    try {
      final db = await _database.database;
      final rows = await db.query(
        DatabaseTables.mediaFileBindings,
        columns: ['file_path'],
        where: 'song_id = ?',
        whereArgs: [songId],
        orderBy: 'is_available DESC, last_seen_at DESC, updated_at DESC, id',
        limit: 1,
      );
      if (rows.isEmpty) return null;
      return await _measure(songId, rows.single['file_path']! as String);
    } catch (error, stackTrace) {
      _log('reading the loudness of $songId', error, stackTrace);
      return null;
    }
  }

  @override
  Future<List<MeasuredLoudness>> albumLoudness(String songId) async {
    try {
      final db = await _database.database;
      final rows = await db.query(
        DatabaseTables.songs,
        columns: ['album_edition_id'],
        where: 'id = ?',
        whereArgs: [songId],
        limit: 1,
      );
      if (rows.isEmpty) return const [];
      final edition = rows.single['album_edition_id']! as String;
      final pending = _albums[edition] ??= _measureAlbum(edition);
      try {
        return await pending;
      } catch (_) {
        _albums.remove(edition); // measure again next time
        rethrow;
      }
    } catch (error, stackTrace) {
      _log('reading the album loudness of $songId', error, stackTrace);
      return const [];
    }
  }

  /// Forgets album measurements (new analyses arrive as songs play).
  void invalidate() => _albums.clear();

  Future<List<MeasuredLoudness>> _measureAlbum(String edition) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT s.id AS song_id, (
        SELECT b.file_path FROM ${DatabaseTables.mediaFileBindings} b
        WHERE b.song_id = s.id
        ORDER BY b.is_available DESC, b.last_seen_at DESC, b.updated_at DESC,
          b.id
        LIMIT 1
      ) AS file_path
      FROM ${DatabaseTables.songs} s
      WHERE s.album_edition_id = ?
      ''',
      [edition],
    );
    final measured = <MeasuredLoudness>[];
    for (final row in rows) {
      final path = row['file_path'] as String?;
      if (path == null) continue;
      final loudness = await _measure(row['song_id']! as String, path);
      if (loudness != null) measured.add(loudness);
    }
    return measured;
  }

  Future<MeasuredLoudness?> _measure(String songId, String filePath) async {
    final source = await _resolver.resolve(
      TrackAnalysisRequest(songId: songId, filePath: filePath),
    );
    if (source is! ResolvedTrackSource) return null;
    final identity = source.identity;
    if (identity == null) return null;
    final lookup = await _cache.lookup(identity);
    if (lookup is! AnalysisCacheHit) return null;
    final lufs = lookup.entry.integratedLufs;
    if (lufs == null || !lufs.isFinite) return null;
    return MeasuredLoudness(
      integratedLufs: lufs,
      truePeakDbtp: lookup.entry.truePeakDbtp,
    );
  }

  static void _log(String what, Object error, StackTrace stackTrace) {
    developer.log(
      'Loudness: $what failed.',
      name: 'sonus.playback',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

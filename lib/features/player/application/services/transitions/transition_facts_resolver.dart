import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../../../../core/audio/analysis_cache/analysis_cache_repository.dart';
import '../../../../../core/database/app_database.dart';
import '../../../../../core/database/database_tables.dart';
import '../../../../library/data/daos/edition_track_order.dart';
import '../../../domain/models/lyric_line.dart';
import '../../../domain/services/lrc_parser.dart';
import '../../../domain/transitions/transition_facts.dart';
import '../../../domain/transitions/transition_protection.dart';
import '../../../domain/transitions/vocal_activity.dart';
import '../track_analysis/track_analysis_result.dart';
import '../track_analysis/track_source_resolver.dart';
import 'transition_analysis_mapper.dart';

/// One queued recording, as the engine integration knows it.
@immutable
class TransitionTrackRef {
  const TransitionTrackRef({
    required this.songId,
    required this.filePath,
    this.duration,
    this.keepSilence = false,
    this.audioEdit,
    this.playbackGainDb = 0,
    this.sessionAnalysis,
  });

  final String songId;

  /// The file playback uses (a path or `content://` URI).
  final String filePath;

  /// The engine's own duration of the loaded file, when known: the most
  /// precise there is. Otherwise the analysis's declared length is used,
  /// then the library's whole seconds.
  final Duration? duration;

  /// The per-song or per-album "Keep silence" exemption (data field only
  /// in 1.7; its switch is a later UI ticket).
  final bool keepSilence;

  /// The Audio Edit that plays instead of the recording, once playback
  /// honours edits.
  final PlaybackBounds? audioEdit;

  /// The loudness-levelling gain the engine applies to this recording.
  final double playbackGainDb;

  /// The F1-2 result the playback scope already holds for this recording,
  /// used only when the cache has nothing (a session-only result, such as
  /// non-MP3 audio). Such facts are never identity-verified, so S-A6 does
  /// not trim them and Fusion treats them as at most "measured".
  final TrackAnalysisResult? sessionAnalysis;
}

/// App Update 1.7 Audio Lab: builds the planner inputs for a (current,
/// next) pair from the F1-1 analysis cache and the library.
///
/// Read-only: it never analyses, writes the cache or the library, or
/// touches a file beyond reading its size and time (through
/// [TrackSourceResolver]). Never throws: a failure gives null, and the
/// caller plays as today (gapless, the whole file).
class TransitionFactsResolver {
  TransitionFactsResolver({
    required this._database,
    required this._resolver,
    required this._cache,
  });

  final AppDatabase _database;
  final TrackSourceResolver _resolver;
  final AnalysisCacheRepository _cache;

  /// Album continuity once decided (continuous or not); unknown is asked
  /// again, since analyses arrive as songs play.
  final Map<String, AlbumContinuity> _decidedAlbums = {};

  /// The facts of the transition from [current] to [next], or null when
  /// either recording cannot be described (not in the library, or no
  /// duration known). [sameEntry] marks Repeat One.
  Future<TransitionPairFacts?> resolvePair(
    TransitionTrackRef current,
    TransitionTrackRef next, {
    bool sameEntry = false,
  }) async {
    try {
      final outgoing = await _resolve(current);
      if (outgoing == null) return null;
      final incoming = sameEntry ? outgoing : await _resolve(next);
      if (incoming == null) return null;
      return TransitionPairFacts(
        current: outgoing.facts,
        next: incoming.facts,
        consecutiveInAlbum: !sameEntry && _consecutive(outgoing, incoming),
        sameEntry: sameEntry,
      );
    } catch (error, stackTrace) {
      _log('resolving a transition', error, stackTrace);
      return null;
    }
  }

  /// The facts of one recording, or null (see [resolvePair]).
  Future<TrackTransitionFacts?> resolveTrack(TransitionTrackRef ref) async {
    try {
      return (await _resolve(ref))?.facts;
    } catch (error, stackTrace) {
      _log('resolving a recording', error, stackTrace);
      return null;
    }
  }

  /// Forgets decided album continuity (after a library rescan, a merge,
  /// or a deliberate analysis retry).
  void invalidate() => _decidedAlbums.clear();

  Future<_Resolved?> _resolve(TransitionTrackRef ref) async {
    final song = await _song(ref.songId);
    if (song == null) return null;
    final measured = await _analysisOf(
      ref.songId,
      ref.filePath,
      fallback: ref.sessionAnalysis,
    );
    final duration = _durationOf(ref, measured, song);
    if (duration == null) return null;
    final analysis = measured?.withVocals(
      await _vocalsOf(ref.songId, duration),
    );
    final edition = song.editionId;
    final order = edition == null ? const <String>[] : await _order(edition);
    final continuity = edition == null
        ? AlbumContinuity.unknown
        : await _continuity(edition, order, ref.songId, analysis);
    return _Resolved(
      facts: TrackTransitionFacts(
        songId: ref.songId,
        duration: duration,
        analysis: analysis,
        albumEditionId: edition,
        albumContinuity: continuity,
        live: LiveRecordingClassifier.isLive(song.liveMarkers),
        keepSilence: ref.keepSilence,
        audioEdit: ref.audioEdit,
        playbackGainDb: ref.playbackGainDb,
      ),
      albumOrder: order,
    );
  }

  static bool _consecutive(_Resolved current, _Resolved next) {
    final edition = current.facts.albumEditionId;
    if (edition == null || edition != next.facts.albumEditionId) return false;
    final order = current.albumOrder;
    final at = order.indexOf(current.facts.songId);
    return at >= 0 &&
        at + 1 < order.length &&
        order[at + 1] == next.facts.songId;
  }

  static Duration? _durationOf(
    TransitionTrackRef ref,
    TrackAnalysisFacts? analysis,
    _SongRow song,
  ) {
    final known = ref.duration ?? analysis?.declaredDuration;
    if (known != null && known > Duration.zero) return known;
    final seconds = song.durationSeconds;
    return seconds > 0 ? Duration(seconds: seconds) : null;
  }

  // ---- Analysis ---------------------------------------------------------

  /// The cached analysis of [songId]'s [filePath], verified against the
  /// file as it is now; else the session result, unverified; else null.
  Future<TrackAnalysisFacts?> _analysisOf(
    String songId,
    String filePath, {
    TrackAnalysisResult? fallback,
  }) async {
    final cached = await _cachedAnalysis(songId, filePath);
    if (cached != null) return cached;
    final entry = fallback?.analysis;
    if (entry == null ||
        fallback!.request.songId != songId ||
        fallback.request.filePath != filePath) {
      return null;
    }
    return TransitionAnalysisMapper.factsOf(entry, identityVerified: false);
  }

  Future<TrackAnalysisFacts?> _cachedAnalysis(
    String songId,
    String filePath,
  ) async {
    final source = await _resolver.resolve(
      TrackAnalysisRequest(songId: songId, filePath: filePath),
    );
    if (source is! ResolvedTrackSource) return null;
    final identity = source.identity;
    if (identity == null) return null;
    final lookup = await _cache.lookup(identity);
    if (lookup is! AnalysisCacheHit) return null;
    return TransitionAnalysisMapper.factsOf(
      lookup.entry,
      identityVerified: true,
    );
  }

  // ---- Vocals -------------------------------------------------------------

  /// How far each lyrics source's line timing is trusted as a vocal map
  /// (F6-6). Lyrics written for a release (provider, embedded, a sidecar
  /// LRC) and the listener's own edits are usually timed to the start of
  /// each sung line; older rows with no recorded source a little less.
  static const Map<String?, double> _timingTrust = {
    'user': 0.8,
    'provider': 0.8,
    'embedded': 0.8,
    'sidecarLrc': 0.8,
    null: 0.7,
  };

  /// AutoLyrics drafts never reach the vocal guard's 0.6: their timing
  /// is unverified, so they may describe vocals but not decide a blend.
  static const double _generatedTrustCap = 0.5;

  /// The vocal curve from [songId]'s synced lyrics, or null when there are
  /// none (unknown, never "no vocals").
  Future<TrackVocalFacts?> _vocalsOf(String songId, Duration duration) async {
    try {
      final db = await _database.database;
      final rows = await db.query(
        DatabaseTables.trackLyrics,
        columns: [
          'synced_text',
          'synced_source',
          'synced_confidence',
          'offset_ms',
        ],
        where: 'song_id = ?',
        whereArgs: [songId],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final row = rows.single;
      final text = row['synced_text'] as String?;
      if (text == null || text.trim().isEmpty) return null;
      final source = row['synced_source'] as String?;
      final trust = source == 'generated'
          ? ((row['synced_confidence'] as num?)?.toDouble() ?? 0).clamp(
              0.0,
              _generatedTrustCap,
            )
          : _timingTrust[source];
      if (trust == null) return null;
      final lines = LrcParser.parse(
        text,
        offset: Duration(milliseconds: (row['offset_ms'] as int?) ?? 0),
      );
      return const VocalActivityFromLyrics().estimate(
        [for (final LyricLine line in lines) _timed(line)],
        duration,
        timingConfidence: trust,
      );
    } catch (error, stackTrace) {
      _log('reading the lyrics vocal map', error, stackTrace);
      return null;
    }
  }

  static TimedLyricLine _timed(LyricLine line) =>
      (start: line.timestamp, sung: line.text.trim().isNotEmpty);

  // ---- Album continuity ---------------------------------------------------

  Future<AlbumContinuity> _continuity(
    String edition,
    List<String> order,
    String songId,
    TrackAnalysisFacts? own,
  ) async {
    final decided = _decidedAlbums[edition];
    if (decided != null) return decided;
    final paths = await _bindingPaths(edition);
    final analyses = <TrackAnalysisFacts?>[];
    for (final id in order) {
      if (id == songId) {
        analyses.add(own?.identityVerified == true ? own : null);
        continue;
      }
      final path = paths[id];
      analyses.add(path == null ? null : await _cachedAnalysis(id, path));
    }
    // The library imports no gapless tag today (see §20).
    final continuity = AlbumContinuityClassifier.classify(analyses);
    if (continuity != AlbumContinuity.unknown) {
      _decidedAlbums[edition] = continuity;
    }
    return continuity;
  }

  // ---- Library reads ------------------------------------------------------

  Future<_SongRow?> _song(String songId) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT s.title AS title, s.version_label AS version_label,
        s.version_characteristics AS version_characteristics,
        s.album_edition_id AS album_edition_id,
        s.duration_seconds AS duration_seconds,
        a.title AS album_title, e.title AS edition_title
      FROM ${DatabaseTables.songs} s
      LEFT JOIN ${DatabaseTables.albums} a ON a.id = s.album_id
      LEFT JOIN ${DatabaseTables.albumEditions} e
        ON e.id = s.album_edition_id
      WHERE s.id = ?
      LIMIT 1
      ''',
      [songId],
    );
    return rows.isEmpty ? null : _SongRow.fromRow(rows.single);
  }

  /// The edition's songs in the album's own order: the order the album
  /// page lists and plays ([editionTrackOrderBy]). `sort_position` alone
  /// is the file-discovery order unless the edition was reordered by hand,
  /// so it must not decide which tracks are consecutive (device QA,
  /// 2026-12-16: an alphabetical `sort_position` hid every album pair).
  Future<List<String>> _order(String edition) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT t.song_id AS song_id
      FROM ${DatabaseTables.albumEditionTracks} t
      WHERE t.album_edition_id = ?
      ORDER BY ${editionTrackOrderBy('t')}
      ''',
      [edition],
    );
    return [for (final row in rows) row['song_id']! as String];
  }

  /// Each of the edition's songs' preferred file, chosen as playback and
  /// the loudness source choose it.
  Future<Map<String, String>> _bindingPaths(String edition) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT t.song_id AS song_id, (
        SELECT b.file_path FROM ${DatabaseTables.mediaFileBindings} b
        WHERE b.song_id = t.song_id
        ORDER BY b.is_available DESC, b.last_seen_at DESC, b.updated_at DESC,
          b.id
        LIMIT 1
      ) AS file_path
      FROM ${DatabaseTables.albumEditionTracks} t
      WHERE t.album_edition_id = ?
      ''',
      [edition],
    );
    return {
      for (final row in rows)
        if (row['file_path'] is String)
          row['song_id']! as String: row['file_path']! as String,
    };
  }

  static void _log(String step, Object error, StackTrace stackTrace) =>
      developer.log(
        'Transition facts: $step failed.',
        name: 'sonus.transitions',
        error: error,
        stackTrace: stackTrace,
      );
}

class _Resolved {
  const _Resolved({required this.facts, required this.albumOrder});

  final TrackTransitionFacts facts;
  final List<String> albumOrder;
}

class _SongRow {
  const _SongRow({
    required this.editionId,
    required this.durationSeconds,
    required this.liveMarkers,
  });

  factory _SongRow.fromRow(Map<String, Object?> row) => _SongRow(
    editionId: row['album_edition_id'] as String?,
    durationSeconds: row['duration_seconds'] as int? ?? 0,
    liveMarkers: LiveMarkers(
      songTitle: row['title'] as String?,
      versionLabel: row['version_label'] as String?,
      liveCharacteristic: _hasLiveCharacteristic(
        row['version_characteristics'],
      ),
      albumTitle: row['album_title'] as String?,
      editionTitle: row['edition_title'] as String?,
    ),
  );

  final String? editionId;
  final int durationSeconds;
  final LiveMarkers liveMarkers;

  /// The stored JSON list of characteristic names contains `live`; an
  /// unreadable value counts as not marked.
  static bool _hasLiveCharacteristic(Object? value) {
    if (value is! String) return false;
    try {
      final decoded = jsonDecode(value);
      return decoded is List && decoded.contains('live');
    } on FormatException {
      return false;
    }
  }
}

import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_tables.dart';
import '../../domain/entities/playback_session_ending.dart';
import '../../domain/repositories/playback_session_ending_repository.dart';

/// Sonus 1.7 D3: ending records in `playback_session_endings` (schema v58).
class SqlitePlaybackSessionEndingRepository
    implements PlaybackSessionEndingRepository {
  const SqlitePlaybackSessionEndingRepository(this._db);

  final DatabaseExecutor _db;

  static const String _table = DatabaseTables.playbackSessionEndings;

  /// SQLite's bound-variable limit is far above this; it keeps each query
  /// small.
  static const int _chunk = 400;

  @override
  Future<void> record(PlaybackSessionEnding ending) async {
    // Written once: an existing record is kept, never rewritten (R-11).
    await _db.insert(
      _table,
      toRow(ending),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  @override
  Future<PlaybackSessionEnding?> getBySessionId(
    String playbackSessionId,
  ) async {
    final rows = await _db.query(
      _table,
      where: 'playback_session_id = ?',
      whereArgs: [playbackSessionId],
      limit: 1,
    );
    return rows.isEmpty ? null : fromRow(rows.single);
  }

  @override
  Future<Map<String, PlaybackEndingKind>> kindsFor(
    Iterable<String> playbackSessionIds,
  ) async {
    final ids = playbackSessionIds.toSet().toList();
    final kinds = <String, PlaybackEndingKind>{};
    for (var i = 0; i < ids.length; i += _chunk) {
      final part = ids.sublist(
        i,
        i + _chunk > ids.length ? ids.length : i + _chunk,
      );
      final rows = await _db.query(
        _table,
        columns: ['playback_session_id', 'ending_kind'],
        where:
            'playback_session_id IN (${List.filled(part.length, '?').join(', ')})',
        whereArgs: part,
      );
      for (final row in rows) {
        final kind = PlaybackEndingKind.fromName(row['ending_kind'] as String?);
        if (kind != null) kinds[row['playback_session_id']! as String] = kind;
      }
    }
    return kinds;
  }

  static Map<String, Object?> toRow(PlaybackSessionEnding ending) => {
    'playback_session_id': ending.playbackSessionId,
    'ending_kind': ending.kind.name,
    'transition_kind': ending.transitionKind,
    'crossover_at': ending.crossoverAt?.toUtc().toIso8601String(),
    'credited_ms': ending.creditedDuration.inMilliseconds,
    'audible_ms': ending.audibleDuration.inMilliseconds,
    'incoming_audible_before_credit_ms':
        ending.incomingAudibleBeforeCredit?.inMilliseconds,
    'outgoing_audible_after_credit_ms':
        ending.outgoingAudibleAfterCredit?.inMilliseconds,
    'effective_end_ms': ending.effectiveEnd?.inMilliseconds,
    'outgoing_reached_effective_end':
        switch (ending.outgoingReachedEffectiveEnd) {
          null => null,
          true => 1,
          false => 0,
        },
    'dropped_content_ms': ending.droppedContent.inMilliseconds,
    'trimmed_leading_ms': ending.trimmedLeading.inMilliseconds,
    'trimmed_trailing_ms': ending.trimmedTrailing.inMilliseconds,
    'audio_edit_id': ending.audioEditId,
    'deck_frames': ending.deckFrames,
  };

  static PlaybackSessionEnding fromRow(Map<String, Object?> row) {
    Duration? ms(String column) {
      final value = row[column] as int?;
      return value == null ? null : Duration(milliseconds: value);
    }

    final kind = PlaybackEndingKind.fromName(row['ending_kind'] as String?);
    if (kind == null) {
      throw StateError('Unknown ending kind ${row['ending_kind']}');
    }
    final crossoverAt = row['crossover_at'] as String?;
    final reached = row['outgoing_reached_effective_end'] as int?;
    return PlaybackSessionEnding(
      playbackSessionId: row['playback_session_id']! as String,
      kind: kind,
      transitionKind: row['transition_kind'] as String?,
      crossoverAt: crossoverAt == null
          ? null
          : DateTime.parse(crossoverAt).toUtc(),
      creditedDuration: ms('credited_ms') ?? Duration.zero,
      audibleDuration: ms('audible_ms') ?? Duration.zero,
      incomingAudibleBeforeCredit: ms('incoming_audible_before_credit_ms'),
      outgoingAudibleAfterCredit: ms('outgoing_audible_after_credit_ms'),
      effectiveEnd: ms('effective_end_ms'),
      outgoingReachedEffectiveEnd: reached == null ? null : reached == 1,
      droppedContent: ms('dropped_content_ms') ?? Duration.zero,
      trimmedLeading: ms('trimmed_leading_ms') ?? Duration.zero,
      trimmedTrailing: ms('trimmed_trailing_ms') ?? Duration.zero,
      audioEditId: row['audio_edit_id'] as String?,
      deckFrames: row['deck_frames'] as int?,
    );
  }
}

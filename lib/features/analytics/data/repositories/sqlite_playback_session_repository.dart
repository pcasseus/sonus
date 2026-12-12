import '../../../../core/database/app_database.dart';
import '../../domain/models/listening_history_cursor.dart';
import '../../domain/entities/playback_session.dart';
import '../../domain/repositories/playback_session_repository.dart';
import '../../domain/repositories/qualified_play_corrections.dart';
import '../daos/playback_session_dao.dart';
import '../mappers/playback_session_row_mapper.dart';

class SqlitePlaybackSessionRepository
    implements PlaybackSessionRepository, AllPlaybackSessions {
  const SqlitePlaybackSessionRepository(this.dao, {this.appDatabase});

  final PlaybackSessionDao dao;

  /// Coordinates standalone production writes with exclusive restoration.
  /// Omit when a caller already owns the transaction.
  final AppDatabase? appDatabase;

  @override
  Future<void> create(PlaybackSession session) {
    final row = PlaybackSessionRowMapper.toRow(session);
    final database = appDatabase;
    if (database == null) {
      return dao.insert(row);
    }

    return database.transaction(
      (transaction) => PlaybackSessionDao(transaction).insert(row),
    );
  }

  @override
  Future<void> save(PlaybackSession session) {
    final row = PlaybackSessionRowMapper.toRow(session);
    final database = appDatabase;
    if (database == null) {
      return dao.update(row);
    }

    return database.transaction(
      (transaction) => PlaybackSessionDao(transaction).update(row),
    );
  }

  @override
  Future<PlaybackSession?> getById(String id) async {
    final row = await dao.findById(id);

    return row == null ? null : PlaybackSessionRowMapper.fromRow(row);
  }

  @override
  Future<List<PlaybackSession>> getByIds(Iterable<String> ids) async {
    final rows = await dao.findByIds(ids);

    return rows.map(PlaybackSessionRowMapper.fromRow).toList(growable: false);
  }

  @override
  Future<List<PlaybackSession>> getOpen() async {
    final rows = await dao.findOpen();

    return rows.map(PlaybackSessionRowMapper.fromRow).toList(growable: false);
  }

  @override
  Future<List<PlaybackSession>> getAll({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
  }) async {
    final rows = await dao.findAll(
      startedAtOrAfter: startedAtOrAfter,
      startedBefore: startedBefore,
    );

    return rows.map(PlaybackSessionRowMapper.fromRow).toList(growable: false);
  }

  @override
  Future<List<PlaybackSession>> getAllIncludingRemoved() async {
    final rows = await dao.findAll(includeRemoved: true);

    return rows.map(PlaybackSessionRowMapper.fromRow).toList(growable: false);
  }

  @override
  Future<List<PlaybackSession>> getHistoryPage({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
    ListeningHistoryCursor? before,
    required int limit,
  }) async {
    final rows = await dao.findHistoryPage(
      startedAtOrAfter: startedAtOrAfter,
      startedBefore: startedBefore,
      cursorStartedAt: before?.startedAt,
      cursorSessionId: before?.sessionId,
      limit: limit,
    );

    return rows.map(PlaybackSessionRowMapper.fromRow).toList(growable: false);
  }
}

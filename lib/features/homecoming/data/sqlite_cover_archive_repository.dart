import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/schema/magazine_cover_archive_schema.dart';
import '../application/models/cover_archive.dart';

/// Where the Sonus Cover Archive is kept.
abstract interface class CoverArchiveStore {
  /// Changes whenever a backup is restored.
  int get restoreGeneration;

  Future<CoverArchiveState?> readState();

  /// Begins the archive at [nowUtc], [firstWeek] being the week it begins
  /// in, unless it has begun; returns the state either way.
  Future<CoverArchiveState> begin({
    required DateTime nowUtc,
    required CoverArchiveWeek firstWeek,
  });

  /// Finalized weeks, newest first.
  Future<List<CoverArchiveIssue>> readIssues();

  /// Writes [decided] (consecutive weeks, oldest first, starting at the
  /// state's next week) once each: published issues are numbered in order,
  /// and the state moves to the last of them. Nothing is written when a
  /// backup was restored since [restoreGeneration] was read, or when the
  /// state has moved on since (another finalization ran). Returns what was
  /// written.
  Future<List<CoverArchiveIssue>> finalize(
    List<CoverArchiveIssue> decided, {
    required int restoreGeneration,
  });
}

class SqliteCoverArchiveRepository implements CoverArchiveStore {
  const SqliteCoverArchiveRepository(this.database);

  final AppDatabase database;

  static const String _issues = MagazineCoverArchiveSchema.issuesTable;
  static const String _state = MagazineCoverArchiveSchema.stateTable;

  @override
  int get restoreGeneration => database.mutationCoordinator.restoreGeneration;

  @override
  Future<CoverArchiveState?> readState() async {
    final db = await database.database;
    return _stateOf(await db.query(_state, where: 'id = 1'));
  }

  @override
  Future<CoverArchiveState> begin({
    required DateTime nowUtc,
    required CoverArchiveWeek firstWeek,
  }) => database.transaction((txn) async {
    await txn.insert(_state, {
      'id': 1,
      'activated_at_utc': nowUtc.toUtc().toIso8601String(),
      'first_week_start': firstWeek.id,
      'decided_through': null,
      'last_issue_number': 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    return _stateOf(await txn.query(_state, where: 'id = 1'))!;
  });

  @override
  Future<List<CoverArchiveIssue>> readIssues() async {
    final db = await database.database;
    final rows = await db.query(_issues, orderBy: 'week_start DESC');
    return [for (final row in rows) ?_issueOf(row)];
  }

  @override
  Future<List<CoverArchiveIssue>> finalize(
    List<CoverArchiveIssue> decided, {
    required int restoreGeneration,
  }) {
    if (decided.isEmpty) return Future.value(const []);
    return database.transaction((txn) async {
      if (restoreGeneration != this.restoreGeneration) return const [];
      final state = _stateOf(await txn.query(_state, where: 'id = 1'));
      if (state == null) return const [];
      // Weeks already in the table (a restored backup) are kept as they
      // are and never decided again.
      final newest = await txn.query(
        _issues,
        columns: ['week_start'],
        orderBy: 'week_start DESC',
        limit: 1,
      );
      final stored = newest.isEmpty
          ? null
          : CoverArchiveWeek.tryParse(newest.single['week_start'] as String?);
      var expected = state.nextWeek;
      if (stored != null && !expected.isAfter(stored)) expected = stored.next;
      if (decided.first.week != expected) return const [];

      var number = state.lastIssueNumber;
      final written = <CoverArchiveIssue>[];
      CoverArchiveWeek? through;
      for (final issue in decided) {
        if (through != null && issue.week != through.next) break;
        final row = issue.isPublished ? issue.numbered(++number) : issue;
        await txn.insert(_issues, _rowOf(row));
        written.add(row);
        through = issue.week;
      }
      await txn.update(_state, {
        'decided_through': through!.id,
        'last_issue_number': number,
      }, where: 'id = 1');
      return written;
    });
  }

  static CoverArchiveState? _stateOf(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return null;
    final row = rows.single;
    final first = CoverArchiveWeek.tryParse(row['first_week_start'] as String?);
    final activated = DateTime.tryParse(
      row['activated_at_utc'] as String? ?? '',
    );
    if (first == null || activated == null) return null;
    return CoverArchiveState(
      activatedAtUtc: activated.toUtc(),
      firstWeek: first,
      decidedThrough: CoverArchiveWeek.tryParse(
        row['decided_through'] as String?,
      ),
      lastIssueNumber: row['last_issue_number'] as int? ?? 0,
    );
  }

  static Map<String, Object?> _rowOf(CoverArchiveIssue issue) {
    final chart = issue.chart;
    return {
      'week_start': issue.week.id,
      'week_end': issue.week.sundayId,
      'status': issue.status.name,
      'issue_number': issue.issueNumber,
      'unpublished_reason': issue.unpublishedReason?.name,
      'artist_id': issue.artistId,
      'artist_name': issue.artistName,
      'artwork_path': issue.artworkPath,
      'headline_id': issue.headlineId,
      'headline': issue.headline,
      'streams': issue.streams,
      'listening_ms': issue.listeningTime.inMilliseconds,
      'is_outright_leader': issue.isOutrightLeader ? 1 : 0,
      'top_song_id': issue.topSongId,
      'top_song_title': issue.topSongTitle,
      'top_song_streams': issue.topSongStreams,
      'chart_week_start_utc': chart?.weekStartUtc.toUtc().toIso8601String(),
      'chart_week_end_utc': chart?.weekEndUtc.toUtc().toIso8601String(),
      'chart_song_id': chart?.songId,
      'chart_song_title': chart?.songTitle,
      'chart_rank': chart?.rank,
      'finalized_at_utc': issue.finalizedAtUtc.toUtc().toIso8601String(),
    };
  }

  /// A stored row; null if it cannot be read (it is then not shown).
  static CoverArchiveIssue? _issueOf(Map<String, Object?> row) {
    final week = CoverArchiveWeek.tryParse(row['week_start'] as String?);
    final finalized = DateTime.tryParse(
      row['finalized_at_utc'] as String? ?? '',
    );
    final status = CoverArchiveStatus.values
        .where((s) => s.name == row['status'])
        .firstOrNull;
    if (week == null || finalized == null || status == null) return null;
    if (status == CoverArchiveStatus.unpublished) {
      return CoverArchiveIssue.unpublished(
        week: week,
        reason:
            CoverArchiveUnpublishedReason.fromName(row['unpublished_reason']) ??
            CoverArchiveUnpublishedReason.noListening,
        finalizedAtUtc: finalized.toUtc(),
      );
    }
    final chartStart = DateTime.tryParse(
      row['chart_week_start_utc'] as String? ?? '',
    );
    final chartEnd = DateTime.tryParse(
      row['chart_week_end_utc'] as String? ?? '',
    );
    final chartTitle = row['chart_song_title'] as String?;
    final chartRank = row['chart_rank'] as int?;
    return CoverArchiveIssue(
      week: week,
      status: status,
      finalizedAtUtc: finalized.toUtc(),
      issueNumber: row['issue_number'] as int?,
      artistId: row['artist_id'] as String?,
      artistName: row['artist_name'] as String?,
      artworkPath: row['artwork_path'] as String?,
      headlineId: row['headline_id'] as String?,
      headline: row['headline'] as String?,
      streams: row['streams'] as int? ?? 0,
      listeningTime: Duration(milliseconds: row['listening_ms'] as int? ?? 0),
      isOutrightLeader: row['is_outright_leader'] == 1,
      topSongId: row['top_song_id'] as String?,
      topSongTitle: row['top_song_title'] as String?,
      topSongStreams: row['top_song_streams'] as int?,
      chart:
          chartStart != null &&
              chartEnd != null &&
              chartTitle != null &&
              chartRank != null
          ? CoverArchiveChartContext(
              weekStartUtc: chartStart.toUtc(),
              weekEndUtc: chartEnd.toUtc(),
              songId: row['chart_song_id'] as String?,
              songTitle: chartTitle,
              rank: chartRank,
            )
          : null,
    );
  }
}

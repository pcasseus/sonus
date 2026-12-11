import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_tables.dart';
import '../../../core/database/schema/sonus100_schema.dart';
import '../../library/data/repositories/merge_history_remap.dart';
import '../domain/listening_facts.dart';

/// The two ways the facts are read, so services can be tested without
/// SQLite.
abstract interface class ListeningFactsReader {
  /// Every song with at least one counted qualified play, as of [nowUtc].
  /// Lifetime totals do not yet include adjustments ([withAdjustments]).
  Future<Map<String, SongListeningFacts>> songFacts({required DateTime nowUtc});

  /// Every finalized week of [chartType] (`songs` or `albums`), official
  /// positions only, oldest first, with merged ids following their merge.
  Future<List<FinalizedChartWeek>> finalizedWeeks(String chartType);

  /// Each song's primary and co-primary artists (never featured or guest
  /// artists), for songs whose credits name them.
  Future<Map<String, Set<String>>> mainArtistCredits();
}

/// Sonus App Update 1.6: one grouped query for every song's plays, and one
/// joined query for the whole finalized chart history (never one query per
/// week or per song).
class SqliteListeningFactsReader implements ListeningFactsReader {
  SqliteListeningFactsReader(this._db);

  final DatabaseExecutor _db;

  @override
  Future<Map<String, SongListeningFacts>> songFacts({
    required DateTime nowUtc,
  }) async {
    final now = nowUtc.toUtc();
    String since(int days) =>
        now.subtract(Duration(days: days)).toIso8601String();
    final recentStart = since(ListeningWindows.recentDays);
    final windows = ListeningWindows.days;
    // Times are stored as UTC ISO-8601 text, so text order is time order
    // to the second; day windows never depend on sub-second order.
    final rows = await _db.rawQuery(
      '''
      SELECT song_id,
        COUNT(*) AS total,
        MIN(qualified_at) AS first_at,
        MAX(qualified_at) AS last_at,
        ${[for (final d in windows) 'SUM(CASE WHEN qualified_at >= ? THEN 1 ELSE 0 END) AS w$d'].join(',\n        ')},
        MAX(CASE WHEN qualified_at < ? THEN qualified_at END) AS before_recent,
        MIN(CASE WHEN qualified_at >= ? THEN qualified_at END) AS first_recent
      FROM ${DatabaseTables.qualifiedPlays}
      WHERE ${Sonus100Schema.countedPlay('id')}
      GROUP BY song_id
      ''',
      [for (final d in windows) since(d), recentStart, recentStart],
    );
    return {
      for (final row in rows)
        row['song_id']! as String: SongListeningFacts(
          songId: row['song_id']! as String,
          lifetimeStreams: (row['total']! as num).toInt(),
          firstQualifiedAt: _time(row['first_at']),
          lastQualifiedAt: _time(row['last_at']),
          windowStreams: {
            for (final d in windows) d: ((row['w$d'] as num?) ?? 0).toInt(),
          },
          lastBeforeRecentAt: _time(row['before_recent']),
          firstRecentAt: _time(row['first_recent']),
        ),
    };
  }

  @override
  Future<List<FinalizedChartWeek>> finalizedWeeks(String chartType) async {
    final rows = await _db.rawQuery(
      '''
      SELECT s.week_start_utc, s.week_end_utc, s.provenance,
        e.entity_id, e.rank, e.title, e.artist_id, e.artist_name,
        e.album_title
      FROM ${DatabaseTables.chartSnapshots} s
      JOIN ${DatabaseTables.chartEntries} e ON e.chart_snapshot_id = s.id
      WHERE s.chart_type = ? AND s.finalized_at IS NOT NULL AND e.rank <= 100
      ORDER BY s.week_start_utc ASC, e.rank ASC
      ''',
      [chartType],
    );
    final remap = await MergeHistoryRemap.load(_db);
    final chainKey = chartType == 'albums' ? 'albums' : 'songs';
    final weeks = <FinalizedChartWeek>[];
    String? currentStart;
    var entries = <FinalizedChartEntry>[];
    var seen = <String>{};
    Map<String, Object?>? head;

    void close() {
      final h = head;
      if (h == null) return;
      weeks.add(
        FinalizedChartWeek(
          weekStartUtc: DateTime.parse(h['week_start_utc']! as String).toUtc(),
          weekEndUtc: DateTime.parse(h['week_end_utc']! as String).toUtc(),
          entries: entries,
          verified: h['provenance'] != 'unverified',
        ),
      );
    }

    for (final row in rows) {
      final start = row['week_start_utc']! as String;
      if (start != currentStart) {
        close();
        currentStart = start;
        head = row;
        entries = [];
        seen = {};
      }
      final id =
          remap.chains.resolveValue(chainKey, row['entity_id']) ??
          row['entity_id']! as String;
      // Two merged duplicates on one week count once, at the better rank
      // (rows arrive rank ascending).
      if (!seen.add(id)) continue;
      entries.add(
        FinalizedChartEntry(
          entityId: id,
          rank: (row['rank']! as num).toInt(),
          title: row['title'] as String? ?? '',
          artistId: row['artist_id'] as String?,
          artistName: row['artist_name'] as String?,
          albumTitle: row['album_title'] as String?,
        ),
      );
    }
    close();
    return weeks;
  }

  @override
  Future<Map<String, Set<String>>> mainArtistCredits() async {
    final rows = await _db.query(
      DatabaseTables.songArtistCredits,
      columns: ['song_id', 'artist_id'],
      where: "artist_id IS NOT NULL AND role IN ('primary', 'coPrimary')",
    );
    final out = <String, Set<String>>{};
    for (final row in rows) {
      out
          .putIfAbsent(row['song_id']! as String, () => <String>{})
          .add(row['artist_id']! as String);
    }
    return out;
  }

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toUtc() : null;
}

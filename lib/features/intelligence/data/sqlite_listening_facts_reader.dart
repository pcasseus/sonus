import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_tables.dart';
import '../../../core/database/schema/sonus100_schema.dart';
import '../domain/listening_facts.dart';

/// The two ways the facts are read, so services can be tested without
/// SQLite.
abstract interface class ListeningFactsReader {
  /// Every song with at least one counted qualified play, as of [nowUtc].
  /// Lifetime totals do not yet include adjustments ([withAdjustments]).
  Future<Map<String, SongListeningFacts>> songFacts({required DateTime nowUtc});

  /// Each song's primary and co-primary artists (never featured or guest
  /// artists), for songs whose credits name them.
  Future<Map<String, Set<String>>> mainArtistCredits();
}

/// Sonus App Update 1.6: one grouped query for every song's plays (never
/// one query per song). Chart weeks come from the Sonus 100's history
/// ([Sonus100ChartWeeks]), not from here.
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

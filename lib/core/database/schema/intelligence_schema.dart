import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Sonus App Update 1.6 (Intelligence, Playlists & Records), local schema
/// v54. Six new, empty tables; no existing row or table is changed.
///
/// - `living_playlists`: the listener's own rule-driven playlists. Only the
///   definition is stored; membership is always worked out from listening
///   history and finalized charts, so playback never writes here.
/// - `playlist_exclusions`: songs the listener removed by hand from a
///   Living Playlist or a Made by Sonus collection. `playlist_key` is a
///   Living Playlist id or a collection key (`sonus:<preset>`), so no
///   foreign key: Made by Sonus collections have no row of their own.
/// - `playlist_presentations`: the vinyl sleeve chosen for any playlist
///   (manual, Living or Made by Sonus), as versioned JSON. Kept apart from
///   `playlists` on purpose: new columns there would be dropped and
///   re-uploaded by older clients' playlist sync.
/// - `chart_forecast_snapshots` / `chart_forecast_entries`: the Monday,
///   Wednesday and final forecast editions of a Sonus 100 week. Read-only
///   once written (triggers), and never mixed with the official chart
///   tables, which stay the historical authority.
/// - `editorial_posts`: Sonus Base's published Moments, each written once
///   under a stable id (its deduplication key) with the words and numbers
///   it was published with, so a restart, restore or sync never tells a
///   story twice or tells it differently. Predictions are marked
///   `speculative` and never confirm a record.
abstract final class IntelligenceSchema {
  static const String livingPlaylists = DatabaseTables.livingPlaylists;
  static const String exclusions = DatabaseTables.playlistExclusions;
  static const String presentations = DatabaseTables.playlistPresentations;
  static const String forecastSnapshots = DatabaseTables.chartForecastSnapshots;
  static const String forecastEntries = DatabaseTables.chartForecastEntries;
  static const String editorialPosts = DatabaseTables.editorialPosts;
  static const String editorialPostsImmutableTrigger =
      'editorial_posts_immutable';

  static const String forecastSnapshotsImmutableTrigger =
      'chart_forecast_snapshots_immutable';
  static const String forecastEntriesImmutableTrigger =
      'chart_forecast_entries_immutable';

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $livingPlaylists (
        id TEXT PRIMARY KEY NOT NULL CHECK (length(trim(id)) > 0),
        name TEXT NOT NULL CHECK (length(trim(name)) > 0),
        rules_json TEXT NOT NULL CHECK (length(rules_json) > 0),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $exclusions (
        playlist_key TEXT NOT NULL CHECK (length(trim(playlist_key)) > 0),
        song_id TEXT NOT NULL CHECK (length(trim(song_id)) > 0),
        created_at TEXT NOT NULL,
        PRIMARY KEY (playlist_key, song_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $presentations (
        playlist_key TEXT PRIMARY KEY NOT NULL
          CHECK (length(trim(playlist_key)) > 0),
        style_json TEXT NOT NULL CHECK (length(style_json) > 0),
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $forecastSnapshots (
        chart_type TEXT NOT NULL CHECK (chart_type IN ('songs', 'albums')),
        week_start_utc TEXT NOT NULL,
        edition TEXT NOT NULL CHECK (edition IN ('early', 'midweek', 'final')),
        week_end_utc TEXT NOT NULL,
        generated_at_utc TEXT NOT NULL,
        rules_version INTEGER NOT NULL CHECK (rules_version >= 1),
        chart_size INTEGER NOT NULL CHECK (chart_size BETWEEN 1 AND 100),
        status TEXT NOT NULL CHECK (status IN ('ready', 'insufficientData')),
        week_play_count INTEGER NOT NULL CHECK (week_play_count >= 0),
        entry_count INTEGER NOT NULL CHECK (entry_count BETWEEN 0 AND 100),
        PRIMARY KEY (chart_type, week_start_utc, edition)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $forecastEntries (
        chart_type TEXT NOT NULL,
        week_start_utc TEXT NOT NULL,
        edition TEXT NOT NULL,
        rank INTEGER NOT NULL CHECK (rank BETWEEN 1 AND 100),
        entity_id TEXT NOT NULL CHECK (length(trim(entity_id)) > 0),
        title TEXT NOT NULL,
        artist_id TEXT,
        artist_name TEXT,
        album_title TEXT,
        current_total INTEGER NOT NULL CHECK (current_total >= 0),
        projected_total INTEGER NOT NULL CHECK (projected_total >= 0),
        low_total INTEGER NOT NULL CHECK (low_total >= 0),
        high_total INTEGER NOT NULL CHECK (high_total >= low_total),
        best_rank INTEGER NOT NULL CHECK (best_rank >= 1),
        worst_rank INTEGER NOT NULL CHECK (worst_rank >= best_rank),
        week_streams INTEGER NOT NULL CHECK (week_streams >= 0),
        previous_rank INTEGER CHECK (previous_rank IS NULL OR previous_rank >= 1),
        peak_rank INTEGER CHECK (peak_rank IS NULL OR peak_rank >= 1),
        weeks_on_chart INTEGER NOT NULL CHECK (weeks_on_chart >= 0),
        movement TEXT NOT NULL
          CHECK (movement IN ('newEntry', 'reentry', 'up', 'down', 'same')),
        PRIMARY KEY (chart_type, week_start_utc, edition, rank),
        FOREIGN KEY (chart_type, week_start_utc, edition)
          REFERENCES $forecastSnapshots (chart_type, week_start_utc, edition)
          ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $editorialPosts (
        post_id TEXT PRIMARY KEY NOT NULL CHECK (length(trim(post_id)) > 0),
        publisher TEXT NOT NULL CHECK (length(trim(publisher)) > 0),
        kind TEXT NOT NULL CHECK (length(trim(kind)) > 0),
        chart_type TEXT CHECK (chart_type IS NULL OR
          chart_type IN ('songs', 'albums')),
        occurred_at_utc TEXT NOT NULL,
        speculative INTEGER NOT NULL CHECK (speculative IN (0, 1)),
        headline TEXT NOT NULL CHECK (length(trim(headline)) > 0),
        body TEXT,
        kicker TEXT NOT NULL,
        status TEXT NOT NULL,
        subject_json TEXT NOT NULL,
        facts_json TEXT NOT NULL,
        created_at_utc TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_editorial_posts_occurred
      ON $editorialPosts (occurred_at_utc)
    ''');
    for (final (trigger, table, message) in [
      (
        forecastSnapshotsImmutableTrigger,
        forecastSnapshots,
        'A published chart forecast is never changed.',
      ),
      (
        forecastEntriesImmutableTrigger,
        forecastEntries,
        'A published chart forecast is never changed.',
      ),
      (
        editorialPostsImmutableTrigger,
        editorialPosts,
        'A published Moment is never changed.',
      ),
    ]) {
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS $trigger
        BEFORE UPDATE ON $table
        BEGIN
          SELECT RAISE(ABORT, '$message');
        END
      ''');
    }
  }
}

import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// The Sonus Cover Archive (App Update 1.4, database version 49): one
/// official Artist cover per calendar week, Monday to Sunday in local time.
///
/// [issuesTable] holds one row per week, written once when the week has
/// ended and never changed: a trigger refuses every UPDATE. A week without
/// enough listening is stored as unpublished, so it is never decided again.
/// Rows hold their own snapshot (names, headline, counts, chart context)
/// with no foreign key, like published Moments: later library edits never
/// rewrite an issue. Permanent deletion removes the issues of what it
/// deletes; nothing else removes one. Kept in local backups; not synced
/// (cloud sync is deferred).
///
/// [stateTable] is device bookkeeping: when the archive began (its first
/// week is the week it began in; earlier weeks are never backfilled) and
/// the latest week decided, so a week removed by a deletion or missing
/// from a restored backup is never decided again from changed data.
abstract final class MagazineCoverArchiveSchema {
  static const String issuesTable = DatabaseTables.magazineCoverIssues;
  static const String stateTable = DatabaseTables.magazineCoverArchiveState;
  static const String immutableTrigger = 'magazine_cover_issues_immutable';

  static const String datePattern =
      "'[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'";

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $issuesTable (
        week_start TEXT PRIMARY KEY NOT NULL
          CHECK (week_start GLOB $datePattern),
        week_end TEXT NOT NULL CHECK (week_end GLOB $datePattern),
        status TEXT NOT NULL CHECK (status IN ('published', 'unpublished')),
        issue_number INTEGER UNIQUE CHECK (issue_number >= 1),
        unpublished_reason TEXT CHECK (unpublished_reason IS NULL
          OR unpublished_reason IN
            ('noListening', 'belowThreshold', 'noReliableName')),
        artist_id TEXT,
        artist_name TEXT,
        artwork_path TEXT,
        headline_id TEXT,
        headline TEXT,
        streams INTEGER NOT NULL DEFAULT 0 CHECK (streams >= 0),
        listening_ms INTEGER NOT NULL DEFAULT 0 CHECK (listening_ms >= 0),
        is_outright_leader INTEGER NOT NULL DEFAULT 0
          CHECK (is_outright_leader IN (0, 1)),
        top_song_id TEXT,
        top_song_title TEXT,
        top_song_streams INTEGER CHECK (top_song_streams IS NULL
          OR top_song_streams >= 1),
        chart_week_start_utc TEXT,
        chart_week_end_utc TEXT,
        chart_song_id TEXT,
        chart_song_title TEXT,
        chart_rank INTEGER CHECK (chart_rank IS NULL
          OR chart_rank BETWEEN 1 AND 100),
        finalized_at_utc TEXT NOT NULL,
        CHECK ((status = 'published') = (issue_number IS NOT NULL)),
        CHECK ((status = 'unpublished') = (unpublished_reason IS NOT NULL)),
        CHECK (status = 'unpublished' OR (artist_id IS NOT NULL
          AND artist_name IS NOT NULL AND headline_id IS NOT NULL
          AND headline IS NOT NULL AND streams >= 1)),
        CHECK ((top_song_id IS NULL) = (top_song_title IS NULL)),
        CHECK ((chart_rank IS NULL) = (chart_song_title IS NULL)),
        CHECK ((chart_rank IS NULL) = (chart_week_start_utc IS NULL))
      )
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS $immutableTrigger
      BEFORE UPDATE ON $issuesTable
      BEGIN
        SELECT RAISE(ABORT, 'A finalized cover issue is never changed.');
      END
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $stateTable (
        id INTEGER PRIMARY KEY NOT NULL CHECK (id = 1),
        activated_at_utc TEXT NOT NULL,
        first_week_start TEXT NOT NULL
          CHECK (first_week_start GLOB $datePattern),
        decided_through TEXT CHECK (decided_through IS NULL
          OR decided_through GLOB $datePattern),
        last_issue_number INTEGER NOT NULL DEFAULT 0
          CHECK (last_issue_number >= 0)
      )
    ''');
  }
}

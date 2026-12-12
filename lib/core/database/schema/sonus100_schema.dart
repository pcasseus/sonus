import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// The lifetime Sonus 100's recorded history and its correction ledger
/// (App Update 1.5 Expression, B7; database version 50). Five new, empty
/// tables; no existing row or table changes.
///
/// History:
/// - [snapshotsTable]: one row per chart type and week, written once when
///   the week closes (Sunday 00:00 local) and never changed. It records the
///   lifetime standings as they stood at the close. Weeks that closed before
///   the history began are never backfilled.
/// - [entriesTable]: the Top 100 of each snapshot, with its own copy of
///   names (no foreign key to the library), like published Moments.
/// - [stateTable]: device bookkeeping. When the history began, and the
///   latest week recorded, so a week removed by a restore is never recorded
///   again from changed data.
///
/// Corrections (Chart Administration):
/// - [correctionsTable]: an append-only ledger. Listening events are never
///   changed or deleted by a correction; totals apply the ledger when read.
///   Undo is a new row that names the row it reverses (at most once).
/// - [correctionPlaysTable]: the plays a session removal excludes, kept
///   with the correction for its audit.
abstract final class Sonus100Schema {
  static const String snapshotsTable = DatabaseTables.sonus100WeekSnapshots;
  static const String entriesTable = DatabaseTables.sonus100WeekEntries;
  static const String stateTable = DatabaseTables.sonus100HistoryState;
  static const String correctionsTable = DatabaseTables.chartCorrections;
  static const String correctionPlaysTable =
      DatabaseTables.chartCorrectionPlays;

  static const String snapshotsImmutableTrigger =
      'sonus100_week_snapshots_immutable';
  static const String entriesImmutableTrigger =
      'sonus100_week_entries_immutable';
  static const String correctionsImmutableTrigger =
      'chart_corrections_immutable';
  static const String correctionPlaysImmutableTrigger =
      'chart_correction_plays_immutable';

  /// SQL that is true when the qualified play whose id is [playIdColumn] is
  /// excluded from statistics by an active (not undone) session removal.
  static String excludedPlay(String playIdColumn) =>
      '$playIdColumn IN (SELECT cp.play_id FROM $correctionPlaysTable cp '
      'WHERE NOT EXISTS (SELECT 1 FROM $correctionsTable u '
      'WHERE u.reverses_id = cp.correction_id))';

  /// SQL that is true when the play is counted (see [excludedPlay]).
  static String countedPlay(String playIdColumn) =>
      'NOT (${excludedPlay(playIdColumn)})';

  /// SQL that is true when the playback session whose id is
  /// [sessionIdColumn] has no play excluded by an active session removal.
  /// [sessionIdColumn] must be table-qualified (`playback_sessions.id`): a
  /// bare name would bind to the subquery's own columns.
  ///
  /// 1.6 production polish (owner direction 2026-12-12): a removed stream
  /// no longer influences any active listening history or statistic, its
  /// listening time and its Listening History entry included, from the
  /// moment it is removed until RemovedStreamPurge deletes it.
  static String countedSession(String sessionIdColumn) =>
      'NOT EXISTS (SELECT 1 FROM ${DatabaseTables.qualifiedPlays} rq '
      'WHERE rq.playback_session_id = $sessionIdColumn AND '
      '${excludedPlay('rq.id')})';

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $snapshotsTable (
        chart_type TEXT NOT NULL CHECK (chart_type IN ('songs', 'albums')),
        week_start_utc TEXT NOT NULL,
        week_end_utc TEXT NOT NULL,
        recorded_at_utc TEXT NOT NULL,
        rules_version INTEGER NOT NULL CHECK (rules_version >= 1),
        source_play_count INTEGER NOT NULL CHECK (source_play_count >= 0),
        correction_count INTEGER NOT NULL CHECK (correction_count >= 0),
        entry_count INTEGER NOT NULL
          CHECK (entry_count BETWEEN 0 AND 100),
        PRIMARY KEY (chart_type, week_start_utc),
        CHECK (week_end_utc > week_start_utc)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $entriesTable (
        chart_type TEXT NOT NULL,
        week_start_utc TEXT NOT NULL,
        rank INTEGER NOT NULL CHECK (rank BETWEEN 1 AND 100),
        entity_id TEXT NOT NULL,
        title TEXT NOT NULL,
        artist_id TEXT,
        artist_name TEXT NOT NULL,
        album_title TEXT,
        lifetime_streams INTEGER NOT NULL CHECK (lifetime_streams >= 1),
        previous_rank INTEGER CHECK (previous_rank IS NULL
          OR previous_rank BETWEEN 1 AND 100),
        movement TEXT NOT NULL
          CHECK (movement IN ('up', 'down', 'same', 'newEntry', 'reentry')),
        peak_rank INTEGER NOT NULL CHECK (peak_rank BETWEEN 1 AND 100),
        weeks_on_chart INTEGER NOT NULL CHECK (weeks_on_chart >= 1),
        PRIMARY KEY (chart_type, week_start_utc, rank),
        UNIQUE (chart_type, week_start_utc, entity_id),
        FOREIGN KEY (chart_type, week_start_utc)
          REFERENCES $snapshotsTable (chart_type, week_start_utc)
          ON DELETE CASCADE,
        CHECK ((movement IN ('newEntry', 'reentry'))
          = (previous_rank IS NULL)),
        CHECK (peak_rank <= rank)
      )
    ''');
    for (final (trigger, table) in [
      (snapshotsImmutableTrigger, snapshotsTable),
      (entriesImmutableTrigger, entriesTable),
    ]) {
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS $trigger
        BEFORE UPDATE ON $table
        BEGIN
          SELECT RAISE(ABORT, 'A recorded Sonus 100 week is never changed.');
        END
      ''');
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $stateTable (
        id INTEGER PRIMARY KEY NOT NULL CHECK (id = 1),
        activated_at_utc TEXT NOT NULL,
        first_week_start_utc TEXT NOT NULL,
        recorded_through_utc TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $correctionsTable (
        id TEXT PRIMARY KEY NOT NULL CHECK (length(trim(id)) > 0),
        song_id TEXT NOT NULL CHECK (length(trim(song_id)) > 0),
        kind TEXT NOT NULL
          CHECK (kind IN ('adjust', 'removeSessions', 'reset', 'undo')),
        count_delta INTEGER NOT NULL,
        play_count INTEGER NOT NULL DEFAULT 0 CHECK (play_count >= 0),
        reverses_id TEXT UNIQUE REFERENCES $correctionsTable (id)
          ON DELETE CASCADE,
        previous_total INTEGER NOT NULL CHECK (previous_total >= 0),
        resulting_total INTEGER NOT NULL CHECK (resulting_total >= 0),
        reason TEXT,
        song_title TEXT NOT NULL,
        artist_name TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        CHECK ((kind = 'undo') = (reverses_id IS NOT NULL)),
        CHECK (kind <> 'adjust' OR count_delta < 0),
        CHECK (kind <> 'reset' OR count_delta <= 0),
        CHECK (kind <> 'removeSessions'
          OR (count_delta = 0 AND play_count >= 1)),
        CHECK (reverses_id IS NULL OR reverses_id <> id)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_chart_corrections_song
      ON $correctionsTable (song_id, created_at_utc)
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $correctionPlaysTable (
        correction_id TEXT NOT NULL
          REFERENCES $correctionsTable (id) ON DELETE CASCADE,
        play_id TEXT NOT NULL,
        song_id TEXT NOT NULL,
        qualified_at TEXT NOT NULL,
        PRIMARY KEY (correction_id, play_id)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_chart_correction_plays_play
      ON $correctionPlaysTable (play_id)
    ''');
    for (final (trigger, table) in [
      (correctionsImmutableTrigger, correctionsTable),
      (correctionPlaysImmutableTrigger, correctionPlaysTable),
    ]) {
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS $trigger
        BEFORE UPDATE ON $table
        BEGIN
          SELECT RAISE(ABORT, 'A chart correction is never changed.');
        END
      ''');
    }
  }
}

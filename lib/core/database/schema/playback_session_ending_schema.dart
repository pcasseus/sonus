import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Sonus 1.7 D3 (local schema v58): how a listening session ended, when a
/// transition setting (crossfade, Fusion, skip silence) was on. One new,
/// empty table; no existing row or table is changed, and
/// `playback_sessions` and its cloud payload stay exactly as they were
/// (decision document §1.5, §7.1).
///
/// - The legacy `end_reason` keeps its fixed set; a handoff is written there
///   as `completed`, and `ending_kind` says what really happened.
/// - Written once when a session ends and never rewritten. Sessions without
///   a record (everything before 1.7, and everything while the settings are
///   off) keep their legacy meaning (R-11).
/// - Device-local in 1.7, like other diagnostics: never backed up, restored
///   or synced. A restore replaces the listening history, and the records of
///   the sessions it replaces go with them (ON DELETE CASCADE), as do those
///   of a song's sessions when it is permanently deleted.
/// - The `*_ms` diagnostics never count toward anything: credited time is
///   the session's `listened_duration_ms`, and audible-but-uncredited time
///   is recorded only to check the engine.
///
/// `CREATE TABLE/INDEX IF NOT EXISTS`, so running it again changes nothing.
/// No downgrade handler: a version 58 database opened by an older build is
/// unsupported (tool/install-device.ps1 refuses downgrades).
abstract final class PlaybackSessionEndingSchema {
  static const String table = DatabaseTables.playbackSessionEndings;
  static const String kindIndex = 'idx_playback_session_endings_kind';

  /// Permanent names (`PlaybackEndingKind`).
  static const List<String> endingKinds = [
    'naturalCompletion',
    'fusionHandoff',
    'crossfadeHandoff',
    'userSkip',
    'editEnd',
    'stopped',
    'interrupted',
    'failed',
  ];

  /// Permanent names (`TransitionKind`).
  static const List<String> transitionKinds = [
    'gapless',
    'cut',
    'fade',
    'blend',
  ];

  static Future<void> create(DatabaseExecutor db) async {
    String list(List<String> values) => values.map((v) => "'$v'").join(', ');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $table (
        playback_session_id TEXT PRIMARY KEY NOT NULL
          REFERENCES ${DatabaseTables.playbackSessions}(id)
          ON UPDATE CASCADE ON DELETE CASCADE,
        ending_kind TEXT NOT NULL
          CHECK (ending_kind IN (${list(endingKinds)})),
        transition_kind TEXT CHECK (transition_kind IS NULL
          OR transition_kind IN (${list(transitionKinds)})),
        crossover_at TEXT
          CHECK (crossover_at IS NULL OR length(crossover_at) > 0),
        credited_ms INTEGER NOT NULL CHECK (credited_ms >= 0),
        audible_ms INTEGER NOT NULL CHECK (audible_ms >= credited_ms),
        incoming_audible_before_credit_ms INTEGER
          CHECK (incoming_audible_before_credit_ms IS NULL
            OR incoming_audible_before_credit_ms >= 0),
        outgoing_audible_after_credit_ms INTEGER
          CHECK (outgoing_audible_after_credit_ms IS NULL
            OR outgoing_audible_after_credit_ms >= 0),
        effective_end_ms INTEGER
          CHECK (effective_end_ms IS NULL OR effective_end_ms >= 0),
        outgoing_reached_effective_end INTEGER
          CHECK (outgoing_reached_effective_end IS NULL
            OR outgoing_reached_effective_end IN (0, 1)),
        dropped_content_ms INTEGER NOT NULL DEFAULT 0
          CHECK (dropped_content_ms >= 0),
        trimmed_leading_ms INTEGER NOT NULL DEFAULT 0
          CHECK (trimmed_leading_ms >= 0),
        trimmed_trailing_ms INTEGER NOT NULL DEFAULT 0
          CHECK (trimmed_trailing_ms >= 0),
        audio_edit_id TEXT
          CHECK (audio_edit_id IS NULL OR length(audio_edit_id) > 0),
        deck_frames INTEGER CHECK (deck_frames IS NULL OR deck_frames >= 0),
        CHECK ((ending_kind IN ('fusionHandoff', 'crossfadeHandoff'))
          = (crossover_at IS NOT NULL)),
        CHECK (ending_kind <> 'editEnd' OR audio_edit_id IS NOT NULL)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $kindIndex
      ON $table(ending_kind)
    ''');
  }
}

import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Stage 2 (Moments compatibility migration, database version 52; 51 on
/// its own branch, renumbered on chart-admin-phase3): what a
/// restored install needs to tell every published Moment exactly as it was
/// first told. Two new, empty tables; every existing row is untouched.
///
/// - `moment_rule_starts`: where each Moments rule started on this install
///   (`milestone_cadence_1_5`, `chronicle_1_1`, ...), mirrored from the
///   device preferences that remain the source of truth
///   (MomentRulesActivation). Kept in local backups and in the cloud
///   archive (`moment_rule_start`), so a restore brings them back; a start
///   from a backup or another device is adopted only by the earlier-only
///   rule (MomentRulesActivation.reconcileStarts).
/// - `moment_story_wordings`: the exact words of each published story, as
///   first shown (headline, byline, body, badges), keyed by a hash of the
///   story id, with the Moments it tells. A story with a row is always told
///   with these words; one without is told from its facts, as before.
///   Kept in local backups and in the cloud archive (`moment_wording`);
///   removed with the Moments it tells when they are permanently deleted.
///
/// No foreign keys: like chart_moment_events, removing a library row never
/// deletes published history.
abstract final class MomentRecordsSchema {
  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseTables.momentRuleStarts} (
        name TEXT PRIMARY KEY NOT NULL CHECK (length(name) BETWEEN 1 AND 64),
        from_utc TEXT NOT NULL CHECK (length(from_utc) > 0)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseTables.momentStoryWordings} (
        story_key TEXT PRIMARY KEY NOT NULL,
        story_id TEXT NOT NULL,
        family TEXT NOT NULL,
        event_keys TEXT NOT NULL DEFAULT '[]',
        occurred_at TEXT NOT NULL,
        publisher TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        headline TEXT NOT NULL CHECK (length(headline) > 0),
        body TEXT,
        kicker TEXT NOT NULL,
        status TEXT NOT NULL,
        captured_at TEXT NOT NULL
      )
    ''');
  }
}

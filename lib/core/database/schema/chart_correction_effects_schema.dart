import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// CHART-ADMIN PHASE 2 design, local schema v53 since CHART-ADMIN PHASE 3
/// (owner-authorised 2026-12-10): 51 Expression baseline, 52 Stage 2's
/// Moments records, 53 this. Local only; nothing deployed.
///
/// - `chart_corrections.received_at_utc`: when an entry reached this
///   device (set when a synced correction is applied here). Null means it
///   arrived when it was made, which is exact for every entry made here
///   and for every entry recorded before v53, so no existing row is
///   rewritten (the ledger is never changed).
/// - `chart_correction_effects`: what each correction did to the
///   published Moments (retracted, revised, recognised, withdrawn,
///   reinstated, re-earned), with the previously reported and corrected
///   facts. Never changed; a later correction or Undo adds effects.
/// - `chart_correction_effect_marks`: the ledger entries whose effects
///   have been worked out (so re-deriving never duplicates them).
/// - `chart_audit_standings`: the Sonus 100 rank and peak before and after,
///   as the review showed them when the correction was confirmed.
///
/// All three tables follow their correction: a permanent deletion of the
/// song removes them with it (foreign keys, ON DELETE CASCADE).
abstract final class ChartCorrectionEffectsSchema {
  static const String correctionsTable = DatabaseTables.chartCorrections;
  static const String effectsTable = DatabaseTables.chartCorrectionEffects;
  static const String marksTable = DatabaseTables.chartCorrectionEffectMarks;
  static const String standingsTable = DatabaseTables.chartAuditStandings;
  static const String receivedAtColumn = 'received_at_utc';

  static const String effectsImmutableTrigger =
      'chart_correction_effects_immutable';
  static const String standingsImmutableTrigger =
      'chart_audit_standings_immutable';

  static Future<void> create(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info($correctionsTable)');
    if (!columns.any((c) => c['name'] == receivedAtColumn)) {
      await db.execute(
        'ALTER TABLE $correctionsTable ADD COLUMN $receivedAtColumn TEXT',
      );
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $effectsTable (
        id TEXT PRIMARY KEY NOT NULL CHECK (length(trim(id)) > 0),
        cause_id TEXT NOT NULL
          REFERENCES $correctionsTable (id) ON DELETE CASCADE,
        kind TEXT NOT NULL CHECK (kind IN ('retracted', 'revised',
          'recognised', 'withdrawn', 'reinstated', 'reearned')),
        achievement_key TEXT NOT NULL CHECK (length(trim(achievement_key)) > 0),
        moment_id TEXT,
        cause_kind TEXT NOT NULL
          CHECK (cause_kind IN ('adjust', 'removeSessions', 'reset', 'undo')),
        cause_created_at_utc TEXT NOT NULL,
        cause_received_at_utc TEXT NOT NULL,
        recorded_at_utc TEXT NOT NULL,
        previous_json TEXT,
        corrected_json TEXT,
        CHECK (kind IN ('recognised', 'withdrawn') OR moment_id IS NOT NULL)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_chart_correction_effects_key
      ON $effectsTable (achievement_key)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_chart_correction_effects_cause
      ON $effectsTable (cause_id)
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $marksTable (
        entry_id TEXT PRIMARY KEY NOT NULL
          REFERENCES $correctionsTable (id) ON DELETE CASCADE,
        processed_at_utc TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $standingsTable (
        correction_id TEXT PRIMARY KEY NOT NULL
          REFERENCES $correctionsTable (id) ON DELETE CASCADE,
        rank_before INTEGER CHECK (rank_before IS NULL OR rank_before >= 1),
        rank_after INTEGER CHECK (rank_after IS NULL OR rank_after >= 1),
        peak_before INTEGER CHECK (peak_before IS NULL OR peak_before >= 1),
        peak_after INTEGER CHECK (peak_after IS NULL OR peak_after >= 1),
        recorded_at_utc TEXT NOT NULL
      )
    ''');
    for (final (trigger, table) in [
      (effectsImmutableTrigger, effectsTable),
      (standingsImmutableTrigger, standingsTable),
    ]) {
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS $trigger
        BEFORE UPDATE ON $table
        BEGIN
          SELECT RAISE(ABORT, 'A chart audit record is never changed.');
        END
      ''');
    }
  }
}

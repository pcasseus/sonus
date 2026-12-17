import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Sonus App Update 1.7 Audio Lab, F1-1 (local schema v55): the analysis
/// cache. One new, empty table; no existing row or table is changed.
///
/// Derived, device-local data: it is rebuilt by analysing the audio again,
/// so it is never backed up, restored or synced, and a restore leaves it as
/// it is (it has no link to songs, only to audio content).
///
/// - Keyed by `audio_signature`, the permanent audio identity of
///   `media_file_bindings` (BUG-09): retagging, renaming or moving a file
///   keeps it, and identical copies share one row. Today only MP3 files
///   have a signature, so only they can be cached (F1-1 report).
/// - `audio_full_hash`: the binding's SHA-256 of all audio bytes when it
///   was known. The signature samples the audio, so a known full hash that
///   disagrees makes the row stale.
/// - `analysis_version`: `AudioAnalysis.currentVersion` when analysed. A
///   row from another version is never returned as current.
/// - `status`: `complete` (every measurement known and trustworthy),
///   `partial` (some audio was not decoded or something is uncertain;
///   `limitations` and `reliability_flags` say what) or `failed` (the
///   content could not be analysed; no measurement is kept).
/// - Times are whole milliseconds, rounded down: a cached boundary never
///   claims more silence than was measured. NULL always means unknown,
///   never zero.
/// - `silence_trusted`: whether the silence boundaries may be acted on.
///   Only a complete analysis whose mono reduction did not cancel can be.
/// - Curves are binary (`AnalysisCurveCodec`); `diagnostics_json` keeps
///   the decode's completeness and trace.
/// - `tempo_bpm` … `vocal_likelihood` are reserved for later Fusion
///   analysis and stay NULL until a ticket writes them.
abstract final class AudioAnalysisSchema {
  static const String table = DatabaseTables.audioAnalysis;
  static const String versionIndex = 'idx_audio_analysis_version';

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $table (
        audio_signature TEXT PRIMARY KEY NOT NULL
          CHECK (length(audio_signature) > 0),
        audio_full_hash TEXT
          CHECK (audio_full_hash IS NULL OR length(audio_full_hash) > 0),
        analysis_version INTEGER NOT NULL CHECK (analysis_version >= 1),
        status TEXT NOT NULL CHECK (status IN ('complete', 'partial', 'failed')),
        mime TEXT,
        decoder_name TEXT,
        sample_rate INTEGER CHECK (sample_rate IS NULL OR sample_rate > 0),
        channels INTEGER CHECK (channels IS NULL OR channels > 0),
        analysis_sample_rate INTEGER
          CHECK (analysis_sample_rate IS NULL OR analysis_sample_rate > 0),
        declared_duration_ms INTEGER
          CHECK (declared_duration_ms IS NULL OR declared_duration_ms >= 0),
        decoded_duration_ms INTEGER
          CHECK (decoded_duration_ms IS NULL OR decoded_duration_ms >= 0),
        missing_ms INTEGER CHECK (missing_ms IS NULL OR missing_ms >= 0),
        leading_silence_ms INTEGER
          CHECK (leading_silence_ms IS NULL OR leading_silence_ms >= 0),
        trailing_silence_ms INTEGER
          CHECK (trailing_silence_ms IS NULL OR trailing_silence_ms >= 0),
        silence_trusted INTEGER NOT NULL DEFAULT 0
          CHECK (silence_trusted IN (0, 1)),
        integrated_lufs REAL,
        loudness_range_lu REAL
          CHECK (loudness_range_lu IS NULL OR loudness_range_lu >= 0),
        sample_peak_dbfs REAL,
        true_peak_dbtp REAL,
        energy_curve BLOB,
        loudness_curve BLOB,
        waveform_peaks BLOB,
        tempo_bpm REAL CHECK (tempo_bpm IS NULL OR tempo_bpm > 0),
        tempo_confidence REAL
          CHECK (tempo_confidence IS NULL
            OR (tempo_confidence >= 0 AND tempo_confidence <= 1)),
        beat_grid BLOB,
        downbeat_offsets BLOB,
        phrase_boundaries BLOB,
        vocal_likelihood BLOB,
        limitations TEXT NOT NULL DEFAULT '',
        reliability_flags TEXT NOT NULL DEFAULT '',
        diagnostics_json TEXT,
        failure_code TEXT
          CHECK (failure_code IS NULL OR length(failure_code) > 0),
        failure_message TEXT,
        analysed_at TEXT NOT NULL CHECK (length(analysed_at) > 0),
        CHECK ((status = 'failed') = (failure_code IS NOT NULL)),
        CHECK (status <> 'failed' OR (
          leading_silence_ms IS NULL AND trailing_silence_ms IS NULL
          AND integrated_lufs IS NULL AND loudness_range_lu IS NULL
          AND sample_peak_dbfs IS NULL AND true_peak_dbtp IS NULL
          AND energy_curve IS NULL AND loudness_curve IS NULL
          AND waveform_peaks IS NULL AND tempo_bpm IS NULL
          AND beat_grid IS NULL AND downbeat_offsets IS NULL
          AND phrase_boundaries IS NULL AND vocal_likelihood IS NULL)),
        CHECK (status <> 'complete' OR (
          decoded_duration_ms IS NOT NULL
          AND leading_silence_ms IS NOT NULL
          AND trailing_silence_ms IS NOT NULL)),
        CHECK (silence_trusted = 0 OR status = 'complete')
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $versionIndex
      ON $table(analysis_version)
    ''');
  }

  /// Local schema v59 (Sonus 1.7 Fusion key analysis): the
  /// `harmony_profile` column, the opening and closing pitch-class profiles
  /// with their confidences (`HarmonyProfileCodec`, 28 bytes). NULL means
  /// unknown; a failed row never holds one (checked on read, as SQLite
  /// cannot add a cross-column CHECK to an existing table).
  ///
  /// Additive and idempotent: it does nothing when the column exists, so a
  /// fresh install and every upgrade path end with the same table. The
  /// table is derived, device-local cache data, never backed up or synced.
  /// Reverting is `ALTER TABLE audio_analysis DROP COLUMN harmony_profile`
  /// (or dropping the cache, which is rebuilt by analysing again); no other
  /// row or table depends on it.
  static Future<void> addHarmonyProfile(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (columns.any((c) => c['name'] == harmonyProfileColumn)) return;
    await db.execute(
      'ALTER TABLE $table ADD COLUMN $harmonyProfileColumn BLOB '
      'CHECK ($harmonyProfileColumn IS NULL '
      'OR length($harmonyProfileColumn) = 28)',
    );
  }

  static const String harmonyProfileColumn = 'harmony_profile';
}

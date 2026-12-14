import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Sonus 1.7 AutoLyrics, AL1 (local schema v57): the per-song AutoLyrics
/// status. One new, empty table; no existing row or table is changed.
///
/// Device-local, like the analysis cache: it records what AutoLyrics found
/// and did on this device, never lyrics text. It is never backed up,
/// restored or synced; a restore leaves it as it is (and generated text,
/// which also stays on the device, owner decision O5, survives a restore
/// with it). A song's permanent deletion removes its row (ON DELETE CASCADE,
/// and the deletion service removes it itself); when duplicates merge, the
/// row follows the kept song unless that song has its own
/// (`MergeHistoryRemap.repointAutoLyrics`).
///
/// - `state`: `none` (missing usable synchronised lyrics was detected;
///   AutoLyrics has not run), `pending` (queued), `generated` (generated
///   text was stored), `withheld` (it ran, but the result was gated as
///   unreliable and nothing was stored), `failed` (`failure_code` says
///   why) or `skippedInstrumental` (it ran and found no singing).
/// - `need`: what detection found missing. `timing`: trusted plain text
///   exists and only its line timing is missing (AL2 alignment).
///   `transcription`: no trusted text (AL3).
/// - `method`: `alignment` (AL2: trusted text, generated timing) or
///   `transcription` (AL3: generated text and timing).
/// - `quality_tier`: the owner's quality tiers (2026-12-14). 1 =
///   experimental transcription, 2 = technically functional
///   synchronisation. Tier 3 (production-quality automatic lyrics) is not
///   met by any method, so it cannot be stored. Alignment is tier 2 and
///   transcription tier 1.
/// - `confidence`: the per-song confidence, 0 to 1 (the same number as the
///   generated text's `*_confidence`). It is a gating score, not a
///   validated accuracy measure (O3 is not approved).
/// - `lines_total` / `lines_timed`: lines in the text and lines given a
///   time; the rest were withheld rather than guessed.
/// - `engine`, `algorithm_version`: what produced the result.
/// - `audio_signature`: the song's binding identity when it ran (NULL when
///   unknown), and `source_text_hash` the SHA-256 of the plain text that
///   was aligned, so a changed file or text makes a result stale.
/// - `attempts`: how many runs were recorded; outcomes are recorded so
///   nothing retries in a loop.
///
/// `CREATE TABLE/INDEX IF NOT EXISTS`, so running it again changes nothing.
/// No downgrade handler: a version 57 database opened by an older build is
/// unsupported (tool/install-device.ps1 refuses downgrades).
abstract final class AutoLyricsSchema {
  static const String table = DatabaseTables.autoLyricsStatus;
  static const String stateIndex = 'idx_auto_lyrics_status_state';

  static const List<String> states = [
    'none',
    'pending',
    'generated',
    'withheld',
    'failed',
    'skippedInstrumental',
  ];

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $table (
        song_id TEXT PRIMARY KEY NOT NULL
          REFERENCES ${DatabaseTables.songs}(id) ON DELETE CASCADE,
        state TEXT NOT NULL CHECK (state IN ('none', 'pending', 'generated',
          'withheld', 'failed', 'skippedInstrumental')),
        need TEXT NOT NULL CHECK (need IN ('timing', 'transcription')),
        method TEXT
          CHECK (method IS NULL OR method IN ('alignment', 'transcription')),
        quality_tier INTEGER
          CHECK (quality_tier IS NULL OR quality_tier IN (1, 2)),
        confidence REAL
          CHECK (confidence IS NULL OR (confidence >= 0 AND confidence <= 1)),
        lines_total INTEGER CHECK (lines_total IS NULL OR lines_total >= 0),
        lines_timed INTEGER CHECK (lines_timed IS NULL OR (lines_timed >= 0
          AND (lines_total IS NULL OR lines_timed <= lines_total))),
        engine TEXT CHECK (engine IS NULL OR length(engine) > 0),
        algorithm_version INTEGER
          CHECK (algorithm_version IS NULL OR algorithm_version >= 1),
        audio_signature TEXT
          CHECK (audio_signature IS NULL OR length(audio_signature) > 0),
        source_text_hash TEXT
          CHECK (source_text_hash IS NULL OR length(source_text_hash) > 0),
        failure_code TEXT
          CHECK (failure_code IS NULL OR length(failure_code) > 0),
        attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
        detected_at TEXT NOT NULL CHECK (length(detected_at) > 0),
        processed_at TEXT,
        updated_at TEXT NOT NULL CHECK (length(updated_at) > 0),
        CHECK ((state = 'failed') = (failure_code IS NOT NULL)),
        CHECK (state NOT IN ('none', 'pending') OR (method IS NULL
          AND quality_tier IS NULL AND confidence IS NULL
          AND processed_at IS NULL)),
        CHECK (state IN ('none', 'pending') OR processed_at IS NOT NULL),
        CHECK (state <> 'generated' OR (method IS NOT NULL
          AND quality_tier IS NOT NULL AND confidence IS NOT NULL)),
        CHECK (method IS NULL OR quality_tier IS NULL
          OR (method = 'transcription' AND quality_tier = 1)
          OR (method = 'alignment' AND quality_tier = 2)),
        CHECK (method IS NULL OR method <> 'alignment' OR need = 'timing')
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $stateIndex
      ON $table(state)
    ''');
  }
}

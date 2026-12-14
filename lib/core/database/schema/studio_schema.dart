import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Sonus App Update 1.7 Audio Lab, S1 (local schema v56): Audio Edits and
/// Song Highlights. Two new, empty tables; no existing row or table is
/// changed.
///
/// D2 names: the UI says **Audio Edits** (`audio_edits`) and **Song
/// Highlights** (`song_marks`). "Moments" belongs to the chart storytelling
/// system, so nothing here uses that word.
///
/// Both tables are metadata only: they describe how to play a recording,
/// never change its file. They are portable (in local backups, optional so
/// older backups still restore) and local (never synced in 1.7).
///
/// - `audio_edits`: a listener's named trim of a song (`start_ms`,
///   `end_ms`, NULL meaning the end of the recording), its fades (lengths
///   and permanent curve keys: `linear`, `equalPower`, `exponential`; NULL
///   reads as `linear`) and gain. `source_signature` is the binding's
///   `audio_signature` when the edit was made, so Sonus can say when the
///   file has changed since. `is_default` marks the edit to play instead of
///   the original; at most one live edit per song (a partial unique
///   index). Playback does not honour it yet: that waits for the D3
///   accounting rule A7 and the new playback engine (F3).
/// - `song_marks`: a Song Highlight, a point (`end_ms` NULL) or a range,
///   with an optional title and note. `is_preferred_preview` marks the one
///   passage to preview the song with; at most one live highlight per song.
///   `sort_order` is reserved for a listener's own order (NULL: by time).
///
/// Removing a row sets `deleted_at` (soft delete); a song's permanent
/// deletion removes its rows (ON DELETE CASCADE, and the deletion service
/// removes them itself). When duplicates merge, rows follow the kept song
/// (`MergeHistoryRemap.repointStudio`).
///
/// `CREATE TABLE/INDEX IF NOT EXISTS`, so running it again changes nothing.
/// No downgrade handler: a version 56 database opened by an older build is
/// unsupported (tool/install-device.ps1 refuses downgrades).
abstract final class StudioSchema {
  static const String audioEdits = DatabaseTables.audioEdits;
  static const String songMarks = DatabaseTables.songMarks;

  static const String audioEditsSongIndex = 'idx_audio_edits_song';
  static const String audioEditsDefaultIndex = 'idx_audio_edits_one_default';
  static const String songMarksSongIndex = 'idx_song_marks_song';
  static const String songMarksPreviewIndex = 'idx_song_marks_one_preview';

  /// The permanent fade curve keys.
  static const List<String> fadeCurveKeys = [
    'linear',
    'equalPower',
    'exponential',
  ];

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $audioEdits (
        id TEXT PRIMARY KEY NOT NULL CHECK (length(id) > 0),
        song_id TEXT NOT NULL
          REFERENCES ${DatabaseTables.songs}(id) ON DELETE CASCADE,
        name TEXT NOT NULL CHECK (length(trim(name)) > 0),
        start_ms INTEGER NOT NULL DEFAULT 0 CHECK (start_ms >= 0),
        end_ms INTEGER,
        fade_in_ms INTEGER NOT NULL DEFAULT 0 CHECK (fade_in_ms >= 0),
        fade_out_ms INTEGER NOT NULL DEFAULT 0 CHECK (fade_out_ms >= 0),
        fade_in_curve TEXT CHECK (fade_in_curve IS NULL
          OR fade_in_curve IN ('linear', 'equalPower', 'exponential')),
        fade_out_curve TEXT CHECK (fade_out_curve IS NULL
          OR fade_out_curve IN ('linear', 'equalPower', 'exponential')),
        gain_db REAL NOT NULL DEFAULT 0
          CHECK (gain_db >= -60 AND gain_db <= 24),
        source_signature TEXT
          CHECK (source_signature IS NULL OR length(source_signature) > 0),
        is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)),
        created_at TEXT NOT NULL CHECK (length(created_at) > 0),
        updated_at TEXT NOT NULL CHECK (length(updated_at) > 0),
        deleted_at TEXT,
        CHECK (end_ms IS NULL OR end_ms > start_ms)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $audioEditsSongIndex
      ON $audioEdits(song_id)
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS $audioEditsDefaultIndex
      ON $audioEdits(song_id)
      WHERE is_default = 1 AND deleted_at IS NULL
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $songMarks (
        id TEXT PRIMARY KEY NOT NULL CHECK (length(id) > 0),
        song_id TEXT NOT NULL
          REFERENCES ${DatabaseTables.songs}(id) ON DELETE CASCADE,
        start_ms INTEGER NOT NULL CHECK (start_ms >= 0),
        end_ms INTEGER,
        title TEXT,
        note TEXT,
        is_preferred_preview INTEGER NOT NULL DEFAULT 0
          CHECK (is_preferred_preview IN (0, 1)),
        sort_order INTEGER,
        created_at TEXT NOT NULL CHECK (length(created_at) > 0),
        updated_at TEXT NOT NULL CHECK (length(updated_at) > 0),
        deleted_at TEXT,
        CHECK (end_ms IS NULL OR end_ms > start_ms)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $songMarksSongIndex
      ON $songMarks(song_id, start_ms)
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS $songMarksPreviewIndex
      ON $songMarks(song_id)
      WHERE is_preferred_preview = 1 AND deleted_at IS NULL
    ''');
  }
}

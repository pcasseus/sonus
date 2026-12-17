import 'backup_manifest.dart';

/// Backup versions this build can restore.
abstract final class BackupCompatibility {
  /// Database versions whose portable tables match the current schema
  /// column for column.
  ///
  /// Migrations 32 and 33 only added internal sync tables, 34 only
  /// device-local organization tables, 35 only the device-local crop table,
  /// 36 only widened a check on chart Moments, 37 only added an internal
  /// sync table, 38 only added nullable release-format columns to the
  /// optional classification table (older rows restore with no format)
  /// 39 only added the nullable release-date precision to editions
  /// (older rows restore without one, then imported year-only dates are
  /// marked again from their provenance), 40 only added nullable Live
  /// columns to the optional classification table (older rows restore as
  /// not stated) and 41 only added the nullable Leaked column to the same
  /// table (older rows restore as not leaked), 42 only added the
  /// device-local deletion ledger and the internal deletion journal (never
  /// in a backup), and 43 only added audio identity columns to the
  /// device-local file bindings and the device-local table of deleted
  /// audio (neither in a backup), and 44 only added the tags' fingerprint
  /// to the same device-local bindings, and 45 only added the optional
  /// disc names (a backup without them restores with none), so backups
  /// from 31 onward restore unchanged. Each entry must be proven by a
  /// migration test before it is added; the schema validator still checks
  /// every payload against the local columns. Listed explicitly so a
  /// schema bump fails the compatibility tests until this set is
  /// reviewed.
  static const restorableDatabaseVersions = {
    31,
    32,
    33,
    34,
    35,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    43,
    44,
    45,
    46,
    47,
    48,
    // App Update 1.4: adds the Sonus Cover Archive (an optional table).
    49,
    // App Update 1.5 (B7): adds the Sonus 100's recorded weeks and the
    // chart correction ledger (optional tables).
    50,
    // Profile Title Typography: adds the hero title styles and the imported
    // fonts and wordmarks (optional tables, and the optional typography/
    // folder). A build of version 50 refuses a version 51 backup cleanly.
    51,
    // Stage 2 (Moments compatibility migration; 51 on its own branch, 52
    // here): adds the Moments starts and published wording (optional
    // tables). A build of version 51 or earlier refuses a version 52 backup
    // (not in its set), cleanly.
    52,
    // Chart Administration (Phase 2 design, Phase 3): adds the correction
    // effects, their marks and the audit standings (optional tables) and
    // the nullable arrival column of the ledger (older rows restore as
    // null). A build of version 52 or earlier refuses a version 53 backup
    // cleanly.
    53,
    // Sonus App Update 1.6: adds Living Playlists, hand exclusions, vinyl
    // sleeve presentations and chart forecast editions (optional tables).
    // A build of version 53 or earlier refuses a version 54 backup cleanly.
    54,
    // Sonus App Update 1.7 (F1-1): adds only the device-local analysis
    // cache, which backups never carry, so a version 55 backup holds the
    // same tables as a version 54 one. A build of version 54 or earlier
    // refuses a version 55 backup cleanly.
    55,
    // Sonus App Update 1.7 (S1): adds Audio Edits and Song Highlights
    // (optional tables). A build of version 55 or earlier refuses a
    // version 56 backup cleanly.
    56,
    // Sonus 1.7 AutoLyrics (AL1): adds only the device-local AutoLyrics
    // status, which backups never carry, so a version 57 backup holds the
    // same tables as a version 56 one (generated lyrics text, also
    // device-local, is never in one: O5). A build of version 56 or earlier
    // refuses a version 57 backup cleanly.
    57,
    // Sonus 1.7 D3: adds only the device-local listening-session ending
    // records, which backups never carry, so a version 58 backup holds the
    // same tables as a version 57 one. A build of version 57 or earlier
    // refuses a version 58 backup cleanly.
    58,
    // Sonus 1.7 Fusion key analysis: adds only a column to the device-local
    // analysis cache, which backups never carry, so a version 59 backup
    // holds the same tables as a version 58 one. A build of version 58 or
    // earlier refuses a version 59 backup cleanly.
    59,
  };

  static bool canRestore(BackupManifest manifest) =>
      manifest.formatVersion == BackupManifest.currentFormatVersion &&
      restorableDatabaseVersions.contains(manifest.databaseVersion);
}

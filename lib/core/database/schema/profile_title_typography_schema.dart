import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Profile Title Typography (database version 51, owner-approved Schema
/// Option A, 2026-12-09): how the three profile hero titles (the Artist
/// Profile name, the Album/Release Profile title and the Song Stats title)
/// are drawn, and the fonts and PNG wordmarks the listener imported for
/// them. Two new, empty tables; every existing row is untouched.
///
/// - `entity_title_styles`: one row per styled entity, keyed by its kind
///   and permanent id (ids survive renames, so a style does too). The
///   style itself is versioned JSON (ProfileTitleStyle.toJson). An edition
///   row may hold a default style, meaning "the default, not the
///   release's". Rows go when their entity is permanently deleted.
/// - `typography_assets`: one row per imported font or wordmark. The file
///   lives in `<app support>/sonus/typography/<sha256>.<ext>` (content
///   addressed, never in `sonus/artwork/`), named here by [file_name]
///   relative to that folder, so a restore needs no path remapping. A
///   wordmark is tied to the exact title it was made for
///   (`title_snapshot`); a font has an empty snapshot. Every asset records
///   when the listener confirmed they may use it. Files are removed only
///   by the listener's own Remove action, never automatically.
///
/// Both tables are local only: they are in local backups (optional tables,
/// so older backups still restore) but never in sync, the cloud archive or
/// `artwork_assets`. No foreign keys to library tables, like
/// `artwork_crops`' polymorphic targets: removing a library row never
/// cascades here (permanent deletion removes the style rows itself).
///
/// `CREATE TABLE IF NOT EXISTS`, so running it again (a repeated startup,
/// or a re-upgrade after a forbidden downgrade) changes nothing.
///
/// Downgrade limitation: there is no downgrade handler. A version 51
/// database opened by a version 50 build is unsupported (sqflite would only
/// rewrite `user_version`, leaving these tables behind); tool/
/// install-device.ps1 refuses lower version codes and fails if
/// `user_version` went back.
///
/// Future dependency: the Stage 2 Moments records (branch
/// stage2-moment-records, which also claimed 51 before this) must move to
/// version 52, or a rebased successor, with its own `case 52`. The ladder
/// stays strictly sequential: a version may never be skipped.
abstract final class ProfileTitleTypographySchema {
  static const List<String> entityKinds = [
    'artist',
    'album',
    'album_edition',
    'song',
  ];

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseTables.typographyAssets} (
        id TEXT PRIMARY KEY NOT NULL CHECK (length(id) BETWEEN 1 AND 64),
        kind TEXT NOT NULL CHECK (kind IN ('font', 'wordmark')),
        file_name TEXT NOT NULL
          CHECK (file_name GLOB '[0-9a-f]*.*' AND length(file_name) <= 72),
        sha256 TEXT NOT NULL CHECK (length(sha256) = 64),
        byte_size INTEGER NOT NULL CHECK (byte_size > 0),
        family_name TEXT,
        full_name TEXT,
        pixel_width INTEGER CHECK (pixel_width IS NULL OR pixel_width > 0),
        pixel_height INTEGER CHECK (pixel_height IS NULL OR pixel_height > 0),
        title_snapshot TEXT NOT NULL DEFAULT '',
        permission_confirmed_at TEXT NOT NULL
          CHECK (length(permission_confirmed_at) > 0),
        created_at TEXT NOT NULL,
        CHECK (
          (kind = 'font' AND title_snapshot = '' AND family_name IS NOT NULL)
          OR (kind = 'wordmark' AND length(title_snapshot) > 0
              AND pixel_width IS NOT NULL AND pixel_height IS NOT NULL)
        ),
        UNIQUE (kind, sha256, title_snapshot)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseTables.entityTitleStyles} (
        entity_kind TEXT NOT NULL
          CHECK (entity_kind IN ('artist', 'album', 'album_edition', 'song')),
        entity_id TEXT NOT NULL CHECK (length(entity_id) > 0),
        style_json TEXT NOT NULL CHECK (length(style_json) > 0),
        updated_at TEXT NOT NULL,
        PRIMARY KEY (entity_kind, entity_id)
      )
    ''');
  }
}

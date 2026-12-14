# Sonus 1.7 Audio Lab — Lyrics, Sound Studio, Song Highlights, Settings and Navigation Gap Audit

> **Owner decisions, 2026-12-13** (see the implementation plan, §0):
> - **D1:** Settings leaves the dock and joins the header (Search → Audio Lab → Imports → Settings).
> - **D2:** the user-facing names are **Song Highlights** (internal `song_marks`) and **Audio Edits**
>   (internal `audio_edits`); **Sonus Moments** stays reserved for chart storytelling.
> - **D5:** online lyrics is research-only for now.
> - **D8:** `lyrics-restore-wip` is preserved untouched, and the lyrics upload gate is unchanged.
>
> This audit's findings are unchanged. Where it says "Song Moments", "marks" or "versions", read
> Song Highlights or Audio Edits.

Phase 0 audit. Read-only. Commit `0190dd9`. **[inference]** marks reasoning that the code
does not state outright.

---

## Part 1 — Lyrics

### 1.1 What already exists

**Storage**
- Table `track_lyrics` (`lib/core/database/schema/lyrics_schema.dart:7-20`): `song_id` (PK,
  FK, cascade), `plain_text`, `synced_text` (raw LRC), and timestamps.
- Provenance columns added in schema v48 (`lib/core/database/schema/lyrics_provenance_schema.dart:22-93`):
  - per kind, `{plain|synced}_source` with values user/provider/embedded/sidecarLrc/sidecarTxt/generated;
  - `_user_edited_at`, `_updated_at`, `_confidence`;
  - `offset_ms` (±600000), `offset_user_edited_at`;
  - `provider`, `provider_ref`, `provider_licence` (cacheable/displayOnly), `language`.
- The DB is at v54 (`lib/core/database/app_database.dart:41`).

**Provenance model** (`lib/core/lyrics/lyrics_provenance.dart`)
- Precedence: user 100 > provider 50 > embedded 40 > sidecarLrc 30 > sidecarTxt 20 > legacy 10 >
  generated 0 (`:179-187`).
- `replaces()` (`:190-208`): a user edit is replaced only by a newer user edit, and missing text never erases existing text.
- `LyricsRows.merge` (`:273-361`) merges each kind separately; only a newer user correction moves the offset.
- `portable()` (`:240-268`) blanks displayOnly text before anything leaves the device.

**Writer** (`lib/core/lyrics/sqlite_lyrics_provenance_store.dart`)
- `saveAutomatic` (`:112-170`) never stores noStore provider text (`:121-125`).
- **`saveUserEdit` (`:174-196`) and `setUserOffset` (`:199-217`) exist, are tested, and have no
  callers in `lib/`.**

**Sources (local only)**
- **Embedded ID3:** `lib/features/import/application/lyrics/id3_lyrics_reader.dart`, pure Dart.
  - Reads USLT/ULT (plain) and SYLT/SLT (synced, ms timestamps only; MPEG-frame timing is skipped, `:150`).
  - **MP3 only:** FLAC/Vorbis `LYRICS`, MP4 `©lyr` and Lyrics3 are not read.
- **Sidecars:** same-stem `.lrc` beats `.txt`.
  - Discovery: `file_system_import_candidate_discovery.dart:242-280` and `saf_import_candidate_discovery.dart:78-99`.
  - Reading: `local_lyrics_source_reader.dart`.
  - Decoding: `lyrics_text_decoder.dart` (BOM UTF-16, then UTF-8, then Latin-1).
- **Ingestion:** `lib/features/import/application/services/lyrics_ingestion_service.dart`.
  - Its header (`:26-27`) says "Local only: nothing is fetched, uploaded or transcribed."
  - It never rewrites the user's files (`:33-34`).
- **Online:** none. No provider client, network code or provider choice exists.

**LRC parser** (`lib/features/player/domain/services/lrc_parser.dart`)
- Handles `[m:ss(.x|.xx|.xxx)]`, multiple timestamps per line and `[offset:]` (last one wins, clamped at 0).
- Enhanced `<mm:ss.xx>` word timing is stripped.
- Metadata tags are ignored; untimed lines continue the previous line; ordering is a stable sort; it never throws.

**Full Player presentation**
- A Lyrics capsule (`lib/core/design/widgets/playback/sonus_now_playing_view.dart:79-112, 510-522`)
  pushes `LyricsPage` (`lib/features/player/presentation/pages/lyrics_page.dart`).
- `SonusLyricsView` (`lib/core/design/widgets/playback/sonus_lyrics_view.dart`):
  - auto-follow at alignment 0.35, jumping instead of scrolling under reduced motion;
  - a manual scroll pauses following, with a "Back to current line" button;
  - active-line highlight;
  - tap-to-seek on synced lyrics;
  - selectable plain text.
- `LyricsController` guards stale loads with a generation counter.

**Cloud and backup**
- Lyrics are a cloud archive kind, but **uploads are gated off**
  (`lib/features/sync/domain/models/lyrics_archive_sync_gate.dart:21-23`, `uploadsEnabled = false`,
  "a release decision").
- Inbound records are merged per text. displayOnly text is ignored inbound and stripped from
  backups (`sqlite_backup_exporter.dart:48-56`).
- Note: Settings lists Lyrics among the synced kinds (`settings_data_coverage.dart:13-22, 174`)
  while upload is disabled. This is a pre-existing wording inconsistency, outside 1.7 scope; it
  is reported here only.

**Unmerged work:** branch `lyrics-restore-wip` has one commit, `68b2698`. It changes
restore/sync semantics (an exact restore replaces lyrics, a restore barrier, and safety-backup
retention). Its message marks it "UNVERIFIED". It is based on 1.3 and needs a real rebase, and
it contains no display, editing or provider work. It is not part of 1.7 unless the owner
schedules it.

**Tests**
- `test/features/player/domain/services/lrc_parser_test.dart`
- `test/features/player/presentation/pages/lyrics_page_test.dart`
- `test/features/player/presentation/controllers/lyrics_controller_test.dart`
- `test/core/lyrics/*`
- `test/core/database/lyrics_provenance_migration_test.dart`
- `test/features/import/**/lyrics*`, `lrc_sidecar_discovery_test.dart`
- `test/features/sync/data/services/lyrics_archive_provenance_test.dart`
- `test/features/recovery/lyrics_provenance_restore_test.dart`

### 1.2 Gap list for 1.7

| Target | Status | Evidence / gap |
|---|---|---|
| Synchronized display (line) | **Present** | Parser, view, follow, tap-seek, tests |
| Stored user offset applied on display | **Missing (defect-class gap)** | `TrackLyricsRowMapper.fromRow` (`lib/features/player/data/mappers/track_lyrics_row_mapper.dart:7-16`) ignores `offset_ms`, although the schema comment says it is "applied on read" (`lyrics_provenance_schema.dart:9-10`) |
| Word-level (enhanced LRC) display | Missing | Stripped by the parser (`:14-26`). Deferred |
| Embedded lyrics beyond ID3 | Missing | No FLAC/Vorbis/MP4 lyrics reading |
| Per-song import (.lrc/.txt) | Missing | Lyrics arrive only through library import or rescan. `file_picker` is already a dependency |
| Manual editing | **Backend only** | `saveUserEdit` with precedence and tests; no UI |
| Global timing offset | **Backend only** | `setUserOffset`; no UI, not applied on read |
| Per-line retiming / tap-along sync | Missing | No per-line model. Plan: edit the timestamps in a structured editor, saved as a user edit of `synced_text` |
| Export (.lrc/.txt) | Missing | Can reuse `BackupDocumentChannel.createDocument` + `writeDocument` |
| **Automatic transcription and synchronisation (AutoLyrics, R-AL)** | **Missing; core 1.7 acceptance requirement (owner, 2026-12-14)** | No transcription, alignment or vocal separation exists. `LyricsSource.generated` with confidence and lowest precedence exists in the schema. Ingestion is explicitly "nothing is ... transcribed". The F0-2/F1-2 analysis path is not sufficient (no PCM retention, no model runtime). Plan §17, starting with the AL0 feasibility study |
| Authorised online discovery | **Missing; schema ready** | `LyricsSource.provider` and the `LyricsLicence` tiers exist (`lyrics_provenance.dart:42-52`). There is no provider, no consent UI and no decision |

### 1.2a AutoLyrics product requirement (owner, 2026-12-14)

The owner's primary lyrics goal is automatic: import a song, Sonus finds it has no lyrics,
transcribes them from the recording on-device, synchronises them, and shows them in the Full
Player, with little or no manual work. Import, editing and offset (L1–L3) are supporting
correction tools.

Constraints recorded with the requirement:
- trusted existing lyrics are preferred;
- user edits remain the top authority;
- provenance, backup and licensing rules hold;
- unreliable recognition is never shown as confident;
- processing is on-device by default, with no upload without explicit authorisation;
- playback is never interrupted.

**Second clarification (same day).**
- AutoLyrics is a **core 1.7 acceptance requirement** (plan §11 item 6a). It is
  automation-first: manual lyric finding, entry, import or timing is **not** an acceptable
  prerequisite, and those tools remain optional fallbacks.
- Pipeline: detect missing lyrics, then authorised-source retrieval when available, otherwise
  automatic transcription, then automatic synchronisation, then display in the Full Player.
- If local transcription is insufficient on Android, the alternatives (including optional,
  consented cloud processing with privacy, terms and cost review) are documented in AL0.

Status: planning only. The implementation plan §17 holds the analysis and the AL0–AL7
workstream. No implementation and no new dependency until the AL0 feasibility and performance
report.

### 1.3 Copyright and provider constraints
- Lyrics text is copyrighted by its publishers. A public API that returns lyrics does not grant
  the right to store, back up or sync that text.
- The existing licence tiers are the right enforcement mechanism:
  - `noStore`: display only during the session, never written;
  - `displayOnly`: stored locally, never backed up or synced;
  - `cacheable`: allowed only when the provider's terms explicitly permit caching.
- Online discovery would send the artist, title and duration of what the listener plays to a
  third party. It must be **off by default, with explicit consent**, and the provider choice
  needs an owner decision and a terms review (plan decision D5).
- Until that decision, 1.7 lyrics work is limited to local features: import, editing, offset,
  sync tool and export. On-device AutoLyrics (§1.2a) is local, but generated text reproduces
  the copyrighted lyrics as heard. Its backup and sync treatment needs an owner decision
  (plan §17.2).

---

## Part 2 — Personal Sound Studio

### 2.1 What exists
- **No** audio decoding, PCM access, waveform data, FFmpeg, MediaExtractor or MediaCodec code
  anywhere in `lib/` or `android/app/src/main/kotlin`.
  - "Waveform" appears only as the brand mark (`sonus_brand_mark.dart`).
  - "Amplitude" appears only as a decorative sine (`sonus_playback_progress.dart:310-399`).
- **File access is read-only.**
  - SAF ranged reads: `SafAudioByteSource` (`lib/features/import/data/services/audio_byte_sources.dart:41-90`,
    "it can never write").
  - Direct reads: `FileAudioByteSource`.
  - Permissions are only READ_MEDIA_AUDIO / READ_EXTERNAL_STORAGE (`AndroidManifest.xml:15-17`).
- **Writing** is possible only to private app storage, or to a user-chosen document through
  `BackupDocumentChannel.kt` (`createDocument`, `writeDocument` at `:92-125`).
- **Non-destructive edit precedent:** artwork crops (`artwork_crop_editor_page.dart`, stored
  crop records, cloud kind `artworkCrop`). This is a good model for trims and fades.
- **Song identity:**
  - `songs.id` is `song_<uuid>` (`lib/core/identity/entity_id.dart`).
  - Files link through `media_file_bindings` (`library_schema.dart:305-340`), which is not unique
    per song. Each binding carries an `audio_signature` (`v1:` sampled SHA-256) and
    `audio_full_hash` (`media_file_signature_schema.dart:5-49`).
  - Bindings are device-local.
  - When duplicates merge, listening follows the kept song (`merge_history_remap.dart`).

### 2.2 Metadata vs audio processing

| Studio capability | Stored as metadata | Needs audio processing |
|---|---|---|
| Waveform visualisation | Peaks cache, derived and device-local | Decode once (shared with Fusion analysis) |
| Segment selection / snipping | start/end ms | No (playback clips with the mix engine) |
| Non-destructive trims | start/end ms | No |
| Custom fades | fade-in/out ms + curve | Applied in real time by the mix engine's gain automation |
| Edited playback preview | n/a | Mix engine, or ExoPlayer clipping for trims-only before the engine exists |
| Saving versions | a version row per song | No |
| Multiple versions per song | many rows → one `song_id` | No |
| Rendered export | n/a | **Yes**: decode → apply → encode (MediaCodec AAC + MediaMuxer) → SAF document. Deferred / optional |

**Source files stay unchanged.** Nothing in 1.7 writes to the user's audio files or tags.

### 2.3 Naming collisions (resolved by D2: Song Highlights and Audio Edits)
- **"Versions":** `songs.version_label` and `songs.version_characteristics`
  (`library_schema.dart:119-120`) already mean release versions (Live, Remix, and so on).
  - Proposed internal name: `audio_edits` / `AudioEdit`.
  - The UI label is the owner's choice ("Edits", "My Versions", "Cuts").
- **"Song Moments":** "Moments" is a large, protected chart-storytelling feature:
  - tables `chart_moment_events`, `moment_rule_starts`, `moment_story_wordings`, `editorial_posts`;
  - code in `lib/features/charts/domain/moments/*`;
  - cloud kinds `allTimeMoment`, `momentEvent`, `momentRuleStart`, `momentWording`;
  - SharedPreferences keys `charts.moments.*`.
  - The UI already uses the phrase "song Moments" for chart Moments about a song
    (`lib/features/charts/presentation/controllers/charts_controller.dart:73,256,1633,1661`).
  - Proposed internal name: `song_marks` / `SongMark`, with **no `moment` substring** in tables,
    classes, wire names or keys, so the Moments guards, greps and protected goldens never match it.
  - The UI label is the owner's choice. "Song Moments" would sit beside chart Moments; "Marks" or
    "Highlights" would avoid the overlap.

---

## Part 3 — Song Highlights (saved ranges; formerly "Song Moments")

- **Nothing exists.** No excerpt, clip, trim or saved time-range model exists in `lib/`.
- Everything is metadata:
  - song_id, start_ms, optional end_ms (a point marker when null), title, note;
  - `is_preferred_preview`, sort order, timestamps.
- Replaying a segment is a playback-engine feature: start and stop at a range, with an optional
  short fade.
  - It needs a "non-counting playback" mode so excerpts never produce qualified plays. See the
    accounting rules in the implementation plan, §4.
- Future Moments collections would be a separate table that joins marks. Deferred.

---

## Part 4 — Audio Settings and navigation

### 4.1 App shell
- **Routing:** Navigator 1.0, a single root navigator, no route table
  (`lib/app/sonus_app.dart:136-163`).
- **Pushes:** full-screen pages go through `_pushOnce(name, builder)`
  (`lib/features/shell/presentation/pages/app_shell_page.dart:384-402`), which dedups by
  `RouteSettings.name`.
- **Bottom dock:** `AppDestination` (`lib/features/shell/domain/models/app_destination.dart:8-31`)
  has home, hot100, insights, tracks, library, playlists and **settings**.
  - The default chrome `ShellChrome.sevenCompactLabels` shows all seven in the dock
    (`app_shell_page.dart:51`).
  - The enum names are permanent page-storage keys.
- **Header today:** waveform mark · Spacer · **Search** · **Imports** (`_TopOverlay`,
  `app_shell_page.dart:1248-1370`).
  - Each control is a 48 dp scrim disc; the row collapses with Home scroll.
  - The legacy AppBar (`:579-608`), tray (`:419-452`) and More sheet (`:454-509`) repeat the same
    actions for other chromes.
- **Required order Search → Audio Lab → Imports → Settings.** Audio Lab is a new disc between
  Search and Imports, opened through `_pushOnce('shell/audio-lab', …)`.
  - **Settings in the header conflicts with Settings being a dock destination today.** Decision
    D1: does Settings leave the dock (six destinations), or appear in both places?
  - Tests hard-code the header list `['shell-search-button','shell-import-button']`
    (`test/features/shell/presentation/pages/app_shell_page_test.dart` ~199-310). The seven-dock
    tests assume seven destinations (`app_shell_seven_dock_test.dart`).

### 4.2 Full Player
- `/now-playing` is a pushed `PageRouteBuilder` (`lib/features/shell/presentation/widgets/shell_playback_slot.dart:194-240`).
  The mini-player hides only while it is the top route (`playback_host.dart:603-608`).
- Top bar (`lib/features/player/presentation/pages/now_playing_page.dart:51-80`):
  - Close on the left;
  - the `_NowPlayingMenu` popup (`now-playing-more`, `:427-457`) with a single item, "End
    session". That menu is the natural home for an "Audio & Playback" shortcut.
- **Playback lives in `PlaybackScope` above the navigator**, so pushing a settings page over Now
  Playing does not interrupt audio, and popping returns to the player. [inference, verified by
  the Queue and Lyrics pages, which already do this at `now_playing_page.dart:327-337`]

### 4.3 Settings
- The landing page `lib/features/settings/presentation/pages/settings_page.dart` has these
  sections: Experience (Appearance, Home, Accessibility, **Playback**), Library, Listening, Data,
  Advanced, About.
- `PlaybackSettingsPage` (`lib/features/settings/presentation/pages/playback_settings_page.dart`,
  119 lines) has one switch, "Remember shuffle and repeat", plus info tiles.
- **The authoritative pattern:**
  - model `PlaybackPreferences` (`lib/features/player/domain/models/playback_preferences.dart`,
    versioned JSON with per-field fallback and permanent enum keys);
  - store `PlaybackPreferencesStore` (SharedPreferences key `playback.preferences`; a version
    mismatch returns defaults, `:82-87`);
  - controller `PlaybackPreferencesController` (created in `playback_scope.dart:97-100`).
- 1.7 extends this into **Audio & Playback**:
  - add fields *additively*, without bumping `version`, because a version bump resets every
    stored preference to defaults;
  - rename the page title;
  - point both the Settings tile and the Full Player shortcut at the same page widget.
- Preferences are device-local and **not backed up or synced** (`settings_data_coverage.dart:49-60`).
- **Guard test:** `test/features/settings/presentation/pages/settings_destinations_test.dart:456-471`
  ("offers no controls the player cannot honour") asserts that the page has no Equalizer,
  Crossfade, Gapless, ReplayGain or Normalization and exactly one Switch.
  - Keep the principle: each control ships only when the engine honours it.
  - Revise the test per ticket, never remove it in bulk.

### 4.4 Accessibility constraints to keep
- 48 dp header discs with tooltips; the brand mark as a semantic header; header controls do not
  collapse while a screen reader is on (`app_shell_page.dart:853`).
- Reduced motion zeroes transitions (`shell_playback_slot.dart:202-210`).
- Large-text threshold `sonusLargeTextScale = 1.3` (`test/core/design/sonus_text_scale_test.dart`).
- Settings are tested at 320 dp with 2× text in every theme (`settings_destinations_test.dart:318`).
- **Audio Lab-specific needs:**
  - a waveform editor must have non-gesture alternatives: numeric fields and ±step buttons for
    start/end/fade;
  - semantic labels must announce times;
  - playhead and selection must not rely on colour alone (high-contrast theme).

### 4.5 Persistence contracts to respect
- **Migrations:** `lib/core/database/database_migrations.dart` handles cases up to 54. The next is
  **55**. The convention:
  - one `schema/<x>_schema.dart` with `CREATE TABLE IF NOT EXISTS`;
  - calls added to both `_onCreate` and the new case;
  - table constants in `database_tables.dart`;
  - no downgrade.
- **Backups:** every physical table must be classified in
  `lib/features/recovery/application/models/backup_table_coverage.dart`. The test
  `backup_physical_schema_test.dart` asserts `hasLength(60)`.
  - Studio edits and marks: `portableData`.
  - The analysis cache: `deviceLocal`/derived.
- **Cloud:**
  - a new archive kind requires a server capability, which is a gated Supabase migration;
  - inbound listening sessions are inserted row for row, so adding columns to synced session
    payloads would break older clients [inference]. Keep new session metadata out of the cloud
    payload until a capability exists.
  - Recommendation for 1.7: Studio data stays **local and portable in backups**, the
    Profile Title Typography precedent (`database_tables.dart:54-57`).
- **Checked and not a defect:** in `database_migrations.dart`, `case 52` (`:617-626`) has no
  `return`. A non-empty Dart 3 `switch` case never falls through, so the case simply ends. New
  cases should still end with `return;` to match the file's convention.

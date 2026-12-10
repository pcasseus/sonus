# Milestone persistence: audit and proposal (App Update 1.5, closure item 12 follow-up)

Status: **AUDIT AND PROPOSAL ONLY.** No code, schema, cloud or device
change was made. Base: `expr-1.5-acceptance` at 2dfee93. The owner decides;
nothing here is authorised by being written down.

Owner requirement (2026-12-09, verbatim): "I do not want these achievements
permanently lost if the phone is replaced or restored. Please audit the
existing Moments persistence, backup, restore, and sync contracts. Propose
a compatible strategy that: Preserves published milestone stories and
timestamps. Keeps old clients safe from unknown story types. Supports
future recovery and device migration. Avoids duplicate publication after
restoration. Does not rewrite historical stories. Does not deploy a
production migration without authorization. Determine whether this can be
safely completed within 1.5 or requires a separately managed compatibility
migration. Do not disable the new milestone stories or silently change
their behavior."

Line numbers refer to 2dfee93 unless a release commit is named. Release
commits on `main` (first-parent history): **1.0 = 484f384** (main before
PR #53), 1.1 = 4f7a36d, 1.2 = 59f301e, 1.3 = 5d04038, 1.4 = 3701e1c.

## Answer in brief

- **Today, milestone records survive a restore from a local backup file,
  but not a restore from the cloud.**
  - A local backup (`.sonus`) carries every milestone record, with every
    fact and its real timestamp. Restored into 1.5, each one is told with
    the same words, because a record's wording depends only on its stored
    row (section 4).
  - A phone that is replaced and restored **from the cloud only** loses
    every milestone record. 1.5 deliberately does not upload them
    (`sqlite_cloud_archive_store.dart:82-97`), and the restored install
    never tells them again: its start is new, and its recording window is
    last week.
- **Full protection through the cloud needs a separately managed
  compatibility migration.**
  - The cloud has no place that 1.0 safely ignores where these rows or the
    start instants could live. So it needs a new archive kind behind a
    capability, as `20261208000001` did for chart corrections.
  - Nothing in 1.5 has to change for it. The rows and start instants stay
    on the original phone, and the later build uploads all of them,
    including the ones recorded before it shipped.
- **"Sonus 1.0 crashes" is half right.**
  - Sonus 1.0 does not crash. Its Moments feed fails to load, and keeps
    failing for good, once one row of an unknown event type reaches its
    database (section 1.6).
  - These are the first new event types since 1.0: 1.1 to 1.4 added none.
    Keeping them out of the `all_time_moment` kind is therefore what
    protects 1.0.
  - 1.1 and later skip unknown types safely. Every version since 1.0 also
    ignores unknown archive kinds and unknown payload columns.
- **There is a pre-existing gap, broader than milestones.** None of the
  Moments start instants (eight preference keys, plus one per refined
  catalog version) is in any backup or in the cloud.
  - After a restore onto a new install, every start is re-recorded at the
    new install's first run.
  - Stored stories whose wording depends on a start can then read
    differently:
    - item 29 song milestones (publisher PulsePop or Sonus Daily);
    - the 1.1 chronicle;
    - the climb wording;
    - refined catalog versions.
  - Restored dominance and joint-control stories were recorded on the old
    phone and are not re-told. Those weeks are never recorded again, so
    they come back only from a local backup.
  - This is documented as intended (`moment_rules_activation.dart:98-101`),
    but it conflicts with "does not rewrite historical stories". Milestone
    record wording does **not** depend on a start.
- **Recommendation: option (d), staged.**
  - **Stage 1 (1.5, now): safe within 1.5.** Local and app-only, no
    production migration. No `lib/` change. Only tests that pin the
    backup-file guarantee, and optional owner guidance.
  - **Stage 2: needs a separately managed compatibility migration.** Two
    new archive kinds (`moment_event` for all-time Moment rows of types 1.0
    does not know, and `moment_rule_start` for the start instants) behind a
    `moment_records_v1` capability, deployed only with authorisation. The
    client uploads and restores both, and adopts an earlier start only
    while that cannot re-word anything already told.
- **No 1.5 data-safety correction is required.**
  - Nothing is destroyed: rows and starts persist on the device and in
    local backups (rows only).
  - The 1.5 exclusion from upload is what keeps 1.0 safe, and must stay.
  - One optional, app-only 1.5 hardening is described in section 8. It is
    not recommended during the freeze.

## 1. Where a Moment lives

### 1.1 Local table

- **Table.** Every Moment is one row of `chart_moment_events`
  (`lib/core/database/schema/chart_schema.dart:145-240`):
  - `id`, plus a UNIQUE `deduplication_key`;
  - `scope` CHECK in (`live`, `finalized`, `allTime`);
  - `event_type` CHECK `length > 0`, and nothing else;
  - entity and related-entity snapshots, `occurred_at`, `created_at`;
  - rank, threshold, `qualified_stream_count`, `milestone_value` columns.
- **No text column.** Headlines and bodies are never stored (section 4).
- **Milestone records** use this table with three new types
  (`chart_moment_event_type.dart:80-88`), scope `allTime`, and the column
  mapping in `MOMENTS_MILESTONES.md` (N in `milestone_value`; track count or
  elapsed seconds in `qualified_stream_count`).
- **Writes** are insert-or-ignore on the dedupe key
  (`chart_moment_event_dao.dart:27`), so a fact is stored once.
- **Readers since 1.1** use `ChartMomentEventRowMapper.tryFromRow`
  (`chart_moment_event_row_mapper.dart:46-53`), which returns null for an
  unknown type. They are in `sqlite_chart_moment_repository.dart:67, 77,
  100, 117, 144`. A strict `values.byName` remains only inside `fromRow`
  (`:65`), behind that check.

### 1.2 Start instants (SharedPreferences, device-local)

All of them live in `SharedPreferencesMomentRulesActivationStore`
(`lib/features/charts/data/services/shared_preferences_moment_rules_activation_store.dart`):

| Key | Line | What it gates | Set when |
|---|---|---|---|
| `charts.moments.rules_activated_utc` | 26 | refined rules (only builds with `SONUS_MOMENTS_REFINED_APPROVED`) | first run of such a build |
| `charts.moments.refined_catalog_v<N>_from_utc` | 29-30 | refined catalog version per story | first run carrying version N |
| `charts.moments.device_polish_from_utc` | 33 | climb wording, "every chart event" | first run carrying it |
| `charts.moments.chronicle_1_1_from_utc` | 36 | 1.1 chronicle recording and wording | first run of 1.1+ |
| `charts.moments.dominance_1_2_from_utc` | 39 | weekly artist-dominance recording | first run with approved lines (`charts_scope.dart:98`) |
| `charts.moments.joint_control_1_2_from_utc` | 42-43 | joint chart control recording | first run with approved lines |
| `charts.moments.new_release_debuts_1_3_from_utc` | 46-47 | new-release debut stories | first run with approved wording |
| `charts.moments.milestone_cadence_1_5_from_utc` | 51-52 | item 29 cadence (recording) and PulsePop publisher (display) | first run of 1.5 (`charts_scope.dart:106`, always) |
| `charts.moments.milestone_records_1_5_from_utc` | 56-57 | milestone records (recording only) | first run with the four families approved (`charts_scope.dart:110`) |

- **Write-once rule.** Every start is read back, or written at the run's
  time and read back (`moment_rules_activation.dart:325-350`).
- **Never derived.** The class contract says a lost instant "gets a new
  one at that run's time … The instant is never derived from listening or
  Moments data" (`:98-101`).
- **Last-seen mark.** A separate key, `charts.moments.last_seen_utc`, is
  device-local by design (`shared_preferences_moments_last_seen_store.dart:7-8,
  16`).

### 1.3 Local backup file (Settings, Backup and restore)

- **Moments are backed up.** `chart_moment_events` is `portableData`
  (`lib/features/recovery/application/models/backup_table_coverage.dart:116-119`).
  Every row of every type, milestone records included, is in every backup
  and is restored by `sqlite_restore_executor.dart:64-77` (replace).
- **Restore filter.** Restore drops only stories of permanently deleted
  entities and moves stories of merged duplicates
  (`restore_ledger_filter.dart:262-280`).
- **Preferences are not backed up.** No start instant, no last-seen mark:
  nothing in `lib/features/recovery` reads SharedPreferences.
- **The format is strict.** It has a tables section only
  (`backup_json_codec.dart:43-84`). Adding a preferences section needs a
  format change.
- **Version guard.** A backup from a newer database version is refused
  (`backup_manifest.dart:30`). A 1.5 backup (database 50) cannot be
  restored into 1.4 (49), so no older build ever loads one.
- **Android Auto Backup.** `AndroidManifest.xml` sets no `allowBackup`
  attribute, so the platform default applies (on). A Google device restore
  may bring back `shared_prefs` and the database together. This is outside
  Sonus's control (quota, user setting), untested, and not relied on here.

### 1.4 Cloud: library sync and the cloud archive

**Library sync** carries the library tables:

- artists, albums, editions, songs (`supabase_sync_contract.dart`);
- song edition memberships, as `songs.edition_memberships`, migration
  `20261025000001`;
- song block state, `is_blocked`, migration `20261006000004`.

It carries no Moments and no preferences.

**The cloud archive** is `public.sonus_archive_records`
(`supabase/migrations/20261026000001_cloud_archive_records.sql:19-46`). It
carries history and user data.

Kinds (`lib/features/sync/domain/models/cloud_archive_record.dart:7-25`):

| Kind | Mutable | What it carries |
|---|---|---|
| `playlist` | yes | playlists |
| `listening_session` | no | session, segments and qualified play, with the original play id |
| `lyrics` | yes | lyrics |
| `artwork_crop` | yes | artwork crops |
| `release_classification` | yes | release classifications, which drive Singles |
| `project_assignment` | yes | artist project assignments, which drive attribution |
| `all_time_moment` | no | all-time Moments |
| `library_deletion` | no | permanent deletions; 1.2, deployed |
| `chart_correction` | no | Chart Administration ledger; 1.5, **migration `20261208000001` not deployed** |

Server constraints:

- **Kind CHECK.** The last deployed list is in `20261108000001:25-37`;
  `20261208000001:27-41` adds `chart_correction`.
- **Key and payload.** Key length 1..512; payload must be a JSON object up
  to 1 MiB (`20261026000001:33-39`).
- **History tombstones** (`20261108000001:40-72`): a tombstone of
  `listening_session`, `all_time_moment` or `library_deletion` is final and
  empty.
- **No check on the payload's contents.** An `all_time_moment` row with an
  unknown `event_type` would be accepted by the server. The 1.5 exclusion
  is about old clients, not upload failures.

Client flow (`cloud_archive_sync_service.dart`):

- **Every pass:** push (`:189`), then retry pending, then pull (`:446`,
  cursor on `server_updated_at, record_id`), then a one-time catch-up per
  kind (`:322`).
- **Immutable kinds** are written insert-if-absent, and "the first copy
  stands" (`:112-113`, `:215`, `:408-409`).
- **History is never removed** from the cloud, except as an empty
  tombstone after a permanent deletion (`:255-259`).
- **`collect`** (`sqlite_cloud_archive_store.dart:50`) uploads every
  `scope = 'allTime'` Moment row as `all_time_moment`, keyed by dedupe key,
  with the whole row as payload. It excludes the three milestone-record
  types (`:82-97`, via `MilestoneRecordFact.localOnlyTypes`,
  `milestone_record_fact.dart:62`). Weekly (`finalized`) and `live`
  Moments are never uploaded.
- **Apply `all_time_moment`** (`:439-480`):
  - skip a story the user permanently deleted, or whose subject (song,
    album or artist, along merge chains) was deleted;
  - remap merged ids;
  - insert-or-ignore into `chart_moment_events`, writing only columns this
    database has (`_known`, `:732-745`; `_insert`, `:755-766`).

### 1.5 What a fresh install restoring from the cloud gets back

| Data | Today (any 1.5 install) | Milestone records |
|---|---|---|
| Library, editions, memberships, block state | yes (library sync) | inputs available |
| Plays (with original ids), sessions | yes (`listening_session`) | inputs available |
| All-time Moments of types 1.0 knows (song/release/artist stream milestones incl. item 29, all-time chart achievements) | yes, exact rows (`all_time_moment`) | n/a |
| Milestone records (three new types) | **no** (never uploaded) | **lost** |
| Weekly (`finalized`) Moments | not uploaded; regenerated by finalizing past weeks from plays, for weeks from the activation week until weekly Moments were retired (`chart_finalization_service.dart:390-416`). Dominance and joint control only for weeks still running at their new start (`:545-558`), so past ones are not regenerated | n/a |
| Chart corrections | only once `20261208000001` is deployed | inputs differ without them |
| Start instants, last-seen mark | **no**; re-recorded at the new install's first run | records start = new first run |
| New-release debut publication snapshots | no (local, backed up, not synced: `new_release_publication_schema.dart:5-13`) | n/a |

**Why lost records are never re-told on that install:**

- `AllTimeMomentService.record` replays all plays but tells only plays
  from the start of last chart week (`all_time_moment_service.dart:36-41,
  251-258`).
- Milestone records are told only from `max(that, records start)` (`:219-223`).
- The records start is the new install's first run, which comes before
  sign-in pulls the old plays.

So old records are neither duplicated nor re-told; they are simply gone.

### 1.6 Old clients and unknown data (proof)

**Unknown event type in `chart_moment_events`:**

- **1.0 (484f384).**
  - `ChartMomentEventRowMapper.fromRow` calls
    `ChartMomentEventType.values.byName(...)`
    (`git show 484f384:lib/features/charts/data/mappers/chart_moment_event_row_mapper.dart`,
    lines 53-55). This throws `ArgumentError` for an unknown name.
  - The repository maps every row of a page with it (`…/sqlite_chart_moment_repository.dart:96`,
    also `:66, :75`).
  - The feed pager reads pages through it (`…/chart_moment_feed_pager.dart:52`).
  - In `ChartsController` the error is caught:
    - the initial load sets `momentFeedError` (`…/charts_controller.dart:1336-1348`);
    - older pages set `momentPageError` (`:809-830`).
  - Outcome: **no app crash, but the Moments feed fails to load**. It keeps
    failing on every launch, because the row stays: archive rows are
    immutable and re-applied on any new 1.0 device. 1.0 has no permanent
    deletion to remove it.
  - How it would get one: 1.0's archive apply inserts any `all_time_moment`
    payload into the table unparsed (`…/sqlite_cloud_archive_store.dart:293-298`).
  - Proven by code reading; not run on a device.
- **1.1 to 1.4, and 1.5.** `tryFromRow` (from f093bfc, in 4f7a36d,
  59f301e, 5d04038 and 3701e1c) skips the row. It stays stored and is shown
  after an upgrade that knows the type.
- **No new types between 1.0 and 1.4.** The event type enum has 35 values
  in 484f384 and 3701e1c, and 38 in 2dfee93. The three milestone-record
  types are the first event types 1.0 does not know. Every `all_time_moment`
  uploaded so far is readable by 1.0.

**Unknown archive kind:**

- Every version since 1.0 reads only the kinds it knows: `_owned` filters
  `kind in (known kinds)` (1.0: `supabase_cloud_archive_gateway.dart:36-44`;
  2dfee93: `:75-84`). `_fromRow` would throw on an unknown kind (`:197-201`),
  but never sees one.
- The push loop skips unknown kinds in its own states (`:244-245`).
- A new kind is therefore invisible to 1.0 through 1.5. This is the
  mechanism `chart_correction` relies on (`20261208000001:23-24`).

**Unknown payload column:** every version writes only the columns its
database has (`_known`; 1.0: `sqlite_cloud_archive_store.dart:323`). Extra
keys are ignored.

**Unknown `chart_type` or `scope` value:** strict `byName` (`:63-64`) in
every version. Milestone records use the existing `songs` and `allTime`, so
this is not triggered.

## 2. Start instants after a restore

The starts do **not** survive a restore onto a new install. They are not in
backups, not in the cloud, and not derived (section 1.2).

Same-device backup restores keep them, because preferences are untouched
by a restore. A Google device restore may or may not bring them back
(section 1.3).

Consequences after a new-install restore:

| Rule | Effect on restored stories | Effect on new stories | Pre-existing? |
|---|---|---|---|
| Milestone records (1.5) | none: wording does not depend on the start (section 4) | told only from the new first run; plays between the last backup/upload and then are not told | new in 1.5, same pattern |
| Item 29 cadence (1.5) | **re-worded**: a milestone after the original start but before the new one is shown as "before the start". Publisher becomes the hash pick (Sonus Daily or PulsePop) instead of PulsePop (`moment_editorial_desk.dart:498-509`, `chart_moment_rules.dart:100-103`), with the earlier wording | cadence from the new first run | 1.5 (same mechanism as below) |
| Chronicle (1.1) | **re-worded**: chronicle wording applies by `occurred_at >= start` (`chart_moment_rules.dart:136-139`) | from the new first run | yes, since 1.1 |
| Climb wording / every chart event | **re-worded** (`:160-171`) | from the new first run | yes, since SN-50 |
| Refined rules and catalog versions (only builds with the define) | **re-worded** (`:175-215`) | from the new first run | yes, since SN-50 |
| Dominance, joint control (1.2) | none for rows restored from a backup. Not in the cloud (weekly scope), and weeks ended before the new start are never recorded again (`chart_finalization_service.dart:545-558`) | from the new first run | yes, since 1.2 |
| New-release debuts (1.3) | recording only; published text is kept in its own table (backups only) | from the new first run | yes, since 1.3 |

So the existing approved stories are affected too:

- Item 29 song milestones keep their rows (cloud and backup) but can
  change publisher and words after a new-install restore.
- Dominance stories survive only through a local backup.

This gap predates the milestone records and is outside their scope. It is
listed because the owner's requirement ("does not rewrite historical
stories") covers it. Stage 2 fixes it for the cloud path; section 8 shows
the backup-path option.

## 3. Can the stories be recomputed identically on a restored device?

The detectors are deterministic: the same inputs give the same keys, the
same reaching plays (real timestamps) and no duplicates (keys dedupe).
**Identical recomputation holds only while the inputs are identical**, and
these inputs can legitimately change after a story was told:

| Input | How it reaches a restored device | Breaks identity when |
|---|---|---|
| Plays (ids, times) | `listening_session` | never (immutable); permanent deletion removes plays on purpose |
| Count corrections | `chart_correction`, **only after `20261208000001` is deployed** | not deployed: a lowering correction is missing, so a song reaches N at an earlier play (different time and play; an ordinal key can name another song) |
| Edition track lists, memberships | library sync | an edition edited after a story: ordinals and completion are recounted, so the same key now means another song (stored row wins on the old phone; recompute differs) or a new key appears (a second story for the same achievement) |
| Blocked songs | library sync | blocked after a story: recompute drops it and shifts later ordinals |
| Singles (release classification) | `release_classification` | reclassified after a story: recompute drops the release's records |
| Artist attribution, song artist | `project_assignment`, library | changed after a story: fastest-record keys (artist id) and holders change |
| Duplicate merges | `library_deletion` (merge chains) | a merge after a story: song-id keys (`fastestToStreams|…|<songId>`) differ |
| Record start | not synced | always: a new first run tells nothing before it |
| Recording window | code | the normal pass tells only last week's plays; a backfill pass would be new behaviour |
| Plays retention | none (no pruning in `lib`) | n/a |
| Dedupe keys | stable by design | as above, when inputs change |

Conclusion: recomputation can reproduce published records **only** if the
library, attribution and corrections have not changed since they were
told. A restore must therefore bring back the **stored rows**; recompute
can only fill gaps. Restoring rows before any recompute also prevents
a second story for a changed achievement: the restored key is present,
so the recomputed row with the same key is ignored.

## 4. Published-story state

- **Text is regenerated, never stored.**
  - `chart_moment_events` has no headline or body column.
  - The desk writes every story at display time from the row, current
    library lookups (names), the build's catalog, the rules (starts) and
    the neighbouring stories (variant chaining,
    `moment_editorial_desk.dart:156, 550`).
- **Milestone record text** (`milestone_record_stories.dart`) depends on:
  - the row's facts and key;
  - lookups: `{artist}`, from the library's current artist name;
  - the build's approved families;
  - the variant of the record story before it (EC-d1 or EC-d2,
    `:350-355`).
- **It does not depend on any start**
  (`moment_editorial_desk.dart:298-322`, `MilestoneRecordStories.plan`).
  Restoring the same rows therefore gives the same words, as long as the
  artist name and the neighbouring completions are the same.
- **Seen/read.** `charts.moments.last_seen_utc` is device-local. Losing it
  only means no "new" dot on the first visit (store doc, lines 7-8). It
  does not need to persist.
- **Feed position.** Not stored: the pager is in memory, and the order is
  `occurred_at`, then `id`. Restored rows keep both, so the order is the
  same. `created_at` is not shown anywhere (only copied by the planner,
  `moment_story_planner.dart:675`).
- **Text snapshots.** None for Moments. The only published-text snapshot
  is `new_release_debut_publications` (local, backed up, not synced). It
  is a precedent if the owner wants frozen words later.

## 5. Options

### (a) Sync the start instants and recompute on restore

- **Can it run in 1.5 with no cloud migration? No.**
  - The cloud has no settings or profile row. Every archive kind is applied
    into a specific table by old clients, so any existing kind used for a
    start would write junk rows on 1.0 to 1.5.
  - No synced record carries the start exactly. An earliest-cadence
    milestone gives only an upper bound, and the contract forbids deriving
    a start from Moments data.
- **Recompute alone cannot restore what was published.** See section 3:
  edits, blocks, reclassification, attribution, merges, and corrections
  not yet deployed. It also needs a new backfill pass beyond the
  last-week window.
- **A local-only part of (a)** (starts in a backed-up table) helps only the
  backup-file path. See section 8.

### (b) Upload the records under an existing kind that old clients ignore safely

- **As they are, under `all_time_moment`: unsafe.** 1.0 inserts the row and
  its Moments feed fails permanently (section 1.6).
- **A disguised payload is mechanically possible.** Omit `event_type` and
  carry it under another key, or use an invalid `scope`. Then 1.0 to 1.5's
  insert-or-ignore skips the row:
  - SQLite `OR IGNORE` skips rows that violate NOT NULL and CHECK (checked
    with SQLite 3.45.3);
  - 1.0 never tombstones immutable records it lacks (484f384
    `cloud_archive_sync_service.dart:175`).
- **Rejected; not truly safe:**
  - It depends on deliberately failing a constraint in old clients. Any
    later default or nullable column would silently break it.
  - 1.0 to 1.4 devices record the cloud fingerprint as agreed without
    storing the row. After upgrading, their pull and catch-up skip agreed
    records (`cloud_archive_sync_service.dart:350-358, 468-471`), so the records stay missing on those
    devices unless special re-read logic is added.
  - It puts data only 1.5+ understands under a kind that older clients
    believe they understand.

### (c) A new archive kind, which needs a cloud migration

**Kinds** (both immutable, first copy stands, history tombstone rules):

- `moment_event`:
  - key = dedupe key, payload = the whole `chart_moment_events` row, as
    `all_time_moment` carries it;
  - used for all-time Moment rows whose type 1.0 does not know: the three
    milestone types now, and any future type;
  - 1.5.x+ clients that do not know a future type still store it, and
    `tryFromRow` skips it until they upgrade.
- `moment_rule_start`:
  - key = the start's name (`milestone_records_1_5`,
    `milestone_cadence_1_5`, `chronicle_1_1`, `device_polish`,
    `dominance_1_2`, `joint_control_1_2`, `new_release_debuts_1_3`,
    `rules_activated`, `refined_catalog_v<N>`);
  - payload `{"from_utc": "<ISO UTC>"}`.

**Migration** (for example `2026121x000001_moment_records_archive.sql`),
additive and idempotent, written like `20261208000001`:

1. Kind CHECK: the existing nine kinds plus `moment_event` and
   `moment_rule_start`.
2. `sonus_keep_tombstone_final()`: both are history kinds. A tombstone is
   final and empty. A live `moment_rule_start` can never change
   (`42501`), like `chart_correction`.
3. `sonus_capabilities()` returns `permanent_deletion_v1`,
   `chart_corrections_v1` and `moment_records_v1`.
   - It replaces the function wholesale, so it **depends on
     `20261208000001`**: deploy after it, or as one reviewed bundle.

**Deployment artefacts:**

- `deploy/…_verify.sql`, read-only:
  - `select public.sonus_capabilities()`;
  - `pg_get_constraintdef` of `sonus_archive_records_kind_check`;
  - the tombstone triggers;
  - `count(*)` per new kind.
- `deploy/…_rollback.sql`:
  - restore the `20261208000001` function and probe, so clients stop
    writing;
  - narrow the kind CHECK only when no row of the new kinds exists;
  - rows are kept.
- `deploy/…_staging_runbook.md`: staging steps, a throwaway local
  container run, and "Production (needs separate authorisation)".

**Old clients:**

- 1.0 to 1.5 (current) never read the new kinds (`_owned` filter, section
  1.6), never write them, and see no change to the existing kinds, rows,
  RLS or grants.
- A client with the code but a server without the capability skips both
  kinds, as `chart_correction` is skipped today
  (`cloud_archive_sync_service.dart:207-211`).

### (d) Hybrid

(a) now, with (c) later for published text and seen state. Re-cast here,
because (a) cannot sync anything without (c):

- **Stage 1 (now, 1.5):**
  - keep everything; no `lib/` change;
  - records and starts stay on the device;
  - records are in local backups (exact rows, same words);
  - add tests that pin this.
- **Stage 2 (separate compatibility release and migration):** option (c)
  for rows and starts, plus a restore-order guard. It uploads every record
  and start already on the phone, so nothing recorded during Stage 1 is
  lost as long as the phone still runs at Stage 2.
- **Published text and seen state need no cloud copy.**
  - Record text is a pure function of the row; the seen mark is
    intentionally local.
  - A frozen-text table, like `new_release_debut_publications`, is
    optional later if the owner wants words fixed against library renames.

**Rejected alternatives:**

- Uploading under `all_time_moment` once no 1.0 device is believed to
  exist: unverifiable.
- Gating by client version on the server: the archive has no client
  version.

## 6. Recommendation

**Option (d), staged.**

- **Stage 1 is "safe within 1.5 (local/app-only, no production
  migration)".**
  - It changes no behaviour and does not disable the stories.
  - What it delivers today: every milestone record is preserved with its
    real timestamp and the same words through a local backup, and not
    duplicated after restore (keys).
  - What it cannot deliver: protection through the cloud alone.
- **Stage 2 "needs a separately managed compatibility migration".**
  - Migration as in (c), deployed only with the owner's authorisation,
    after or with `20261208000001`.
  - It delivers protection through the cloud, start-faithful wording for
    every restored Moment (it also closes the pre-existing gap in section
    2 on the cloud path), no duplicates, no rewritten history, and
    forward-compatible types.

## 7. Exact changes, risks and tests

### Stage 1 (1.5): tests only (owner approval 2026-12-09; done)

Owner (2026-12-09, verbatim): "Add the test-only persistence safeguards to
Expression 1.5. Verify: Local backup and restore preserve every eligible
published milestone story. Original wording, timestamps and stable
identifiers survive restoration. Stories do not duplicate after repeated
restoration. New story types remain excluded from incompatible legacy
cloud record uploads. Starting-point behavior is documented and tested
where the current backup architecture supports it. Do not change app
behavior merely to make these tests pass without reporting the underlying
issue."

There are no `lib/` changes.

**The new test file.**
`test/features/recovery/milestone_persistence_restore_test.dart` uses the
app's own backup and restore path: `BackupRestoreController` over
`DefaultRecoveryService`.
1. Back up the old phone.
2. Save the file to a "Downloads" document provider; it is verified by
   reading it back.
3. On a second phone (a fresh database, its own files and preferences),
   pick the file, preview it, then confirm the restore.

**The fixture.**
- Locket by Ayo Nova, with the same plays as the service test.
- `AllTimeMomentService` records, on a file database:
  - all 30 milestone records across the three new types (Standard and
    Deluxe ordinals, both completions, four Deluxe-exclusive stories, two
    speed records);
  - the songs' item 29 stream milestones;
  - the other all-time Moments.
- `ChartMomentArtistDominanceDetector` records a weekly dominance story.

| Test | Pins | Result |
|---|---|---|
| every published milestone record, song milestone and dominance story comes back as the same row: ids, keys, timestamps and every fact | whole `chart_moment_events` rows identical after restore onto a new phone | pass |
| every story reads word for word the same, with the same byline, id and time, under the same starts | desk output (id, family, publisher, headline, body, time) identical, all 30 records, song milestones and the dominance story included | pass |
| restoring twice, then recording again, duplicates and re-tells nothing | two restores give the same rows. Running the detector again with the old starts, and with a new install's own starts, adds no row | pass |
| a restored phone still never offers the three new types; every other all-time Moment still uploads; weekly Moments never did | `SqliteCloudArchiveStore.collect()` on the restored phone: `all_time_moment` keys equal every `allTime` row except the 30 records; no `finalized` (dominance) key | pass |
| start instants are device-local: no backup carries a start instant | no value in any table of the verified backup equals a start instant | pass |
| … a restore never touches this phone's starts | same-device restore leaves preferences as they were | pass |
| … a fresh install records new starts at its first run: nothing restored is lost or told again | the new phone's records and cadence starts are its first run. The restore keeps them and brings every row back; recording again adds nothing | pass |
| … milestone record wording does not depend on the starts: a new install tells every restored record word for word | all 30 record stories identical under the new install's own starts | pass |
| … known gap: an item 29 song milestone byline follows the device-local cadence start, so a new install tells restored ones as from before it | original bylines are all PulsePop; on the new install they differ (section 2) | pass (pins today's behaviour) |
| … a new install tells every restored song milestone with its original byline | the desired property | **skipped**, known pre-existing gap (section 2), for Stage 2 |

Existing safeguards still pass:
- `test/features/sync/data/services/milestone_record_archive_test.dart`:
  collect excludes the three types.
- The 1.1+ readers skip unknown types (`tryFromRow`, existing charts
  tests).

Results, 2026-12-09 (branch `acc5-stage1-tests`):
- `flutter test --no-pub -j 2 test/features/recovery test/features/sync
  test/features/charts`: **2,647 passed, 1 skipped (the known gap above),
  0 failed**.
- `flutter analyze` on the new file: no issues.

**No defect was found in the 1.5 code under test.** The one failing
property is the pre-existing start-instant gap. It is reported and
skipped, not fixed.

Not covered in Stage 1:
- A restore through the cloud. It cannot preserve the records today
  (section 1.5); that is Stage 2.
- Android Auto Backup. It is outside Sonus's control.

Still open: owner guidance "take a local backup before replacing a
phone". It is new wording and needs owner approval.

### Stage 2 (compatibility release)

| # | Change (file) | Risk | Mitigation |
|---|---|---|---|
| 1 | `supabase/migrations/…_moment_records_archive.sql` + verify, rollback, runbook | production migration | staging first; deploy only with authorisation; additive and idempotent |
| 2 | `CloudArchiveKind.momentEvent('moment_event', mutable: false)`, `momentRuleStart('moment_rule_start', mutable: false)` (`cloud_archive_record.dart`) | none alone | |
| 3 | `CloudArchiveGateway.supportsMomentRecords()` from `sonus_capabilities` (`supabase_cloud_archive_gateway.dart:54-60`) | wrong gate gives a `23514` push error | skip both kinds without the capability, as `_push` does for `chart_correction` |
| 4 | `SqliteCloudArchiveStore.collect`: rows of `MilestoneRecordFact.localOnlyTypes` (renamed: "types 1.0 cannot read") as `moment_event`; each start present in preferences as `moment_rule_start` (inject a reader of the activation store) | uploads data 1.0 must not get | 1.0 never reads the new kind (proved, section 1.6) |
| 5 | `apply(moment_event)`: the `all_time_moment` path (deletion ledger, merge chains, insert-or-ignore), shared rather than copied | double insert | UNIQUE dedupe key; insert-or-ignore |
| 6 | `apply(moment_rule_start)`: `MomentRulesActivation.adoptEarlierStart(name, fromUtc)`. Moves a local start **earlier only** while nothing this install recorded under that rule could change words (records: no record row; cadence, chronicle, polish, catalog: no Moment at or after the local start; dominance and joint control: no such event). Never moves a start later. Clears the memoised futures. Second, already-active devices keep their own start. | re-wording a told story | the adoption rule; a test per rule |
| 7 | `deletedHere(moment_event)` by the moment ledger, as `all_time_moment`; `moment_rule_start` never deleted | | |
| 8 | Restore-order guard: on a signed-in install, milestone-record recording waits until the `moment_event` kind has been caught up once (`caughtUp`), so a recompute never saves a different row before the original arrives | delayed stories on first sync | only until the first catch-up |
| 9 | Docs: `MOMENTS_MILESTONES.md`, this file | | |

**Stage 2 tests:**

- Migration (local container): kind check, tombstone finality, immutable
  starts, capability list, rollback with and without rows.
- Gateway: capability parsing.
- Store and sync:
  - round trip of each record type through `moment_event`, identical rows;
  - an unknown future type is stored and skipped by `tryFromRow`;
  - deletion ledger and merge remap;
  - no upload without the capability.
- 1.0 safety: `_owned` excludes both kinds; a 1.0-shaped reader never sees
  them.
- Starts:
  - adoption moves earlier only, under each rule;
  - never later;
  - not on a device that has already told stories;
  - first copy stands across two devices.
- End to end on in-memory databases: old phone records, uploads; new
  install restores from the "cloud" fake. Same keys, `occurred_at`,
  `source_id`, headlines (records and item 29 publisher); no duplicate
  after a second sync and a recording pass.
- Restore-order guard.
- Legacy Moments goldens unchanged.

## Stage 2 design (implemented on branch `stage2-moment-records`, 2026-12-09)

Owner authorisation (2026-12-09): design and implement the compatibility
migration locally, with isolated database and staging verification;
include the older Moments stories and their starting points. Not deployed,
not pushed, not merged. It supersedes the plan in section 7 where they
differ; the differences are called out below.

Two layers carry the history:
- **the cloud archive**, behind the capability `moment_records_v1` of
  cloud migration `20261210000001` (three new kinds);
- **the local database and backup file**, local schema version 51 (two new
  optional portable tables). This closes the local backup gap from the
  Stage 1 tests (item 29 bylines), which section 8 left optional.

### 1. The wording snapshot

What it is:
- The exact words of a published story, kept the first time the Moments
  feed shows it. It stores the publisher (byline), variant, headline, body,
  kicker and status, together with the story id, its family, when it
  occurred, the deduplication keys of the Moments it tells, and when the
  words were kept.
- It lives in the local table `moment_story_wordings`, keyed
  `'w1:' + sha256(story id)`.

How it is kept:
- `ChartsController._composeMomentStories` tells each composed story with
  its kept words (`MomentStoryWordings.told`), then keeps the words of
  every shown story that has none yet (`_keepWordings`).
- The write runs in the background with insert-or-ignore, so the first
  words stand. It is skipped if a restore happened since the load began
  (`restoreGeneration`).

What is not kept:
- Developing stories, and stories with updates: their words change during
  their day by design.
- New-release stories that are not yet recorded: those have their own
  publication record (1.3).

When kept words are used:
- Only when the story id and the family match.
- A story whose family changed (for example, after a merge) is told as
  composed. Its kept row remains.
- Kept words override wording only. Facts, ranks, visuals and updates are
  always composed.

Why a snapshot and not only recomputation:
- The words of a story depend on the starts, the refined catalog version,
  the lookups (names, formats, covers) and the editorial rotation.
- Section 3 shows that the starts can be carried, but the other inputs
  cannot all be frozen. Keeping the words makes the published story a
  historical record.
- It is additive. A story without a snapshot is told exactly as today.

Where the snapshots go:
- **Backups.** Both new tables are portable data: they are in every
  version 51 backup, optional, and listed in the manifest.
- **The cloud.** Each snapshot is one `moment_wording` record.
- **When a backup is restored:**
  - A restore keeps a wording row only if every Moment it tells is kept
    and none is in this device's deletion ledger
    (`RestoreLedgerFilter`).
  - Restoring an older backup without the table clears this device's
    wordings, as for the chart correction ledger (`clearedWhenAbsentTables`).
    This is because the Moments they tell are replaced.
- **Permanent deletion:** it deletes the wording rows of the deleted
  Moments in the same transaction.

### 2. Dominance history (rows, start, joint control)

The rows:
- Weekly artist-dominance and joint chart control stories are `finalized`
  rows of type `artistSimultaneousThresholdSongs`. They are told by their
  `source_id` prefix (`dominance:` and `joint:`).
- No version uploaded them before.
- Their keys are deterministic: the snapshot id comes from the chart type
  and week, so every device computes the same key for the same week.

How they sync:
- Stage 2 uploads them as `moment_event`, payload = the whole row.
- They are applied through the same path as all-time Moments, so they
  arrive with identical ids, keys, `source_id`, `occurred_at` and
  `created_at`.

Their starts:
- `dominance_1_2` and `joint_control_1_2` are mirrored and synced like
  every other start.
- They are **recording-only** (see section 3): they decide which weeks
  get recorded, not how a recorded story reads. So they are never
  adopted. A restored dominance story comes back as its stored row and is
  told the same; an earlier start would only record weeks late that this
  device never told.

### 3. The starts, and the exact merge rule

Where they live:
- Preferences remain the source of truth.
- `MomentRulesActivation` mirrors every start this build carries into the
  local table `moment_rule_starts(name, from_utc)`:
  - names: `rules_activated`, `refined_catalog_v<n>`, `device_polish`,
    `chronicle_1_1`, `dominance_1_2`, `joint_control_1_2`,
    `new_release_debuts_1_3`, `milestone_cadence_1_5`,
    `milestone_records_1_5`;
  - the table is in backups, and each row is one `moment_rule_start`
    record in the cloud.
- Applying a start from a backup or from the cloud only ever stores it in
  the table, and only when none is stored or it is earlier
  (`_applyRuleStart`). The cloud keeps its first copy: the trigger forbids
  any change.
- **On every rules load**, `reconcileStarts()` runs before the rules are
  resolved. Afterwards, `reconcileStarts(adopt: false)` brings the table
  up to this install's starts (compare-and-set, so a restore landing in
  between is never overwritten).

**The rule.** For each start the build carries:
- S is the start in the table (from a restored backup or another device;
  the cloud's first copy).
- L is this install's start in preferences.
- W is where this install began keeping every story's words. It is
  recorded once, at the first run of a Stage 2 build. It is an instant
  only if the install then held **no Moment at all** (a fresh install).
  Otherwise it is the marker `held-moments` (an update from an earlier
  version, whose stories may have been shown in words never kept).

| Case | Result |
|---|---|
| S absent, unreadable, or not UTC | L stays |
| the start is recording-only (`dominance_1_2`, `joint_control_1_2`, `milestone_records_1_5`) | L stays (never adopted, no backfill) |
| no L | S is adopted |
| S at or after L | L stays: a start never moves later |
| S before L, W is an instant and L is at or after W | S is adopted: every story shown here since W keeps its words |
| S before L otherwise | S is adopted only if no Moment here occurred at or after S and before L (none could read differently) |

After adopting a start:
- The memoised rules are dropped, so the next load uses it.
- The table then holds the effective start, which is what the next
  backup and upload carry.

Failure handling:
- A storage failure leaves every start as it is and is logged.
- W is not recorded until the database copy is attached, so a fresh
  install is never mistaken for an update.

This differs from section 7, item 6:
- The adoption is driven by the table, not by the sync apply.
- It covers every start, which answers open question 2.
- It never backfills recording-only starts, which answers open question 3:
  only what was recorded is told.

Effect:
- A new phone restored from a backup or from the cloud adopts the old
  phone's cadence start, chronicle, polish and catalog starts. Its
  restored item 29 milestones therefore keep their PulsePop byline.
- An updated phone (W = `held-moments`) keeps its own starts whenever a
  story it told could change.

### 4. The server

The migration `20261210000001_moment_records.sql` adds three kinds:
- `moment_event`: Moments 1.0 cannot read, plus the weekly dominance and
  joint control stories.
- `moment_rule_start`: permanent. No delete, no payload change, no
  tombstone.
- `moment_wording`.

The record rules:
- `moment_event` and `moment_wording` cannot change while live. A
  tombstone is final and empty.
- Every earlier kind keeps its rules.
- `sonus_capabilities()` adds `moment_records_v1`.

Idempotency:
- **Server.** The migration uses `drop constraint if exists` and `create
  or replace`, so re-applying changes nothing. The clients write with
  `ON CONFLICT DO NOTHING` (insert-only for immutable kinds), so the first
  copy stands.
- **Client.** Keys are stable: the Moment's deduplication key, the rule
  name, or the story-key hash. Applying a record is insert-or-ignore, or
  an earlier-only update for starts.

Ordering:
- The migration **depends on 20261208000001**. A guard block refuses to
  run (error 55000, nothing changed) unless the probe returns
  `chart_corrections_v1`.
- Both migrations replace the kind check, the trigger function and the
  probe wholesale. 20261210000001 carries everything 20261208000001
  added, so it can never re-enable corrections on a server that rolled
  them back.

Rollback (`deploy/20261210000001_rollback.sql`): it restores the
20261208000001 function and probe, choosing its path automatically.
- **Before real use** (no row of the three kinds): it also narrows the
  kind check.
- **After real use**: it rolls back the probe and the rules only. The rows
  and the kinds stay. Stage 2 clients stop sending and applying the three
  kinds, and every client keeps syncing. Re-applying the migration later
  restores everything with every row intact.

### 5. The client

Capability-gated upload and restore:
- `CloudArchiveSyncService` asks the probe once per pass
  (`supportsMomentRecords`).
- **Without the capability**, behaviour is exactly as today:
  - the three kinds are not collected for upload, not retried, and not
    caught up;
  - a pulled record of these kinds is skipped, but the cursor advances;
  - their `caughtUp` marks are forgotten, so the first pass with the
    capability reads every record once. This matters because the cursor
    may already have passed them.

The 1.0 exclusion is kept:
- `all_time_moment` still carries only all-time Moments of the 35 Sonus
  1.0 event types (`MomentArchiveCompatibility.sonus10EventTypes`), which
  is exactly what 1.5 uploads.
- Every other all-time Moment (the three 1.5 record types and any later
  type) goes to `moment_event`.

Restore path:
- `moment_event` is applied through the same code as `all_time_moment`:
  - the moment deletion ledger (a Moment deleted here is never revived,
    and its cloud copy is emptied);
  - the merge chains (ids remapped as for all-time Moments);
  - insert-or-ignore on the deduplication key.
- A record that is missing here (for example, after restoring an older
  backup) but present in the cloud is fetched and applied again, unless
  it was deleted here, in which case the cloud copy is emptied.
- A `moment_wording` is applied as received: the cloud's first copy
  replaces this device's words for that story (`_resolve` downloads on a
  conflict), unless one of its Moments was deleted here. Content this
  version cannot read waits (missing dependencies) for an update.

Upload of existing local stories:
- On the first capable pass, everything already on the device is
  collected and sent. That includes every stored Moment, the starts (the
  mirror is filled on the first rules load) and the words of every story
  shown since the update.
- Words of stories shown before the update were never kept; those
  stories are told from their facts and starts, as today.

Wait for the first catch-up (restore-order guard):
- While a capable pass has not finished catching up `moment_event`,
  `MomentRecordsHold.shared` is held.
- While it is held, `AllTimeMomentService` records no milestone record.
  So a new phone never records its own version of a record (possibly
  with a different ordinal or time) before the original arrives.
- The hold is released in a `finally` block, so a failed pass releases
  it too.

### 6. Older clients are unaffected

| Version | How it reads the archive | Moments reader | With Stage 2 records in the account |
|---|---|---|---|
| 1.0 (484f384) | `kind in (` its 7 kinds `)` (`supabase_cloud_archive_gateway.dart:42`) | strict `fromRow` (fails on an unknown type) | never sees the three kinds; `all_time_moment` holds only its 35 types |
| 1.1 (4f7a36d) to 1.3 | `kind in (` its 7 or 8 kinds `)` | `tryFromRow` (skips unknown) | never sees the three kinds |
| 1.4 (5b6fbe9) | `kind in (` its 8 kinds `)` (line 61) | `tryFromRow` | never sees the three kinds |
| 1.5 (3bcd44d) | `kind in (` its 9 kinds `)` (line 82) | `tryFromRow` | never sees the three kinds; uploads the same `all_time_moment` set |

The server never sends an older client a row of a kind it did not ask
for. The kinds it does read keep the same content and rules.

Proof by test:
- `milestone_persistence_restore_test.dart` checks that every
  `all_time_moment` is of a 1.0 type and that the older kinds hold
  nothing else.
- The staging harness runs a real 1.4 client and a real 1.0 archive
  client against the account after Stage 2 uploads (section 7).

### 7. Verification (2026-12-09)

Unit tests (all pass):
- `test/features/recovery/milestone_persistence_restore_test.dart`:
  - The Stage 1 tests are cherry-picked from caa3796. "No backup carries
    a start" becomes "the backup carries the starts in
    `moment_rule_starts` only". The known-gap test becomes "Stage 2 closes
    the item 29 gap". The skipped test "a new install tells every restored
    song milestone with its original byline" is un-skipped and passes.
  - New group "Stage 2: the cloud archive (moment_records_v1)":
    - every kind is sent;
    - a fresh phone restores word for word with identical ids and times,
      adopts the cadence start, keeps its own records start;
    - a second sync writes nothing;
    - the first copy of the words stands;
    - with the capability absent nothing is sent, and everything arrives
      once it is present;
    - a deleted Moment and its words are emptied in the cloud;
    - the hold is set during the first catch-up.
- `test/features/charts/application/services/moment_rule_starts_reconcile_test.dart`
  covers every row of the rule table:
  - fresh install;
  - recording-only;
  - W instant;
  - L before W;
  - an updated install;
  - never later;
  - starts not carried by this build;
  - unreadable copy;
  - a restore racing the write;
  - no mirror yet.
- `test/core/database/moment_records_schema_migration_test.dart`: v51 is
  additive and idempotent, and older backups restore.
- Wording rows go with deleted Moments:
  - `restore_ledger_filter_wording_test.dart`;
  - `permanent_deletion_service_test.dart`.
- Fixtures shared with the staging harness: `test/support/locket_moments.dart`.

SQL gates (isolated stack `sonus_cs_local`; `sql_gates_1`): 38 of 38
steps pass (details in the runbook).

Staging harness (`run_stage2_harness.sh`; results in section 7a).

### 7a. Staging harness results

Run `harness_2` (final code), isolated stack `sonus_cs_local` only, logs
in `C:/dev/sonus/test_runs/2026-12-09-stage2-local/harness_2`: **every
phase passed (RESULT=0).** An earlier run, `harness_1`, passed phases 1-6;
its phase 8 failed to compile because of an edit made during the run, so
`harness_2` repeats every phase.

| Phase | What ran | Result |
|---|---|---|
| 1 default, whole `test/integration/staging` | MR0-MR5: A with every kind uploads; fresh B restores word for word; second sync writes nothing; recording again adds nothing. Also chart corrections CC0-CC7, permanent deletion S3-S7 and C1-C15, guard | 43 passed, 2 skipped (phase-only files) |
| 2 1.4 client (5b6fbe9, `cs-oldclient-14`) | an install and a fresh install sync twice and load Moments; it listens and syncs again; cloud moment records untouched | 3 passed; 68 stored Moments, 36 stories, no sync error, no Stage 2 table |
| 3 1.0 archive client (484f384, `cs-oldclient-10`) | 1.0's own archive sync, twice; Moments load (strict reader) | 2 passed; 69 records read (68 Moments, all 1.0 types), second pass 0/0, no load error. Control: one `editionTrackMilestone` row makes 1.0 fail ("No enum value with that name") |
| 4 moments-after-old | cloud moment records identical to A's upload; A and B sync without change | 1 passed |
| 5 rollback after real use | notice "Rolled back after real use: probe and rules only; rows and kinds kept." | probe = `permanent_deletion_v1,chart_corrections_v1` |
| 6 no-moments | a new account's device with every kind sends none of the three kinds; listening and the 68 1.0 Moments sync; B holds no record, weekly story, start or words | 2 passed |
| 7-8 forward again, moments-forward | the same devices send 4 starts, 69 words and the moment events; B equal to A; a further sync writes nothing | 1 passed |
| 9 verify | three capabilities, 6 triggers, kind check with the three kinds | pass |

Device A's account in phase 1: 101 stored Moments (68 of 1.0 types as
`all_time_moment`; 30 milestone records and 3 weekly dominance and joint
control stories as `moment_event`), 4 starts and 69 kept wordings.

What could not be run:
- Sonus 1.0 has no staging harness. Its archive sync and Moments reader
  ran as composed in 1.0's `SyncScope`, but the library-table sync did
  not. That sync never touches the archive.
- The "existing" 1.4 install first synced after A's upload, not before.
  Its second and later passes run with the cursor past the new records.
- Sonus 1.1 to 1.3 and 1.5 (3bcd44d) were not run. They are proved by
  code (section 6): the same `kind in (...)` reader as 1.4.

### 8. Local schema 51 and older builds

Version 51 is additive and backward compatible. It adds two tables, with
no change to any existing table. Both are optional in a backup: a version
31 to 50 backup restores on a 51 build. Starts are kept as they are on
this device; wordings are cleared, because the Moments they tell are
replaced.

An older build restoring a version 51 backup **fails cleanly**, as
today's version check does:
- `BackupCompatibility.restorableDatabaseVersions` of a version 50 build
  (1.5 at 3bcd44d) ends at 50, so its restore preview says the backup
  cannot be restored, and nothing is written.
- Installing an older APK over a newer one is a versionCode downgrade,
  which Android refuses; it is not a restore path.

### 9. Remaining recovery limitations

- **Words of stories shown before the update are not kept.** On a new
  phone they are told from facts and starts. With the carried starts this
  is identical for every rule in section 3. It can differ only where
  inputs outside the starts changed: names, covers, formats, or the
  rotation for families whose variant depends on lookups.
- **A merge that changes a story's id or family** loses its kept words.
  The story is told as composed; the kept row stays.
- **Names are frozen in the words** (for example, an artist renamed
  later). This is intended for a historical record. Facts and visuals
  stay current.
- **Hold and app exit.** Killing the app during the first capable sync
  releases the hold with the process. On the next launch, milestone
  records may be recorded before the catch-up resumes. The UNIQUE
  deduplication key prevents a duplicate of the same record, but a
  record computed here first stands locally over the original.
- **Recording-only starts are not adopted.** Weeks or plays the old phone
  never processed are not recorded late on a new phone (by design).
- **Without the capability** (before deployment, or after a rollback),
  milestone records, weekly stories, starts and words reach a new phone
  only through a local backup file.
- **Android Auto Backup** remains outside Sonus's control.

### 10. Production deployment prerequisites (ordered)

1. Owner authorisation for production (separate from this staging work).
2. Fresh production backup (`cloud_backups/<date>-before-moment-records`)
   with row counts per kind.
3. 20261208000001 deployed and verified first. Its probe must return
   `chart_corrections_v1`, or 20261210000001 refuses to run.
4. Apply 20261210000001 with the pinned CLI (2.121.0), once.
5. Run `deploy/20261210000001_verify.sql`:
   - the probe returns all three capabilities;
   - 6 tombstone triggers exist;
   - the kind check includes the three kinds;
   - each new kind holds 0 rows;
   - every earlier count is unchanged.
6. Rollback criteria:
   - verify fails;
   - a Stage 2 sync fails on a moment kind;
   - any older client's sync fails after a Stage 2 device has synced.

   Before any Stage 2 device syncs, the rollback takes the before-use
   path; afterwards, the probe-only path. No row is ever removed.
7. App version gating: release the Stage 2 build (local schema 51) only
   after verify passes. Older builds need no change. A Stage 2 build
   reaching users first behaves as 1.5 until the probe offers
   `moment_records_v1`.

## 8. Is a 1.5 data-safety correction needed?

**No.**

- Nothing is destroyed or made unrecoverable by 1.5. Rows are on the
  device and in every local backup. Starts are on the device, and the
  Stage 2 build uploads them from there.
- The upload exclusion (`sqlite_cloud_archive_store.dart:82-97`) is the
  correct safety measure for 1.0 and must stay until Stage 2 provides a
  kind 1.0 ignores.

**Optional and not recommended during the freeze.** To make a
*backup-file* restore onto a new phone keep start-faithful wording, the
starts would have to be in the backup:

- a new portable local table `moment_rule_starts(name TEXT PRIMARY KEY,
  from_utc TEXT NOT NULL)`, which is now local schema **v52** (app-only,
  no production migration; v51 is Profile Title Typography, owner decision
  2026-12-09, see `TYPOGRAPHY.md`);
- backup coverage `portableData`, `requiredInEveryBackup: false`;
- the activation store mirroring preferences into it;
- after a restore, the same earlier-only adoption rule as Stage 2 #6.

It is pre-existing scope (section 2) and a local schema step, so it fits
Stage 2 better.

## Open questions for the owner

1. Authorise drafting Stage 2 (migration file, verify, rollback, runbook;
   staging only)? A production deployment would be a separate
   authorisation, after or together with `20261208000001`.
2. Should Stage 2 also cover the pre-existing start gap for item 29,
   chronicle, climb wording, refined catalogs, dominance and joint control
   (recommended: same kind, same rule)?
3. Should a restored install also backfill milestone records for synced
   plays from the synced start that the old phone never processed (told
   late, with real timestamps)? Recommended: no. Tell only what was
   recorded, plus the normal last-week window.
4. Approve owner guidance wording for "take a local backup before
   replacing a phone"?

## Release decision, 2026-12-09: Stage 2 is a separate follow-up update

Owner decision: keep the branch `stage2-moment-records` (HEAD `9ebcf87`,
worktree `C:/dev/sonus/worktrees/stage2-moment-records`) separate from
Expression 1.5. Do not merge it or deploy its migrations. Expression 1.5
ships the Stage 1 tests only.

Stage 2 is evaluated separately. These are its release blockers:
1. **Interrupted first sync.** It must not replace authoritative historical
   records. Today, killing the app during the first capable sync releases
   the hold, so a locally computed record can stand over the original.
2. **Merges.** Song and artist merges must keep a story's identity and its
   saved wording. Today, a merge that changes a story's id or family loses
   its saved words.
3. **Older published wording.** Words shown before Stage 2 were never
   saved, so they are recomputed. A safe way to preserve them is needed.
4. **Starting points.** Recovering them must not compromise historical
   achievements. The merge rule and the never-adopted recording starts
   need review.
5. **Older clients.** Their compatibility must stay protected. 1.0 and 1.4
   were run on the local stack; 1.1 to 1.3 and 1.5 without Stage 2 were
   checked in code only.

Production also needs `20261208000001` first, and separate authorisation
for both migrations (checklist above).

# Sonus 100, Historical Charts, Moments and Chart Administration (B7)

Authorization: EXPR-B7-CHARTS-EDITORIAL. This document is the B7 audit and
behaviour contract. It is written before any B7 code changes. It records what
the code did at 943438d, and what B7 keeps, changes and adds.

## 1. Audit: where stream totals come from

### 1.1 The authoritative record

- `qualified_plays` (`analytics_schema.dart`) is the only store of qualified
  streams.
  - One row per qualified session, keyed by `playback_session_id`, which is
    UNIQUE.
  - Ids are stable: `play_<uuid>`.
  - `qualified_at` is in UTC.
  - Qualification (`ListeningQualificationPolicy`) needs 30 s of listening;
    for a track under 30 s, half the track with a 5 s minimum.
- No song, album or artist row carries a counter column, and no counts are
  kept in SharedPreferences. Every live total is recomputed from
  `qualified_plays` when it is read:
  - charts, Song Stats, Insights, Homecoming, Wrapped;
  - artist profile and library statistics.
- In-memory caches are cleared by `LibraryChangeSignal.listeningRecorded`.
- **Frozen derived records.** These never change after they are written, so
  they show what was true when they were recorded:
  - finalized weekly charts (`chart_snapshots` / `chart_entries`);
  - published Moments (`chart_moment_events`);
  - magazine cover issues (`magazine_cover_issues`, protected by an UPDATE
    trigger).

### 1.2 Charts at 943438d

| View | Window | Stored? | Ranking |
|---|---|---|---|
| All-time ("career") | lifetime | no; recomputed from every play | count desc, then who reached the count first, then id |
| This Week | Sunday 00:00 local, weekly reset | no; provisional | count desc, then most recent play, then id |
| Finalized weeks | weekly reset | yes (`chart_snapshots`, provenance original/unverified) | as This Week |

- The Sonus 100 tab mixes all three in one older/newer navigation, so a
  weekly-reset chart is presented as the Sonus 100.
- Home's "Hot 100 Bulletin" shows the latest *weekly-reset* finalized week.
- Weekly finalization also feeds weekly Moments, Song Stats chart history,
  Wrapped weekly number ones and the cover facts.

### 1.3 Week conventions

- Chart and analytics weeks: Sunday 00:00 local to the next Sunday 00:00
  local (`ChartWeekResolver`). They are built from local calendar dates, so a
  DST week is 167 or 169 hours and the closing instant follows the wall
  clock.
- Cover Archive weeks: Monday to Sunday local (`CoverArchiveWeek`). This is
  independent of the charts.
- Live magazine cover: the local calendar month.

### 1.4 Sync

- Library sync carries artists, releases, songs and artwork only. Plays and
  aggregates are never library-synced.
- Plays travel in the cloud archive as immutable `listening_session` records:
  session, segments and play, written once, first copy stands.
- Apply inserts with `ConflictAlgorithm.ignore`, and skips sessions in the
  deletion ledger and plays of user-deleted songs.
- The server allows a fixed list of archive kinds (constraint
  `sonus_archive_records_kind_check`, migration 20261108000001). **A new
  kind, such as a chart correction, needs a server migration.** B7 is not
  authorized to make one.
- Tombstones (`library_deletion`) are permanent, both on the server and in
  the local deletion ledger. They are built for irreversible deletion, not
  for reversible corrections.

### 1.5 Backup and restore

- Plays, sessions, segments, charts, Moments and cover issues are portable.
  The deletion ledger and journal stay on the device.
- Restore is a replace: dependent tables are cleared and reinserted. The
  ledger filter drops ledgered sessions and plays.
- Restorable database versions are 31 to the current version. The backup's
  version must not be newer than the installed database.

### 1.6 Migrations

- The local database is at v49 (`app_database.dart`).
- Migrations step one version at a time (`database_migrations.dart`).
- Every recent migration only adds empty tables or nullable columns.

### 1.7 Homecoming

- The weekly featured artist lives in the Cover Archive. Its own Monday to
  Sunday window resets weekly, and decided issues are immutable.
- The live cover is monthly.
- Neither is part of, or resets, any chart.

### 1.8 Moments

- Moments live inside the Sonus 100 tab, behind a Charts / Moments switch.
- The archive is a section of that page (Recent / Archive), with search and a
  week filter.
- There are two publishers: Sonus Daily and PulsePop.
- Headlines are regenerated from catalogs each time they are shown, and
  legacy goldens pin those catalogs, so headline wording cannot change.

### 1.9 Settings and authorization

- Settings has no Advanced section and no owner or admin role, PIN or
  biometric gate.
- The device owner is the only user of the device's data, and the signed-in
  account is the same person.

### 1.10 Wording

- "Hot 100" appears in Sonus 100 page chrome, Song Stats, Settings, Home
  section copy, and in headline catalogs and archived cover text.
- The tab label is already "Sonus 100".

## 2. Decisions (B7)

### 2.1 Lifetime Sonus 100

- The Sonus 100 is the lifetime chart: every qualified stream, never reset.
- Ranking is unchanged: count descending, then the song that reached its
  count first, then the id.
- **One documented addition for corrections:** a song whose count is
  corrected "reaches" its new count at the moment of the correction.
- A correction never awards a peak to another song: peaks are reached only
  on a song's own plays.
- The weekly-reset This Week and finalized weeks leave the Sonus 100
  navigation. They are still finalized and stored, as the weekly listening
  record behind Moments, Song Stats and Wrapped. Nothing is deleted.
  *(Superseded in part by DECISION_REGISTER FP-2, 2026-12-08: from the week
  of 6 Dec 2026, finalized weeks no longer make weekly-chart Moments; the
  snapshots are still recorded.)*
- Home's bulletin shows the lifetime Sonus 100 at its latest week close
  (recorded, or labelled "Reconstructed") instead of a weekly-reset week.
  Its layout is unchanged. The magazine covers still cite the finalized
  weekly charts.

### 2.2 Historical calendar

- A week closes at the chart week boundary (Sunday 00:00 local, DST
  following the wall clock).
- **Recorded weeks.** From the first launch of v50, each week that closes is
  stored once as a lifetime snapshot. Creation is idempotent
  (UNIQUE week_start). Each snapshot holds:
  - the week, its closing instant, and when it was recorded;
  - the rules version, and the number of plays and corrections it was
    built from;
  - per entry: rank, song id, title, artist, lifetime total at the close,
    previous rank, movement, peak to date and weeks on chart.
- **Earlier weeks.** These are never stored or backfilled. They are offered
  only as a *reconstruction* from the timestamped listening record, labelled
  "Reconstructed", for each week since the first play.
- **Weeks before the first play** are unavailable and marked so.
- **Corrections.** A recorded snapshot is never replaced. When a later
  correction touches plays before a recorded week's close, that week shows a
  "Corrected since recorded" note and offers the corrected reconstruction as
  a separate view.

### 2.3 Corrections

- Corrections never delete or modify listening events.
- They live in their own append-only ledger (`chart_corrections`, with
  `chart_correction_plays` for event-level corrections), and are applied
  when totals are read.
- Effective lifetime total of a song = its qualified plays, minus plays
  excluded by an active session removal, plus the sum of count adjustments.

| Operation | Effect | Where it applies |
|---|---|---|
| Adjust (−N) | count delta at the correction instant | lifetime song totals (Sonus 100 ranking and snapshots from then on, Song Stats lifetime, lifetime Moments) |
| Remove sessions | the selected plays are excluded | every statistic: all charts (lifetime and weekly), Insights, Home, Wrapped, Song Stats. Not listening history, which keeps the session; not sync, which keeps the event |
| Reset to zero | count delta of −(effective total at that instant) | as Adjust |
| Undo | a reversal entry linked to the original | an Adjust or Reset reversal adds back exactly what was removed, so plays made since are kept; a removal reversal ends the exclusion |

- **Aggregate corrections** (adjust, reset) never touch weekly or monthly
  statistics, because which week the plays belonged to is unknown.
- **Event-level removals** affect the weeks the plays were in. Weeks that
  are still live update. Finalized weekly charts, published Moments and
  issued covers stay as recorded.
- **Validation.**
  - Amounts are whole numbers from 1 to the current effective total.
  - A removal or undo never leaves a negative total.
  - The replay clamps at zero as a last line of defence.
- **Idempotency.**
  - Each submission carries a client-generated id.
  - A repeated id is a no-op.
  - A correction is reversed at most once (UNIQUE reverses_id).
- **Atomicity.** Each correction is one SQLite transaction.
- **History.** Ledger rows are immutable (UPDATE trigger).
- **Albums.** Song count corrections don't apply to the album chart, since
  the album an aggregate belonged to is unknown. Session removals apply to
  both charts.

### 2.4 Sync and backup

> Superseded by the release hardening (§5.1): corrections now sync through
> the `chart_correction` archive kind once migration 20261208000001 is
> deployed, and a signed-in device makes no changes until then. The text
> below records the B7 state.

- Corrections are portable in backups (all three new tables).
- Corrections are **not sent to the cloud**: the server cannot store a new
  record kind without a migration.
  - Because corrections never delete plays, a play synced from the cloud
    cannot "resurrect" a corrected total. Exclusions match play ids, and
    count deltas are applied on top of whatever plays exist.
  - Other devices on the same account keep their uncorrected totals.
- **Safety gate:** on a signed-in device, Chart Administration says plainly
  that corrections stay on this device and in its backups, and every
  correction's confirmation asks for that to be acknowledged.
- **Blocker:** cross-device corrections need a server migration adding a
  `chart_correction` archive kind (not authorized).

### 2.5 Authorization

- Chart Administration sits in Settings → Advanced.
- It edits only this device's database, the same data the device owner can
  already delete permanently.
- No new authentication is added.
- Every mutation shows a preview and needs a confirmation. A reset needs the
  song's title to be typed.

### 2.6 Moments

- Editorial redesign of the feed and the story page: a lead story, sections,
  chart movement, attribution and timestamps.
- Sonus Daily and PulsePop keep their identities.
- Headline wording is unchanged: the catalogs are pinned.
- The Moments archive opens from Settings (Listening & Charts → Moments
  archive). The feed's Recent / Archive switch is removed; its empty state
  says where the archive is.

### 2.7 Wording

- Interface chrome says "Sonus 100".
- Headline catalogs, archived covers and stored text keep their wording.
- Identifiers (`hot100`, `AppDestination.hot100`, table names) are
  unchanged.

## 3. Migration

- **v50 (one step).** Adds the lifetime history tables
  (`sonus100_week_snapshots`, `sonus100_week_entries` and
  `sonus100_history_state`) and the correction ledger (`chart_corrections`
  and `chart_correction_plays`).
- Every new table starts empty, with UPDATE-refusing triggers on the
  history and the ledger. No existing row is rewritten, so rolling back
  means ignoring the empty tables.
- Backups:
  - The history and the ledger are portable and optional, and v50 joins
    the restorable versions.
  - The history state is internal and kept through a restore.
  - A backup without the ledger (made before v50) clears it, because its
    plays predate every correction.
- Tests: fresh install equals upgrade, idempotent re-run, constraints,
  triggers, exclusion SQL, backup coverage, and the fresh-reinstall
  restore.

## 4. As built (B7, 2026-12-08)

Commits b760cc0 (this audit) to ebc9add on `app-update-1.5`, local only.

### 4.1 Corrections

- **Undo is deactivation, not a counter-write.** An undo row references the
  correction it reverses (UNIQUE `reverses_id`). Totals are replayed from
  the plays and the *active* corrections:
  - an adjustment or reset that has been undone stops applying;
  - a session removal that has been undone stops excluding its plays.

  The plays made since are therefore always kept. Reset, two new plays, then
  undo gives 12, not the stale 10.
- **One shared rule.** `LifetimeTotal.of` replays plays and count
  corrections in time order (`ChartRankingEvent.chronological`: time, then
  entity, then a play before a correction), clamped at zero. The Sonus 100
  ranking engine, its weekly replay, Song Stats and lifetime Moments all use
  it, so their totals agree (integration test
  `test/features/charts/integration/b7_correction_consistency_test.dart`).
- **Milestones.** A lifetime milestone is told only when a song reaches a new
  highest count. Streams that come back after a correction never repeat a
  milestone.
- **Merges.** Corrections follow the song through merges when read
  (`MergeHistoryRemap`). The ledger itself is never rewritten.
- **Permanent deletion.** Deleting a song removes its corrections and every
  recorded Sonus 100 week that contained the song or its release. Those
  weeks then show as reconstructions, with the note "This week's record was
  removed with permanently deleted music."
- **Restore.** Restoring a backup without the ledger (made before v50)
  clears the ledger, because its plays predate every correction.
- **"Corrected since recorded".** This is shown when a correction made at or
  after the moment a week was recorded changes listening before that week's
  close. A note too many is honest; a missed one is not.

### 4.2 Interface

- **Sonus 100 tab.** The masthead is "THE LIFETIME CHART / Sonus 100".
  Navigation runs from the current standings back through each closed week.
  A calendar sheet marks every week Recorded or Reconstructed and says where
  the history began; weeks before the first stream are unavailable.
  - Rows show last week and peak.
  - A recorded week that was corrected keeps its record, and offers "Show
    corrected view".
- **Chart Administration** (`chart_administration_page.dart`).
  - Song search, with each song's lifetime total and Sonus 100 position.
  - Three methods: remove streams (validated), remove sessions (event level;
    removed sessions are shown and disabled), and reset.
  - Every correction has a preview and a confirmation. A reset needs the
    title typed. (The B7 acknowledgement on signed-in devices was replaced
    by the sync gate in §5.1.)
  - History and Undo, per song and for every correction.
  - Large text: the methods become chips. Screen readers hear "from X to
    Y".
- **Moments.**
  - A dateline under the masthead.
  - The newest story leads as a TOP STORY feature, and stories sit under day
    sections (Today, Yesterday, then dates).
  - The story page gives the exact local date and time.
  - Headlines, publishers, badges and movement are unchanged.
- **Moments archive.** Opened from Settings → Listening & Charts →
  `MomentsArchivePage`, with the same stored stories, search, week menu and
  filters.
- **Wording.**
  - Interface chrome says "Sonus 100", "Weekly Top 100" and "Lifetime Albums
    & EPs".
  - Home says "Sonus 100 Bulletin" and "View Full Sonus 100".
  - Headline catalogs, archived covers and identifiers are unchanged.

### 4.3 Limitations (open)

Items 1, 3 and 5 of the B7 list were closed by the release hardening (§5).

1. **Cross-device corrections.** Closed in code (§5.1). They need cloud
   migration 20261208000001 deployed; until then a signed-in device makes
   no changes.
2. **Count corrections** (adjust, reset) change song totals only.
   - Artist rankings, listening minutes, album totals and every week's own
     listening are unaffected.
   - Session removals apply everywhere streams are counted.
3. **Late plays.** Closed (§5.2).
4. **Cover teaser wording.** The cover teaser "Inside: Hot 100 Bulletin" is
   left as it is, because it belongs to the cover headline catalog, whose
   issued text is archived.
5. **Deletion preview.** Closed (§5.4).
6. **Legacy navigation code.** The weekly-history navigation code remains,
   for configurations without a lifetime history. The app always provides
   one.
7. **Reconstructed weeks.** These are shown, labelled and never stored, for
   weeks before the history began. This is a product decision for the
   owner: hiding them instead would leave those weeks "unavailable".
8. **Relation to CH-01 to CH-05.**
   - B7 records **weekly** lifetime snapshots for songs and albums, as the
     B7 brief asks. It does not record the packed **daily** snapshots or
     the **artists** chart of the earlier approved direction (CH-01,
     CH-02).
   - Existing weekly records stay intact (CH-03).
   - The pending CH-04 semantics are decided here: deletion (4.1), late
     plays (§5.2) and recorded versus reconstructed (2.2).
   - Daily snapshots and an artists history remain deferred.

### 4.4 Evidence

- Boards are in `_internal/expression/10_checkpoint_b7/renders/`:
  - `before/`: 943438d's Chart Studio and Moments labs;
  - `after/`: `test/visual_lab/expression_b7`, plus before/after boards.
- No protected reference was re-recorded. `test/visual_baselines` passes
  unchanged (99).

## 5. Release hardening (EXPR-B7-RELEASE-HARDENING, 2026-12-08)

### 5.1 Corrections across devices

- **Kind.** A new cloud archive kind, `chart_correction`: one record per
  ledger entry, keyed by the correction id. The payload is the ledger row,
  plus the excluded plays for a session removal.
- **Written once.** A record is never rewritten. An Undo is its own record
  naming its target.
- **Server.** Migration `supabase/migrations/20261208000001_chart_corrections.sql`
  is **not deployed**. It:
  - adds the kind;
  - keeps a live correction unchangeable;
  - lets a removed correction only be emptied (`'{}'`), and keeps it removed;
  - adds `chart_corrections_v1` to `sonus_capabilities()`.

  Runbook, verify, rollback and SQL tests are under `supabase/deploy/` and
  `supabase/tests/`.
- **Sending.** A correction is sent only when the server reports the
  capability. Otherwise nothing is sent and the sync still succeeds.
- **Applying.** The id is kept, so a retry or a second delivery changes
  nothing.
  - An Undo waits until its target is on the device.
  - Two devices undoing the same correction reach one outcome.
  - A correction of a song permanently deleted on this device is never
    applied, and its cloud copy is emptied.
  - Content this version cannot read waits, and nothing of it is written.
- **Restore.** If an older backup is restored without a correction that is
  still in the cloud, the correction is applied again. Only Undo takes a
  correction back.
- **Gate.** On a signed-in device, Chart Administration makes changes only
  after `CloudCorrectionReadiness` confirms the capability.
  - A confirmed answer is remembered, so changes still work offline.
  - Otherwise changes are paused, and the page says so. Totals and history
    can still be viewed.
  - A device that is not signed in keeps its corrections locally. They are
    sent once it is signed in and the server carries them.
- **Older clients.** Sonus 1.4 reads only the archive kinds it knows, so it
  never sees corrections. It shows totals without them until it is updated.
- **Catch-up.** Every device reads each kind once, in full, by key, to pick
  up records its cursor has already passed. This covers a device updated
  from a version without corrections, and the pre-1.5 pull-order defect
  (§5.5).

### 5.2 Late listening

- **Resets.** A reset brings its song to zero *at its instant*. The amount
  it removes is worked out whenever totals are read, from the song's plays
  ordered by when they qualified.
  - A play heard before the reset that reaches the device later (from
    another device, or after time offline) stays inside the reset.
  - A play heard after the reset counts.
  - Undo still ends the reset.
- **Revised weeks.** A recorded week can differ from the same week rebuilt
  now, without any correction: listening heard before the close arrived
  afterwards, or a merge happened later. That week is
  `revisedSinceRecorded`.
  - The record is kept as it was.
  - The page says the listening reached Sonus after the week was recorded,
    and offers "Show current view". That view is labelled as rebuilt from
    the record as it is now.
  - A correction keeps its own note and its "corrected view".

### 5.3 Wording

- "Weekly Top 100" names only the weekly-streams charts.
- The Sonus 100 history says "Sonus 100" and "Week ending".
- Homecoming's Bulletin, when it shows the lifetime chart, reads "Lifetime
  streams as of the week of …", and screen readers hear "N lifetime
  streams".
- Homecoming's weekly featured artist is unchanged.

### 5.4 Deletion and analytics

- **Deletion preview.** The preview lists the deleted song's chart
  corrections (along its merge chain, Undo entries included) and the
  recorded Sonus 100 weeks that will be removed. It says those weeks are
  then shown reconstructed, and that other weeks and corrections stay.
- **Analytics.** Song Stats, Pulse, Wrapped, weekly charts and the
  new-release evidence read counted plays (session removals only).
  Adjustments and resets reach only lifetime totals. A test pins this.

### 5.5 Pre-existing defect fixed

- **Cause.** Since the cloud archive was added, `SupabaseCloudArchiveGateway`
  called postgrest's `order()` without `ascending: true`. That call defaults
  to descending order.
- **Effect.** Archive pages came back newest first. Any pull longer than one
  page (200 records) left older records behind: listening, Moments,
  deletions and playlists from other devices. This happens on a new
  device, or after time offline.
- **Fix.** Reads are now oldest first. The one-time catch-up in §5.1
  recovers any records that were skipped.

### 5.6 Remaining

- **Deployment.** Migration 20261208000001 needs separate authorisation.
  Its SQL was verified in a throwaway local container at the final
  regression gate (see the runbook). The app-against-stack staging run is
  still to be done.
- **Concurrent adjustments.** If two devices each remove streams from the
  same song at once, both removals apply; both stay in the history and can
  be undone. Resets are exact.
- **Duplicate Undo.** When two devices undo the same correction, the second
  Undo stays in the cloud and is shown only on the device that made it.
  The outcome is the same on every device.

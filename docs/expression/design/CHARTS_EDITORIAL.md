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
- Home's bulletin shows the lifetime Sonus 100 top 5 instead of a
  weekly-reset week. Its layout is unchanged.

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

- Corrections are portable in backups (all three new tables).
- Corrections are **not sent to the cloud**: the server cannot store a new
  record kind without a migration.
  - Because corrections never delete plays, a play synced from the cloud
    cannot "resurrect" a corrected total. Exclusions match play ids, and
    count deltas are applied on top of whatever plays exist.
  - Other devices on the same account keep their uncorrected totals.
- **Safety gate:** on a signed-in device, Chart Administration says plainly
  that corrections stay on this device and in its backups, and requires that
  to be acknowledged before the first correction.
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
- The Moments archive opens from Settings, as well as from the feed.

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

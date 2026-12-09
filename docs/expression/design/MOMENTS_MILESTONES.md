# Moments milestones (App Update 1.5 Expression, acceptance items 29 to 32)

Status: item 29 implemented and live behind its own write-once start.
Items 30 and 31 **implemented end to end** (closure item 12): wording
APPROVED by the owner on 2026-12-09, recorded from their own write-once
start and told as Sonus Daily stories ("Milestone records" below). Item 32
is covered by tests for every rule, old and new.

Nothing here edits a golden, re-tells a published story, migrates stored
data, changes the local schema or touches the cloud.

## Closure item 11: Top 20 and Top 15 chart milestones (verified, no new rule)

Verified end to end (`test/features/charts/application/services/top_20_top_15_moments_test.dart`,
real replay, service, store, aggregator and desk). What already existed:

| Pathway | Top 20 / Top 15 | Story |
|---|---|---|
| Weekly final (`ChartMomentFinalizedDetector.thresholds`) and live (`ChartMomentLiveDetector.thresholds`) | first entry (`firstThresholdEntry`) and return (`thresholdReturn`) | first entries: `songFirstThreshold` / `songThresholds`, `releaseFirstThreshold` / `releaseThresholds` (approved generic `{zone}` lines, SN-50 Batch 6) |
| All-time first entry (`AllTimeHistoryReplay.thresholdZones`, from the SN-50 activation or the chronicle start) | `thresholdEntry` zone 20 / 15, key `alltime|<chart>|thresholdEntry|<id>|<zone>` | chronicle on: `songChartMove` / `releaseChartMove`, status `TOP 20 ENTRY` / `TOP 15 ENTRY`; SN-50 only: `songFirstThreshold` |
| All-time return (`AllTimeHistoryReplay.chronicleZones`, from the chronicle start) | `thresholdReturn` zone 20 / 15, key `...|thresholdReturn|<id>|<zone>|<playId>` | `songChartMove` / `releaseChartMove`, status `BACK IN TOP 20` / `BACK IN TOP 15` |
| Weekly zone longevity (`ChartMomentLongevityCalculator`) | weeks in the Top 20 / Top 15 | `songWeeksMilestone` (unchanged) |

Real headlines from the test (song and release, today's rules):

- `"North Star" by Ayo Nova climbs 1 place to #20 on the Sonus Hot 100, enters the Top 20 for the first time and reaches a new peak.`
- `"North Star" by Ayo Nova climbs 1 place to #15 on the Sonus Hot 100, enters the Top 15 for the first time and reaches a new peak.`
- `"North Star" by Ayo Nova climbs 4 places to #17 on the Sonus Hot 100, and returns to the Top 20.`
- `"North Star" by Ayo Nova climbs 4 places to #13 on the Sonus Hot 100, returns to the Top 15 and reaches a new peak.`

Pinned by the tests: each first entry once; a return is a return (never
"first"); recording the same plays again mints no event and no story
(stable keys); no zone entry without a start; a weekly release return to
the Top 20 is never a first entry.

Deliberately unchanged:

- `AllTimeHistoryReplay.peakZones` (50, 25, 10, 5, 3, 2): adding 20 or 15
  would change the `zone` (part of the key) of new-peak stories already
  told, re-telling them. A first Top 20 / Top 15 is already told by the
  first entry ("enters the Top 20 for the first time and reaches a new
  peak").
- `ZoneWeeks.zones` (3, 5, 10, 25, 50, 75, 100, 200): weeks in zones on the
  chart entry details sheet, not a Moment; adding rows changes that screen
  (owner question).

## Item 29: song stream milestones 25, 50, then every 50, without end

### Rule

| Qualifying play                         | Song milestones                                   | Publisher (refined rules)          |
|-----------------------------------------|---------------------------------------------------|------------------------------------|
| Before the cadence start, or no start   | 25, 50, 100, 250, 500, 1000, 2500, 5000, 10000 (unchanged) | Sonus Daily (unchanged)  |
| At or after the cadence start           | 25, 50, 100, 150, 200, 250, … every 50, no upper limit     | PulsePop                 |

- The cadence is judged at the instant of the play that reached the total
  (`StreamMilestoneCadence.reaches(total, at)`), so a total reached before
  the start keeps today's list: 150 or 200 reached before the start is
  never told late.
- Under the earlier (non-refined) rules a story's publisher is picked by a
  hash, as before; after the start a song milestone is PulsePop's there
  too. Stories before the start are word for word what they were (tested).
- PulsePop uses its existing approved song milestone lines
  (`song-streams-p1` … `song-streams-p6`; p6 stays excluded with a guest
  credit under the refined catalog). No new wording.
- Dedupe key unchanged: `alltime|songs|streamMilestone|<songId>|<n>`.
  Story time is the qualifying play's `qualifiedAt`.
- Stories are still recorded from the start of last chart week
  (`AllTimeMomentService._storiesFrom`) and never before the D5 deletion
  cutoff. No volume cap, no weekly stories (the weekly
  `ChartMomentMilestoneDetector` is untouched, and `MomentFamily.of` tells
  no weekly stream milestone).
- A milestone below 1,000 that shares its play with another story stays
  supporting text, as today (`MomentStoryPlanner.majorStreamMilestone`).

### Start instant

- `MomentMilestoneCadenceStore` (`readMilestoneCadenceStart` /
  `writeMilestoneCadenceStart`), implemented by
  `SharedPreferencesMomentRulesActivationStore` under
  `charts.moments.milestone_cadence_1_5_from_utc`.
- `MomentRulesActivation.milestoneCadenceFrom()` records it once on the
  first run of a build that carries it (same `_startOnce` path as the
  new-release debut start), never moves it, and retries on a later call
  if it could not be read or saved (no start that run: today's cadence).
- Carried as `ChartMomentRules.milestoneCadenceFromUtc`
  (`withMilestoneCadence`, `opensMilestoneCadence(occurredAt)`).
- Wired in `deviceMomentRulesActivation` on every build: the wording is
  already approved.

### Release and artist milestones

Unchanged (`releaseStreamMilestones`, `artistStreamMilestones`). The brief
asks for song milestones; an open-ended release or artist cadence would add
new totals with their own publisher question, so it is not "trivially
consistent" and is left for the owner to decide.

### Corrections (B7)

Unchanged rule, now tested for the open-ended cadence: a milestone fires
only on a play that brings the total past its highest yet, so a correction
down and back up never re-fires one, and a correction lowering a total
never takes back a milestone already told (stored events are never
deleted; corrections apply from their own instant).

## Item 30: album-edition track milestones and completion

Nothing like it existed (no "every track" or edition-order logic in
Moments). Implemented in the domain:

- `StreamThresholdReaches.of(events, thresholds)`: per song, the play at
  which its total first reached each threshold, counted exactly as the
  Sonus 100 and song milestones count it (corrections at their own
  instant, a reach only on a new highest total). Tested to agree with the
  all-time replay's song milestones, corrections included.
- `EditionMilestoneDetector.detect(editions, reaches, fromUtc)`: for each
  edition separately, its 1st, 2nd, … and final track to reach a
  threshold; the final one `completes` the edition.
  - Thresholds (closure item 12, approved): **25, 50, 100, 150, 200, 250,
    then every 50 without a maximum**
    (`StreamMilestoneCadence.isOpenEndedSongMilestone`, the song cadence
    from its start), no volume cap, every threshold and every track set
    its own fact (nothing collapsed). Reaches come from
    `StreamThresholdReaches.atMilestones`.
  - Track sets (`EditionTrackSet`): the whole edition, and for a
    non-Standard edition (Deluxe, …) of a release that also has a Standard
    edition, its **exclusive** tracks (on it, not on the Standard) with
    their own ordinals and completion. Needs `EditionTrackList.releaseId`
    and `type`; not when the edition shares no track with the Standard
    (the set would repeat the edition).
  - Track sets with fewer than 2 distinct songs are skipped (a one-track
    set's first track is its completion).
  - A song on the Standard and the Deluxe counts once for each, at the
    same play: it is one song with one lifetime total, whichever edition
    it was played from. A song listed twice on one edition counts once
    there. It never counts in the Deluxe-exclusive set.
  - Each edition and track set has its own completion key, so the Deluxe
    completing never re-tells the Standard's.
  - `EditionMilestone.remaining` (tracks still to go) for the wording.
  - Ordinals count the whole history; only milestones at or after
    `fromUtc` are returned.
  - Keys: `alltime|editions|trackMilestone|<editionId>|<threshold>|<ordinal>`
    and `alltime|editions|editionComplete|<editionId>|<threshold>`;
    exclusive set: `alltime|editions|exclusiveTrackMilestone|<editionId>|<threshold>|<ordinal>`
    and `alltime|editions|exclusiveComplete|<editionId>|<threshold>`. The
    ordinal owns its key, so a recount that hands an ordinal to another
    song (an undo of a correction, a merge) can never tell it twice.
  - The final track's ordinal and the completion come from the same play;
    the desk should tell it once, as the completion.

## Item 31: artist fastest-to-threshold records

`ArtistFastestRecordDetector.detect(reaches, artistOf, fromUtc)`:

- Per artist (listening attribution, `ArtistAttributor.artistFor`) and
  threshold (**25, 50, 100, 150, 200, 250, then every 50 without a
  maximum**, closure item 12), the record is the shortest time from a
  song's first qualified play to the play that reached the threshold.
  Eligible songs: those `artistOf` names (null for a blocked song or one
  without an artist).
- A later, faster song replaces the holder. `ArtistFastestRecordDetector.holders`
  keeps every holder in order (the song that set the record, then each
  one that broke it, with the record it broke), so earlier holders and
  their stories are never taken back or re-told.
- Owner decision (2026-12-09), replacing the earlier "first song only
  sets the record": the artist's **first** eligible song to reach a
  threshold establishes the benchmark and **is** a story (FR-d1), told
  beside the song's own milestone from the same play, without waiting for
  another song to beat it. A later, faster song is a new record (FR-d2,
  naming the song it beat). A tie never beats the record.
- Records count the whole history: a song after the start must beat every
  earlier song, told or not.
- Key: `alltime|artists|fastestToStreams|<artistId>|<threshold>|<songId>`
  (a song holds its artist's record for a threshold at most once: the
  benchmark or a later beat, never both). Time is the qualifying play; a
  beat carries the song it beat, the benchmark none.

## Item 32: corrections never fabricate milestone histories

Tests for each rule:

- song milestones: down and back up never re-fires; a lowered total never
  takes one back (replay and service level);
- threshold reaches: a correction never reaches a threshold; a lowered
  total never un-reaches it; brought back up never reaches it again; a
  later correction never moves an earlier reach;
- edition ordinals and completion: never at a correction; lowering a track
  after completion takes nothing back and brings nothing back;
- fastest records: a correction never makes a song faster or a record of
  its own; a lowered total brought back up never breaks a record again; a
  correction before the reach only delays it to the real play.

No stored data is migrated; no production migration.

### Edition names (closure item 12)

`EditionMilestoneNames.of(baseTitle, editions)` (application layer): an
edition reads as the library shows it (`releaseDisplayTitle`); when two
editions of one release would read the same, each adds its label in
parentheses (`editionLabel`): "Midnight Atlas (Standard)" and "Midnight
Atlas (Deluxe)". An edition whose own title already differs ("Midnight
Atlas (Deluxe Edition)") keeps it. `label` gives the word for
"Deluxe-exclusive".

## Milestone records: items 30 and 31 in the app (closure item 12)

Owner decision, 2026-12-09: approve the informative (Sonus Daily) lines
ED-d1, ED-d2, EC-d1, EC-d2, EX-d1, EX-d2, EXC-d1, FR-d1 and FR-d2 and the
four badges; the first song to a threshold sets a benchmark that is told;
every threshold (25, 50, 100, 150, 200, then every 50) is kept; Standard,
Deluxe and Deluxe-exclusive stay apart; historical publication integrity,
real timestamps and stable deduplication are kept.

### Start instant

`MomentRulesActivation.milestoneRecordsFrom()` records its **own**
write-once start in `SharedPreferences`
(`charts.moments.milestone_records_1_5_from_utc`, through
`MomentMilestoneRecordsStore`), the first time a build with the four
families in `MomentHeadlines.approvedFamilies` runs
(`MomentHeadlines.milestoneRecordsApproved`). It is never moved, also not
by a later build; the other starts are untouched. `ChartMomentRules
.milestoneRecordsFromUtc` carries it. Nothing that happened before it is
told, then or later; ordinals and records still count the whole history,
so the first record after the start may be the 7th track or a song that
beat an untold earlier one. Without a start (wording not approved, or the
store unreadable) nothing is recorded.

### Recording and storage (no schema change)

`AllTimeMomentService.record` runs the detectors from max(stories start,
records start) when the records start is set:

- Reaches: `StreamThresholdReaches.atMilestones` over the qualified plays
  and count corrections (corrections never reach a threshold).
- Editions: `getReleaseEditions` and `getSongEditionMemberships`
  (only when the library implements both), for releases kept in the
  all-time album entities (so Singles, `ReleaseChartEligibility`, are left
  out), memberships of non-blocked library songs only. Each edition is
  named by `EditionMilestoneNames`; the exclusive set by its label.
- Artists: `ArtistFastestRecordDetector` with the song's library artist
  (blocked songs and songs without an artist are not eligible; a Single
  is, as an artist's song).

Three new `ChartMomentEventType`s, stored in the existing
`chart_moment_events` columns:

| Fact | Column |
|---|---|
| event type | `editionTrackMilestone` (ordinal, edition or exclusive), `editionComplete` (edition or exclusive completion), `artistFastestToStreams` |
| key and id | the detector's key (above); the kind (edition, exclusive, completion) and the ordinal are read from it |
| N (threshold, no maximum) | `milestone_value` (`threshold` stays null: its CHECK stops at 200) |
| track count of the set | `qualified_stream_count` (edition records) |
| elapsed time to N | `qualified_stream_count`, in seconds (speed records) |
| song | `entity` |
| edition or exclusive set | `related_entity` (id = edition id, title = edition name or the label, album title = release title) |
| song the record beat | `related_entity` (FR-d2; none for the benchmark FR-d1) |
| time | `occurred_at` = the real play that reached N; `source_id` = its play id |

`MilestoneRecordFact.of(event)` reads these back. The final track's play
is stored once, as the completion (no ordinal key), so it is told once. A
second run writes nothing (keys dedupe). Corrections never re-tell.
Known edge: if an edition's track list is edited later, a recount can
place a completion or ordinal at a past play; keys dedupe and nothing
before the start is told, but a new key after the start can appear.

Older builds: Sonus 1.1 and later skip unknown event types
(`ChartMomentEventRowMapper.tryFromRow`). Sonus 1.0 would not, so the
records are **local only**: `SqliteCloudArchiveStore.collect` leaves the
three types out of the `all_time_moment` upload (no cloud migration, no
upload can fail on them). They are therefore not in the cloud backup; a
restore re-records them only from plays after the start.

### Stories

Four families (`MomentFamily.editionMilestone`, `editionComplete`,
`deluxeExtras`, `artistSpeedRecord`), all in `approvedFamilies`, out of the
legacy catalog. `MilestoneRecordStories` splits a play's record events
from its other events before planning, so the song milestone (and any
other story of the play) is told exactly as without them, under the
earlier, refined and chronicle rules; each record is its own mandatory
story (`<item id>#record:<key>`), shown after the play's other stories.
Publisher Sonus Daily; kicker "Streaming milestone"; card format
spotlight (MILESTONE) led by "N STREAMS" with the status badge; category
Milestones (edition families) or Artist records (speed records); visuals
song and artist, or song and song for FR-d2. EC-d1 or EC-d2 is picked
from the story's id (stable), never the same as the previous completion
told.

`{time}`: whole days from 2 days, otherwise whole hours from 2 hours,
otherwise minutes, **rounded up** (so "within" is always true), never "0"
("1 minute"). `{n}` and `{trackCount}` with thousands separators.

### APPROVED wording (2026-12-09)

Status: **APPROVED (2026-12-09)**, in the app as
`MilestoneRecordHeadlines` (`lib/features/charts/presentation/editorial/
milestone_record_stories.dart`); also word for word in
`test/visual_evidence/moments_milestones_render_test.dart`
(`approvedLines`), which checks every example below against the app.

Placeholders: `{work}` song title in quotes; `{artist}`; `{edition}` the
edition's name (`EditionMilestoneNames`: "Locket (Standard)", "Locket
(Deluxe)" when both would read "Locket"); `{release}` the release title;
`{label}` the edition label ("Deluxe"); `{ordinal}` first … tenth in
words, then 11th, 12th, …; `{n}` the threshold with thousands separators
(25, 650, 1,050); `{trackCount}` tracks in the set (edition or exclusive
tracks); `{time}` as above; `{previousWork}` the record it broke.

| Line | Status | When |
|---|---|---|
| ED-d1: `{work} is the first track on {edition} to reach {n} streams.` | APPROVED (2026-12-09) | edition, ordinal 1 |
| ED-d2: `{work} is the {ordinal} track on {edition} to reach {n} streams.` | APPROVED (2026-12-09) | edition, ordinal 2 to the last but one |
| EC-d1: `Every track on {edition} has now reached {n} streams, completed by {work}.` | APPROVED (2026-12-09) | edition completion (one of the two, by story id) |
| EC-d2: `With {work} at {n} streams, all {trackCount} tracks on {edition} have reached the mark.` | APPROVED (2026-12-09) | edition completion (the other) |
| EX-d1: `{work} is the first of the {trackCount} {label}-exclusive tracks from {release} to reach {n} streams.` | APPROVED (2026-12-09) | exclusive set, ordinal 1 |
| EX-d2: `{work} is the {ordinal} {label}-exclusive track from {release} to reach {n} streams.` | APPROVED (2026-12-09) | exclusive set, ordinal 2 to the last but one |
| EXC-d1: `All {trackCount} {label}-exclusive tracks from {release} have now reached {n} streams, completed by {work}.` | APPROVED (2026-12-09) | exclusive set completion |
| FR-d1: `{work} is the fastest {artist} song to reach {n} streams, within {time} of its first play.` | APPROVED (2026-12-09) | the artist's first song to N (benchmark) |
| FR-d2: `{work} reaches {n} streams within {time} of its first play, a new record for {artist}, ahead of {previousWork}.` | APPROVED (2026-12-09) | a later, faster song |

Not adopted (never in the app): ED-d3, ED-p1, ED-p2, ED-p3, EC-p1 (the
"Clean sweep!" line), EC-p2, EX-p1, EXC-p1, FR-p1, FR-p2. PulsePop tells
none of these records.

Badges (approved): `EDITION MILESTONE` (ED-d1, ED-d2), `EDITION COMPLETE`
(EC-d1, EC-d2), `DELUXE EXTRAS` (EX-d1, EX-d2, EXC-d1), `SPEED RECORD`
(FR-d1, FR-d2).

### Filled examples (as the app tells them)

Fixture: "Locket" by Ayo Nova; Standard 11 tracks, Deluxe 15 (adds "Clasp
(Acoustic)", "Open Locket", "Late Bloom", "Silver Thread (Live at the
Harbour Hall)"); "Night Swim" a later single.

| Case | Line | Example |
|---|---|---|
| First Standard track | ED-d1 | "Silver Thread" is the first track on Locket (Standard) to reach 25 streams. |
| Second Standard track | ED-d2 | "Keep It Close" is the second track on Locket (Standard) to reach 25 streams. |
| Last Standard track | EC-d1 | Every track on Locket (Standard) has now reached 25 streams, completed by "The Long Way Home". |
| Standard edition completion | EC-d2 | With "The Long Way Home" at 25 streams, all 11 tracks on Locket (Standard) have reached the mark. |
| Deluxe edition order | ED-d2 | "Small Hours" is the third track on Locket (Deluxe) to reach 50 streams. |
| Deluxe-exclusive tracks | EX-d1 | "Open Locket" is the first of the 4 Deluxe-exclusive tracks from Locket to reach 25 streams. |
| Deluxe-exclusive tracks | EX-d2 | "Late Bloom" is the second Deluxe-exclusive track from Locket to reach 25 streams. |
| Deluxe-exclusive complete | EXC-d1 | All 4 Deluxe-exclusive tracks from Locket have now reached 25 streams, completed by "Clasp (Acoustic)". |
| Deluxe edition completion | EC-d2 | With "Silver Thread (Live at the Harbour Hall)" at 100 streams, all 15 tracks on Locket (Deluxe) have reached the mark. |
| Deluxe edition completion | EC-d1 | Every track on Locket (Deluxe) has now reached 100 streams, completed by "Silver Thread (Live at the Harbour Hall)". |
| First Ayo Nova song to 25 (benchmark) | FR-d1 | "Late Bloom" is the fastest Ayo Nova song to reach 25 streams, within 3 days of its first play. |
| First Ayo Nova song to 100 (benchmark) | FR-d1 | "Photograph in Gold" is the fastest Ayo Nova song to reach 100 streams, within 12 days of its first play. |
| A later song breaks the record | FR-d2 | "Night Swim" reaches 50 streams within 47 hours of its first play, a new record for Ayo Nova, ahead of "Open Locket". |
| Large milestone (no maximum) | ED-d1 | "Silver Thread" is the first track on Locket (Standard) to reach 650 streams. |
| Large milestone (no maximum) | FR-d1 | "Silver Thread" is the fastest Ayo Nova song to reach 1,050 streams, within 40 days of its first play. |

Open for the owner (wording not covered by the approval): the kicker
"Streaming milestone" (reused from song milestones), the "N STREAMS"
badge, the card body texts (reused from song milestones), the categories
above, and `DELUXE EXTRAS` for an exclusive set whose label is not
"Deluxe" (for example "Expanded").

## Evidence

Closure item 12: `moments_milestones_render_test.dart` also renders every
APPROVED example above as the app tells it (real recorded records, the
real desk and the Charts page's Moments feed card, `MomentFeedCard`:
spotlight number, "N STREAMS" and the approved badge), each under an
"APPROVED 2026-12-09" band, on the S26 Ultra at 1x and 2x text. Renders
and boards (`board_s26_1.0x.png`, `board_s26_2.0x.png`):
`C:/dev/sonus/test_runs/2026-12-09-closure-evidence/moments/approved_run2/`
(`approved_run1/` holds the same stories on the older `MomentPostCard`).

`test/visual_evidence/moments_milestones_render_test.dart` renders real
Moments cards from the desk (`--dart-define=SONUS_EVIDENCE_OUT=<folder>`):
before the start (Sonus Daily, 100 and 250 streams, unchanged) and after it
(PulsePop, 150, 200 and 1,050 streams), on the S26 Ultra (384x832) and
360x780 at 1x and 2x text. The "before" cards are rendered with the same
code: stories before the start are proven word for word identical to
stories with no start at all (moment_milestone_cadence_publisher_test).

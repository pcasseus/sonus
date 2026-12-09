# Moments milestones (App Update 1.5 Expression, acceptance items 29 to 32)

Status: item 29 implemented and live behind its own write-once start.
Items 30 and 31 implemented as domain detection with tests; their stories
are not recorded or shown yet, because their wording (below) awaits owner
approval and the story desk integration listed under "What remains" is not
built. Item 32 is covered by tests for every rule, old and new.

Nothing here edits a golden, re-tells a published story, migrates stored
data or touches the cloud.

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
- Decision: the artist's first song to reach a threshold only sets the
  record and is **not** a story (nothing was beaten; it is already told as
  the song's own milestone). A tie never beats the record.
- Records count the whole history: a song after the start must beat every
  earlier song, told or not.
- Key: `alltime|artists|fastestToStreams|<artistId>|<threshold>|<songId>`
  (a song beats its artist's record for a threshold at most once). Time is
  the qualifying play; the record carries the song it beat.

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

## What remains for items 30 and 31 (needs owner approval first)

1. Approve or rewrite the wording below.
2. Record with their **own** write-once start (for example
   `MomentMilestoneRecordsStore`), recorded only once the wording is
   approved, as artist dominance does: using the item 29 start would tell
   records from before approval as soon as it lands.
3. New `ChartMomentEventType`s (`editionTrackMilestone`,
   `editionComplete`, `artistFastestToStreams`; older builds skip unknown
   types via `ChartMomentEventRowMapper.tryFromRow`). Suggested fields:
   entity = the song (album title = edition title), related entity = the
   edition (edition id, display title) or the record it beat. With the
   open-ended thresholds (closure item 12) N can pass 200, so it no longer
   fits `threshold` (CHECK 1 to 200 in `chart_schema.dart`): N belongs in
   `milestoneValue`, as song stream milestones store it, and the ordinal,
   track count and elapsed time need a home of their own (a local schema
   step, or derived from the key and the plays). The previous record's
   time has no column, so the proposed lines do not state it.
4. `AllTimeMomentService`: read editions and memberships
   (`ReleaseEditionQueryRepository`, `SongEditionMembershipQueryRepository`),
   leave out Singles and blocked songs, run the detectors from
   max(stories start, records start), save with the keys above.
5. New families, kept out of `MomentHeadlines._library` (the legacy catalog
   golden iterates it) and out of `approvedFamilies` until approved; the
   planner must keep them from hiding the song milestone story of the same
   play; publisher, kicker, status, category, card format and visuals.
6. Time wording for records: whole days from 2 days, otherwise whole hours
   from 2 hours, otherwise minutes; never "0".

### PROPOSED wording (NOT APPROVED; not in the app)

Status: **PROPOSED, awaiting owner approval** (closure item 12, revised
2026-12-09). Publication of every line below is OFF: the detectors run in
tests only, nothing is recorded or told, and no line is in
`MomentHeadlines`, `RefinedHeadlineCatalog` or `approvedFamilies`. The
lines also live, word for word, in
`test/visual_evidence/moments_milestones_render_test.dart`
(`proposedLines`), which checks every example below.

Changes from the first draft (14 lines): FR-d1, FR-d2 and FR-p2 now say
"within {time} of its first play" (FR-p2 dropped "{time} flat"), because
`{time}` is rounded and "flat" or a bare "in 3 days" could overstate it;
five Deluxe-exclusive lines (EX-*, EXC-*) are new. The other eleven are
unchanged.

Placeholders: `{work}` song title in quotes; `{artist}`, `{artist's}`;
`{edition}` the edition's name (`EditionMilestoneNames`: "Locket
(Standard)", "Locket (Deluxe)" when both would read "Locket"); `{release}`
the release title; `{label}` the edition label ("Deluxe"); `{ordinal}`
first … tenth in words, then 11th, 12th, …; `{n}` the threshold with
thousands separators (25, 650, 1,050); `{count}` tracks there now;
`{trackCount}` tracks in the set (edition or exclusive tracks);
`{remaining}`; `{time}` whole days from 2 days, otherwise whole hours from 2
hours, otherwise minutes, **rounded up** (so "within" is always true),
never "0"; `{previousWork}` the record it broke.

Edition track milestones (Sonus Daily d, PulsePop p):

- ED-d1: `{work} is the first track on {edition} to reach {n} streams.` (ordinal 1)
- ED-d2: `{work} is the {ordinal} track on {edition} to reach {n} streams.`
- ED-d3: `{edition} now has {count} of its {trackCount} tracks at {n} streams, with {work} the latest.`
- ED-p1: `First one there: {work} leads {edition} to {n} streams.` (ordinal 1)
- ED-p2: `Track number {count} at {n} streams: {work} keeps {edition} moving.`
- ED-p3: `{count} down, {remaining} to go: {work} reaches {n} streams on {edition}.`

Edition completion, told once for the final track's play:

- EC-d1: `Every track on {edition} has now reached {n} streams, completed by {work}.`
- EC-d2: `With {work} at {n} streams, all {trackCount} tracks on {edition} have reached the mark.`
- EC-p1: `Clean sweep! Every track on {edition} has now hit {n} streams.`
- EC-p2: `{work} completes the set: all {trackCount} tracks on {edition} are at {n} streams.`

Deluxe-exclusive tracks (new):

- EX-d1: `{work} is the first of the {trackCount} {label}-exclusive tracks from {release} to reach {n} streams.` (ordinal 1)
- EX-d2: `{work} is the {ordinal} {label}-exclusive track from {release} to reach {n} streams.`
- EX-p1: `{count} of {trackCount} {label} extras at {n} streams: {work} is the latest.`
- EXC-d1: `All {trackCount} {label}-exclusive tracks from {release} have now reached {n} streams, completed by {work}.`
- EXC-p1: `Extras complete! {work} brings every {label}-exclusive track from {release} to {n} streams.`

Artist fastest-to-threshold records:

- FR-d1: `{work} is the fastest {artist} song to reach {n} streams, within {time} of its first play.`
- FR-d2: `{work} reaches {n} streams within {time} of its first play, a new record for {artist}, ahead of {previousWork}.`
- FR-p1: `New record! {work} is {artist's} fastest song to {n} streams.`
- FR-p2: `Within {time}: {work} passes {previousWork} as {artist's} quickest song to {n} streams.`

Proposed card badges (also wording): `EDITION MILESTONE`,
`EDITION COMPLETE`, `DELUXE EXTRAS`, `SPEED RECORD`.

### PROPOSED filled examples (NOT APPROVED)

Fixture: "Locket" by Ayo Nova; Standard 11 tracks, Deluxe 15 (adds "Clasp
(Acoustic)", "Open Locket", "Late Bloom", "Silver Thread (Live at the
Harbour Hall)"); "Night Swim" a later single.

| Case | Line | Example |
|---|---|---|
| First Standard track | ED-d1 | "Silver Thread" is the first track on Locket (Standard) to reach 25 streams. |
| First Standard track | ED-p1 | First one there: "Silver Thread" leads Locket (Standard) to 25 streams. |
| Second Standard track | ED-d2 | "Keep It Close" is the second track on Locket (Standard) to reach 25 streams. |
| Second Standard track | ED-d3 | Locket (Standard) now has 2 of its 11 tracks at 25 streams, with "Keep It Close" the latest. |
| Second Standard track | ED-p2 | Track number 2 at 25 streams: "Keep It Close" keeps Locket (Standard) moving. |
| Last Standard track | EC-d1 | Every track on Locket (Standard) has now reached 25 streams, completed by "The Long Way Home". |
| Last Standard track | EC-p2 | "The Long Way Home" completes the set: all 11 tracks on Locket (Standard) are at 25 streams. |
| Standard edition completion | EC-d2 | With "The Long Way Home" at 25 streams, all 11 tracks on Locket (Standard) have reached the mark. |
| Standard edition completion | EC-p1 | Clean sweep! Every track on Locket (Standard) has now hit 25 streams. |
| Deluxe edition order | ED-d2 | "Small Hours" is the third track on Locket (Deluxe) to reach 50 streams. |
| Deluxe edition order | ED-p3 | 3 down, 12 to go: "Small Hours" reaches 50 streams on Locket (Deluxe). |
| Deluxe-exclusive tracks | EX-d1 | "Open Locket" is the first of the 4 Deluxe-exclusive tracks from Locket to reach 25 streams. |
| Deluxe-exclusive tracks | EX-d2 | "Late Bloom" is the second Deluxe-exclusive track from Locket to reach 25 streams. |
| Deluxe-exclusive tracks | EX-p1 | 2 of 4 Deluxe extras at 25 streams: "Late Bloom" is the latest. |
| Deluxe-exclusive complete | EXC-d1 | All 4 Deluxe-exclusive tracks from Locket have now reached 25 streams, completed by "Clasp (Acoustic)". |
| Deluxe-exclusive complete | EXC-p1 | Extras complete! "Clasp (Acoustic)" brings every Deluxe-exclusive track from Locket to 25 streams. |
| Deluxe edition completion | EC-d2 | With "Silver Thread (Live at the Harbour Hall)" at 100 streams, all 15 tracks on Locket (Deluxe) have reached the mark. |
| Deluxe edition completion | EC-d1 | Every track on Locket (Deluxe) has now reached 100 streams, completed by "Silver Thread (Live at the Harbour Hall)". |
| Fastest Ayo Nova song to 25 | FR-d1 | "Late Bloom" is the fastest Ayo Nova song to reach 25 streams, within 3 days of its first play. |
| Fastest Ayo Nova song to 50 | FR-p1 | New record! "Open Locket" is Ayo Nova's fastest song to 50 streams. |
| Fastest Ayo Nova song to 100 | FR-d1 | "Photograph in Gold" is the fastest Ayo Nova song to reach 100 streams, within 12 days of its first play. |
| A later song breaks the record | FR-d2 | "Night Swim" reaches 50 streams within 2 days of its first play, a new record for Ayo Nova, ahead of "Open Locket". |
| A later song breaks the record | FR-p2 | Within 2 days: "Night Swim" passes "Open Locket" as Ayo Nova's quickest song to 50 streams. |
| Large threshold (no maximum) | ED-d1 | "Silver Thread" is the first track on Locket (Standard) to reach 650 streams. |

Notes for the owner: a "fastest" story is only told when a song beats an
earlier one (the first song to a threshold only sets the record, already
told as its own stream milestone); the last track's milestone and the
completion are one play, told once as the completion; the cards in the
evidence reuse the song milestone card (its category chip reads
"STREAMING MILESTONE"), the category and visuals for the new families are
also open.

## Evidence

Closure item 12: `moments_milestones_render_test.dart` also renders every
PROPOSED example above on the real Moments card, each under a "PROPOSED,
NOT APPROVED" band (S26 Ultra 1x and 2x text, 360x780), evidence only.

`test/visual_evidence/moments_milestones_render_test.dart` renders real
Moments cards from the desk (`--dart-define=SONUS_EVIDENCE_OUT=<folder>`):
before the start (Sonus Daily, 100 and 250 streams, unchanged) and after it
(PulsePop, 150, 200 and 1,050 streams), on the S26 Ultra (384x832) and
360x780 at 1x and 2x text. The "before" cards are rendered with the same
code: stories before the start are proven word for word identical to
stories with no start at all (moment_milestone_cadence_publisher_test).

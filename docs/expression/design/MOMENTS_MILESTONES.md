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

### New wording awaiting owner approval (not in the app)

Placeholders: `{work}` song title in quotes, `{artist}`, `{artist's}`,
`{edition}` (edition title, with its type in parentheses when the release
has several editions with the same title, e.g. "Album (Deluxe)"),
`{ordinal}` (first, second, …), `{n}` (25, 50, 100), `{count}`,
`{trackCount}`, `{remaining}`, `{time}`, `{previousWork}`.

Edition track milestones (proposed publisher: Sonus Daily):

- ED-d1: `{work} is the first track on {edition} to reach {n} streams.` (ordinal 1)
- ED-d2: `{work} is the {ordinal} track on {edition} to reach {n} streams.`
- ED-d3: `{edition} now has {count} of its {trackCount} tracks at {n} streams, with {work} the latest.`
- ED-p1: `First one there: {work} leads {edition} to {n} streams.` (ordinal 1)
- ED-p2: `Track number {count} at {n} streams: {work} keeps {edition} moving.`
- ED-p3: `{count} down, {remaining} to go: {work} reaches {n} streams on {edition}.`

Edition completion (proposed publisher: PulsePop):

- EC-d1: `Every track on {edition} has now reached {n} streams, completed by {work}.`
- EC-d2: `With {work} at {n} streams, all {trackCount} tracks on {edition} have reached the mark.`
- EC-p1: `Clean sweep! Every track on {edition} has now hit {n} streams.`
- EC-p2: `{work} completes the set: all {trackCount} tracks on {edition} are at {n} streams.`

Artist fastest-to-threshold records (proposed publisher: PulsePop):

- FR-d1: `{work} is the fastest {artist} song to reach {n} streams, in {time}.`
- FR-d2: `{work} reaches {n} streams in {time}, a new record for {artist}, ahead of {previousWork}.`
- FR-p1: `New record! {work} is {artist's} fastest song to {n} streams.`
- FR-p2: `{time} flat: {work} passes {previousWork} as {artist's} quickest song to {n} streams.`

## Evidence

`test/visual_evidence/moments_milestones_render_test.dart` renders real
Moments cards from the desk (`--dart-define=SONUS_EVIDENCE_OUT=<folder>`):
before the start (Sonus Daily, 100 and 250 streams, unchanged) and after it
(PulsePop, 150, 200 and 1,050 streams), on the S26 Ultra (384x832) and
360x780 at 1x and 2x text. The "before" cards are rendered with the same
code: stories before the start are proven word for word identical to
stories with no start at all (moment_milestone_cadence_publisher_test).

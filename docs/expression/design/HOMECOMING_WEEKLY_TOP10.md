# Homecoming: This Week's Top 10 (EXPR-1.5-ACCEPTANCE item 8)

Owner rule: the **Sonus 100** is the permanent lifetime ranking and never
resets. The Homecoming magazine section that B7 turned into the "Sonus 100
Bulletin" (lifetime totals at each week's close, B7-11 and B7H-5) returns to
a **weekly-streams Top 10**: streams qualified during the chart week,
resetting each week. It is a magazine feature only. There is no new chart
destination, and it makes no Moments. This reverses B7-11 and B7H-5 for
this section only. The Sonus 100 page, Chart Journey and weekly finalization
are unchanged.

Item 9 (Heavy Rotation) was approved as it is. It is untouched.

## 1. Data source

- **Weeks.** Each week runs from Sunday 00:00 local to the next Sunday,
  using the app's existing `ChartWeekResolver`. No new boundary is added.
- **The week in progress** comes from the existing provisional chart,
  `ThisWeekChartService` (the same service Song Stats uses). It builds the
  week in memory from `qualified_plays`, with the same ranking as a
  finalized week:
  - ordered by week streams, then the most recent play, then id;
  - blocked songs left out.

  The week is never stored, so it creates no chart week and no Moment.
- **Home now builds the week itself.** Home builds it through
  `ThisWeekChartService.fromStores(...)`. This new factory only wraps the
  existing constructor. That keeps Homecoming free of a snapshot builder of
  its own. The shared read contract still holds: T4 in
  `shared_read_contract_test.dart` forbids Home from importing
  `chart_snapshot_builder_service.dart`, and Home does not.
- **Last week** is the stored, finalized weekly Songs chart
  (`chart_snapshots` / `chart_entries`), read exactly as stored.
- **Lifetime snapshots are filtered out.** The adapter ignores any snapshot
  with a `sonus100:` id, so a lifetime total can never appear in this
  section.
- **Where the code lives:**
  - `CurrentChartWeekReader` (`application/sources/current_chart_week.dart`)
    reads the week in progress. It also records whether anything qualified
    in the previous week.
  - `RepositoryFinalizedChartWeeksReader.currentWeek` reads it alongside
    the finalized weeks. It replaced `lifetimeBulletin`.
  - `Hot100BulletinAdapter.weeklyTopTen` picks which week to show.
- **Identifiers keep their old names.** These include `Hot100Bulletin`,
  `HomeSectionId.hot100Bulletin` (stored layout key `hot100_bulletin`),
  widget keys and file names.

## 2. Which week is shown (the fallback rule)

Owner decision, EXPR-1.5-ACCEPTANCE-CLOSURE item 7: there is no minimum
number of songs. The earlier five-song rule is withdrawn.

1. **The week in progress, as soon as one song is ranked in it**, with
   exactly the songs it has: one song shows one row, two songs show two,
   and so on up to the Top 10. Its caption is "This week so far · November
   29 – December 5, 2026". It changes as you listen, because Home reloads
   on `listeningRecorded`.
2. **Otherwise (no song ranked this week yet) last week's final chart.**
   This applies when the week ending at this week's Sunday 00:00 is
   finalized. Its caption is "Last week · November 22–28, 2026 · Final" (or
   "· Reconstructed" for an unverified week). Last week's ranking is never
   shown under the "This week so far" label.
3. **Otherwise the empty state:** "Songs you stream this week appear here,
   ranked by their streams."

Only the week immediately before counts as "Last week". An older finalized
week is never shown under that label.

If the week in progress cannot be read, the section falls back to last
week, or to the empty state if last week is not finalized either. When no
current-week source is wired (tests or fixtures), the section shows the
latest finalized week as "Week of … · Final".

## 3. Movement

Movement compares with the previous week's weekly-streams chart:

- **Finalized weeks** show the movement stored with the week.
- **The week in progress** uses the provisional chart's comparison with the
  previous finalized week (`previousFinalRank`). It is shown only when that
  comparison is defined:
  - the previous week is finalized; or
  - the previous week had no qualified streams at all, so there is no chart
    to compare with and "New" or "Re-entry" is true.
- **When the comparison is not defined,** the rows show no movement tag and
  screen readers hear no movement, rather than a wrong "New". This happens
  when the previous week had listening but has not been finalized yet. That
  window lasts from Sunday 00:00 until the Charts load finalizes the week,
  which is usually app start; Home re-reads after that load.

## 4. Copy

| Where | Before | Now |
|---|---|---|
| Title (Home, Edit Home, headings) | Sonus 100 Bulletin | This Week's Top 10 |
| Caption | Lifetime streams as of the week of … · Final | This week so far · … / Last week · … · Final |
| Row figure | N streams (lifetime) | N streams (that week) |
| Screen reader figure | N lifetime streams | N streams this week so far / last week / that week |
| New entry, spoken | new this week | new this week (current week) / new that week (finalized week) |
| Empty | The Sonus 100 appears here once a chart week has closed. | Songs you stream this week appear here, ranked by their streams. |
| Failed | The Sonus 100 Bulletin could not load. | This Week's Top 10 could not load. |
| Link | View Full Sonus 100 → | removed |

All of these strings are new wording and need the owner's approval.

**The link is removed.** "View Full Sonus 100" opened the Sonus 100 page,
which is now the lifetime chart and not this weekly ranking. The weekly
views are no longer offered anywhere (B7), so the link has no truthful
destination. Each row still opens its song's stats, which show the song's
weekly ranks. `HomecomingActions.openFullHot100` and `showHot100Week` stay
in the code, with their own tests, but the section no longer calls them.

## 5. Covers and archived issues

- **The section is never archived.** Home shows only one, current copy of
  it. It is not stored with any magazine issue, so no past issue
  recomputes it.
- **The Sonus Cover Archive** (`magazine_cover_issues`, version 49) stores
  each week's Artist cover. The stored fields are: artist, headline,
  streams, listening time, top song, and one chart rank with its week. The
  table has an immutable UPDATE trigger. It stores no Bulletin rows and no
  side lines or teasers. Nothing in this change reads or writes it.
- **"Last month" covers** in the cover pager are composed live, as before.
  Covers still cite only finalized weekly charts (D1). The week in progress
  is never passed to the covers: `FinalizedChartWeeks.forCovers` is
  unchanged.
- **The cover teaser (B7-10).** The "Inside: …" side line is composed each
  time a cover is shown, from the sections on Home now, and is never
  stored. It used to say "Inside: Hot 100 Bulletin", naming a section Home
  no longer has. It now names the section, **"Inside: This Week's Top 10"**,
  set in four short rows: INSIDE: / THIS / WEEK'S / TOP 10.
  - These rows fit within the side line's 110-unit allowance. "WEEK'S" is
    narrower than "BULLETIN".
  - No archived cover text exists to change, so none was changed.
  - The headline catalogs are unchanged.

## 6. Not changed

- The Sonus 100 page, its week history and its Moments.
- Chart Journey.
- `ChartFinalizationService` and weekly Moments, which stay retired
  (FP-2).
- Heavy Rotation and the cover rules.
- The protected visual baselines.

## 7. Tests

- `test/features/homecoming/application/sources/weekly_top10_source_test.dart`
  covers:
  - the fallback rule, including that an older week is never shown as
    "Last week";
  - the movement rule;
  - lifetime snapshots never being shown;
  - the reader, including a failed read, artwork lookup and that it only
    reads.
  - A SQLite test checks ranking by week streams over lifetime totals, ties
    broken by the most recent play, and the reset on the next Sunday. It
    also checks that no `chart_snapshots`, `chart_entries` or
    `chart_moment_events` rows are written.
  - This file was `lifetime_bulletin_source_test.dart`.
- `continue_and_bulletin_sections_test.dart` and
  `hot100_bulletin_artwork_test.dart` cover the title, captions, weekly
  spoken figures, hidden movement, expansion to 10, no link and no lifetime
  wording.
- `homecoming_controller_test.dart` checks that the week in progress
  follows refreshes and falls back to last week, and that covers still cite
  only finalized weeks.
- `homecoming_shell_integration_test.dart` checks that the shell offers no
  full-chart link and that expanding changes no destination or chart view.
- The teaser tests are in `cover_headline_engine_test.dart` and
  `magazine_cover_view_test.dart`.
- The evidence render is `test/visual_evidence/weekly_top10_render_test.dart`.

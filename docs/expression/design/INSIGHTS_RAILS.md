# Insights artwork rails, Pulse polish and the retired Legacy Home option (App Update 1.5 Expression, acceptance items 15-19)

Authorization: **EXPR-1.5-ACCEPTANCE** items 15, 16, 17 (Insights rails),
19 (Sonus Pulse polish) and 18 (Legacy Home option retired). No schema
change, no migration, no change to recorded history or to the Pulse
statistics model.

Evidence: `C:/dev/sonus/test_runs/2026-12-08-acceptance-evidence/renders/insights_agent/`
(`before/` on the unmodified branch, `after/` with these changes), rendered
by `test/visual_evidence/insights_rails_render_test.dart` from the fixture
month in `test/features/analytics/presentation/support/pulse_rails_fixtures.dart`.

## 1. Insights ranking rails (items 15-17)

| Area | Before | After |
|---|---|---|
| Rows | `_PulseRankingRow`: rank, 44 dp artwork, name, subtitle, value and a share-of-#1 bar behind the row | `PulseRankingRail` (new, `lib/features/analytics/presentation/pulse/pulse_ranking_rails.dart`): a horizontal rail of `PulseRailCard`s inside the same card |
| Top artists | Rotating circle / rounded / square thumbnails; the subtitle was the artist's library totals | 3:4 portrait (crop focus a little above centre, as Home did), fading into the info panel where gradients are allowed; `#n` badge on the artwork; below it the name (2 lines), the selected metric with its unit, the rank movement, and "N songs · M releases" heard in the period |
| Top tracks | Row | Square cover with `#n`; title (2 lines), artist, metric and movement |
| Top albums & EPs | Row | Square cover with `#n`; title, "artist · format", metric and movement, "N songs" heard |
| Metric menu, Top 5/10/25, empty message | Header above the rows | Unchanged (same keys and behaviour). The rail keeps its scroll place on a Top N change and starts at #1 on a metric or period change (`SonusHorizontalRail` identity) |
| Detail | Inline under the opened row | Inline under the rail (the same `PulseItemDetail`: totals, lifetime, comparison, trend, related, Play / Open artist / Open album / Reset colours / Close). The opened card wears a 2 dp ring in the artwork accent (3 dp `textPrimary` in high contrast); the hero's ring highlight of that item is unchanged |
| Status | BLACKLISTED / UNAVAILABLE / HISTORICAL badge | Same badge, under the card's numbers |

Design notes
- The legacy Home rails (`lib/features/home/**`, protected) were the
  reference only; nothing there was edited or extracted. The new widgets
  are public and live with the other Pulse widgets.
- Every card is built (a ranking holds at most 25), in a horizontal
  `SingleChildScrollView` with `IntrinsicHeight`, so the rail is exactly as
  tall as its tallest card: at 2x text the rail grows, nothing is clipped,
  and no height is guessed from the text scale.
- Card widths come from the card's own width: about 2.25 portrait cards
  (128-184 dp) or 2.4 square cards (120-176 dp) per view, so a partial
  next card always shows.
- Cards are opaque (`raisedSurface`) in every mode, outlined in high
  contrast; the portrait fade is drawn only where gradients are allowed
  (never under Low effects, High contrast or Decoration Off). No glow or
  blur anywhere in the rails.
- Semantics: one button per card, `selected`/`expanded` while its detail
  is open, labelled "Rank n, name[, artist], value[, counts][, movement]
  [, status]". Cards are far larger than 48 dp.
- The old row keys (`pulse-row-{kind}-{id}`) stay on the cards, so
  existing flows and tests that open an item still find it.

Counts (no schema change)
- `PulseInsightsService` now gathers, play by play, the distinct songs per
  lead artist, releases (album ids) per lead artist and songs per release
  as sets, passed to `PulsePeriodData` (`songCountOfArtist`,
  `releaseCountOfArtist`, `songCountOfRelease`). Sets mean a song played
  from two editions of one release counts once, and editions are already
  one album id, so nothing is double-counted. Data built without the sets
  (older fixtures) derives the counts from the track-artist and
  track-release maps.
- The counts are **what was heard in the period**, not library totals.
  The artist card no longer shows the library line ("24 songs · 3
  releases") the old row used as its subtitle. Wording "N songs · M
  releases" awaits the owner's approval like other new UI wording.

## 2. Sonus Pulse polish (item 19)

The ring (`PulseHero`, `PulseRingLayout`, `PulseRingPainter`) and its
statistics are unchanged; only presentation was added.

- Selected spoke: its glow now takes the measure's colour (or the open
  item's artwork accent) instead of white, slightly wider and softer, and
  eases in once per selection (`motion.medium`). Drawn only where
  `PulsePalette.allowGlow` (Standard or Expressive decoration, never Low
  effects, High contrast or Decoration Off).
- Selection marker: a small dot just beyond the selected spoke's tip
  (month view); in the year view an arc over the selected day's month just
  outside the ring, with the dot on it, so it is clear which month "Open
  {month}" opens. Plain strokes, so they show in every mode, full strength
  in high contrast.
- Measure switch: the centre total cross-fades (`AnimatedSwitcher`,
  `motion.medium`); the spokes already sweep from what is on screen to the
  new values.
- Accessible drill-down: in the year view, with a day selected, the hero
  offers the custom semantics action "Open {month}" (the on-screen button
  sits under `ExcludeSemantics`, so screen readers could not reach it
  before). The existing summary, readout value, adjust actions and "Show
  as list" are unchanged.
- No looping or flashing animation: every animation runs once and stops.
  Under Reduce motion every duration is zero, so the selection, the glow
  where allowed and the new total are simply there.

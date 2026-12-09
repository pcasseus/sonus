# Insights artwork rails, Pulse polish and the retired Legacy Home option (App Update 1.5 Expression, acceptance items 15-19)

Authorization: **EXPR-1.5-ACCEPTANCE** items 15, 16, 17 (Insights rails),
19 (Sonus Pulse polish) and 18 (Legacy Home option retired). No schema
change, no migration, no change to recorded history or to the Pulse
statistics model.

Evidence: `C:/dev/sonus/test_runs/2026-12-08-acceptance-evidence/renders/insights_agent/`
(`before/` on the unmodified branch, `after/` with these changes), rendered
by `test/visual_evidence/insights_rails_render_test.dart` from the fixture
month in `test/features/analytics/presentation/support/pulse_rails_fixtures.dart`.

## 0. Editorial presentation (EXPR-1.5-REFINEMENT, owner-approved direction 2026-12-09)

Supersedes the card visuals in section 1 (the rankings, metrics, Top
5/10/25, metric menu, detail, keys and semantics there are unchanged).

- Page: no section containers. Headings, spacing and hairline dividers
  (`PulseHairline`) separate the comparison chips, Listening overview, More about,
  Months, Milestones and the three rankings; the overview figures sit on
  the page with a short metric stripe; Milestone rows are divided by
  hairlines. The page's list runs full width (sections keep the gutter)
  so the ranking rails reach the screen's edges with their first tile on
  the gutter.
- Tiles (`PulseRailTile`, replacing `PulseRailCard`): standalone artwork,
  no card. Artists are circular portraits, tracks and releases
  rounded-square covers (`metrics.artworkRadius`); the `#n` badge sits on
  the artwork (soft shadow; outlined in high contrast). Beneath: the
  title (2 lines, 3 from 1.3x, ellipsis; the full title is always in the
  semantics label), the artist / "artist · format" line (1 line, 2 from
  1.3x), the ranked figure with the rank movement, and one supporting line
  with the other measures (listening time with Streams, streams with
  Minutes, both with All plays) and the counts. A number never splits and
  never ends a line apart from its unit (`PulseRailTile.whole`); the
  supporting line never starts with a separator. The semantics label adds
  the newly shown measures.
- Sizes: the artwork is about 2.4 tiles per view, 140-184 dp
  (`PulseRankingRail.artworkSize`), and does not grow with text. At large
  text only the words' column widens (60% of the extra scale,
  `PulseRankingRail.tileWidth`), stopping where at least
  `PulseRankingRail.minPeek` (64 dp) of the next artwork stays on screen
  (centred portraits stop sooner). Placeholder initials do not scale with
  text.
- Selection: the open item's artwork wears the ring (2.5 dp accent; 3 dp
  `textPrimary` in high contrast); its artwork tint shows as a full-width
  wash behind the section (`pulse-section-{kind}`).

## 1. Insights ranking rails (items 15-17)

| Area | Before | After |
|---|---|---|
| Rows | `_PulseRankingRow`: rank, 44 dp artwork, name, subtitle, value and a share-of-#1 bar behind the row | `PulseRankingRail` (new, `lib/features/analytics/presentation/pulse/pulse_ranking_rails.dart`): a horizontal rail of `PulseRailCard`s inside the same card |
| Top artists | Rotating circle / rounded / square thumbnails; the subtitle was the artist's library totals | 3:4 portrait (crop focus a little above centre, as Home did), fading into the info panel where gradients are allowed; `#n` badge on the artwork; below it the name (wrapping in full), the selected metric with its unit, the rank movement, and "N songs · M releases" heard in the period |
| Top tracks | Row | Square cover with `#n`; title and artist (wrapping in full), metric and movement |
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
  next card always shows. Large text widens the cards with the text scale,
  up to 82% of the rail's view (`PulseRankingRail.maxViewShare`), so names
  and "160 streams" wrap at word boundaries instead of breaking inside
  words and a part of the next card still peeks in.
- Large text (EXPR-1.5-ACCEPTANCE-CLOSURE item 8): the first (active)
  card's rank, title, artist (with format), metric, movement and counts are
  shown in full at the full text size: no line has a line limit or an
  ellipsis (they wrap, and the rail grows), no font is shrunk and the text
  scale is never clamped. Artist portraits ease from 3:4 to square between
  1x and 1.6x text (`PulseRankingRail.artworkAspect`), so the words sit
  higher in the card; covers stay square. Tested at 1x, 1.3x and 2x at
  320, 360 and 384 dp (`pulse_ranking_rails_test.dart`).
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

## 3. Legacy Home retired as a choice (item 18)

| Area | Before | After |
|---|---|---|
| Settings › Home | "Home Experience" radio pair (Living Magazine / Legacy Home); Customize footer "Edit Home applies to the Living Magazine." under Legacy Home, with Edit Home disabled | No Home Experience section. The page keeps Customize (Edit Home, always enabled when the magazine's controller is present, plus the caller's extra rows) and the Cover Archive. The Settings landing row still reads "Home · Living Magazine" |
| Failed magazine cover | "Use Legacy Home" button over the placeholder | Removed; the placeholder and its "cover failed" line are unchanged |
| Stored `home.experience = legacy` | Opened Legacy Home | `HomeExperience.resolveStored` maps it (and any unknown value, or a non-string) to the Living Magazine. The preference is **read, never rewritten**: reading Home never writes to the device, nothing can fail mid-write, and an older build would still find what the person chose. A later choice (none is offered now) would overwrite it as before |

What remains, and why
- `lib/features/home/**` (Legacy Home: `HomePage`, `HomeScope`,
  `HomeController`, its data service and models) is protected and
  untouched; its golden baselines pump `HomePage` directly.
- `HomeExperience.legacy`, its storage id and `fromStorageId` stay, so a
  stored value is understood (and safely resolved) rather than unknown.
- `HomeExperienceController.select` still accepts `legacy`, and
  `HomeDestination` / `LegacyHomeScope` still route to and scope Legacy
  Home when code selects it: the shell integration and Legacy Home scope
  tests use this, and it is the in-code rollback. No screen calls it, so in
  normal use Legacy Home's controller is never created and nothing of it is
  read.
- The "settling" frame before the stored choice is read stays, unchanged.
- `HomeExperienceCopy` keeps its Legacy Home lines, unused, beside the
  code they describe. No historical magazine content, cover archive or
  other Homecoming infrastructure was removed.

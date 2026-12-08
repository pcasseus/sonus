# B4: protected reference updates (EXPR-B4-SHELL)

Re-recorded 2026-12-08 on `app-update-1.5`. Approval: EXPR-B4-SHELL (App Update 1.5
Expression, Checkpoint B4: the floating, scroll-aware dock with the mini-player, the slim
header without the destination tab strip, Model B navigation with More, and the one
authorized Library content change, removing the outer featured-stat container, NV-06).

## Review before re-recording

- Every protected scenario was rendered exactly as its baseline test does and compared
  pixel by pixel with the old reference (`test/visual_lab/expression_b4/shell_diff_lab_test.dart`).
  The "before" is the committed reference at `8c85bd1`.
- **Now Playing: unchanged** (8 of 8 identical). Now Playing covers the dock completely,
  so its references were not re-recorded.
- **Roster: the roster itself only moved.** Two independent checks:
  - *Pinned geometry* (`goldens/roster/geometry.json`, 16 scenarios × 11 parts, logical
    pixels): **no part changed size anywhere** (featured frame, portrait, name, the five
    grid tiles checked, SELECT ARTIST). With a song queued at normal text, every part
    moved exactly −52 dp, the height the tab strip took, on all three devices
    (384×832, 412×915, 360×780). The approved S26 picture stays 182 × 186.8 dp and the
    playing roster stays 570 dp on the S26.
  - *Shifted pixels:* the new roster band compared with the old band 52 dp lower. At
    360×780 (density 3, a whole-pixel shift) it is identical to the old roster (largest
    difference 2/255). At density 2.8125 the shift is a fractional pixel, so edges differ
    by anti-aliasing. Beyond that, the only area changed in the playing scenarios is the
    statistics panel, whose outer frame was removed (approved, NV-06).
- **Space adaptations (allowed: "space adaptation, responsive adjustments"), no size
  change:**
  - *No song queued, normal text:* the roster gets 634 dp instead of 640 (the dock's top
    margin and navigation row stand where there was only the system inset). It still
    lays out at 570 dp plus the mini-player allowance, so the featured artwork is
    identical with and without a song; the grid sits 3 dp and SELECT ARTIST 6 dp higher
    than the plain −52 dp shift.
  - *1.3× text (scrolling layout):* the navigation row grows with the text (no cap,
    57 dp instead of 52), so the scrolling viewport is 5 dp shorter (11 dp with no
    song) and SELECT ARTIST sits that much higher. Everything still scrolls into view.
  - Neither is a composition change, and no part of the roster changed size.
- **Home and navigation:** changes are the header (tab strip and Settings button gone),
  content moved up 52 dp, the floating dock, and (navigation) the placeholder page,
  Insights instead of Tracks, since Tracks is now a pushed page. Nothing else.
- After re-recording, the same lab reports 33 of 33 images identical to fresh renders.

## Roster band against the old roster moved up 52 dp

| Scenario | Roster (dp) | >8/255 | >64/255 | Max |
|---|---|---|---|---|
| s26_track | 92.0-662.0 | 7.77% | 0.41% | 117 |
| s26_no_track | 92.0-726.0 | 13.19% | 5.18% | 255 |
| s26_monochrome | 92.0-662.0 | 7.73% | 0.41% | 117 |
| s26_high_contrast | 92.0-662.0 | 2.99% | 0.43% | 194 |
| s26_text_1_3 | 92.0-656.0 | 3.32% | 2.98% | 255 |
| 360x780_track | 92.0-610.0 | 0.00% | 0.00% | 2 |
| 412x915_track | 92.0-745.0 | 6.70% | 0.39% | 117 |

Concentrated in the statistics panel (frame removed) in the playing scenarios; in the
grid and SELECT ARTIST for `s26_no_track` and SELECT ARTIST for `s26_text_1_3` (the space
adaptations above).

## Changed references (25 of 33)

| Reference | Pixels changed | Beyond 8/255 | Max change | Rationale |
|---|---|---|---|---|
| `roster/s26_track.png` | 81.90% | 70.36% | 232 | Header 52dp shorter (tab strip removed); floating dock with the mini-player row and navigation row; frame around the featured statistics removed (NV-06). Roster parts move up 52dp, sizes unchanged (see below) |
| `roster/s26_no_track.png` | 82.79% | 67.76% | 255 | Header 52dp shorter (tab strip removed); floating dock with the mini-player row and navigation row; frame around the featured statistics removed (NV-06). Roster parts move up 52dp, sizes unchanged (see below) |
| `roster/s26_monochrome.png` | 80.91% | 68.95% | 255 | Header 52dp shorter (tab strip removed); floating dock with the mini-player row and navigation row; frame around the featured statistics removed (NV-06). Roster parts move up 52dp, sizes unchanged (see below) |
| `roster/s26_high_contrast.png` | 64.68% | 56.46% | 238 | Header 52dp shorter (tab strip removed); floating dock with the mini-player row and navigation row; frame around the featured statistics removed (NV-06). Roster parts move up 52dp, sizes unchanged (see below) |
| `roster/s26_text_1_3.png` | 82.71% | 69.87% | 237 | Header 52dp shorter (tab strip removed); floating dock with the mini-player row and navigation row; frame around the featured statistics removed (NV-06). Roster parts move up 52dp, sizes unchanged (see below) |
| `roster/360x780_track.png` | 80.90% | 68.00% | 232 | Header 52dp shorter (tab strip removed); floating dock with the mini-player row and navigation row; frame around the featured statistics removed (NV-06). Roster parts move up 52dp, sizes unchanged (see below) |
| `roster/412x915_track.png` | 83.20% | 69.82% | 232 | Header 52dp shorter (tab strip removed); floating dock with the mini-player row and navigation row; frame around the featured statistics removed (NV-06). Roster parts move up 52dp, sizes unchanged (see below) |
| `home/s26_track.png` | 53.77% | 51.04% | 232 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/s26_no_track.png` | 53.27% | 50.36% | 232 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/s26_monochrome.png` | 51.95% | 50.63% | 255 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/s26_high_contrast.png` | 51.91% | 50.65% | 241 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/s26_text_1_3.png` | 50.34% | 47.63% | 232 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/360x780_track.png` | 51.32% | 48.83% | 232 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/412x915_track.png` | 56.93% | 54.13% | 232 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/s26_scrolled_track.png` | 63.85% | 61.61% | 232 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `home/s26_scrolled_no_track.png` | 61.09% | 59.35% | 232 | Header 52dp shorter (tab strip removed), content moves up 52dp; floating dock with the mini-player row and navigation row |
| `navigation/s26_track.png` | 16.48% | 13.89% | 232 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/s26_no_track.png` | 9.42% | 7.12% | 232 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/s26_monochrome.png` | 13.57% | 13.52% | 255 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/s26_high_contrast.png` | 13.52% | 13.51% | 232 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/s26_text_1_3.png` | 17.91% | 15.36% | 232 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/360x780_track.png` | 17.39% | 14.83% | 232 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/412x915_track.png` | 15.02% | 12.73% | 232 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/s26_text_2_0.png` | 21.28% | 18.74% | 232 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |
| `navigation/s26_monochrome_no_track.png` | 7.18% | 7.17% | 255 | Header without the tab strip and Settings (now in More); floating dock with the navigation row; placeholder page Tracks -> Insights (Tracks is now a pushed page) |

Unchanged (8): every `now_playing` reference.

## Geometry records

- `goldens/roster/geometry.json`: −52 dp on y for every part; sizes unchanged; the
  space adaptations above; `miniPlayer` now records the mini-player row inside the dock.
- `goldens/home/geometry.json`: content −52 dp; `miniPlayer` as above.
- `goldens/navigation/geometry.json`: the tab and Settings parts are replaced by the dock
  parts (`dock`, `dockSurface`, `navigationRow`, `homeEntry`, `insightsEntry`,
  `moreEntry`); placement rules now check the dock (the page ends where the dock begins;
  the dock reaches the screen bottom; dock height = margin + mini-player row +
  navigation row + system inset).

## Harness and test updates (assertions kept)

- `support/baseline_app.dart` `openTab`: primary destinations from the dock, the others
  from More. `now_playing_baseline_test.dart` and the navigation suite start from the
  Insights placeholder page instead of Tracks.
- `artist_roster_test.dart`: the dock entry instead of the Library tab; roster top
  92 dp instead of 144 (the header is 52 dp shorter); the roster ends where the dock
  begins and is 570 dp tall (NV-05, added); Playlists from More. Every size, layout and
  invariant assertion is unchanged.
- **Protected manifest:** recorded under EXPR-B4-SHELL.

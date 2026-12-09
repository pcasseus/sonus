# EXPR-1.5-ACCEPTANCE: protected references awaiting named approval

Status: **AWAITING OWNER APPROVAL. Nothing has been re-recorded.** The protected goldens,
pinned geometry and `protected_manifest.json` are unchanged on `expr-1.5-acceptance`, so
the protected suites fail on this branch until the owner approves (or rejects) the
changes below. The brief: "Request named approval before updating protected references."

Proposed approval name: **EXPR-1.5-ACCEPTANCE-SHELL** (navigation C+B, palette) and,
separately, **EXPR-1.5-ACCEPTANCE-NOW-PLAYING** (Now Playing V2, below).


## FINAL: both approvals granted and recorded, 2026-12-09

The owner reviewed `Sonus_1.5_final_visual_review_2dfee93.zip` (in
`C:/dev/sonus/test_runs/2026-12-09-closure-evidence/`) and granted:

| Approval | Scope | Commit |
| --- | --- | --- |
| **EXPR-1.5-ACCEPTANCE-SHELL**, amended for Option A | 25 PNGs (home 9, navigation 9, roster 7) and `navigation/geometry.json` | `58aa3de` |
| **EXPR-1.5-ACCEPTANCE-NOW-PLAYING** (r5) | 8 PNGs and `now_playing/geometry.json` (6 scenes) | `1acaa8d` |
| Manifest | Both approvals named in one history entry | the following commit |

How the records were made and checked:
- **Recorded on screens one at a time.** Each screen was re-recorded on its
  own with `--update-goldens`, never the whole suite.
- **Same app code as the review package.** No `lib/` change between
  `2dfee93` and the re-record.
- **Identical to what was reviewed.** All 33 new PNGs match the package's
  AFTER images pixel for pixel, and both geometry files match it value for
  value.
- **Roster content unchanged.** Only the header band and the dock band
  changed; the content in between is identical. Home and roster geometry
  are unchanged.
- **Checked against fresh renders:**
  - the four baseline files pass without `--update-goldens`;
  - the affected tests the manifest tool lists pass (424);
  - the manifest tool's `check` reports "Protected screens unchanged since
    the manifest."
- **Untouched:** legacy Moments goldens and every other golden.

Logs: `C:/dev/sonus/test_runs/2026-12-09-closure-evidence/rerecord_final/`.

## Option A default and keyboard focus, 2026-12-09 (HEAD `57a6a3c`)

**Option A is now the default** (`sevenSelectedLabel`): seven destinations
in one row, only the current one labelled, with no More. The dock and
mini-player styling is unchanged.

**The dock and mini-player can be reached by keyboard.** The Tab order is:
1. Search and Import;
2. the page;
3. the mini-player;
4. the seven tabs;
5. back to Search.

The focus ring is drawn round the pill only, so it never crosses the
selected label (tested at 320/360/384/412 dp × 1.0/1.3/2.0 text).

**Protected status is unchanged, and nothing is re-recorded:**
- `test/visual_baselines` has 53 failing: home 9, navigation 22 (9 goldens +
  13 geometry), roster 7, now_playing 14, manifest 1.
- The strict lab has 52 failing.
- Logs: `C:/dev/sonus/test_runs/2026-12-09-closure-evidence/protected_status_57a6a3c/`.

**What a re-record under the shell approval would write**, previewed
without `--update-goldens` in `dock_a_final/protected_preview/`, with
`diff_summary.md` and `geometry_diff.md` there:
- **All 25 Home, Navigation and Roster PNGs.** Each carries both:
  - Option A's navigation row, about 44 dp at 1.0x and 59 dp at 2.0x;
  - the already-approved header and mini-player changes (Option C overlay,
    restored tint).
- **Navigation `geometry.json`:**
  - homeEntry and insightsEntry move;
  - moreEntry goes;
  - appMark, appTitle, searchButton, importButton and pages change as in
    the earlier diff.
- **Home and Roster geometry:** unchanged.

## Navigation amendment, 2026-12-09: SHELL approval partly superseded

**Step 1: approval granted.** The owner granted
**EXPR-1.5-ACCEPTANCE-SHELL** for:
- the transparent top overlay (S, Search and Imports);
- the shell visual fixes;
- the restored mini-player tint;
- the neutral navigation row;
- the in-dock More.

**Step 2: re-recorded, not committed.** The Home, Navigation and Roster
goldens were re-recorded at `70e101a`. Before they were committed, the
owner amended the approval:
- **More is removed from the bottom navigation.** All seven destinations
  (Home, Sonus 100, Library, Insights, Tracks, Playlists, Settings) are to
  be directly available in the floating dock.
- **This supersedes the destination-arrangement part** of the SHELL
  approval.
- **The navigation references are not to be re-recorded** until the
  seven-destination design is reviewed.

**Step 3: committed goldens restored.** The re-record was preserved as
evidence, not committed:
`C:/dev/sonus/test_runs/2026-12-09-closure-evidence/shell_rerecord/`
(`README.md`, `goldens_before/`, `goldens_rerecorded_superseded/`).
The committed goldens were restored, and the manifest was never updated.

**Roster composition, verified.** Between the header band and the
mini-player strip, every roster golden pixel is unchanged, and the roster's
geometry is unchanged.

**Still approved in principle:**
- the transparent header;
- the shell colour and visual refinements;
- the artwork-tinted mini-player, with the navigation following the theme.

**Protected checks stay failing until the owner approves the final dock.**
These are the home, navigation and roster goldens, the navigation geometry
and the manifest. They are then re-recorded once, under the amended SHELL
approval.

## Closure update, 2026-12-09 (EXPR-1.5-ACCEPTANCE-CLOSURE)

The owner withheld both approvals until the finished appearance was ready
and asked for further refinement first. **Still nothing re-recorded.** The
request now covers the appearance below. The sections that follow describe
the original request.

**EXPR-1.5-ACCEPTANCE-SHELL** now covers:
- navigation C+B (`50202b0`) and the palette selection (`50fd3a5`);
- the shell fixes from the closure review:
  - at large text only the current destination is labelled;
  - More's row keeps its labels;
  - Home's scrolled status band is solid;
  - pages fade under the overlay instead of a hard cut;
  - the S, Search and Imports share one disc;
- the mini-player's restored per-song tint and accent. This is the owner's
  decision of 2026-12-09: the navigation row stays neutral.

**EXPR-1.5-ACCEPTANCE-NOW-PLAYING** now covers the closure refinement:
- the artwork is the screen;
- the layout depends on the cover's shape;
- no cover is cropped or dissolved;
- the scrim sits below the picture;
- the play button is glass.

**Protected checks failing at `8fcb368`** (53; the diagnostic full suite,
whose log is kept). All 53 still fail at the branch head.

| Suite | Failing checks | Covered by |
| --- | --- | --- |
| home | 9 goldens | shell |
| navigation | 9 goldens and 13 pinned geometry | shell |
| roster | 7 goldens | shell |
| now_playing | 8 goldens and 6 pinned geometry | Now Playing |
| protected_manifest | 1 (shell and Now Playing hashes) | both |

`strict_protected_goldens_test.dart` mirrors the same goldens (52).

**Evidence** is in `C:/dev/sonus/test_runs/2026-12-09-closure-evidence/`:
- shell: `boards_run3/` and `boards_run4_miniplayer/`;
- Now Playing: `boards/01b_r4_photo_shapes_412x915.png` and `02`–`06`.

The inspiration references are described in
`VISUAL_INSPIRATION_LIBRARY.md`.

## How the review was made

- `test/visual_lab/expression_b4/shell_diff_lab_test.dart` (the B4 diff lab, unchanged)
  rendered every protected scenario exactly as its baseline test does, through the code at
  `ee75578`, and compared each with the committed golden ("before").
- Output (not committed): `C:\dev\sonus\test_runs\2026-12-08-acceptance-evidence\protected_diff_lab_ee75578\`
  (`STATS.md`, `REGIONS.md`, `B4_*_before_after.png`, `B4_focus_*.png`). Its `SHIFTED.md`
  table assumes B4's 52 dp move and does not apply here.
- Full protected run at `ee75578`: 60 pass, 39 fail (all listed below).

## What changed, and what did not

| Area | Result |
|---|---|
| Now Playing (8 goldens) | **Identical**, 0 changed pixels. The palette change (item 7) does not move it. |
| Artist Roster (7) | The roster band itself is **unchanged** (the diff is dark over the whole roster). Only the header and the mini-player differ. |
| Home (9), Navigation (9) | Header and mini-player only, as above. |
| Pinned geometry (13 of 15 navigation scenarios) | The first reported move is the waveform S mark: 30x30 dp at top 51 becomes 28x28 dp at top 52 (it moves from the header bar into the transparent top overlay). The checker stops at the first mismatch per scenario; dock entries keep 48 dp targets (asserted in `app_shell_route_dedup_test.dart`). |
| Manifest | Hashes of shell, dock, mini-player, `playback_host.dart` and the shared `sonus_artwork_palette.dart` changed; one dependency list changed (`material_color_utilities` import). |

### The changes themselves

1. **Navigation C+B** (item 4, commits `dc94440`, `50202b0`; decision AR-1). The header
   bar becomes a transparent top overlay with the waveform S, Search and Imports (item 6:
   the official mark, no new logo). Home runs full-bleed under it. More unfolds Tracks,
   Playlists and Settings inline above the dock (no sheet, no page reflow). The roster's
   composition is untouched. Alternatives A, B and C stay selectable (`ShellChrome`) and
   are documented in `NAVIGATION_OPTIONS.md` with boards.
2. **Mini-player palette** (item 7, `50fd3a5`). When an artwork's leading colour is
   near-neutral, the scheme seeds from a distinctive secondary colour instead (cream/tan
   cover with red: red progress and a faint warm wash instead of pale cream). Vivid covers
   are identical; pure greys still take the theme. Board:
   `boards_run2/06b_mini_player_palette_crops.png`.

## Failing protected checks at `ee75578` (39)

- `home_baseline_test.dart`: 360x780_track, 412x915_track, s26_high_contrast,
  s26_monochrome, s26_no_track, s26_scrolled_no_track, s26_scrolled_track, s26_text_1_3,
  s26_track.
- `navigation_baseline_test.dart` goldens: 360x780_track, 412x915_track,
  s26_high_contrast, s26_monochrome, s26_monochrome_no_track, s26_no_track, s26_text_1_3,
  s26_text_2_0, s26_track.
- `navigation_baseline_test.dart` pinned geometry: 360x780 and 384x832 and 412x915,
  track and no-track, text 1.0 and 1.3, plus 384x832_track_text_2.0 (13).
- `roster_baseline_test.dart`: 360x780_track, 412x915_track, s26_high_contrast,
  s26_monochrome, s26_no_track, s26_text_1_3, s26_track.
- `protected_manifest_test.dart`: the manifest records the current protected and shared
  files.

## Now Playing V2 (proposed approval EXPR-1.5-ACCEPTANCE-NOW-PLAYING)

Item 12, commits `c8c2866` and `0358c3c` (design note `NOW_PLAYING_V2.md`). Only the two
files Now Playing owns changed (`sonus_now_playing_view.dart`, `now_playing_page.dart`); no
shared protected file, no engine, queue, seek, qualification or media-session code.

- Artwork environment: an NP-only layer draws the cover's own shape with its edges
  extended, blurred, from behind the status bar, fading without a band into the controls;
  its opacity under text is capped so text keeps 4.5:1 on every theme (tested against
  1,200+ sampled colours).
- Tighter rhythm: cover 313 to 339 dp on the S26 (261 to 305 at 360x780), transport
  10-22 dp lower; play 76 dp and every target 48 dp kept.
- Queue and Lyrics become quiet icon-and-label buttons at the row ends; Lyrics shows only
  when lyrics exist (or reading them failed, so retry stays reachable).
- High Contrast: no layer, opaque ground, bordered cover and buttons (before: a restrained
  blurred bleed). Low Effects / Decoration Off / no artwork: flat theme ground.
- Close chevron, More menu, swipe-down (140 dp / 900 dp/s) and transitions unchanged.

Board: `test_runs/2026-12-08-acceptance-evidence/boards_run3/15_now_playing_v2.png`. Golden
tool diffs: `renders/now_playing_agent/after/golden_failures/`. Full after set:
`renders/now_playing_agent/after/final/` (34 PNGs).

Failing protected checks this adds (all in `now_playing_baseline_test.dart`):
- goldens (8): s26_track (31.3% of pixels), s26_monochrome (35.8%), s26_high_contrast
  (42.8%), s26_text_1_3 (36.8%), 360x780_track (37.0%), 412x915_track (30.6%),
  s26_text_2_0 (57.0%), s26_monochrome_high_contrast (50.3%);
- pinned geometry (6): 384x832, 412x915, 360x780 at text 1.0 and 1.3 (cover, title and
  transport move; Queue and Lyrics move to the row ends);
- manifest hashes of the two owned files; `strict_protected_goldens_test.dart` fails on
  the same 8 goldens.

## If approved

Re-record only the suites above (`flutter test --update-goldens` on the four shell baseline
test files, and `now_playing_baseline_test.dart` only under the Now Playing approval), refresh the manifest with `protected_manifest_tool.dart`, re-run the diff lab to
confirm every protected image matches a fresh render, and record the approval name in the commit and in
`DECISION_REGISTER.md`. Legacy Moments goldens are not involved and are never regenerated.

## If rejected

`ShellChrome.header` restores the previous header and the sheet-based More (still tested),
and the palette change is one commit (`50fd3a5`) that can be reverted on its own.

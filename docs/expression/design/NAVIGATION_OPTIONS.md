# Header and navigation options (EXPR-1.5-FINAL-POLISH, EXPR-1.5-ACCEPTANCE, 2026-12-08)

## Update under EXPR-1.5-ACCEPTANCE: recommendation C+B

The acceptance brief defines Option B as an **expanded dock**: more direct
destinations without a larger footprint. That is not the first-pass B
below (Search and Imports moved into More's sheet), so a real expanded dock
was built (`ShellChrome.expandedDock`).

- **How it works:** More unfolds a second row inside the dock (Search,
  Imports, Tracks, Playlists, Settings), each a 48 dp target.
  - **Labels in the unfolded row (EXPR-1.5-ACCEPTANCE-CLOSURE):** every
    entry shows its icon and its label at every text size, at full size.
    A label that no longer fits its share wraps to a second line; it is
    never shrunk or hidden. C+B's three entries fit on one line at 2× on a
    360 dp screen.
  - **More itself at large text:** once the destination labels no longer
    fit, the open More shows only its chevron. Its name stays in the
    tooltip and for screen readers, and it keeps its 48 dp target, so the
    current destination is the only labelled entry in the dock row.
- **No reflow:** the row rises over the page instead of shrinking it, so
  nothing on the page reflows (`_FloatingTray` in `playback_host.dart`).
- **Closing it:** Back folds it first. Choosing a destination or an entry
  folds it.
- **Reduce motion:** it appears at once.

**Recommendation and default on `expr-1.5-acceptance`:
`ShellChrome.overlayTray`, which is C's top plus B's inline More.**

- **At the top (from C):** Search, Imports and the waveform S, one tap
  away; a full-bleed Home; the Library roster unchanged.
- **More (from B):** unfolds Tracks, Playlists and Settings inline. There
  is no modal sheet, dimming or second surface, which removes the friction
  the owner described.
- **Unchanged:** the dock keeps all five labels, and the dock footprint is
  unchanged until More is tapped.
- **The alternatives stay selectable** through `ShellChrome` for the
  renders: header, A, first-pass B, expanded-dock B, C with the sheet.

Evidence, in `test_runs/2026-12-08-acceptance-evidence/`:

| Board | Shows |
|---|---|
| `boards/01` | Options on S26 Home (first render; B's tray did not open, the bug fixed below) |
| `boards/02` | Library and Low effects |
| `boards_run2/01` | Home, then More, all options (fixed B) |
| `boards_run2/03` | 360×780 at 2× text |
| `boards_run2/04b` | B, C and C+B with the tray rising over the page |
| `boards_run2/05` | C+B: Library, Low effects, High contrast, scrolled, Sonus 100 |

Renders are in `renders/shell_options_run3` (all options) and
`run4`–`run7` (the B and C+B fixes); earlier runs are kept.

**Two fixes found by the renders:**
- `ShellDockController.attach` ignored a republished navigation whose only
  change was the tray, so the tray never opened.
- The tray first shrank the page, which made Home's cover re-flow.

**Still the owner's visual sign-off:** this is a material choice between
alternatives, and it changes protected Navigation, Home and Roster
references.

Branch `expr-1.5-shell-options`, a proposal branch off `app-update-1.5`. It
changes protected files (the shell, the dock and the mini-player), so the
protected references need a named owner approval before they are
re-recorded. Until then this branch is evidence and a ready implementation.

## What the device showed

The 52 dp header is the same colour as the page background, `(23, 25, 29)`
on the S26 Ultra screenshots. The "discoloured strip" is a seam: Home's
magazine cover and the Library roster paint their own lighter surfaces
starting 52 dp below the status bar. On Sonus 100 and Insights, whose pages
use the theme background, no seam is visible.

## The bottom row: can nine destinations fit?

No, not with 48 dp targets. The dock is 16 dp narrower than the screen:

| Screen | Room for 9 entries | Room for 6 | Room for 5 |
|---|---|---|---|
| 360 dp | 38 dp each | 57 dp | 69 dp |
| S26 Ultra (384 dp) | 41 dp each | 61 dp | 74 dp |

Six entries fit their targets, but not their labels. The row already hides
every unselected label when labels do not fit (see Option A's renders).
Tracks, Playlists and Settings therefore stay in More, which now opens
exactly once (FP-1).

## The options

- **A: no header; Search in the dock.** The dock row is Home, Sonus 100,
  Library, Insights, Search and More; More holds Imports, Tracks, Playlists
  and Settings.
- **B: no header; Search and Imports in More.** The dock is unchanged; More
  holds Search, Imports, Tracks, Playlists and Settings.
- **C: transparent top overlay.** There is no strip. The waveform S, Search
  and Imports float over the page, each control on a small circular scrim.
  - The scrims appear only over Home's artwork. In High Contrast they are
    opaque discs with a border.
  - On Home the overlay fades as the page scrolls. It follows Home's
    existing collapse request, so it hides instantly under Reduce motion
    and never while a screen reader navigates.
  - A soft status-bar scrim fades in once content scrolls beneath it.
  - Home's cover runs to the top edge. Its artwork fills the inset, and its
    text starts below it (`MagazineCoverView.topReserve`), so the
    composition below the inset is unchanged.
  - Every other page sits exactly where it sits today, so the Library roster
    composition is untouched. That includes Legacy Home, which is still a
    selectable Home experience: only the Living Magazine draws to the top.
  - Pushed pages keep their own app bar and back control, with no duplicate
    navigation.

All renders are deterministic Flutter renders of the real shell, playback
host, dock, mini-player, Homecoming (with generated cover art) and Library
roster. Sonus 100 and Insights are stand-ins, as in the protected
navigation baselines. Renders are in
`test_runs/2026-12-08-final-polish-evidence/renders/shell_options_run2/`
and the boards in `boards_run2/`; the harness is
`test/visual_evidence/shell_options_render_test.dart`.

| | Current | A | B | C |
|---|---|---|---|---|
| Strip or seam on Home | yes | none (cover under status bar) | none | none: full-bleed cover |
| Seam on Library | 92 dp band | 40 dp status band; roster enlarged | as A | 92 dp band, now holding only the mark and two controls |
| Library roster composition | unchanged | **changed** (taller) | **changed** | unchanged |
| Search | 1 tap | 1 tap (dock) | 2 taps (More) | 1 tap |
| Imports | 1 tap | 2 taps (More) | 2 taps | 1 tap |
| Dock labels at 1x | all | **selected only** | all | all |
| 2x text, 360 dp | fine | icon-only dock | fine | fine |
| Status-bar contrast | header | scrim on scroll | scrim on scroll | scrim on scroll; overlay fades |
| Brand | mark + wordmark | none at top | none at top | waveform S at top |
| Complexity | — | low | low | moderate (overlay, cover top reserve) |

## Decision: Option C

C removes the seam where it is visible, on Home, and makes the cover truly
immersive. It keeps Search and Imports one tap away with full dock labels,
keeps the waveform S visible, and is the only option that leaves the
protected Library roster as it is.

A costs the dock its labels. B hides Search behind More. Both enlarge the
roster, and both leave a status band on the Library anyway.

**Remaining tradeoff.** On the Library a band remains above the roster.
Removing it would mean letting the roster's backdrop extend under the
overlay, a change to the protected roster that needs its own approval.

## Mini-player (item 4)

In the dock the mini-player no longer paints its own artwork-tinted
surface (`atmosphere.surface` at 90%), which made it a separately coloured
card in Tape Deck, Evergreen, Kickflip, Daylight and Dusk.

- **Surface:** it now uses the dock's surface.
- **Controls:** they use the theme's playback colour, readable whatever the
  artwork.
- **Artwork accent:** the artwork shows as a faint wash from the artwork
  side and in the progress line.
- **High Contrast, Low effects and Decoration Off:** no wash, and the
  dock's opaque surface.
- **Elsewhere:** outside the dock, the bar is unchanged.

Before and after for every theme is in
`boards/03_mini_player_themes_before_after.png`.

## Protected references affected

The goldens below change, while every geometry pin and the no-track goldens
still pass:

- **Navigation goldens:** all with-track scenarios (mini-player and dock;
  with C, also the top).
- **Home goldens:** all with-track scenarios (mini-player; the legacy Home
  page is unaffected by C, because the baselines pump it without
  `ShellTopInset`).
- **Roster goldens:** all with-track scenarios (mini-player only; the roster
  itself is unchanged).

The protected manifest's hashes also change. Re-recording needs the owner's
named approval after seeing the new look on the device.

## Logo audit (item 3)

I searched `lib/` and the Android resources for standalone "S" letters
and brand uses.

- **No plain-letter S is drawn as a logo anywhere in the app.**
  - The only `'S'` literals are the weekday initials in Monthly Insights
    and the alphabet index; both are content, not branding.
- **The shell top: waveform S** (`SonusBrandMark`, `SonusBrandConcept.selected`).
  - Option C keeps the mark and drops the "Sonus" wordmark beside it. The
    mark alone still announces "Sonus", once.
  - It takes the theme's accents. In High Contrast it sits on an opaque
    disc with a border, so it keeps its contrast over artwork.
- **About Sonus: waveform S**, unchanged.
- **Playback notification and status bar: waveform S**
  (`ic_stat_sonus.xml`, same geometry), unchanged.
- **Launcher icon:** a separate asset (SN-48L), out of scope.
- **Android launch screen:** the theme background only, no mark. Adding
  one needs a raster export of the mark, which is not an existing asset.
  This is noted as a follow-up, not done.
- **Editorial "SONUS" mastheads** (Homecoming covers, the Folio, Monthly
  Insights, Year in Sonus) are kept. They are the Homecoming editorial
  identity the brief protects.

## Seven destinations, no More (navigation amendment, 2026-12-09)

Owner amendment (AR-13): More is removed and all seven destinations are
direct (Home, Sonus 100, Library, Insights, Tracks, Playlists, Settings).
Search and Imports stay in the top overlay. The dock's approved styling is
kept exactly: background, shape, selected pill, label style, and the
artwork-tinted mini-player above a theme-coloured row. Only the destination
structure changes.

Three candidates, as extra `ShellChrome` variants. The default
(`overlayTray`) is unchanged until the owner approves one.

| Variant | What it does | Verdict |
| --- | --- | --- |
| `sevenSelectedLabel` (A) | One row of seven. Icon first; only the current destination is labelled when not every label fits. The current slot is at least 56 dp and the others at least 48 dp. Below a 344 dp row (320 dp screens) the row scrolls, with an edge fade. | **Recommended.** All seven are on screen from 360 dp up, at today's dock height; no label wraps |
| `sevenScroll` (B) | One row, every label shown, scrolls when it does not fit. | A destination is already off screen on the S26 at 1.0x (More by another name) |
| `sevenTwoTier` (C) | Two rows, every label shown. | Costs 52 dp of page height at 1.0x, 57 dp at 1.3x and 100 dp at 2.0x (the roster's hero leaves the screen at 320 dp, 2.0x), and wraps "Insight/s" |

Shared behaviour:
- Each destination is a shell page, so its state is kept, and swipe reaches
  all seven.
- Back from Tracks, Playlists or Settings returns to the destination it
  was reached from.
- Pushed pages fold the row away.
- Each entry is a tab named "Tab n of 7", with a tooltip and at least a
  48 × 48 dp target.
- Styling proof: the selected-pill crops and the dock fill match today's
  (`boards2/07`, `08`).

**Tests:** `test/features/shell/presentation/pages/app_shell_seven_dock_test.dart`
(60 tests).

**Evidence:** `C:/dev/sonus/test_runs/2026-12-09-closure-evidence/dock7/`
(`REVIEW.md`, `metrics.md`, `boards2/`).

**Known gap, also in today's dock:** pressing Tab from the page does not
reach the dock, because the playback host draws it outside the page's focus
scope. It is not fixed here.

**Once a candidate is approved:**
1. Make it the default.
2. Re-record Navigation (including the pinned geometry that lists More),
   Home, Roster and the Now Playing scenes that show the dock.
3. Refresh the manifest.

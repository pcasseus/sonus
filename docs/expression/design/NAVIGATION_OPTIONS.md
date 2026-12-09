# Header and navigation options (EXPR-1.5-FINAL-POLISH, 2026-12-08)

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

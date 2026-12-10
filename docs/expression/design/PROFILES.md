# Immersive Artist and Album Profiles (App Update 1.5 Expression, B5)

Authorization: **EXPR-B5-PROFILES**. Presentation only: no schema change,
no migration, no change to analytics, artwork records, edition persistence,
track identities, ordering or playback.

## 1. Audit and implementation map

| Area | Before (666d7f3) | B5 |
|---|---|---|
| Artist hero | 4:3 banner fading into the page, circular portrait overlapping it, name beside the portrait, "Your #1 artist" pill and a glass streams plate | Full-bleed 4:3 banner (the Studio crop, unchanged) under the status bar and toolbar, fading into the artwork's atmosphere; a large Display-role name over the fade; no portrait, rank pill or statistics plate |
| Artist without a banner | Atmosphere gradient; portrait in the circle | The portrait fills the hero instead (spec 9.4: the artist stays recognisable); with neither, a typographic hero over the release-artwork atmosphere |
| Artist playback | Shuffle tile and a full-width Play all bar | Removed as bars; a compact pair under the name (a 52 dp filled Play in the artwork's accent, and a Shuffle toggle), same keys, tooltips and behaviour |
| Top Tracks | Accent-bar heading, rows on frosted glass, See All button in the glass | Editorial heading with See All as its trailing link; rows directly on the page, ranked, with hairline dividers |
| Releases | Accent-bar headings with count pills, carousels | Editorial headings with the count as quiet text; carousels kept, covers sized from the page width |
| Collaborations / Collaborators | Frosted glass panels | Directly on the page with hairline dividers; grouping by release kept |
| Album hero | Square framed cover (40% of the height, cropped to square), title, artist, edition pill, summary line, metadata line, edition selector, edition summary line, Play pill and Shuffle tile | Cover at its own shape (square, portrait or wide; aspect clamped 0.66–1.78, decoded at display size) filling about the upper half, with a soft depth shadow, over a clipped bleed of the artwork that runs down into the page; one info area; a compact 56 dp Play and a Shuffle toggle. Screens 560 dp and wider put the cover beside the info |
| Album metadata | Edition pill + "6 tracks • 20 min" + "date • genre" + "Standard · date · 6 tracks" under the selector | Two interpunct lines that wrap between items: `[edition] · tracks · runtime` and `genre · date`; the edition is named in the selector when there is one, never twice; missing values are left out |
| Tracklist | Frosted glass panel with its own "Tracks 6" heading | Rows directly on the page, hairline dividers, numbering and disc headings kept; the count lives in the metadata only |
| Toolbars | Artist: translucent blurred bar with a fading title. Album: pinned bar that fills in and shows the title | Both: a clear toolbar with the back and actions controls on small round scrims, and a soft top scrim for the status bar. No pinned title (spec 11.5) |

Kept unchanged: every menu item and its key (Artist Studio, Library
placement, edit name, header and portrait artwork, reposition, clear,
remove, delete permanently; album artwork, Release Studio, editions, track
menus), section tabs and their scrolling, See All, contributor pages,
loading, error, not-found, empty and unavailable states, the edition
selector's keys and behaviour (PATCH-01), disc grouping (REF-13),
soundtrack credit summaries (C2), the playing indicator, selection mode
and the unavailable-songs notice (BUG-09).

Files: `lib/core/design/widgets/profile/` (shared components),
`artist_profile_page.dart`, `artist_profile_header.dart`,
`artist_profile_section_heading.dart`, `artist_profile_tracks_list.dart`,
`artist_profile_collaborators.dart`, `album_profile_page.dart`. The roster,
Now Playing, the Studios and the shell are not touched.

Evidence: `test/visual_lab/expression_b5/profiles_lab_test.dart` renders 39
cases (artwork kinds and shapes, fallbacks, three phone sizes, 1.3x and
2.0x text, Daylight, Voltage, Sonus Signal, High contrast, Low effects)
before and after, with side-by-side boards. Renders are written outside
the repository (`_internal/expression/08_checkpoint_b5/renders/`); the lab
draws real soft shadows (`debugDisableShadows = false` per case).

## 2. Typography and atmosphere

- Names and titles use the B3 Display role (`displayMedium` for artists,
  `headlineLarge` for releases) through `SonusProfileTitle`: a heading in
  semantics, wrapping by word (`SonusWordFitText`), upper-cased where the
  theme sets display text in capitals, weight clamped to the face's
  catalog range, and scaled text capped at 72 dp so 2x text cannot push
  the page off screen. No new typography system.
- The atmosphere is the existing profile environment
  (`SonusProfileColors`, `SonusProfileBackdrop`) from the hero artwork. The
  album adds `SonusArtworkBleed`, a blurred, tone-mapped copy of the cover
  clipped to the hero and faded out. No bleed under Low effects,
  Decoration Off or where the page is not tinted; High contrast keeps a
  restrained backdrop and solid control discs with a border.
- No per-entity override is stored; no migration.

## 3. Accessibility and motion

- The toolbar has no title; the back and actions controls sit on small
  round scrims (`SonusProfileNavScrim`) with tooltips. Back shows only when
  there is a page to return to.
- `SonusProfileTopScrim` deepens once content scrolls under the toolbar,
  instantly under Reduce motion; where gradients are off it becomes a
  solid page-colour fill.
- Metadata lines are read as one phrase ("6 tracks, 20 min").
- Large text: section actions (See All) move under the subtitle; the
  metadata wraps between items, never inside one.

## 4. Shared components

`lib/core/design/widgets/profile/sonus_immersive_profile.dart`:
`SonusArtworkBleed`, `SonusProfileNavScrim`, `sonusProfileBackButton`,
`SonusProfileTopScrim`, `SonusProfileTitle`, `SonusProfileMetaLine`,
`SonusShapedArtwork`. Test helper: `test/support/profile_meta.dart`.

## 5. Known limitations

- Under High contrast the artist photo ends on a crisp edge instead of
  fading (as before B5).
- A portrait-only artist fills the hero with the portrait framed on its
  upper part; an unusual crop can still lose the face. The saved crop is
  not changed.
- The heading's See All moves under the subtitle above
  `sonusLargeTextScale`, so at 2x text Top Tracks takes one more line.

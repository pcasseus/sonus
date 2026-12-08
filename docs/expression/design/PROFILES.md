# Immersive Artist and Album Profiles (App Update 1.5 Expression, B5)

Authorization: **EXPR-B5-PROFILES**. Presentation only: no schema change,
no migration, no change to analytics, artwork records, edition persistence,
track identities, ordering or playback.

## 1. Audit and implementation map

| Area | Before (666d7f3) | B5 |
|---|---|---|
| Artist hero | 4:3 banner fading into the page, circular portrait overlapping it, name beside the portrait, "Your #1 artist" pill and a glass streams plate | Full-bleed 4:3 banner (the Studio crop, unchanged) under the status bar and toolbar, fading into the artwork's atmosphere; a large Display-role name over the fade; no portrait, rank pill or statistics plate |
| Artist without a banner | Atmosphere gradient; portrait in the circle | The portrait fills the hero instead (spec 9.4: the artist stays recognisable); with neither, a typographic hero over the release-artwork atmosphere |
| Artist playback | Shuffle tile and a full-width Play all bar | Removed as bars; a compact 48 dp Play and Shuffle pair beside the section tabs, same keys and behaviour |
| Top Tracks | Accent-bar heading, rows on frosted glass, See All button in the glass | Editorial heading with See All as its trailing link; rows directly on the page, ranked, with hairline dividers |
| Releases | Accent-bar headings with count pills, carousels | Editorial headings with the count as quiet text; carousels kept, covers sized from the page width |
| Collaborations / Collaborators | Frosted glass panels | Directly on the page with hairline dividers; grouping by release kept |
| Album hero | Square framed cover (40% of the height, cropped to square), title, artist, edition pill, summary line, metadata line, edition selector, edition summary line, Play pill and Shuffle tile | Cover at its own shape (square, portrait or wide) filling about the upper half, over a local bleed of the artwork that runs down into the page; one info area |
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
before and after, with side-by-side boards.

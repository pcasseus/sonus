# Album Profile V2: artwork as environment (App Update 1.5 Expression)

Authorization: **EXPR-1.5-ACCEPTANCE item 11**. This changes presentation
only. There is no schema change and no migration. Edition persistence,
track ordering, Song IDs, metadata authority, artwork records, menus and
playback are unchanged. It builds on the B5 contract in
[PROFILES.md](PROFILES.md). Where the two differ, this document replaces
B5's Album rows. The Artist profile is unchanged.

## 0. Closure refinement (EXPR-1.5-ACCEPTANCE-CLOSURE)

The owner compared V2 with two saved inspiration references (a dark
night-time photograph and a bright seaside photograph, local only, never
in the repository). V2's remaining problems were abrupt switches from the
cover into grey or uniform bands, visible image boundaries, empty space
that weakened the artwork, small low-contrast metadata, a scrolled toolbar
that looked detached, and tracklists that lost the header's atmosphere.
The refinement keeps V2's structure and changes these points.

| Area | V2 (c3b10b1) | Closure |
|---|---|---|
| Square cover | Under the toolbar, 92 dp down on the S26, with the derived layer above it | From the very top of the screen, full width, under the status bar and the toolbar's controls (about 45% of a 412x915 phone). Landscape art keeps its place under the toolbar, with the derived layer above it |
| Page colour | The shared artwork palette's tint, which for a bright or colourless cover is a generic blue or grey | Read from the cover's own lower edge (`AlbumArtworkSample`: the bottom 18%, weighted by how much of it each colour covers, never the most saturated speck). It is toned only as far as the text needs (`AlbumPageTone`): the same amount comes off every channel, so the hue and colour strength stay the cover's own. A near-white edge becomes a near-neutral mid grey; sand becomes a rich brown; a dark edge is kept as it is. The scaffold, the tracklist, menus and sheets, and the scrolled toolbar all use this one colour |
| Transition | A long blurred layer under a page-colour scrim, fading through the tracklist | The cover's lower edge dissolves through the derived layer into the page colour (`AlbumHeroFade`, `AlbumCoverDissolve`) and then stops. The page colour's coverage rises on one eased curve. Under the title it is just enough for every text colour to keep 4.5:1 over this cover's measured lower edge. On a dark edge the title sits in the dissolve, overlapping the cover by up to 28 dp. On a bright edge the title sits up to 52 dp below it, and the dissolve starts up to 40 dp higher, so the change stays soft. Only the last 24 dp of the cover is feathered: embedded cover typography stays visible |
| Toolbar controls | Round grounds of the page colour | Glass: the cover blurred through a translucent disc of the page colour, with a faint rim. The disc keeps its 3:1 minimum. The status-bar shade (near-white tops only) now ends 24 dp below the status bar instead of at the toolbar's lower edge |
| Scrolled toolbar | Frosted page colour at 82% or more, with a hairline | The page colour at 90% or more, frosted, with no line (High contrast keeps its solid 1.5 dp edge). The tracks scroll under the top of the same page |
| Play | A round accent button | A pill named "Play", with the same button, key, tooltip and action. It is filled with the cover's accent where the lower half of the cover has a colour with character (chroma 0.4 or more and at least 0.6% of the area: gold, orange, vivid blue). Otherwise, for skin, stone, sand and greys, it is glass like Shuffle. The accent is toned to 4.5:1 on the page, and the pill's label keeps 4.5:1 on it. Shuffle is a 52 dp glass circle |
| Hero order and type | Title, artist, two metadata lines, editions, Play | Title (12% larger), artist (letter-spaced, semi-bold), editions, Play and Shuffle, then the metadata. The metadata is 15 sp semi-bold and letter-spaced; its first line is in the accent |
| Tracklist | Theme text on the tint | On the same page colour. Where Play is filled with the accent, track titles take the accent too (4.5:1 on the page) |
| Edition selector | A quiet selected segment: accent at 22% over the surface | The same, made fainter where needed so the label keeps 4.5:1 (a light accent from the cover would otherwise wash it out) |

Unchanged:

- High contrast, Low effects and Decoration Off: no tone is applied, and
  the flat theme page and framed cover stay.
- The wide layout and missing artwork.
- Edition switching (keys and behaviour).
- Disc grouping, track rows and menus, Release actions, Studio access,
  playback and every semantics label.
- `sonus_artwork_palette.dart` and the shared profile widgets.

Before the cover has been measured (its first frames), the page shows the
palette's colours, as V2 did. The title sits where a bright edge would put
it, then eases up (220 ms; at once under Reduce motion) once a dark edge
is measured. After that, the measurement is cached per file.

### 0.1 Owner decisions 2 and 3 (closure 2)

Owner decision 2 (bright artwork, adaptive treatment) and decision 3
(track titles, selective accents) replace two rows of the table above.

| Area | Closure | Closure 2 |
|---|---|---|
| Page colour for a very bright cover | Toned down to a mid tone under light text (a near-white edge became a mid grey; sand became brown) | Where the lower edge's relative luminance is 0.45 or more, the page stays light in the edge's own hue (saturation capped at 0.6) under dark ink: an almost-black of the page's hue (HSL lightness 0.09). This holds also in a dark app theme. `AlbumPageTone.resolve` lifts the page by at most 12 equal 1% steps per channel until the secondary text reads. It keeps the light page only if every role keeps 4.5:1: primary, secondary, the accent, text on glass and on rows, and the label on a filled Play. Otherwise it falls back to the closure's mid or dark toning. A near-white stays near-neutral (warm white), pale sand stays sand, pale sky stays pale blue, and bright yellow becomes a calmer straw yellow. There is no universal grey |
| Light page chrome | n/a | The status-bar icons and the toolbar's back and release-actions icons follow the page's text tone (dark on a light page). The glass discs, the scrolled toolbar fill and the status-bar shade use the page colour and ink; a dark icon over a bright top needs no shade. Text without its own colour, and list icons in menus and sheets, take the ink (`_InkedPage`). Menus and sheets float on the page's raised surface |
| Track titles | Took the accent wherever Play was filled with it | Neutral (the page's text colour) by default. Only the playing song's title and bars take the accent: toned in lightness until it keeps 4.5:1 on its highlighted row, falling back to the text colour. Play, the selected edition and the selection states keep the accent |
| Metadata line | The first line in the accent | Neutral (the page's text colour). It is not a meaningful highlight: it was in the accent only because Play was |

High contrast, Low effects and Decoration Off are unchanged (no tone is
applied). In Daylight the text is already dark, so a bright edge is toned
lighter and gives a light page, as before.

## 1. What changed, and why

| Area | B5 (before) | V2 (after) |
|---|---|---|
| Space above the cover | The cover started below the status bar *and* a 56 dp toolbar, then a further 4 dp. Over a radial "light" on the page colour, this left an empty band about 100 dp deep on the S26 (`before_r2/01_locket_standard_s26.png`) | No empty band. The cover, or a layer derived from it, fills the screen from the top edge: behind the status bar and behind the toolbar (`after/01_locket_standard_s26.png`) |
| Cover composition | The cover's own aspect inside a framed, shadowed box sized to about 46% of the height, centred with gutters | Composed by the cover's own shape (section 2): portrait art becomes a poster from the top of the screen; square and landscape art runs edge to edge; the flat appearances, wide screens and missing art stay framed. Never cropped, never stretched (`BoxFit.contain` at the cover's measured aspect) |
| Transition into the page | A clipped bleed of the cover under the hero, then a radial light. Visible edges where the box, the bleed and the light met | One continuous layer derived from the cover: mirrored tiles of it, blurred, around the cover's own rectangle. The cover dissolves into this layer at its lower edge, and a scrim sized to the cover's measured light rises under the title. The layer carries on, fading, into the tracklist. There are no rectangles and no flat-colour divisions (`after/02_locket_deluxe_s26.png`, `after/12_scrolled_mid_s26.png`) |
| Toolbar | Clear and untitled; a top scrim that deepened once scrolled | Clear over the cover, with Back and Release actions on small round grounds sized for 3:1 over this cover's top. A status-bar shade appears only where the cover's top needs one. Once the hero's title has scrolled away, the toolbar fills in (frosted; solid and bordered under High contrast; solid under Low effects) and shows the release's title on one compact line (`after/12_scrolled_mid_s26.png`, `after/13_scrolled_deep_s26.png`) |
| Status bar icons | Light icons always | Follow the page's brightness (`SonusSystemBars.styleFor`), so a light theme gets dark icons |
| Metadata | `[edition] · tracks · runtime`, `genre · date` | Unchanged. The stated release format (Single / EP / Album, from Release Studio) now leads the first line when one is stated: `EP · 11 tracks · 38 min`. It reuses the existing labels; nothing is guessed when no format is stated |
| Pull to refresh | The indicator's offset counted the toolbar twice | Starts at the toolbar's lower edge |

Control placement: Back and Release actions keep their keys, tooltips,
48 dp targets and positions. The round grounds behind them are at least
46% opaque, and denser where the cover's top is bright. They clear once
the toolbar fills in, so the controls never sit on two grounds at once.
The Standard / Deluxe selector, Play and Shuffle stay in the hero under
the metadata. On both test screens they are within the first screen at
1x text (`after/01_locket_standard_360.png`).

## 2. Composition rules (`AlbumCoverLayout`)

The cover's aspect comes from the decoded file (`ResizeImage` at the
widest width the mode can show, rounded up to 64 px). The cover is laid
out at exactly that aspect, so it can never be cropped or stretched.

| Cover | Composition | Placement |
|---|---|---|
| Portrait (aspect < 0.9) | `poster` | Full page width from the top of the screen (behind the status bar and toolbar). At most 70% of the page height; a narrower poster is centred (`after/05_portrait_s26.png`) |
| Square (aspect up to 1.25) | `edgeToEdge` | Full page width from the very top of the screen (closure), under the status bar and the toolbar's glass controls. At most 50% of the page height |
| Landscape (wider than 1.25) | `edgeToEdge` | Full page width, its top tucked 4 dp under the toolbar's lower edge so the art meets the controls, with the derived layer above. At most 50% of the page height (`after/06_landscape_s26.png`) |
| Missing artwork | `framed` | The established placeholder (`album-profile-artwork-fallback`), framed below the toolbar (`after/18_no_artwork_s26.png`) |
| High contrast, Low effects, Decoration Off | `framed` | The cover at its own aspect in a framed box below the toolbar. High contrast adds a 1.5 dp border (`after/14_high_contrast_s26.png`, `after/16_low_effects_s26.png`) |
| Screens 560 dp and wider | `framed` | The cover beside the details, as in B5 (`after/22_wide_landscape_phone.png`) |

Edge-to-edge and poster covers have no frame, rim, radius or shadow: they
are part of the page. After the closure:

- Their bottom 24 dp is feathered into the derived layer.
- A cover that starts under the toolbar has its top 20 dp feathered.
- A cover narrower than the page has its sides feathered over 14 dp. A framed cover keeps B5's soft depth where glow is
allowed.

## 3. The derived layer (`AlbumArtworkExtension`)

The layer is drawn only where gradients are allowed (Decoration Subtle
and up, without High contrast or Low effects). It sits behind the scroll
view and moves with it.

- **Source:** the same file as the cover, decoded at 160 px.
- **Shape:** `_MirroredArtworkPainter` draws the cover at its own
  rectangle, plus mirrored copies around it, out past the screen. This
  extends the art's edges rather than stretching it.
- **Blur:** 24 sigma. The cover itself is drawn sharp, on top.
- **Tone map:** near-identity (`AlbumToneMap.dark` or `.light`, chosen
  from the page's brightness), so the extension matches the cover and
  shows no band.
- **Scrim (closure):** above the details there is no scrim of its own.
  `AlbumCoverDissolve`, drawn over both the cover and the layer, raises
  the page colour from the cover's feathered edge to solid just below
  the title. The layer ends where the dissolve is solid; below that is
  the page colour.
- **Wide layout:** beside the cover, the layer keeps V2's scrim and its
  fade over the tracklist.

### Contrast: at least 4.5:1, measured on this cover

`AlbumArtworkLight` reads the decoded pixels once per file and caches
them: an LRU cache of 48 files. It keeps the four brightest and four
darkest blocks of a 12-column grid, for the whole cover and for its top
30%. `albumScrimAlpha` then finds the lightest scrim, in steps of 1/40,
at which every text colour keeps 4.5:1 over all of those blocks after the
tone map. Icons need 3:1. Before the file has been measured, the scrim
assumes the worst artwork any colour could give.

- A dark cover needs almost no scrim, so its art runs right up to the
  title (`after/04_dark_s26.png`).
- A near-white cover gets a near-solid scrim under the text. It also
  gets a status-bar shade, the page colour taken halfway to black, under
  light icons (`after/03_bright_s26.png`).

These widget tests and lab checks measure real pixels:

- `album_artwork_stage_test.dart`: the worst-case grid and measured
  extremes.
- `album_profile_render_test.dart`: rendered text contrast for cool,
  warm, neutral and near-white covers, at the top and scrolled.

## 4. Appearances

| Setting | Behaviour |
|---|---|
| High contrast | Opaque throughout: no derived layer, no feathering, no blur, no status shade. The cover is framed with a 1.5 dp border. Control grounds are solid and bordered. The collapsed toolbar is solid with a 1.5 dp lower border (`after/14_high_contrast_s26.png`, `after/15_high_contrast_scrolled_s26.png`) |
| Low effects / Decoration Off | Flat page colour, no derived layer, no feathering, no blur. The cover is framed and the collapsed toolbar is solid (`after/16_low_effects_s26.png`, `after/17_low_effects_scrolled_s26.png`) |
| Reduce motion | The toolbar title and fill change at once: no fade or rise |
| 2x text | The hero wraps by word. The toolbar title stays on one line (text scale clamped to 1.6) with an ellipsis. Nothing overflows at 360x780 or on the S26 (`after/10_text2x_360.png`, `after/11_text2x_scrolled_360.png`) |
| Daylight (light theme) | Light tone map, dark status icons, dark text kept at 4.5:1 (`after/20_daylight_s26.png`, `after/21_daylight_bright_s26.png`) |

## 5. Kept unchanged

The following are all unchanged:

- **Hero content:** title (Display role), artist link, edition selector
  keys and behaviour (PATCH-01), Play and Shuffle.
- **Tracklist:** disc grouping (REF-13), track rows and menus, soundtrack
  credit summaries (C2), the playing indicator, selection mode and the
  unavailable-songs notice.
- **Page states:** loading, error and not-found.
- **Menus:** every Release actions menu item.
- **Navigation:** the scroll view's `PageStorageKey`, and the hero's
  disposal when scrolled away.

Switching to Deluxe swaps the cover, its composition, the derived layer
and the tracks together (`after/02_locket_deluxe_s26.png`: 15 tracks, its
own cover).

## 6. Files

- `lib/features/library/presentation/widgets/album_profile/album_artwork_stage.dart`
  (new): the following classes.
  - `AlbumCoverLayout`
  - `AlbumToneMap`
  - `albumScrimAlpha`
  - `AlbumArtworkLight`
  - `AlbumArtworkExtension`
  - `AlbumCoverArt`
  - `AlbumArtworkStage`
- `lib/features/library/presentation/widgets/album_profile/album_page_tone.dart`
  (closure, new): `AlbumArtworkSample` (the lower edge and accent, read
  from the pixels) and `AlbumPageTone` (toned page, text, accent and
  glass colours, applied to the page's `SonusProfileColors`).
  `album_artwork_stage.dart` also gains `AlbumHeroFade` and
  `AlbumCoverDissolve`. `AlbumArtworkLight` gains the cover's lower-edge
  extremes and its sample.
- `lib/features/library/presentation/widgets/album_profile/album_profile_chrome.dart`
  (new): the following classes.
  - `AlbumProfileBackdrop`
  - `AlbumToolbarDisc`
  - `AlbumToolbarTitle`
  - `AlbumToolbarFill`
  - `AlbumStatusProtection`
- `lib/features/library/presentation/pages/album_profile_page.dart`:
  - the stage, toolbar and hero
  - the release-format read
- Protected shared files, used but not edited:
  - `sonus_immersive_profile.dart`: `SonusProfileTitle`,
    `SonusProfileMetaLine`
  - `sonus_artwork_environment.dart`: `toneMapWith`
  - `sonus_system_bars.dart`

## 7. Tests

New:

- `test/features/library/presentation/widgets/album_profile/album_artwork_stage_test.dart`:
  - every composition keeps the cover's aspect within the page
  - poster, edge-to-edge and framed placement
  - the scrim keeps 4.5:1 over the worst case and over measured extremes
  - the light extremes
- `test/features/library/presentation/pages/album_profile_v2_test.dart`,
  with real generated files on the S26:
  - the layer runs under the status bar
  - square, portrait, landscape and very tall covers are never cropped
  - the fallback
  - Deluxe switches the cover, its shape and the 15 tracks
  - Back and Release actions are reachable and at least 48 dp, at rest
    and scrolled
  - the toolbar title appears only once the title's middle has passed
    under the toolbar
  - High contrast and Low effects variants
  - 2x text at 360x780 without overflow
  - a near-white cover gets a status shade
  - the release format leads the metadata

B5 tests updated to the new behaviour (the brief explicitly changes it):

- `album_profile_design_test.dart`:
  - "a clear, untitled toolbar" becomes "an edge-to-edge cover under the
    controls; the toolbar fills in and names the release"
  - "toolbar scrim changes at once" becomes "the toolbar fills in and
    names the release at once"
  - "the page's light shows behind the hero" becomes "the artwork, not
    light pools, carries the page; the toolbar frosts once scrolled"
  - "the cover carries a soft depth" becomes "an edge-to-edge cover has
    no frame; a framed cover keeps its depth"
  - "the artwork bleeds into the page" becomes "the hero sits on the
    artwork stage"
  - the flat-mode test also asserts that there is no derived layer
- `test/visual_lab/album_profile_render_test.dart`:
  - environment keys become the derived layer
  - the cover may tuck 4 dp under the toolbar
  - the collapsed toolbar fills in and names the release on one line
  - the clear-then-frosted toolbar
  - the High contrast / Low effects / Bold text expectations
  - the contrast measurements are unchanged and pass

Closure tests:

- `album_page_tone_test.dart` (new) checks the following:
  - the lower edge is chosen by population;
  - the accent comes from the lower half, and colourless halves have none;
  - every text colour keeps 4.5:1 on the toned page for 8 edges x 4
    accents, in dark and light themes;
  - a dark edge is kept, sand stays its hue, and near-white stays
    neutral;
  - the dissolve covers what the text needs, without steps.
- `album_profile_v2_test.dart` checks the following:
  - a square cover starts at the top;
  - the page takes the brown of a cover's lower edge;
  - the metadata and Play take its gold at 4.5:1;
  - the scrolled toolbar is that colour, with no line;
  - Low effects stays flat.
- `album_profile_render_test.dart` measures rendered text contrast on
  photo-like bright and dark covers, at rest and scrolled, at 412x915.
- Tests updated to the new behaviour:
  - the square-cover position (stage, design, render and v2 tests);
  - the glass controls (a `BackdropFilter` on each control at rest; the
    bar's own frost only once scrolled).

## 8. Evidence

Closure evidence (412x915, 40 dp status bar), rendered with
`--name closure_` and `SONUS_EVIDENCE_OUT`, is in
`C:/dev/sonus/test_runs/2026-12-09-closure-evidence/album/`:

- `before/`: V2 at c3b10b1.
- `after/`: the refinement.
- `iter1/`…`iter7/`: the design iterations.
- `boards/`: comparison boards, with the owner's two references as a
  column.

The photo-like covers are generated from noise and shapes in
`test/visual_lab/album_profile_v2/photo_covers.dart`.

V2 evidence:

All evidence is in
`C:/dev/sonus/test_runs/2026-12-08-acceptance-evidence/renders/album_v2_agent/`.
It was rendered by
`test/visual_lab/album_profile_v2/album_profile_v2_lab_test.dart`, with
synthetic artwork only.

- `before/`: B5 at the branch base. Its `02_locket_deluxe_*` files show
  Standard, because the first lab's Deluxe tap missed.
- `before_r2/`: B5 re-rendered with the corrected lab, so Deluxe is
  selected.
- `after/`: V2.
- `after/compare/`: before (`before_r2`) and after, side by side, for
  every case.
- `iter1/`…`iter9/`: the design iterations.

Every case is rendered on the S26 (384x832, `_s26`) and at 360x780
(`_360`):

| File | Shows |
|---|---|
| `01_locket_standard` | A locket-like album, Standard edition: 11 tracks, a rose cover with a gold heart locket |
| `02_locket_deluxe` | The same album after selecting Deluxe: 15 tracks, a different navy cover with stars |
| `03_bright` | A near-white cover |
| `04_dark` | A near-black cover |
| `05_portrait` | A 2:3 portrait cover, shown as a poster |
| `06_landscape` | A 16:9 landscape cover, edge to edge |
| `07_single` | A one-track single |
| `08_multidisc` | A three-disc, 30-track anthology at the top |
| `09_multidisc_scrolled` | The anthology scrolled to its disc headings, with the compact toolbar title |
| `10_text2x` | 2x text at the top |
| `11_text2x_scrolled` | 2x text, scrolled |
| `12_scrolled_mid` | Scrolled 320 dp: the cover leaving, and the layer carried into the tracks |
| `13_scrolled_deep` | Scrolled 760 dp: the frosted toolbar with the title |
| `14_high_contrast` | High contrast at the top |
| `15_high_contrast_scrolled` | High contrast, scrolled |
| `16_low_effects` | Low effects at the top |
| `17_low_effects_scrolled` | Low effects, scrolled |
| `18_no_artwork` | The fallback |
| `19_tall_lab` | A tall lab cover |

S26-only cases:

- `20_daylight_s26`: the light theme.
- `21_daylight_bright_s26`: a bright cover in the light theme.
- `22_wide_landscape_phone`: 800x400, the wide layout.

### Closure 2 evidence

`closure2_*` cases in `album_profile_v2_lab_test.dart` (412x915, run with
`--name closure2_`) cover a bright photo, near-white, pale sand, pale sky,
bright yellow, the dark photo (regression), the playing song on a dark and
on a light page, a light page scrolled (toolbar), 2x text (top and
scrolled), High contrast, Daylight, and the release actions and a song
menu open on a light page. Renders and boards (Reference(s) | Current
(8fcb368) | Revised) are under
`test_runs/2026-12-09-closure-evidence/album/run_closure2/`, outside the
repository.

## 9. For the owner

- **Wording:** the release format (Single / EP / Album) now appears in the
  Album metadata when Release Studio has a stated one. It uses the
  existing `ReleaseFormat.label` strings.
- **Light pools:** removed on the Album page only. The Artist page keeps
  B5's.
- **Status shade:** a near-white cover's top gets a dark status-bar
  shade, so the system icons keep 3:1. This is a deliberate trade-off;
  the alternative is dark icons, which would flip with every cover.
- **Closure wording:** the Play pill shows the word "Play" on screen.
  It is the button's existing tooltip and spoken label, now visible.
  This needs owner wording approval.
- **Closure trade-offs:**
  - A bright lower edge in a dark theme becomes a mid tone of its own hue
    under light text. Making the page light with dark text would flip the
    theme per cover.
  - The cover's last 24 dp is feathered, and on a bright lower edge the
    page colour starts up to 64 dp above the bottom. Embedded typography
    in that strip is softened, not removed.

## 10. Known limitations

- **Measurement timing:** before a cover's light has been measured (its
  first frame), the scrim assumes the worst artwork. A dark cover can
  therefore lighten slightly once measured. After that, the result is
  cached.
- **First view (closure):** on the first view of a cover, the page turns
  from the palette's colour to the lower edge's colour once the cover is
  measured. On a dark edge, the title also eases up into the dissolve.
- **Light page threshold (closure 2):** the light page begins at a lower
  edge of relative luminance 0.45. A cover just below it (a bright but
  mid-grey edge, such as the bright photo's concrete) keeps the toned mid
  page, so two similar covers either side of it look different.
- **Playing row on a light page:** the highlight is the accent at 22% over
  the page, as on dark pages; with a deep accent on sand it reads as a
  muted grey-blue band.
- **Short releases:** a release too short to scroll its title's middle
  under the toolbar keeps its hero title and never shows a toolbar title.
  This is deliberate.

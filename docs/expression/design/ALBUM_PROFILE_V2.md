# Album Profile V2: artwork as environment (App Update 1.5 Expression)

Authorization: **EXPR-1.5-ACCEPTANCE item 11**. This changes presentation
only. There is no schema change and no migration. Edition persistence,
track ordering, Song IDs, metadata authority, artwork records, menus and
playback are unchanged. It builds on the B5 contract in
[PROFILES.md](PROFILES.md). Where the two differ, this document replaces
B5's Album rows. The Artist profile is unchanged.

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
| Square and landscape | `edgeToEdge` | Full page width, its top tucked 4 dp under the toolbar's lower edge so the art meets the controls. At most 50% of the page height (`after/06_landscape_s26.png`) |
| Missing artwork | `framed` | The established placeholder (`album-profile-artwork-fallback`), framed below the toolbar (`after/18_no_artwork_s26.png`) |
| High contrast, Low effects, Decoration Off | `framed` | The cover at its own aspect in a framed box below the toolbar. High contrast adds a 1.5 dp border (`after/14_high_contrast_s26.png`, `after/16_low_effects_s26.png`) |
| Screens 560 dp and wider | `framed` | The cover beside the details, as in B5 (`after/22_wide_landscape_phone.png`) |

Edge-to-edge and poster covers have no frame, rim, radius or shadow: they
are part of the page. Their top 14 dp and bottom 32 dp are feathered into
the derived layer. A framed cover keeps B5's soft depth where glow is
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
- **Scrim:** a page-colour scrim. It is clear down to the cover's
  feathered lower edge, then rises over 58 dp to the strength the text
  needs before the title.
- **Fade:** the layer fades out over the tracklist, from 40% of a screen
  below the cover to more than a screen below it.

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

## 8. Evidence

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

## 9. For the owner

- **Wording:** the release format (Single / EP / Album) now appears in the
  Album metadata when Release Studio has a stated one. It uses the
  existing `ReleaseFormat.label` strings.
- **Light pools:** removed on the Album page only. The Artist page keeps
  B5's.
- **Status shade:** a near-white cover's top gets a dark status-bar
  shade, so the system icons keep 3:1. This is a deliberate trade-off;
  the alternative is dark icons, which would flip with every cover.

## 10. Known limitations

- **Measurement timing:** before a cover's light has been measured (its
  first frame), the scrim assumes the worst artwork. A dark cover can
  therefore lighten slightly once measured. After that, the result is
  cached.
- **Short releases:** a release too short to scroll its title's middle
  under the toolbar keeps its hero title and never shows a toolbar title.
  This is deliberate.

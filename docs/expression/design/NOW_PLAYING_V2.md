# Now Playing V2 (App Update 1.5 Expression, acceptance item 12)

Owner's direction from the S26 Ultra acceptance review: immersive artwork
that fades into the controls; compact Queue and Lyrics; keep the close
control, swipe-down to close and the expand/collapse behaviour; no badge
unless metadata supports it. Presentation only: **no change** to the audio
engine, queue logic, seek behaviour, stream qualification or the media
session. Builds on the B6 contract in `PLAYER_STUDIOS.md` (section 2).

Files: `lib/core/design/widgets/playback/sonus_now_playing_view.dart`
(layout, artwork environment, compact actions) and
`lib/features/player/presentation/pages/now_playing_page.dart` (Lyrics
availability). `sonus_playback_controls.dart` and
`sonus_playback_progress.dart` are unchanged. No shared protected file
was edited (`sonus_immersive_profile.dart`, `sonus_artwork_environment.dart`,
`sonus_profile_effects.dart`, `sonus_artwork_palette.dart`, the shell, the
playback host and the mini-player are only used, as before).

## 1. Artwork as the environment

B6 drew `SonusArtworkBleed` (the cover stretched over the top 74% of the
screen, blurred, faded) behind a framed cover. Because the stretched copy
was much larger than the cover, its features sat in other places (a bright
moon glowed beside the cover), and its fade ended at a fixed share of the
screen regardless of where the controls were.

V2 draws `NowPlayingEnvironment`, local to Now Playing:

- **Aligned to the cover.** The cover (decoded at 96 px) is drawn exactly
  where the layout's cover sits, at its own shape (aspect 0.66 to 1.78,
  at the foot of its square slot, as `SonusShapedArtwork` places it), and
  its **edge pixels are extended outward** (clamped tiling), then blurred
  (sigma 26) and tone-mapped. So the colour around the cover is the colour
  at its edge: the cover sits inside its own extension with no seam, and
  no feature of the picture is repeated or misplaced. Never cropped or
  distorted: the cover itself is unchanged.
- **Behind the status bar, across the screen.** The layer starts at the
  screen's top edge and spans its width; a light status-bar scrim
  (`sonus-now-playing-top-scrim`, black 28% to clear) keeps system icons
  legible over bright covers. Close and More keep their round scrims.
- **Fades into the controls, without an edge.** Opaque down to a third of
  the cover, then eased (smoothstep, 8 stops) to a text-safe opacity
  exactly where the title begins, then eased to nothing over half the
  details' height (96 to 200 dp), i.e. into the progress and transport.
  The mask is drawn past the layer's bounds so no partly covered edge row
  escapes it (an early render showed a hairline there).
- **Adaptive scrim (contrast).** Where text sits over the layer its
  opacity is capped by `NowPlayingEnvironmentContrast.safeOpacity`: the
  highest opacity at which title, artist, album and times
  (`textPrimary`, `textSecondary`, and the accent when the artist is a
  link) keep **at least 4.5:1** against the layer blended over the
  atmosphere ground, for **any** cover. "Any cover" is bounded exactly:
  the tone map is affine, so the brightest colour the blurred layer can
  show is no brighter than the brightest mapped corner of the colour
  cube, and the darkest is the per-channel minimum. Measured caps: 0.32 to
  0.50 across the 14 themes. Over the cover's own region nothing but the
  toolbar (on scrims) sits, so the layer is opaque there.
- **Scrolls with the content.** At large text, where the page scrolls, the
  layer is painted as part of the scrolling column (a child of the
  layout's render object, reaching past it to the screen edges), so the
  contrast cap stays under the title as it moves. The fade under the app
  bar now eases in with the scroll offset, so at rest the layer behind the
  status bar is whole.
- **Wide layout (landscape, tablets).** Same layer, fading horizontally
  from the cover to the cap at the details column. The details now scroll
  the full height of the screen instead of being cut off at an edge in
  the middle of a landscape phone (pre-existing defect, visible in the
  before renders).
- **Cost.** Decoded once at 96 px per cover; painted in its own
  `RepaintBoundary`, so playback ticks repaint only the progress. The
  previous cover's layer stays until the next is decoded (no flash).

### Accessibility settings

| Setting | Environment | Blur | Ground | Cover | Queue / Lyrics |
|---|---|---|---|---|---|
| Default (Standard, Expressive, Subtle) | Drawn | Yes | Artwork atmosphere gradient | Soft depth shadow | Quiet text buttons |
| High contrast | **None** (B6 drew a restrained blurred bleed) | No | Theme, opaque | Bordered | Opaque surface, bordered |
| Low effects | None | No | Theme, flat | No shadow | Quiet |
| Decoration Off | None | No | Theme, flat | No shadow | Quiet |
| No artwork | None | No | Theme | Music-note placeholder | Quiet |

Reduce motion: unchanged (collapse and open already honour it; the
environment has no motion).

## 2. Vertical rhythm

| Gap | B6 | V2 |
|---|---|---|
| Top (under the app bar) | 12 | 8 |
| Cover to title | 24 | 20 |
| Title to artist | 6 | 4 |
| Album to progress | 18 | 8 (the bar's 48 dp target already holds air) |
| Progress to transport | 12 | 8 |
| Transport to Queue/Lyrics | 18 | 6 |
| Bottom | 24 | 16 |

Room left over on tall screens is now shared above the cover and below
the controls (half each) instead of collecting under the controls. The
transport row is unchanged (76 dp play button, 48 dp targets) and stays
the anchor; the cover's square slot keeps the transport in the same place
from song to song whatever the cover's shape.

Result (protected geometry scenarios, `after/final/protected/geometry.json`
in the evidence folder): cover 313 to 339 dp on the S26 Ultra, 261 to
305 dp on 360x780, 372 dp (unchanged, capped) on 412x915 with the cover
30 dp lower; the transport moves 10 to 22 dp down, nearer the thumb.

## 3. Compact Queue and Lyrics

- Icon (20 dp) and label, secondary text colour, **no fill**, 48 dp tall
  (`_CompactAction`). Lyrics sits under shuffle, Queue under repeat, so
  they read as secondary to the transport; the label stays visible (and
  is the screen-reader name), so no tooltip is needed.
- High contrast: opaque surface fill with a border.
- **Lyrics only when the song has lyrics.** The page reads the existing
  `LyricsController` state: shown when `LyricsState.hasLyrics` (plain or
  synced lines), or when reading lyrics failed (so the Lyrics screen's
  retry stays reachable); hidden while loading and when there are none.
  Without a lyrics controller (tests, harnesses) availability is unknown
  and Lyrics stays, as before. Queue never moves.
- Lyrics added while a song plays appear on the next song or reopen of
  the lyrics controller (the controller reloads on song change, as
  before).

## 4. Badges

Audit: Now Playing shows no badge, chip or label beyond metadata. Every
string is backed by data: title, artist (with credits), album, elapsed
and remaining time. B6 already decided against a quality badge (Sonus has
no verified lossless or hi-res information); nothing was removed in V2
and none was added. A test pins this (no Badge or Chip, no
Hi-Res/Lossless/FLAC/HQ/Dolby/Atmos/kbps text).

## 5. Kept

Every key (`now-playing-*`, including `-artwork`, `-queue`, `-lyrics`),
the Close chevron and More menu (End session), swipe-down collapse
(140 dp / 900 dp/s, scroll-first at large text, system gesture area left
alone, reduced motion), the rise from the mini-player, seeking, the
controls and their disabled states, coordinator calls, the media session.

## 6. Tests

- `test/core/design/sonus_playback_components_test.dart`: environment
  geometry (behind the status bar, full width, cap exactly at the title,
  cover in its slot, runs past the title); none under High contrast, Low
  effects, Decoration Off or without artwork (no `ImageFiltered` or
  `BackdropFilter` either); High contrast borders; compact actions 48 dp
  with no fill; Lyrics hidden with Queue in place.
- `test/core/design/now_playing_environment_contrast_test.dart`: for all
  14 themes, 1,200+ sampled cover colours and blends keep 4.5:1 at the
  cap, and the cap is tight (+0.02 fails).
- `test/features/player/presentation/pages/now_playing_v2_test.dart`:
  Lyrics availability on the real page (with, without, empty lyrics),
  Queue and Lyrics semantics, no badge without metadata, 2x text on the
  S26 Ultra and 360x780 with every control reachable and at least 48 dp.
- `now_playing_immersive_test.dart`: the scroll-first collapse test now
  uses 320x400 (V2 fits 320x480 without scrolling); its assertions are
  unchanged.

## 7. Protected references (needs the owner's named approval)

The `now_playing` owned files `sonus_now_playing_view.dart` and
`now_playing_page.dart` changed, so the 8 Now Playing goldens and the 6
geometry scenarios no longer match. They were **not** re-recorded and the
manifest was **not** updated. Renders of every protected scenario, old
and new, and the golden tool's diff images are in the evidence folder
(`before/protected`, `after/final/protected`, `after/golden_failures`).

## Evidence

`test/visual_evidence/now_playing_v2_render_test.dart` (writes only with
`--dart-define=SONUS_EVIDENCE_OUT=<folder>`): S26 Ultra and 360x780;
bright, dark, neutral, portrait, landscape-shaped and default covers; 1x
and 2x text; High contrast, Low effects, Decoration Off; with and
without lyrics; paused and playing; no artwork; long credits scrolled;
landscape phone; Daylight; plus the protected scenarios and geometry.
Renders stay outside the repository.

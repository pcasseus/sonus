# Now Playing V2 (App Update 1.5 Expression, acceptance item 12; closure refinement)

Owner's direction from the S26 Ultra acceptance review: immersive artwork
that fades into the controls; compact Queue and Lyrics; keep the close
control, swipe-down to close and the expand/collapse behaviour; no badge
unless metadata supports it. Closure review (EXPR-1.5-ACCEPTANCE-CLOSURE):
"The artwork should feel like the screen itself, not simply a larger cover
rectangle placed inside a themed background." Presentation only: **no
change** to the audio engine, queue logic, seek behaviour, stream
qualification, stream counting or the media session. Builds on the B6
contract in `PLAYER_STUDIOS.md` (section 2).

Files: `lib/core/design/widgets/playback/sonus_now_playing_view.dart`
(layout, the stage, the wide layout's environment, compact actions),
`lib/core/design/widgets/playback/sonus_playback_controls.dart` (optional
play-button fill, icon colour and rim; defaults unchanged),
`lib/features/player/presentation/pages/now_playing_page.dart` (Lyrics
availability, artwork tones, light status bar over artwork) and
`lib/features/player/presentation/widgets/now_playing_artwork_tones.dart`
(new: reads a cover's shape and brightness). `sonus_playback_progress.dart`
is unchanged. No shared design file was edited (`sonus_artwork_palette.dart`
is only used, as the mini-player uses it).

## 0. Closure refinement: the artwork as the screen (phones)

V2 still drew the cover as a rounded card inset in a blurred, darkened
extension. On a phone (narrower than 720 dp) with artwork, Now Playing is
now a **stage**:

- **Full bleed.** The picture starts at the screen's top edge (the status
  bar sits over it, under a light scrim that ends with the toolbar, with
  light status-bar icons) and spans the full width. No card, corner,
  border or shadow.
- **No artwork content is lost** (closure follow-up; owner rule: never
  crop meaningful subjects or embedded lettering). Every shape is shown
  whole: nothing is cropped at its top or foot, and nothing of it is
  dissolved beyond a thin feather at its foot.
- **Top content clears Close and More, for every shape** (closure r5).
  When a cover's top band (the part the status bar and the Close/More row
  would cover) holds content (lettering, a crown, a subject's edge), the
  picture starts below that row, with a 1% feather at its top and the
  blurred continuation filling above it. A square keeps the full width
  where it can and otherwise narrows (never below the floor) so the title
  and controls still fit; a wide picture is placed no higher than the
  row. A plain top (sky, gradient, photo texture) stays full bleed behind
  the status bar.
- **Known before it is shown; never a snap** (closure r5b). The placement
  depends on the cover's tones, so they are read ahead:
  `NowPlayingArtworkPrefetcher` (owned by `PlaybackScope`) reads the
  current song's cover as soon as playback knows it, then the next two in
  the queue (wrapping with repeat all), one at a time, each once, through
  the same cache as the page (`NowPlayingArtworkToneSampler`, 96 px
  decode, the 24 most recent). It only acts when the current song or the
  queue around it changes, never on playback ticks, and adds no blur. The
  read is needed in every appearance, Low effects included, as it sets
  the placement and the scrim. Reads run in the root zone, so they fill
  the cache even when nobody waits for them.
  - Opening Now Playing, or the next song arriving on it, normally finds
    the tones known: the first frame is final and nothing moves.
  - Not yet read: if the cover shown before it (or, on opening, the last
    one Now Playing showed) is the same shape, its placement is kept;
    while the new cover's shape is unknown too it is taken to be that
    one's (the likeliest). A cover known to be another shape starts in
    the safe placement, below Close and More. The scrim always assumes
    the brightest cover until the tones are read.
  - When the tones arrive while the cover is shown and the placement
    changes, the picture, details and scrim move there over 280 ms
    (`SonusNowPlayingView.placementMotion`, ease in-out cubic); the scrim
    stays at the stronger of the two on the way. With reduced motion
    (the app's or the system's) or Low effects nothing slides: the
    picture dissolves from the old placement into the new one, and the
    text and controls fade out and then in, so they never show twice.
    A new song is placed at once.
- **Image-aware, not one composition** (`RenderNowPlayingStage`):
  - *Square*: full width from the top. On a tall screen it grows into the
    spare room by at most 4% of its sides (`maxGrowthCrop`); where the
    details need the room it narrows a little instead, never cropped.
  - *Tall* (portrait, poster, below 0.85:1): whole, at a height bounded so
    the details fit, narrowing over its continuation with soft side edges
    (at most 3% of each side, 10 dp). Top content: as above.
  - *Wide* (at least 1.2:1): full width at its own shape, placed in a
    square-ish stage with its continuation above (behind the status bar)
    and below; not cropped to square.
  - A floor (62% of the width, at least 200 dp) instead of shrinking to a
    thumbnail; below it the details scroll.
- **Feather and continuation.** The picture meets its continuation in a
  feather at its foot of at most 8% of its height: 7% where the foot is
  plain, 1% (at least 2 dp) where it holds content. Wide pictures' top
  fade follows the same rule. The longer transition happens **below** the
  foot: 16 to 40 dp of continuation before the title. "Content" is read
  cheaply by `NowPlayingArtworkToneSampler`: for each of 20 bands, the mean
  step in brightness to the next pixel across and down in its busiest row
  (lettering and hard edges score high, sky, gradients and grain low;
  above 0.08 is content; unknown counts as content).
  Behind the whole screen is the continuation: the picture where it is
  drawn, its sides extended and its **reflection, stretched twofold**,
  above and below it, blurred once (sigma 36). So every edge continues
  without a seam, and the area under the controls carries the picture's own
  colours (skin, sea, deck) rather than one streaked row or a theme colour.
  Farther away the reflection settles toward the picture's edge colour
  (55% over 1.2 picture heights), so no single feature (a dark mark on a
  white cover) stands out far below it.
- **Details just below the picture's foot.** Title (bold, large, white),
  artist and album, left-aligned; then the progress, the transport (glass
  play button: white 18% with a 40% white rim, white icon) and the quiet
  Lyrics and Queue row. Least gaps 10/2/8 dp; room left over is shared
  (most around the transport, each gap within a limit, the rest lowering
  the details) so little dead space collects at the bottom. Gutter is the
  page gutter + 6 dp.
- **Adaptive scrim, only where text sits.** A black scrim eases in from
  the picture's foot (never over the picture) and is whole from the title
  down. Its strength is the least that keeps
  the title (white), artist, album and times (white 85%) at **4.5:1** and
  the glass play button's icon at 3:1 against the brightest colour behind
  them (`NowPlayingStageContrast.scrimFor`). That colour comes from
  `NowPlayingArtworkToneSampler` (the player feature): the cover decoded
  at 96 px, blurred as the stage blurs it but lighter (so its brightest
  colours are, if anything, brighter than those shown), read in 20 bands;
  the stage takes the brightest band as far up the picture as its
  reflection below the foot reaches, with a 0.5 margin for the estimate. Dark covers
  get no scrim; without tones (before
  they are read, or in tests) the scrim assumes a white cover.
- **Accent.** The cover's colour as the mini-player picks it
  (`SonusArtworkPalette`, which prefers a distinctive colour over a
  near-neutral lead), lightened until it keeps 3:1 on the brightest ground
  the stage leaves; white for monochrome covers. It colours the progress
  and selected shuffle/repeat.
- **Low effects and Decoration Off**: the same stage with no blur at all:
  the continuation is a static gradient of the picture's top and foot
  colours, the scrim exact for them (+0.2 for 8-bit rounding). No motion
  was added anywhere.
- **High contrast**: the same picture, then a **solid** ground under the
  text and controls (the foot colour darkened until white keeps 12:1),
  white artist/album/times, a solid white play button with a black icon,
  bordered Queue/Lyrics on black, a stronger top scrim.
- **Large text**: the stage lays out the details first and the picture
  gives way down to its floor; past that the page scrolls (the stage,
  continuation and scrim scroll together). Nothing clips or overlaps at 2x
  on 412x915, the S26 Ultra or 360x780.
- **Wide screens and no artwork**: unchanged (section 1 below; the music
  note placeholder in its frame).

Measured, not assumed: `now_playing_v2_test.dart` renders the real page
with the stage drawn without its text and checks the brightest pixel
behind every line of text (bright photo square/tall/wide, near-white,
dark, Low effects, High contrast at 7:1, Daylight).

## 1. Artwork as the environment (V2; now the wide layout only)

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

Phone stage (closure refinement):

| Setting | Picture | Continuation | Blur | Under text | Play button | Queue / Lyrics |
|---|---|---|---|---|---|---|
| Default (Standard, Expressive, Subtle) | Full bleed | Reflection, blurred | Yes (once, static) | Adaptive black scrim | Glass | Quiet text buttons |
| Low effects | Full bleed | Static edge-colour gradient | **No** | Adaptive black scrim (exact) | Glass | Quiet |
| Decoration Off | Full bleed | Static edge-colour gradient | No | Adaptive black scrim (exact) | Glass | Quiet |
| High contrast | Full bleed | Static edge-colour gradient | No | **Solid** dark ground (12:1) | Solid white | Black, bordered |
| No artwork | Placeholder in its frame (V2) | None | No | Theme | Accent | Quiet |

Wide layout (V2, unchanged):

| Setting | Environment | Blur | Ground | Cover | Queue / Lyrics |
|---|---|---|---|---|---|
| Default (Standard, Expressive, Subtle) | Drawn | Yes | Artwork atmosphere gradient | Soft depth shadow | Quiet text buttons |
| High contrast | None | No | Theme, opaque | Bordered | Opaque surface, bordered |
| Low effects | None | No | Theme, flat | No shadow | Quiet |
| Decoration Off | None | No | Theme, flat | No shadow | Quiet |

Reduce motion: unchanged (collapse and open already honour it; the
environment has no motion).

## 2. Vertical rhythm (V2; the phone stage now uses section 0)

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

- `test/core/design/sonus_playback_components_test.dart`: the stage
  (picture full width from the top with no frame, continuation over the
  whole screen, title below the picture's foot, scrim below the foot and
  whole from the title; none for a dark cover, more for a bright one;
  wide covers keep their shape with continuation above and below; for
  square, 2:3, 9:16 and 16:9, plain and with edge content: never cropped
  top or foot, foot feather at most 8% (2% with content), any picture
  with top content below Close and More and a plain top full bleed,
  everything on screen; High
  contrast solid, Low effects
  and Decoration Off flat, never a blur widget); square covers full width
  from the top and growing by at most their sides; 2x text at 320 dp
  scrolls with the picture at its floor; compact actions; Lyrics hidden
  with Queue in place.
- `test/core/design/now_playing_environment_contrast_test.dart`: the wide
  layout's cap for all 14 themes (unchanged), and the stage: for 400+
  colours the scrim keeps text at 4.5:1 and the glass icon at 3:1, and is
  tight; dark colours need none; the accent keeps 3:1; High contrast's
  ground keeps 12:1.
- `test/features/player/presentation/widgets/now_playing_artwork_tones_test.dart`:
  the sampler's bands, edge colours and file reading.
- `test/features/player/presentation/pages/now_playing_v2_test.dart`:
  Lyrics availability, semantics, no badge, 2x text on the S26 Ultra and
  360x780, the **composited contrast measured on the rendered page**, and
  a poster and a square cover with solid marks at their very top and foot
  keeping both marks' exact colours over their whole area (not cropped,
  hidden, dissolved or scrimmed), clear of Close's and More's hit areas,
  on 412x915, the S26 Ultra and 360x780, at 1x and 2x text.
- `test/features/player/presentation/pages/now_playing_placement_motion_test.dart`:
  the covers read ahead (current and next two, wrapping only with repeat
  all); with them read by the prefetcher before the page opens, the first
  frame is final and changing song moves nothing; a late result moves the
  picture through frames between its start and end; with reduced motion
  or Low effects it crossfades instead (laid out where it ends); an unread
  square after a plain-top square keeps that placement, and an unread
  cover known to be tall starts below Close and More. No timers are left
  pending.
- `now_playing_immersive_test.dart`: unchanged (swipe-down, Close,
  scroll-first collapse, seeking all pass as before).

## 7. Protected references (needs the owner's named approval)

The `now_playing` owned files `sonus_now_playing_view.dart`,
`now_playing_page.dart` and (closure refinement) `sonus_playback_controls.dart`
changed, so the 8 Now Playing goldens and the 6 geometry scenarios no
longer match, and `protected_manifest_test` lists the three files. They
were **not** re-recorded and the manifest was **not** updated.

## Evidence

`test/visual_evidence/now_playing_v2_render_test.dart` (writes only with
`--dart-define=SONUS_EVIDENCE_OUT=<folder>`): S26 Ultra and 360x780;
bright, dark, neutral, portrait, landscape-shaped and default covers; 1x
and 2x text; High contrast, Low effects, Decoration Off; with and
without lyrics; paused and playing; no artwork; long credits scrolled;
landscape phone; Daylight; plus the protected scenarios and geometry.
Renders stay outside the repository.

Closure refinement evidence (outside the repository):
`C:/dev/sonus/test_runs/2026-12-09-closure-evidence/now-playing/`, with
`before_c3b10b1/` and `after_final/` renders (412x915 and S26 Ultra; bright
photo-like square, tall, poster and wide covers, dark, near-monochrome and
near-white covers; 1x and 2x text; High contrast; Low effects; Daylight)
and boards beside the owner's saved inspiration screenshot (a local
reference only, never in the repository). Every photo-like cover is drawn
from a formula (`test/visual_evidence/support/now_playing_photo_art.dart`).

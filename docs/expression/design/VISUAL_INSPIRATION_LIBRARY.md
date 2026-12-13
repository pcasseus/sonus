# Sonus Visual Inspiration Library

Owner-selected images that show the visual outcome Sonus is aiming for
(EXPR-1.5-ACCEPTANCE-CLOSURE item 2). Consult them before changing Album
Profile, Now Playing, or any surface where artwork is meant to become the
environment.

## 0. What these images are, and what they are not

Sonus keeps three kinds of visual reference. Do not confuse them.

| Kind | Purpose | Where | Committed? |
| --- | --- | --- | --- |
| **Inspiration references** (this document) | The desired visual outcome: the feeling and composition to aim for | `C:/Projects/Sonus/archive/Sonus_Archive/01_Design_References/design_refs/` on the owner's machine | **No.** They are third-party screenshots. They must never be copied into tracked assets, test fixtures, goldens or docs images. |
| **Protected references** | The approved implementation baseline that regression tests compare against | `test/visual_baselines/**`, the protected manifest, `docs/expression/design/*_PROTECTED_REFERENCES.md` | Yes. They change only with a named owner approval. |
| **Evidence renders** | The current implementation, rendered for comparison | `C:/Projects/Sonus/test_runs/<date>-<name>/` (one fresh folder per run, never deleted; runs before 2026-12-10 are archived under `C:/Projects/Sonus/archive/Sonus_Archive/07_Historical_Visual_QA/test_runs/`) | No |

An inspiration image is never a pass/fail target and never a golden. A
change "matches the reference" only when the owner says so after seeing
evidence renders side by side with it.

## 1. The references

All three are PNG files, 707 × 1536 pixels, saved by the owner in
`C:/Projects/Sonus/archive/Sonus_Archive/01_Design_References/design_refs/` (originally
`C:/dev/sonus/design_refs/`; moved in the 2026-12-10 consolidation). They were captured from another music
application. Their artwork and interface belong to their owners.

| File | Shows | Used for |
| --- | --- | --- |
| `album-profile-so-close-to-what.png` | An album page for dark, photographic artwork (a figure on a red carpet at night, gold title lettering) | Album Profile: dark artwork, accent-coloured actions, a tracklist that keeps the header's atmosphere |
| `album-profile-housewife.png` | A single's page for bright photographic artwork (a sunlit boat scene, sky and sea) | Album Profile: bright artwork that stays bright, mid-tone page colour, integrated typography |
| `now-playing-housewife.png` | The full-screen player for the same bright artwork | Now Playing: artwork as the screen itself, with the song information and controls inside the transition |

## 2. Purpose of each reference

- **So Close To What (album):** how a dark cover becomes a whole page.
  - The page takes its colour from the bottom of the artwork (a deep
    brown).
  - The art's accent (gold) carries into the Play button, the metadata
    line and the track titles.
  - The tracklist reads as part of the same image.
- **Housewife (album):** how bright artwork avoids a heavy dark wash. The
  picture stays luminous. Legibility comes from a soft, local fade into a
  mid warm grey sampled from the art, not from darkening the whole image.
- **Housewife (Now Playing):** the primary target for immersion. In the
  owner's words: *the artwork should feel like the screen itself, not
  simply a larger cover rectangle placed inside a themed background.*

## 3. Artwork positioning and cropping

- **Full bleed.** The artwork starts at the very top edge (behind the
  status bar) and spans the full width. There is no card, no rounded
  corner, no border and no inset.
- **Albums:** the artwork fills roughly the top 45% of the screen. On Now
  Playing it fills roughly the top 55–60% before dissolving.
- **The subject stays whole.** Faces, figures and title lettering are not
  cut.
- **Sonus rules, from the owner's requirements:**
  - Never crop meaningful subjects or embedded cover typography.
  - Square art fills the width.
  - Portrait art fills the width with a bounded height.
  - Landscape art keeps its own aspect, with a soft continuation above or
    below instead of a crop to square.
  - Layout is image-aware, not one rigid composition for every shape.

## 4. Full-screen composition

- **One continuous picture, not stacked widgets.** Image, title, actions
  and list share one surface.
- **Vertical rhythm:** image → title zone (inside the fade) → actions →
  metadata line → list (albums), or → progress → transport → utility row
  (player).
- **Little dead space.** On the player the controls are spread down the
  lower half, so the bottom of the screen is not empty.

## 5. Colour and lighting

- **The page colour comes from the artwork's own lower region:** deep
  brown under the dark cover, warm mid grey under the bright one. It does
  not come from the theme or a generic black or grey.
- **On the player, the lower area is a heavy blur of the artwork itself.**
  It keeps the artwork's tones (sky, skin, white boat) as soft
  out-of-focus light.
- **One accent from the artwork** colours the primary action and the
  metadata when it is readable (gold on brown). Bright artwork with no
  strong accent keeps white and neutral controls.
- **No heavy overall darkening.** Bright images stay bright. Contrast is
  local to the text.
- In Sonus the colour choice follows `SonusArtworkPalette` (see
  THEME_SYSTEM.md, "Artwork palette selection"): representative,
  population-weighted colours, never a speck.

## 6. Text placement and contrast

- **Album:** the title is large, centred in the fade zone, and visually
  part of the artwork. The artist sits below in letter-spaced capitals.
  The metadata line (ALBUM · 15 SONGS · 42 MIN · POP) is letter-spaced in
  small capitals, in the accent colour.
- **Now Playing:** the title is bold and large, left-aligned. The artist
  is lighter underneath. Both sit exactly where the sharp image dissolves.
  Secondary actions (library, favourite) are on the same line at the
  right.
- All text stays readable on the composited background. Sonus requires
  WCAG AA: 4.5:1 for body text, measured by its contrast tests.

## 7. Toolbar treatment

- **Album:** back and more are small circular translucent ("glass")
  buttons floating over the image. There is no bar background at the top
  of the page.
- **When scrolled,** a collapsed toolbar must use the page's own sampled
  colour so it does not feel detached. It must never be a generic grey.
- **The status bar** is drawn over the image, with its icons readable.

## 8. Playback and control placement

- **Album:**
  - a wide Play pill (accent-filled when readable) and a row of round
    glass action buttons;
  - then the metadata line, then the tracklist with subtle dividers.
- **Now Playing:**
  - a thin progress line with small elapsed and remaining times;
  - an evenly spaced transport row: shuffle, previous, a large play/pause
    in a translucent circle, next, repeat;
  - a quiet utility row at the bottom. In Sonus that row holds **Lyrics
    and Queue** only.

## 9. How backgrounds transition into content

- **No visible image boundary.** The art fades over its last part into
  the sampled page colour (albums) or into its own blur (player).
- **The transition holds the title.** It is the composition's hinge, not
  a gap.
- **The list continues on the same colour** with low-contrast dividers,
  so scrolling keeps the atmosphere.

## 10. Behaviour Sonus must preserve

Inspiration never overrides Sonus behaviour.

- **Album Profile:**
  - Standard and Deluxe edition switching;
  - metadata, tracklists and disc grouping;
  - Studio access, play and shuffle;
  - semantics.
- **Now Playing:**
  - the playback engine and media session;
  - Queue and Lyrics, seeking and progress, shuffle and repeat;
  - swipe-down dismissal and mini-player expansion;
  - accessibility semantics;
  - stream counting and analytics.
- **Everywhere:**
  - High Contrast and Low Effects (no live blur or motion when Low
    Effects is on);
  - 2× system text without clipping;
  - 48 dp touch targets;
  - theme fallback for greyscale artwork;
  - the official waveform S identity.

## 11. What must not be copied literally

- **The other application's interface:**
  - its tab bar (Home, Artists, Albums, Songs, Playlists, My MONO), its
    icons, button shapes and fonts;
  - the "Lossless" badge;
  - volume, AirPlay and output controls;
  - pin, stack and lyrics-book buttons Sonus does not have;
  - copyright footers and the "Average plays per song" caption.
- **Any feature Sonus does not support.** No decorative or fake controls.
- **The artworks themselves.** Sonus fixtures and goldens use synthetic
  or licensed images only.
- **Pixel-exact layouts.** The goal is the same level of artwork immersion
  in Sonus's own visual identity, not a reproduction.

## Using the library

1. Before designing or reviewing a surface listed above, open the matching
   reference at full size.
2. Render the real app (an evidence harness with
   `--dart-define=SONUS_EVIDENCE_OUT`) into a fresh `test_runs` folder.
   Local, uncommitted crops of the references may be used as evidence
   inputs through `SONUS_EVIDENCE_COVERS`.
3. Put the reference beside the renders on a comparison board, and name
   honestly what still differs.
4. Protected references are re-recorded only after the owner approves the
   finished appearance by its named approval.

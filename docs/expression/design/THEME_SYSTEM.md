# Theme system: approved contract

Decisions TH-01 to TH-11 and BR-01 to BR-04 in `../DECISION_REGISTER.md`.

## Architecture (approved)

- **A theme is a token set.** One implementation renders every theme; screens never branch on theme identity.
- **Token groups:**
  - palette, with contrast checks per theme;
  - type: Display, Editorial, Interface and Accent faces;
  - shape;
  - surface;
  - texture;
  - decoration;
  - lighting;
  - atmosphere;
  - optional decorative motion.
- **Themes differ in kind, not in accent colour alone.**
- **Six families organise the gallery:** Editorial & Luxury, Electric & Pop, Atmospheric & Cinematic, Minimal & Modern, Retro & Experimental, Street & Culture. The architecture holds 33 candidates now and scales past 50: adding a theme is data, not code.
- **Launch is 14 themes:** the nine historical themes, **modernized**, plus new themes. The five new launch names await confirmation (TH-05). The remaining candidates ship in expansion waves.

## Identity and preferences (approved)

- **The nine historical storage keys are permanent:**

  ```
  concrete_spray, kickflip, after_hours, y2k_replay, neon_mixtape,
  haze_2017, monochrome, daylight, evergreen
  ```

  A user's saved choice keeps pointing at the same key. The **visual design behind a historical key may be replaced**: these themes are modernized, not frozen.
- **Defaults:** Sonus Signal is the default for new installations. Existing installations keep their theme.
- **Decorative motion** is opt-in, off by default. It is always off under Reduce motion, the device's animation settings, and low-effects mode.

## Ownership contracts (approved)

- **Brand:** the Waveform S logo is preserved and does not change with themes. The brand core is Sonus Signal.
- **Editorial category inks are fixed in every theme:**

  | Category | Ink |
  |---|---|
  | Artist | `#E8333C` |
  | Song | `#3D7BFF` |
  | Album | `#E9B949` |

  Text on them uses a contrast-safe foreground.
- **Artwork atmospheres:** artwork-derived backgrounds (Now Playing, Artist and Album heroes) belong to the artwork. Themes may supply type and control colours, never the atmosphere.
- **Library:** the locked roster design is preserved (see `NAVIGATION.md`).

## Implemented in Checkpoint B2

- **Engine:** `SonusThemeDefinition` carries the Expression token groups as optional fields (family, surface treatment, texture kind, lighting, atmosphere, per-role fonts, decorative motion). Their defaults reproduce the historical themes exactly. The factory exposes them as the `SonusThemeTreatment` theme extension; no screen reads it yet.
- **Equivalence guard:** `test/core/design/sonus_theme_equivalence_test.dart` checks the nine historical themes across the full appearance matrix (1,755 specs) against a snapshot taken before B2. It is regenerated only with a named approval, for example when a historical theme is modernized.
- **Sonus Signal** (`sonus_signal`) is in the catalog, appended after the nine historical keys. `SonusThemeId.defaultTheme` stays Concrete & Spray; `SonusThemeId.newInstallTheme` is Sonus Signal.
- **Brand:** `SonusBrand` (logo colours, Signal palette) and `SonusEditorialInks`. The Homecoming covers use the inks since B3 S7 (see "Homecoming editorial inks").
- **New-install default (B2-D3):** `AppearanceInstallClassifier` runs at startup before anything creates Sonus data. It persists `appearance.install` once, as `fresh` or `existing`, from explicit evidence:
  1. appearance preferences;
  2. any other Sonus setting, in either SharedPreferences API;
  3. the library database;
  4. an in-app restore.

  Only a fresh installation defaults to Sonus Signal. A fresh installation that is later restored from a backup becomes existing. A missing or unreadable marker always reads as existing. The appearance store moves only the default: a stored choice always wins, and nothing is written until the user changes a setting.
- **Preferences** stay at version 1, with two optional keys, `decorativeMotion` and `roleFonts`. A document with no Expression choices is byte-for-byte what 1.4 writes.
- **First frame:** `main()` preloads the appearance controller before `runApp`, waiting at most 2 seconds, so the app opens in the right theme with no default-theme flash.
- **Scheduling:** the first time scheduled themes are turned on, while the schedule still has its untouched defaults, both day and night start from the active theme. A schedule the user has set up is never rewritten. The optional key `schedule.configured` marks this.

### Known limitations (B2)

- **A restored fresh installation changes on its next launch, not at restore time.** A new installation that restores a Sonus backup is reclassified as existing on its next cold start. From then on it uses Concrete & Spray as its default, unless the user chose a theme. The restore runs inside the already-open app and the backup and restore engine is not modified in B2 (B2-C4), so the switch waits for the next launch. Appearance preferences are not part of backups (TH-11, deferred).
- **The schedule's "untouched" check** reads a 1.4 schedule that exactly equals the defaults (Daylight 7:00, Concrete & Spray 19:00) as never set up. 1.4 did not record whether a schedule had been set up.

## Rendering engine (B3 S3, EXPR-B3-CONSOLIDATED)

- **Who is drawn by it:** a theme that declares a surface treatment (`SonusThemeDefinition.isExpressive`, `SonusThemeTreatment.expressive`). The historical themes declare none until S6, so everything they draw is unchanged: protected screenshots and the 1,755 equivalence cases stay identical.
- **Backdrop:** `SonusThemeBackdrop` paints the background, atmosphere, texture and lighting behind every page route. The theme's page transitions wrap each route in one (`SonusBackdropPageTransitionsBuilder`). Pages and app bars are transparent under these themes. One `RepaintBoundary`, deterministic painters, no images, no blur.
- **Textures:** grain, halftone, scanlines, paper fibre, grid, starfield, brushed metal, tape stripes, all procedural at the theme's strength. Lighting: top glow, spotlight, vignette, neon bloom, sunset, rim light.
- **Surfaces:** `SonusSurfaces` makes cards flat, glass (translucent, no blur), paper (soft shadow), matte, satin or metal. Used by `SonusSurfaceCard`, `SonusMetricTile` and `SonusFormSection`. Metric kickers use the Accent style.
- **Safeguards:** High contrast, low effects and Decoration off remove the atmosphere and lighting; High contrast also makes surfaces flat and solid. Decorative motion (highlight shimmer, beat pulse, atmosphere drift) is opt-in, off under Reduce motion and low effects, at most 30 frames a second, and paused while the app is in the background.
- **Artwork owns its pages:** Artist and Album profiles and Now Playing paint their own artwork colours over the backdrop; Now Playing (its own route) is opaque. Homecoming covers paint opaque and are unchanged.
- **Opaque page colour:** code that must hide what is behind it uses `SonusTheme.pageBackgroundOf`, not `scaffoldBackgroundColor` (mini-player slot, system inset, cover pager fade). For the historical themes it is the same colour.
- **Review boards:** `test/visual_lab/expression_b3/rendering_lab_test.dart` (R01 Signal on the real pages under every safeguard, R02 every texture and lighting).

## New launch themes (B3 S4, EXPR-B3-CONSOLIDATED)

Four themes join Sonus Signal, appended after it with permanent keys (B3-D3). Values come from the reviewed B1 lab library (plan 2.1).

| Theme | Key | Family | Surface · texture · lighting | Decoration | Motion (opt-in) | Display / Editorial / Interface / Accent |
|---|---|---|---|---|---|---|
| Newsprint Night | `newsprint_night` | Editorial & Luxury | paper · paper fibre · none | rules | none | Playfair Display / Newsreader / platform / Bebas Neue |
| Voltage | `voltage` | Electric & Pop | glass · none · neon bloom | neon | beat pulse | Anton (capitals) / DM Serif Display / Plus Jakarta Sans / Big Shoulders |
| Dusk | `dusk` | Atmospheric & Cinematic | glass · grain · sunset | haze | atmosphere drift | Cinzel (capitals) / Instrument Serif / Figtree / Oswald |
| Tape Deck | `tape_deck` | Retro & Experimental | paper · tape stripes · sunset | stickers | none | Shrikhand / Young Serif / Space Grotesk / Space Mono |

- **Contracts:** every theme passes the WCAG token checks in standard and High contrast. Every theme has a distinct look. Treatments differ within each family. Every typed theme has its own four faces. Every declared face is bundled and suits its role, so the resolver never skips a theme default.
- **Decorations may repeat across families** (rules, neon, stickers). The historical ten keep distinct motifs.
- **Capitals for display (B3-D6):** fixed page titles (Sonus 100, Moments, Sonus Pulse, Monthly Insights, Year in Sonus, About, and every `SonusPageHeader`) render through `SonusDisplayText`. Names of songs, artists and albums keep their own case.
- **Tape stripes** sit inside the top system inset, under the status bar, so they never cross a title.
- **Preferences:** a 1.4 or B2 build reading one of these keys falls back to its install default (unknown key); nothing else changes.
- **Review boards:** `test/visual_lab/expression_b3/launch_themes_lab_test.dart` (L01 five real destinations in real faces; L02 2.0× text, High contrast, low effects, Bold text). The same file checks all five destinations at 360 dp with 2.0× text in every new theme.

## Appearance gallery (B3 S5, EXPR-B3-CONSOLIDATED)

- **Gallery:** the theme grid in Appearance becomes a gallery.
  - Search by name, family, mood (identity words), look (surface, texture, lighting, decoration, motion) or font. Each tile says why it matched ("Family: Electric & Pop", "Font: Anton"); a name match needs no note.
  - Family filters scroll on one line, so long names never clip at 2.0× text.
  - Favourites and Recently used appear as shortcut rows while not searching.
  - Tiles show the theme's palette, still backdrop (expressive themes; motion never runs in a tile), display face, motif mark and name. Selection is marked by a check as well as the border.
- **Preview before applying:** a tile opens the theme's preview page. The preview is drawn under a local `Theme`, so the app keeps its appearance until **Apply**.
  - Four samples: Home, Now Playing, Sonus 100, Insights.
  - Customise: a font per role, decoration, decorative motion, and **Reset to theme**. Everything is staged until Apply.
  - **Apply** commits the theme and its customisation in one save, adds the theme to Recently used, and keeps the existing schedule-override behaviour.
  - **Cancel** changes nothing. Back with staged changes asks before discarding, so a choice is never silently dropped.
  - A failed save is reported by a snack bar on return, as well as the page's banner.
- **Font picker:** bundled families only, nothing is downloaded. Interface offers text-safe faces only (TY-08). Each family's name is drawn in its own face at a size it reads at (text 18, display 22, showpiece 28 sp). Search and category filters. Under Bold text or High contrast it explains that interface text stays on the system font.
- **Accessibility:** decorative motion is disabled, with the reason, under Reduce motion and Low effects. Tiles follow High contrast. Every control has a label, and the gallery and preview are keyboard reachable through to Apply. The gallery, preview and picker lay out at 320 dp with 1.0× and 2.0× text.
- **Preferences:** `favouriteThemes` and `recentThemes` are optional version-1 keys (at most 12 recents), written only when non-empty.
  - Absent, the document is byte-for-byte what 1.4 and B2 write.
  - Unknown theme keys from a newer Sonus are kept and written back.
  - Malformed items are reported and dropped one by one; the rest of the document still reads.
  - Older builds ignore both keys. No storage migration.
- **Schedule:** the day and night pickers still list every theme.
- **Review board:** `test/visual_lab/expression_b3/gallery_lab_test.dart` (G01: gallery, search, preview, samples, customise, font picker at 1.0× and 2.0×).

## Modernized historical themes (B3 S6, EXPR-B3-LEGACY-THEMES)

The nine historical themes are rebuilt from the reviewed B1 lab library (plan section 2.1). Storage keys are unchanged, so saved choices, schedules, favourites and recents carry over without migration.

| Theme | Surface | Texture | Lighting | Atmosphere | Motion (opt-in) | Display / Editorial / Interface / Accent |
|---|---|---|---|---|---|---|
| Concrete & Spray | matte | grain | – | – | – | Permanent Marker / Archivo / system / Bebas Neue |
| Kickflip | flat | grain | – | – | – | Bungee / Archivo / Plus Jakarta Sans / Rubik Mono One |
| After Hours | glass | starfield | neon bloom | teal and ember | drift | Sora / Instrument Serif / Sora / Oxanium |
| Y2K Replay | satin | – | top glow | violet | shimmer | Tilt Warp / Sora / Sora / Silkscreen |
| Neon Mixtape | glass | scanlines | neon bloom | violet and teal | beat pulse | Syne / Space Grotesk / DM Sans / Big Shoulders |
| 2017 Haze | glass | grain | vignette | lilac and rose | drift | Instrument Serif / Instrument Serif / Manrope / Space Mono |
| Monochrome | flat | – | – | – | – | Montserrat / Newsreader / Inter / Bebas Neue (capitals) |
| Daylight | paper | paper fibre | sunset | – | – | Instrument Serif / Newsreader / Figtree / Space Mono |
| Evergreen | matte | paper fibre | top glow | moss | drift | Cormorant / Literata / Figtree / Caveat |

- **Kept exactly:** storage keys, motifs, progress styles, card, artwork and control radii, motion curves, families and reactivity defaults (a test compares each with the frozen pre-S6 definition). Layout does not move.
- **Palettes:** the lab's refined core colours (background, surfaces, text, divider, accents); neutral, tertiary, error and chart colours are kept. **Concrete & Spray keeps Revision 9 exactly:** the logo shares its blue and rose.
- **Y2K Replay keeps its chrome motif** (the lab proposed stickers). Kickflip and Tape Deck already use stickers, and the historical ten keep distinct decoration marks. Open for review.
- **Identity lines** are the lab's stories (Y2K Replay's adapted to its chrome motif).
- **Typography presets** now size and weigh headings only: every theme names its own faces, and a face is drawn only at weights it has (S2). The per-role font picker (S5) chooses families.
- **Engine paths kept under test:** the non-expressive and role-less paths still exist. Tests check them against the frozen pre-S6 definitions (`test/core/design/support/pre_s6_historical_themes.dart`, via `SonusThemeFactory.buildDefinition`). The artwork-resolver parity fingerprints are unchanged on those inputs.
- **Protected screens:** 24 of 33 references re-recorded under EXPR-B3-LEGACY-THEMES; each one and its rationale is in `B3_S6_PROTECTED_REFERENCES.md`. Geometry and the roster composition are unchanged; High contrast is identical. The theme equivalence guard now holds the modernized themes (`fixtures/theme_equivalence_post_b3_s6.json`).

## Homecoming editorial inks (B3 S7, EXPR-B3-CONSOLIDATED)

- **Inks:** the live magazine covers on Home use `SonusEditorialInks` through `MagazineCoverColors`: Artist red `#E8333C` (was pink `#FF4FC8`), Song and Welcome blue `#3D7BFF` (was cyan `#3EF0F0`), Album and Library gold `#E9B949` (unchanged). The cover field stays `#0B0B0F`.
- **Contrast:** every ink meets WCAG AA as text on the cover field (red 4.6:1). Labels on an ink use `SonusEditorialInks.onInk`: dark on all three for normal text (white fails AA on the red and the blue).
- **Layout:** unchanged; the lab layout reports before and after are identical (stand-in and real artwork, 1.0× and 2.0× text).
- **Archive:** finalized issues in the Sonus Cover Archive are drawn in the theme's colours, never the cover inks, so they are not recoloured. Their wording is unchanged. A test guards it.
- **Statistics, headlines and archived wording:** untouched.

## Artwork palette selection (EXPR-1.5-ACCEPTANCE item 7, CLOSURE item 6)

One upstream point, `SonusArtworkPalette.extractFromImage`, gives the
artwork colours used by the mini-player and dock, the profile atmospheres
and the player.

1. **Greyscale gate (unchanged).** Artwork where fewer than 5% of the
   pixels carry colour returns no artwork colour. Black, white and grey
   covers take the theme.
2. **Candidates.** The visible pixels are quantized once (Celebi, 128
   colours, the same as Material). Each candidate has a share of the
   artwork and an HCT chroma.
3. **Material's lead first.** Material's `Score` picks the leading colour.
   If it has chroma 24 or more, the result is exactly Material's. A vivid
   cover is never changed (a test pins equality).
4. **A better colour for a near-neutral lead.** When the lead is a cream,
   beige, tan, brown, grey or black (chroma below 24), Sonus looks for a
   distinctive candidate:
   - chroma at least 36, **and**
   - at least 3% of the artwork.

   Of those, the one with the most presence wins: share × chroma. Ties go
   to the larger share, then the lower ARGB. It seeds a fidelity scheme. A
   speck of colour never tints the player: a 2% cluster is ignored, and a
   test pins that.
5. **Downstream safeguards (unchanged).**
   - `strongestReadable` and `distinctAccent` keep contrast.
   - High Contrast, Low Effects and Decoration Off keep their own
     treatments.
   - A track change keeps the previous colours until the new ones arrive,
     so there is no flicker.

**Evidence.** In `C:/dev/sonus/test_runs/2026-12-09-closure-evidence/palette/`:
- `board_palette_before_after.png`: before `50202b0`, after, and after in
  High Contrast.
- `*__candidates.txt`: each cover's candidate list.

**What the evidence shows.**
- **Drawn "Housewife-like" cover** (cream wall, tan furniture, a red dress
  and green foliage): before, a neutral; after, the red.
- **Real Housewife artwork**, cropped locally from the owner's saved
  references (never committed). It is sky blue (chroma 19–25), white,
  grey and tan skin (chroma 23), with no red or green region. Material's
  choice, the sky blue, is kept. It is representative, and nothing
  changes.
- **So Close To What:** dark browns with a gold title. The amber accent
  comes from Material's own choice.
- **Vivid covers:** identical before and after.

The evidence harness (`test/visual_evidence/mini_player_palette_render_test.dart`)
takes `--dart-define=SONUS_EVIDENCE_COVERS=<folder>` to render local cover
images and write their candidate lists. The folder is never committed.

## Pending

- Theme names and per-theme treatments (TH-02).
- Light themes (TH-10).
- Appearance preferences in backup (TH-11).

# Expression decision register

App Update 1.5 Expression. This is the authoritative record of decisions. Where a decision differs from `EXPRESSION_SPEC.md`, the decision wins.

**Status values:**

| Status | Meaning |
|---|---|
| **APPROVED** | The owner decided it, in the owner's words or a faithful summary, with the date. |
| **DIRECTION** | The direction is approved; the named details are still open. |
| **RECOMMENDED** | Proposed by the implementer and **not** approved. Never treat it as a decision. |
| **PENDING** | Awaiting the owner's decision or a separate review. |
| **REJECTED** / **SUPERSEDED** | Not to be implemented, with the reason and what replaces it. |

Newest entries are last within each section. Working proposals, renders and measurements stay in the ignored `_internal/expression/` folder and are referenced here by name only.

## Checkpoint A: audit

| ID | Date | Decision | Status |
|---|---|---|---|
| A-01 | 2026-12-07 | Checkpoint A audit accepted. | APPROVED |

## Checkpoint B1: process directives (2026-12-07)

| ID | Decision | Status |
|---|---|---|
| B1-P1 | B1 is proposal and review work only: no production code, schema, persistence, navigation or playback changes | APPROVED (observed) |
| B1-P2 | Archived Homecoming covers and recorded headlines keep their historical wording; new generated material says "Sonus 100" | APPROVED |
| B1-P3 | Screenshot baselines change only after a named review and approval per checkpoint; functional assertions are preserved | APPROVED |

## B1 refinement review: decisions (2026-12-07)

### Brand and editorial colours

| ID | Decision | Status |
|---|---|---|
| BR-01 | Sonus Signal (palette Direction A) is the default core identity. Ink & Rose influences the Editorial family; Afterglow influences Atmospheric. | APPROVED |
| BR-02 | Editorial category inks: Artist `#E8333C`, Song `#3D7BFF`, Album `#E9B949` | APPROVED |
| BR-03 | Preserve the Waveform S logo | APPROVED |
| BR-04 | Foreground colours are chosen for contrast. Dark labels on blue-filled controls are acceptable where contrast requires them. | APPROVED |

### Themes

| ID | Decision | Status |
|---|---|---|
| TH-01 | Six-family, 33-candidate theme architecture: token-driven, with palette, type, surface, texture, decoration, lighting, atmosphere and motion per theme | APPROVED |
| TH-02 | Candidate theme names and the exact treatments of each theme | PENDING (reviewed per theme in the visual checkpoints) |
| TH-03 | 14-theme launch target | APPROVED |
| TH-04 | **The nine historical themes are modernized, not kept unchanged.** Their identifiers (storage keys) and users' preferences are preserved, but their visual designs are replaced. *Supersedes the B1R proposal to "continue" them unchanged.* | APPROVED |
| TH-05 | Launch composition: the nine modernized historical themes plus five new ones (Sonus Signal, Newsprint Night, Voltage, Dusk, Tape Deck) | DIRECTION (the five names are provisional: B2-N1) |
| TH-06 | The remaining candidates ship in planned expansion waves | APPROVED |
| TH-07 | Sonus Signal is the default for **new installations**; existing installations keep their theme | APPROVED |
| TH-08 | Decorative motion is opt-in and respects accessibility settings (Reduce motion, device animation settings) | APPROVED |
| TH-09 | Themes never override artwork atmospheres or the fixed magazine category colours; the locked Library design is preserved | APPROVED |
| TH-10 | Light themes | PENDING (recommended: none in 1.5) |
| TH-11 | Appearance preferences in backup and sync | PENDING (deferred until the contracts are reviewed: B2-N3) |

### Typography

| ID | Decision | Status |
|---|---|---|
| TY-01 | The 60-family catalog and four roles: Display, Editorial, Interface, Accent | APPROVED |
| TY-02 | Global font selection, plus per-artist and per-album Display and Editorial overrides | APPROVED |
| TY-03 | Readability fallbacks and licence compliance are preserved (per-family licence review, Reserved Font Name rules) | APPROVED |
| TY-04 | Prefer **bundling all required launch-theme fonts** if the measured APK cost stays reasonable (lab measurement: about 1.07 MB at one weight, Latin; to be re-measured on a real release build). Additional catalog entries come as optional downloadable packs. | DIRECTION (confirm after the real-build measurement) |
| TY-05 | Before implementing runtime downloads, verify Flutter font-loading compatibility, Unicode coverage and real-device performance | APPROVED (a gate) |
| TY-06 | Local persistence and backup first; cloud sync of typography overrides needs separate approval later | APPROVED |
| TY-07 | Reserved Font Name families ship unmodified rather than renamed subsets | RECOMMENDED |
| TY-08 | Interface role limited to text-safe faces | RECOMMENDED |

### Navigation

| ID | Decision | Status |
|---|---|---|
| NV-01 | A unified, scroll-aware floating dock is the implementation direction | APPROVED |
| NV-02 | Model B: swipes move among the four primary destinations; Tracks, Playlists and Settings open from More as pushed pages | APPROVED |
| NV-03 | The mini-player never disappears because of navigation auto-hide | APPROVED |
| NV-04 | Accessibility and reduced-motion safeguards are kept (no auto-hide with a screen reader; no animation with Reduce motion) | APPROVED |
| NV-05 | **Do not hardcode the Library roster to 570 dp across devices.** Preserve its current composition with responsive sizing and visual regression checks. *Rejects the B1R "pin at 570 dp" proposal.* | APPROVED |
| NV-06 | **The only authorized Library content change is removing the outer featured-stat container** | APPROVED |
| NV-07 | Dock text capped at 1.3× with labels giving way to icons | SUPERSEDED by B4-2 (no cap) |
| NV-08 | Navigation is not part of B2 | APPROVED |

### Chart history

| ID | Decision | Status |
|---|---|---|
| CH-01 | Packed daily cumulative snapshots with finalized weekly reference data is the preferred architecture | APPROVED |
| CH-02 | Include the artists chart | APPROVED |
| CH-03 | Existing weekly records stay intact | APPROVED |
| CH-04 | Deletion, late-play and recorded-versus-reconstructed semantics are finalized in a **separate technical review** before any schema work | APPROVED (process); semantics PENDING |
| CH-05 | No chart-history changes in the first visual checkpoint | APPROVED |

### Documentation

| ID | Decision | Status |
|---|---|---|
| DC-01 | Approved specifications, decisions and relevant design contracts are tracked in `docs/expression/` | APPROVED |
| DC-02 | Temporary renders, reference artwork and font binaries stay out of tracked documentation | APPROVED |
| DC-03 | The register distinguishes approved choices from recommendations and pending details (this file) | APPROVED |

### Next checkpoint

| ID | Decision | Status |
|---|---|---|
| NX-01 | Checkpoint B2 is narrow: brand tokens, the shared theme-engine foundation, appearance preference compatibility, and tests | APPROVED |
| NX-02 | B2 does not rebuild the Artist Profile, Album Profile, Studios, Now Playing, Moments or navigation | APPROVED |
| NX-03 | Before production code changes, present the exact files, the preference migration, the test plan and the affected protected baselines | APPROVED (done; plan approved as B2-D0) |
| NX-04 | No protected screenshot baseline is approved for re-recording | APPROVED (standing until a named approval) |

## Checkpoint B2: decisions (2026-12-07)

| ID | Decision | Status |
|---|---|---|
| B2-D0 | B2 approved to begin: theme-engine foundation, brand tokens, optional preferences, Sonus Signal and tests, limited to the files and architecture in the B2 plan. **The nine existing themes stay visually identical in B2.** | APPROVED |
| B2-D1 | `EXPR-B2-ENGINE`: refresh the protected-screen source fingerprints of the six shared engine files only. Conditions: every protected screenshot stays pixel-identical, layout assertions pass, no reference image is re-recorded, no visual test is weakened or disabled, and B2 stops and reports on any visual difference. | APPROVED (conditional) |
| B2-D2 | Homecoming cover colours are **not** changed in B2. The approved inks (BR-02) stay locked and are implemented in a later named visual checkpoint. B2 makes no intentional visible change for existing installations on their existing themes. | APPROVED |
| B2-D3 | Reliable first-install versus existing-install detection with an **explicit persisted marker**, with existing preferences and database presence considered. Existing users keep their theme. Concrete & Spray users stay on it until they choose otherwise or modernization is approved. New installs get Sonus Signal. Restored installs and users with existing preferences must not be misclassified. Stable across restarts and upgrades. | APPROVED (revised) |
| B2-D4 | Sonus Signal is selectable through the existing Appearance interface, with the minimum UI and no redesign | APPROVED |
| B2-N1 | The five new launch theme names stay provisional; the expanded catalog is not finalized in B2 | APPROVED |
| B2-N2 | Existing light/dark and accessibility behaviour is preserved; new light-theme designs come later | APPROVED |
| B2-N3 | Broader backup and cloud sync of the new appearance preferences is deferred until the contracts are reviewed | APPROVED |
| B2-N4 | The 1.3× dock text cap stays unresolved and does not affect B2 | PENDING |

## Checkpoint B2: closure review (2026-12-07)

| ID | Decision | Status |
|---|---|---|
| B2-C1 | B2 provisionally accepted. The `EXPR-B2-ENGINE` approval is extended to the two new engine files added to the fingerprints (`sonus_brand.dart`, `sonus_type_roles.dart`). It does not authorize changes to protected reference images. | APPROVED |
| B2-C2 | Fix the initial theme flash: resolve preferences before the first themed frame, with the smallest practical change, preserving startup recovery, database initialization, account state and theme selection | APPROVED (done: preload in `main()`; no protected file changed) |
| B2-C3 | First-time scheduling initializes both day and night from the active theme; existing user-defined schedules are not modified | APPROVED (done) |
| B2-C4 | Restored-installation reclassification happening on the next launch is a **known limitation**; the backup and restore engine is not modified in B2 | APPROVED |
| B2-C5 | Sonus Signal keeps its provisional radius, heading font and treatment; no further cosmetic change without a dedicated visual review | APPROVED |

| B2-C6 | **B2 accepted and closed at `29b8be0`**: 8,900 passed, 32 skipped, 0 failed; analysis and git checks clean; 1,755 equivalence cases unchanged; protected screenshots passed without re-recording. The restore-classification edge case stays deferred; backup and restore are not expanded to resolve it. | APPROVED |

## Checkpoint B3: planning (2026-12-07)

| ID | Decision | Status |
|---|---|---|
| B3-P1 | B3 covers: the final Sonus Signal review; the expanded theme system and initial launch themes; the 60-family typography architecture with a realistic bundled and optional font strategy; a redesigned Appearance gallery; the Homecoming editorial colours as a separately validated slice | APPROVED (assignment) |
| B3-P2 | Planning only: no production source changes, no protected baseline changes, no push or merge. The plan and decision list are delivered before implementation. | APPROVED |
| B3-D0 | Seven-slice structure | APPROVED |
| B3-D1/D2 | Unmodified launch font files (F-A); the 31 launch families bundled; the full 60-family catalog retained as the long-term target | APPROVED |
| B3-D3 | New theme names and keys: Newsprint Night `newsprint_night`, Voltage `voltage`, Dusk `dusk`, Tape Deck `tape_deck` | APPROVED |
| B3-D4 | Signal (EXPR-B3-SIGNAL): atmosphere `#16233F` into `#111318`, top glow kept, control radius 12, Display and Editorial Fraunces, Interface and Accent the readable interface face (no Bebas Neue); brand colours and Waveform S unchanged | APPROVED |
| B3-D5/D6 | Readable Interface restriction; accessible upper-case display (original case kept for screen readers) | APPROVED |
| B3-D7 | Redesigned Appearance gallery (search, families, live preview, Apply/Cancel/Reset, role fonts, favourites, recents) | APPROVED |
| B3-D8 | Typography architecture must support future per-artist and per-album overrides; their persistence and editing UI stay deferred (no migration) | APPROVED |
| B3-D9 | Appearance preferences device-only in B3; backup and sync reserved for a later review | APPROVED |
| B3-D10 | Protected baselines: capture, render, diff, separate intended changes from regressions; re-record only changes covered by the authorization, documented; any change to the Library roster's core presentation stops for review | APPROVED (EXPR-B3-CONSOLIDATED) |
| B3-D11 | Historical Homecoming covers are not silently recoloured; archived issues keep their treatment and wording | APPROVED (replaces the plan's recommendation) |
| B3-D12 | Release-APK size measurement, not installed | APPROVED |
| B3-D13 | Phone QA after rendering lands, in a separately authorised session | APPROVED (deferred) |
| B3-C0 | **EXPR-B3-CONSOLIDATED**: S1–S7 implemented as one milestone with scoped commits per slice, without stopping between slices except for data risk, out-of-scope roster change, a material spec conflict, a new paid/external dependency or licensing problem, or an unresolvable regression. No migrations; listening, charts, sync, backup schema, identifiers and playback untouched. | APPROVED |

## Checkpoint B3: final integration (2026-12-08)

| ID | Decision | Status |
|---|---|---|
| B3-F1 | **EXPR-B3-LEGACY-THEMES**: the nine historical themes modernized (keys, preferences and the responsive roster composition kept; Concrete & Spray keeps Revision 9 colours; Y2K Replay keeps chrome). References updated only after review; 24 of 33 re-recorded, each listed in `design/B3_S6_PROTECTED_REFERENCES.md`; the pre-B2 equivalence fixture retired for a post-S6 snapshot | APPROVED, DONE (842407c) |
| B3-F2 | Live Homecoming covers, including look-back covers for earlier months, use the red/blue/gold inks; finalized Cover Archive issues keep their saved presentation, headlines, statistics and data | APPROVED, DONE (69e6737) |
| B3-F3 | Typography defect found in the S6 review (named faces flattened Material's medium titles and labels) fixed before any re-recording | DONE (2141f45) |
| B3-F4 | Accelerated closeout: focused verification for local closeout; the complete Flutter suite deferred to the pre-merge gate and must pass before `app-update-1.5` merges into `main` | APPROVED |
| B3-STATUS | **B3 implementation complete, pending full regression.** Not pushed, not merged; no next checkpoint started | CURRENT |

## Checkpoint B4: shell (2026-12-08)

| ID | Decision | Status |
|---|---|---|
| B4-1 | **EXPR-B4-SHELL**: floating, scroll-aware dock in the playback host (mini-player row + navigation row: Home, Sonus 100, Library, Insights, More); slim 52 dp header without the tab strip; Model B swipes among the four primary destinations; Tracks, Playlists and Settings open from More as pushed pages; route names, page storage keys, playback and `requestDestination` contracts kept | APPROVED, DONE |
| B4-2 | **No dock text cap**: labels follow the system text size; when they no longer fit only the selected label stays (wrapping if needed), others keep tooltips and semantics; 48 dp targets; the row grows with the text. Supersedes NV-07 | APPROVED, DONE |
| B4-3 | Auto-hide off on the Library (its roster sizes from the height left), with a screen reader, with animations disabled and under Reduce motion; the mini-player row never tucks | DONE |
| B4-4 | Library: the outer featured-stat container removed (NV-06); roster allowance = the mini-player row height; playing roster stays 570 dp on the S26, not hardcoded (NV-05) | DONE |
| B4-5 | Protected references: 25 of 33 re-recorded after review (roster parts moved −52 dp with sizes unchanged; space adaptations of 3–11 dp documented); Now Playing unchanged; recorded in `design/B4_SHELL_PROTECTED_REFERENCES.md` | APPROVED, DONE |
| B4-6 | Focused verification only; the complete Flutter suite stays deferred to the pre-merge gate (B3-F4) | APPROVED |
| B4-STATUS | **B4 implementation complete, pending full regression and device QA.** Not pushed, not merged | CURRENT |

## Checkpoint B5: immersive profiles (2026-12-08)

| ID | Decision | Status |
|---|---|---|
| B5-1 | **EXPR-B5-PROFILES**: immersive Artist and Album Profiles, presentation only (no schema change, migration, analytics, artwork-record, edition-persistence, track-identity, ordering or playback change). Contract: `design/PROFILES.md` | APPROVED, DONE |
| B5-2 | Artist hero: the 4:3 header photo full-bleed under the status bar and toolbar (the Studio crop unchanged), a large Display-role name; no portrait circle, "Your #1 artist" pill or streams plate. The standing is still computed by the controller (and tested there) | DONE |
| B5-3 | Without a header photo the portrait fills the artist hero (spec 9.4, recognisable artist). Presentation only; supersedes SN-45 "neither stands in" for the hero | DONE |
| B5-4 | Top Tracks kept and improved (editorial heading, See All as its action, rows on the page with hairlines), following the newer B5 brief over spec 9.1; its subtitle drops "not the one above" | DONE |
| B5-5 | Large Play all / Shuffle controls replaced by a compact Play (filled, artwork accent) and Shuffle toggle on both profiles; keys, tooltips and behaviour kept | DONE |
| B5-6 | No pinned title on either profile (spec 11.5): a clear toolbar with control scrims and a top scrim that deepens once scrolled | DONE |
| B5-7 | Album info area: `[edition] · tracks · runtime`, then `genre · date`; missing values left out. The edition is named once (by the selector when shown, else in the summary; a lone Standard edition is not labelled). The REF-15 "Date not set" summary is superseded by omitting a missing date; REF-12a (no borrowed dates) kept | DONE |
| B5-8 | Album cover at its own shape (aspect 0.66–1.78) with a clipped artwork bleed; tracks directly on the page, numbering, disc grouping, credits, menus and selection kept | DONE |
| B5-9 | Hero titles cap scaled text at 72 dp | DONE |
| B5-10 | Protected references: none re-recorded; the protected manifest check reports no change | DONE |
| B5-11 | Focused verification only; the complete Flutter suite stays deferred to the pre-merge gate (B3-F4) | APPROVED |
| B5-STATUS | **B5 implementation complete, pending full regression and device QA.** Not pushed, not merged | DONE (superseded by B6-STATUS) |

## Checkpoint B6: immersive Now Playing and the Studios (2026-12-08)

| ID | Decision | Status |
|---|---|---|
| B6-1 | **EXPR-B6-PLAYER-STUDIOS**: immersive Now Playing, connected mini-player gestures, Artist Studio consolidation, Release Studio presentation. Presentation and interaction only (no playback engine, queue, stream-qualification, analytics, media-session, schema, migration, sync, edition-persistence, track-identity or ordering change). Contract: `design/PLAYER_STUDIOS.md` | APPROVED, DONE |
| B6-2 | Now Playing backdrop: a blurred extension of the cover (decoded at 96 px, blurred once, its own layer) fills the upper 74% behind the status bar with a vivid tone map and a soft status-bar scrim. None under Low effects or Decoration Off; restrained under High contrast | DONE |
| B6-3 | Cover at its own shape (0.66–1.78) inside the layout's square slot, wide covers resting at its foot, with a soft depth shadow where glow is allowed; a High-contrast border; placeholder when missing | DONE |
| B6-4 | No visible "Now Playing" title (redundant); the route is still named for screen readers. Close and More on control scrims | DONE |
| B6-5 | Queue and Lyrics as 48 dp glass capsules (solid with a border under High contrast). No quality badges: Sonus has no verified lossless or hi-res information to show | DONE |
| B6-6 | Swipe down collapses Now Playing (140 dp or a 900 dp/s fling; follows the finger, springs back otherwise; only from the top where the page scrolls; drags starting in the system gesture area are ignored; immediate under reduced motion). Close kept | DONE |
| B6-7 | The mini-player also opens on a deliberate 40 dp upward pull, not only a fling. The open transition stays the existing rise from the bar: a shared-element (hero) flight is not possible because the mini-player is outside the navigator | DONE |
| B6-8 | Protected `now_playing` references (8 goldens + geometry) re-recorded under EXPR-B6-PLAYER-STUDIOS after a full pixel comparison: roster, Home and navigation identical (25 of 25). Record: `design/B6_PLAYER_PROTECTED_REFERENCES.md` | DONE |
| B6-9 | Artist Studio is the one place for artist edits: identity (name, merge, library placement), artwork (banner and portrait with previews; add or replace with the crop editor, reposition, clear), MusicBrainz, and Manage (remove from the library, delete permanently, with their existing confirmations). The Artist Profile keeps a single Studio button in place of its actions menu | DONE |
| B6-10 | Release Studio: a release preview (cover at its own shape), flat section headings, flat song rows with hairlines, quieter track-order tools, cover preview at its own shape. Every key, anchor, flow and ordering rule kept | DONE |
| B6-11 | Track Studio unchanged: it already uses the shared Studio sections; restyling it would only risk its editing contracts | DONE |
| B6-12 | Studios keep Sonus colours; only their previews show the artist's or release's own artwork. Profiles and Now Playing remain artwork-driven | DONE |
| B6-13 | Two roster tests failing since B5 (they read the artist's name from the profile's former bar title) now check the opened profile's own artist | DONE |
| B6-14 | Focused verification only; the complete Flutter suite stays deferred to the pre-merge gate (B3-F4) | APPROVED |
| B6-STATUS | **B6 implementation complete, pending full regression and device QA.** Not pushed, not merged; B7 not started | DONE (superseded by B7-STATUS) |

## Checkpoint B7: Sonus 100, historical charts, Moments and Chart Administration (2026-12-08)

| ID | Decision | Status |
|---|---|---|
| B7-1 | **EXPR-B7-CHARTS-EDITORIAL**: the Sonus 100 as the lifetime chart with a weekly history, Chart Administration, the Moments editorial redesign and the archive in Settings. Contract: `design/CHARTS_EDITORIAL.md` | APPROVED, DONE |
| B7-2 | The Sonus 100 never resets. Ranking unchanged (count, then who reached it first, then id); a corrected song reaches its new count at the correction | DONE |
| B7-3 | Local schema v50, additive only: lifetime week snapshots (songs and albums, recorded once at Sunday 00:00 local close, idempotent, immutable) and the correction ledger. No existing row rewritten; no cloud migration | DONE |
| B7-4 | Weeks before the history began are offered only as labelled reconstructions, never stored; weeks before the first stream are unavailable. A recorded week is never replaced: a later correction adds a "corrected since recorded" note and a separate corrected view | DONE (owner to confirm showing reconstructions) |
| B7-5 | Corrections: remove streams, remove sessions (event level), reset; append-only ledger, atomic, idempotent by request id; undo deactivates the original, so plays made since are kept | DONE |
| B7-6 | One effective total everywhere (Sonus 100, its weeks, Song Stats, lifetime Moments); session removals also leave every other statistic. Finalized weekly charts, published Moments and issued covers are never rewritten | DONE |
| B7-7 | (Closed in code by B7H-1.) **Sync blocker**: the server's archive kinds cannot carry a correction without a server migration (not authorized). Corrections stay on the device and in its backups; signed-in devices are told so and acknowledge it per correction. A synced play cannot resurrect a corrected total | BLOCKER, GATED |
| B7-8 | Chart Administration in Settings → Advanced, shown only where the Sonus 100 is. No new authentication: it edits only this device's data, as permanent deletion does; every mutation has a preview and a confirmation (a reset by typing the title) | DONE |
| B7-9 | Moments: dateline, a TOP STORY lead, day sections, exact story timestamps. Headlines, publishers (Sonus Daily, PulsePop), badges and stored text unchanged. The archive moves to Settings → Listening & Charts | DONE |
| B7-10 | Wording: interface chrome says "Sonus 100" (Weekly Top 100 and Lifetime Albums & EPs where they differ). Headline catalogs, archived covers, identifiers and DB keys unchanged; the cover teaser "Inside: Hot 100 Bulletin" stays (catalog text) | DONE |
| B7-11 | Homecoming not redesigned: its bulletin reads the lifetime Sonus 100's latest week close; covers and the weekly featured artist unchanged | DONE |
| B7-12 | Weekly lifetime snapshots per the B7 brief, not the packed daily snapshots or artists chart of CH-01/CH-02; CH-04's pending semantics decided in `design/CHARTS_EDITORIAL.md` §4 | DONE (owner to confirm against CH-01/CH-02) |
| B7-13 | Protected references: none re-recorded; `test/visual_baselines` unchanged | DONE |
| B7-14 | Focused verification only; the complete Flutter suite stays deferred to the pre-merge gate (B3-F4) | APPROVED |
| B7-STATUS | **B7 implementation complete, pending full regression and device QA.** Not pushed, not merged | SUPERSEDED by B7H-STATUS |

## B7 release hardening (EXPR-B7-RELEASE-HARDENING, 2026-12-08)

| ID | Decision | Status |
|---|---|---|
| B7H-1 | Corrections sync as archive kind `chart_correction`. Server migration 20261208000001 is written, **not deployed**; capability `chart_corrections_v1`. Contract `design/CHARTS_EDITORIAL.md` §5.1. Closes B7-7 in code | DONE (deployment needs authorisation) |
| B7H-2 | A signed-in device changes nothing in Chart Administration until the capability is confirmed (remembered once confirmed). The acknowledgement checkbox is removed. Viewing, playback, library and charts are never blocked | DONE |
| B7H-3 | A reset is zero at its instant, by qualification time. Late or duplicate plays never escape it; later plays count | DONE |
| B7H-4 | Late listening before a recorded week's close marks it `revisedSinceRecorded`. The record is never replaced; a separate "current view" is offered | DONE |
| B7H-5 | The Homecoming Bulletin names lifetime totals as lifetime. "Weekly Top 100" is only for the weekly-streams charts | DONE |
| B7H-6 | The permanent-deletion preview lists the chart corrections and recorded Sonus 100 weeks it removes | DONE |
| B7H-7 | Pre-existing: archive reads were newest first (postgrest default), so pulls longer than one page skipped older records. Fixed, with a one-time catch-up per kind | DONE |
| B7H-STATUS | **Hardening complete; the full Expression regression suite can begin.** Not pushed, not merged. Then device QA; production use of cross-device corrections waits for the migration's deployment | CURRENT |

## Final acceptance polish (EXPR-1.5-FINAL-POLISH, 2026-12-08)

| ID | Decision | Status |
|---|---|---|
| FP-1 | More route stacking fixed: More opens one sheet; a More entry, Search and Imports each push once; a primary destination closes the sheet (`app_shell_route_dedup_test.dart`) | DONE |
| FP-2 | **Weekly-chart Moments retired** (supersedes `design/CHARTS_EDITORIAL.md` §2.1, which kept weekly Moments generating). Chart weeks starting on or after Sunday 6 Dec 2026 (local) make no weekly-chart Moments (`ChartFinalizationService.weeklyMomentsRetiredFromWeekStartUtc`, `ChartsScope.weeklyMomentsRetiredFromLocal`). Weekly snapshots are still finalized and stored. Earlier weeks keep their rules even when finalized late. Stored and published Moments, covers and listening are untouched; the catalogs, editorial desk and legacy goldens are unchanged. The lifetime Sonus 100 Moments (`AllTimeMomentService`) continue. New-release debut stories now come only from lifetime debuts | DONE |
| FP-3 | Moments empty states no longer speak of a "chart week" (a resetting chart) | DONE |
| FP-4 | Chart Administration: Sonus 100 order (its positions, then the engine rule: streams, then the song that reached its count first, then id); cover artwork; "Choose by date and time" for session removal. Nothing is applied without preview and confirmation | DONE |
| FP-5 | Rank movement is spoken in positions ("Up 1 position", "Unchanged"), never as a percentage; the visible "+4% position" note is not read | DONE |
| FP-6 | Settings describes sync from the real contracts: history, playlists, lyrics and organization sync; chart corrections once the cloud supports them; weekly charts, recorded Sonus 100 weeks and the Cover Archive stay on the device | DONE |
| FP-7 | New Song covers read "SONUS 100 NOW" (Artist: "on the Sonus 100 now"); archived issues keep their stored weekly wording | DONE |
| FP-8 | Version name 1.5.0 (pubspec only); versionCode still from `tool/build-release.ps1` | DONE |
| FP-9 | FLO "Small Doses" correction (15 Nov, after 07:42 local): 29 sessions, 32 → 3, Sonus 100 #3 → #95 (real engine, on a copy). **Not executed**: it needs the owner's confirmation, and a signed-in device waits for the `chart_corrections_v1` deployment (or the owner corrects while signed out) | AWAITING OWNER |
| FP-10 | Header: Option C, a transparent top overlay. There is no strip. The waveform S, Search and Imports float over the page (scrims only over Home's artwork; opaque in High Contrast), and the full-bleed Living Magazine cover keeps its text below the inset. Other pages, including the Library roster, are placed as before. The overlay fades on Home scroll (instant under Reduce motion, never with a screen reader). Options A (Search in the dock) and B (Search and Imports in More) were rendered and rejected (`design/NAVIGATION_OPTIONS.md`). Only on branch `expr-1.5-shell-options` | AWAITING OWNER (protected references) |
| FP-11 | Mini-player in the dock: shares the dock's surface; controls use the theme's playback colour; artwork is only a faint wash and the progress line; no wash in High Contrast, Low effects or Decoration Off. Only on branch `expr-1.5-shell-options` | AWAITING OWNER (protected references) |
| AR-1 | **EXPR-1.5-ACCEPTANCE navigation**: recommended and default on `expr-1.5-acceptance` is `ShellChrome.overlayTray`, C's top overlay plus the brief's Option B. More unfolds Tracks, Playlists and Settings as a second dock row that rises over the page (no sheet, no reflow; Back folds it). Header, A, first-pass B, expanded-dock B and C with the sheet are kept for comparison (`design/NAVIGATION_OPTIONS.md`) | AWAITING OWNER (visual sign-off, protected references) |
| AR-2 | **Mini-player palette** (item 7): when an artwork's leading colour is near-neutral (HCT chroma < 24), the scheme seeds from the most distinctive candidate with chroma ≥ 36 and ≥ 3% of the pixels; vivid covers unchanged, pure greys keep the theme (`sonus_artwork_palette.dart`, shared protected) | AWAITING OWNER (protected references, `ACCEPTANCE_PROTECTED_REFERENCES.md`) |
| AR-3 | **Homecoming "This Week's Top 10"** (item 8): weekly streams, the current week once ≥ 5 songs rank, otherwise last week's final chart (labelled), never lifetime totals; "View Full Sonus 100" link removed; new-cover teaser "Inside: This Week's Top 10". Reverses B7-11 and B7H-5 for this section only; supersedes B7-10's teaser rule for new covers. Archived issues store no Top 10 and are unchanged (`design/HOMECOMING_WEEKLY_TOP10.md`) | IMPLEMENTED; wording and the 5-song threshold AWAITING OWNER |
| AR-4 | **Chart movement** (items 20-23): journeys start at the first ranked position (Top 200); a debut or re-entry shows its move since entering at once ("+68 · since entering at #190"); badges TOP 100 DEBUT, BUBBLING UNDER DEBUT, RE-ENTRY, PEAK; LIVE once as the chart status (was CURRENT). Moments story statuses unchanged | IMPLEMENTED (wording AWAITING OWNER) |
| AR-5 | **Chart Journey** (items 24-26): Daily and Intraday views; intraday = positions observed on the song's own plays today (falls never drawn); gold rings for climbs ≥ 5/10/15 (default 10, device preference) | IMPLEMENTED (wording AWAITING OWNER) |
| AR-6 | **Song stream milestones** (item 29): from a per-install start recorded once (`charts.moments.milestone_cadence_1_5_from_utc`), 25, 50, then every 50 without end, told by PulsePop with approved lines; earlier milestones keep their cadence, publisher and words (`design/MOMENTS_MILESTONES.md`) | IMPLEMENTED |
| AR-7 | **Edition order/completion and artist fastest records** (items 30-31; superseded in part by AR-14): detection only, thresholds 25/50/100; 14 proposed headline lines; needs its own start recorded after approval. Corrections never fire, move or re-fire any milestone (item 32, tested) | DETECTION IMPLEMENTED; wording AWAITING OWNER |
| AR-8 | **Import review reconciler** (item 13): missing reasons clear when the value is present; uncertain reasons only on user-confirmed provenance after flagging; alternate recording and tags-name-another-release never auto-clear; runs at startup, after library edits and before counts. Real-data dry run: 293 stale track-number reasons clear, 0 reviews resolve (all 353 still have guessed artist/album) (`design/IMPORTS_REVIEW.md`) | IMPLEMENTED; how users confirm guessed values AWAITING OWNER |
| AR-9 | **Compact help** (items 14, 39): shared `SonusInfoButton` / `showSonusInfoSheet`; Imports instructions and the review explanation moved into sheets; errors and warnings stay on the page | IMPLEMENTED (wording AWAITING OWNER) |
| AR-10 | **Insights rails and Pulse** (items 15-17, 19): artwork rails replace ranking bars (metric menu, Top 5/10/25 and detail kept; editions never double-counted; "N songs · M releases" counts what was heard); Pulse selection glow/marker, cross-faded total, "Open {month}" action, all gated by accessibility settings (`design/INSIGHTS_RAILS.md`) | IMPLEMENTED (wording AWAITING OWNER) |
| AR-11 | **Legacy Home retired** (item 18): Settings and the failed-cover fallback no longer offer it; a stored `legacy` (or unknown) value opens the Living Magazine and is left unrewritten; the Legacy Home code is kept for tests and rollback | IMPLEMENTED |
| AR-12 | **Now Playing V2** (item 12): artwork environment fading into the controls with a contrast-capped scrim, larger cover, quiet Queue/Lyrics at the row ends (Lyrics only with lyrics), High Contrast opaque and bordered; close, swipe-down, transitions and all playback behaviour unchanged (`design/NOW_PLAYING_V2.md`) | IMPLEMENTED; AWAITING OWNER (protected references) |
| AR-13 | **Navigation amendment** (2026-12-09, EXPR-1.5-ACCEPTANCE-CLOSURE). The owner first granted EXPR-1.5-ACCEPTANCE-SHELL for AR-1 with the closure fixes and the restored mini-player tint. Then, before anything was committed, the owner amended it: **More is removed**, and all seven destinations (Home, Sonus 100, Library, Insights, Tracks, Playlists, Settings) are reached directly from the floating dock. Search and Import stay in the top overlay. The dock, its atmosphere and the mini-player integration are kept; targets stay at least 48 dp; names are not permanently hidden; the roster's geometry and content space are kept. The shell re-record made under the first approval was kept as evidence and not committed (`ACCEPTANCE_PROTECTED_REFERENCES.md`) | AWAITING OWNER (seven-destination options with real renders, then the final navigation approval) |
| AR-14 | **Owner decisions, 2026-12-09 (after `e6601d7`).** Navigation: **Option A** (`sevenSelectedLabel`: one row of seven, only the current destination labelled) is the preferred final solution, keeping the dock background, shape, selected styling and the artwork-tinted mini-player. It becomes the default, and keyboard Tab focus must reach the dock. The protected references are re-recorded only after the owner reviews the S26 and 2x boards and grants the precise approval. Now Playing: the r5 adaptive artwork is the right direction; boards are reviewed before the eight references are re-recorded. Wording approved: the "Song titles are correct too" switch and its explanation (W-I-31), off by default; "Climbs 10+" as the default, with 5+ and 15+ available; the visible Album "Play" label. Milestones: lines ED-d1, ED-d2, EC-d1, EC-d2, EX-d1, EX-d2, EXC-d1, FR-d1 and FR-d2 are approved. The other ten proposed lines, including "Clean sweep!", are not adopted. The badges EDITION MILESTONE, EDITION COMPLETE, DELUXE EXTRAS and SPEED RECORD are approved. **The first eligible artist song to set a fastest-to-threshold benchmark is also told (FR-d1)**, which replaces the earlier "first song only sets the record". Thresholds are 25, 50, 100, 150, 200, then every 50 without end; Standard, Deluxe and Deluxe-exclusive stay distinct; historical publication, timestamps and deduplication are preserved. Cloud: the local Supabase staging run (`supabase/deploy/20261208000001_staging_runbook.md`, Run 2026-12-09) is accepted as evidence; production deployment remains unauthorised | APPROVED (wording, direction); protected references AWAITING OWNER |
| AR-15 | **Final visual approvals and release scope** (2026-12-09). The owner reviewed the image package and granted **EXPR-1.5-ACCEPTANCE-SHELL** (amended, Option A) and **EXPR-1.5-ACCEPTANCE-NOW-PLAYING** (r5). The protected references are re-recorded (`ACCEPTANCE_PROTECTED_REFERENCES.md`, FINAL). Release scope: Expression 1.5 includes the Stage 1 persistence tests; **Stage 2 (`stage2-moment-records`) stays separate**, with no merge and no deploy, as a follow-up update with release blockers recorded in `MILESTONE_PERSISTENCE.md` | APPROVED; protected references RECORDED |

## Refinement: Profile Title Typography (EXPR-1.5-REFINEMENT, 2026-12-09)

| ID | Decision | Status |
|---|---|---|
| PT-1 | Per-entity hero title styles on exactly three surfaces (Artist Profile name, Album/Release title with edition overrides, Song Stats title); every other surface untouched; the default title stays pixel-identical to `53492e2`. Contract: `design/TYPOGRAPHY.md` (Profile Title Typography) | DONE |
| PT-2 | **Option A: local schema v51** (`entity_title_styles`, `typography_assets`), additive, app-only. Downgrade: an older build cannot open a v51 database or restore a v51 backup. Milestone persistence Stage 2 moves to v52 | DONE (local; no cloud or production migration) |
| PT-3 | Local backup carries the styles, the asset rows and a `typography/` folder (content addressed, verified, deduplicated, damaged or missing files skipped, unsafe entries refused); older backups still restore; not cloud-backed | DONE |
| PT-4 | Imported TTF/OTF fonts and PNG wordmarks: checked first, a permission confirmation stored with the asset, local only (never uploaded, never in `artwork_assets`, a synced table or `sonus/artwork/`); SVG out of scope | DONE |
| PT-5 | Wordmarks are tied to the exact title; after a rename the letters are drawn and the editor and Studio row say "Lettering is for '<old title>' — update or remove". High contrast and text 1.6+ draw letters. New UI wording awaits owner approval | DONE, wording pending approval |

## Standing rules

- No push, merge, pull request, deployment, phone installation or cloud change without the owner's authorization. Silence is not authorization.
- Protected visual baselines are never re-recorded without a named approval. The legacy Moments goldens are never regenerated.
- Finalized charts, published Moments, listening history and recording identities are protected.

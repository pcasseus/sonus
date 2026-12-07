<!--
Source: the user's "Master Implementation Brief for Claude Code" (2026-12-07),
transcribed verbatim. One edit for the public repository: the local machine
path on the Repository line is replaced by "the `sonus_next` checkout".
Decisions taken after the brief live in DECISION_REGISTER.md and override
it where they differ.
-->

# SONUS APP UPDATE 1.5 — EXPRESSION
## Master Implementation Brief for Claude Code

**Project:** Sonus  
**Repository:** the `sonus_next` checkout — verify current path before working  
**Release:** App Update 1.5 — Sonus Expression  
**Status:** Approved design direction; implementation pending  
**Predecessor:** App Update 1.4 — Homecoming: The Living Magazine, merged through PR #57  
**Development approach:** Audit first, implement in scoped stages, preserve existing functionality.

---

# 1. PROJECT OBJECTIVE

Sonus Expression is a comprehensive visual redesign of the existing Flutter application.

The objective is to establish Sonus as a recognizable, premium, personalized pop-culture music experience, rather than a collection of independently styled utility screens.

The visual identity draws from:

- Music and fashion magazines.
- Billboard-inspired charts.
- Pop-culture journalism and social news.
- Video-game roster selection.
- Artist promotional campaigns.
- Album packaging and record sleeves.
- Cinematic music playback.
- Personalized music analytics.

These references are intentional. Different Sonus features should have different presentation identities while remaining part of one cohesive application.

Expression should prioritize:

1. A permanent Sonus brand identity.
2. Replacement of the existing nine-theme lineup.
3. A significantly expanded typography system.
4. More deliberate and expressive decorations.
5. Reorganized global navigation.
6. Immersive Artist Profiles.
7. Immersive Album Profiles.
8. Redesigned Now Playing and mini-player.
9. Editorial Sonus Moments.
10. Consolidated Artist and Album Studios.
11. Sonus 100 branding.
12. Minimal, specifically authorized Library adjustments.
13. Preservation of the completed Homecoming experience.
14. Accessibility, performance, reliability, and responsive design.

**Expression is not authorization to rewrite Sonus's database, playback engine, chart history, import architecture, account system, or synchronization contracts.**

Existing domain functionality should be reused wherever possible.

---

# 2. EXECUTION RULES

Before writing implementation code:

1. Confirm the repository is on the correct merged baseline.
2. Verify the working tree is clean.
3. Inspect the existing application architecture.
4. Identify the relevant widgets, controllers, services, repositories, routes, theme tokens, and tests.
5. Identify existing reusable Homecoming visual components.
6. Identify screens and services whose behavior must remain unchanged.
7. Produce a source-grounded implementation map.
8. Divide implementation into independently testable checkpoints.

Do not assume old file paths or widget names still exist.

Locate the actual files in the current repository.

Do not create duplicate implementations where existing abstractions already solve the problem.

Do not perform destructive migrations or remove persistent data without an explicit compatibility strategy.

**Do not implement the entire update in one massive coding pass.**

Use the final approved visual specifications as the design authority, then implement by workstream.

For unresolved brand colors, font selections, or detailed layout choices, produce reviewable previews or proposals rather than silently inventing permanent design decisions.

---

# 3. SONUS BRAND IDENTITY

## 3.1 Brand philosophy

Sonus is a personal pop-culture music universe.

The product should feel:

- Editorial.
- Cinematic.
- Immersive.
- Expressive.
- Modern.
- Personal.
- Premium.
- Musically driven.

Avoid excessive dashboard styling, indiscriminate glass containers, repetitive cards, heavy outlines, and generic utility-app presentation.

Not every screen needs to look like a magazine.

Instead, each major destination should have a recognizable design role.

| Destination | Identity |
|---|---|
| Home | Living music magazine |
| Library | Game-roster-inspired music selection |
| Sonus 100 | Professional personal music charts |
| Moments | Personalized music-news publication |
| Insights | Music analytics and reporting |
| Artist Profile | Artist editorial feature |
| Album Profile | Immersive record/album campaign |
| Now Playing | Cinematic music environment |
| Studios | Creative editing workspaces |
| Settings | Organized Sonus control center |

These experiences must share a coherent visual foundation.

## 3.2 Core brand palette

The existing Waveform S logo remains the official Sonus mark.

Its visual identity uses:

- Charcoal / near-black.
- Electric blue with a slight periwinkle quality.
- Rose pink.
- Light neutral text.

The logo's blue should not be incorrectly interpreted as cyan or purple.

Preserve the existing brand mark unless a separate explicit redesign is approved.

**The final Sonus palette is not fully locked yet.**

Start with the existing logo colors as reference values. Build a reviewable core palette and token proposal rather than hardcoding arbitrary permanent brand colors.

The previous spray-paint/skater aesthetic should not dictate the new application's entire presentation.

Sonus can retain recognizable blue and pink branding while adopting a more sophisticated editorial design language.

## 3.3 Brand tokens

Create or refine shared design tokens for:

- Backgrounds.
- Foreground text.
- Secondary text.
- Accent colors.
- Borders.
- Dividers.
- Navigation surfaces.
- Control states.
- Glass surfaces.
- Shadows.
- Glow.
- Corner radius.
- Spacing.
- Typography.
- Animation duration and easing.
- Accessibility overrides.

Tokens must work with the existing appearance and persistence architecture.

Avoid scattering raw color constants and visual styling rules throughout unrelated screens.

---

# 4. VISUAL OWNERSHIP CONTRACT

This is one of the most important architectural requirements.

Sonus must distinguish between global themes, editorial categories, and artwork-driven immersive presentations.

## 4.1 Sonus-controlled surfaces

These screens should use the currently selected Sonus theme:

- Sonus 100.
- Insights.
- Tracks.
- Playlists.
- Search.
- Settings.
- Global application navigation.
- Shared menus and dialogs.
- Artist Studio controls.
- Album Studio controls.
- General application utilities.

The active Sonus theme determines shared interface colors, typography defaults, surfaces, and controls.

## 4.2 Editorial category colors

The Living Magazine uses fixed category identities:

| Category | Required color identity |
|---|---|
| Artist Headliner | RED |
| Top Song | BLUE |
| Top Album | GOLD |

**The Artist Headliner's existing pink coloring must become red.**

Song remains blue.

Album remains gold.

These editorial colors must not be replaced with dominant colors extracted from individual covers.

They are stable editorial category identifiers.

The actual color values should be finalized within the brand system and checked for contrast.

Homecoming's existing content generation, magazine navigation, statistics, and cover logic must remain intact.

Only authorized global-shell adjustments and this explicit editorial color correction are in scope for Home.

## 4.3 Artist and Album Profiles

Artist Profiles and Album Profiles use their own artwork-driven visual presentation.

These pages should be allowed to override the global Sonus color scheme for their immersive surfaces.

Use their respective artwork to inform:

- Background atmosphere.
- Ambient gradients.
- Color washes.
- Lighting.
- Text contrast.
- Artwork transitions.
- Decorative accents.

Do not blindly use the most dominant image color.

Apply controlled palette extraction, contrast normalization, or established fallback logic.

The goal is a coherent artistic environment, not a randomly colored interface.

## 4.4 Artist and Album Studios

Studios use a hybrid rule:

**Editing interface:** Global Sonus theme.

**Creative preview:** Actual artist or album presentation.

Editing controls must remain consistent and readable regardless of the artwork being edited.

## 4.5 Now Playing

Now Playing uses artwork-driven atmosphere with a consistent Sonus interaction system.

Its background and atmospheric tints follow the currently playing track's artwork.

Transport controls, gestures, accessibility, and behavior remain consistent.

## 4.6 Library exception

The Library selection page is a protected visual surface.

Its established game-roster identity must be preserved.

Only the specific modifications described in Section 10 are authorized.

---

# 5. APPEARANCE SYSTEM REBUILD

## 5.1 Retire the existing visual theme lineup

The current themes are:

1. Concrete & Spray.
2. Kickflip.
3. After Hours.
4. Y2K Replay.
5. Neon Mixtape.
6. 2017 Haze.
7. Monochrome.
8. Daylight.
9. Evergreen.

These visual themes are being retired from the new user-facing theme catalog.

However, do not immediately delete the underlying technical appearance infrastructure.

Preserve and reuse functional components such as:

- Theme persistence.
- Theme switching.
- Appearance settings.
- Scheduled themes.
- Accessibility settings.
- Contrast handling.
- Reduced-motion controls.
- Existing theme-controller contracts where appropriate.

Implement backward-compatible preference migration or fallback for users with previously selected themes.

The replacement theme names, palettes, and count must be reviewed before they are finalized.

## 5.2 New theme organization

Investigate a curated family-based structure:

- Editorial.
- Electric.
- Atmospheric.
- Minimal.
- Retro / Experimental.

These are proposed families, not a requirement to ship exactly five themes.

Every selected theme should still look unmistakably like Sonus.

Avoid making each theme feel like an entirely different application.

## 5.3 Theme previews

Redesign Appearance Settings so users can meaningfully preview visual changes.

Instead of showing only a few colored circles, provide previews resembling actual Sonus UI.

Potential preview surfaces:

- Global navigation.
- Chart ranking.
- Music headline.
- Mini-player.
- Section typography.
- Buttons and controls.

Preview changes before permanently applying them.

Preserve clear Apply, Cancel, and Reset behavior where appropriate.

---

# 6. TYPOGRAPHY SYSTEM

Typography is a major Expression priority, not a minor settings adjustment.

The current three modes—Street Bold, Editorial, and Classic UI—are insufficient for the intended level of customization.

Create a larger, organized typography catalog.

## 6.1 Typography roles

Separate typography by purpose.

**Interface typography**

Used for buttons, controls, menus, metadata, settings, and ordinary text.

**Display typography**

Used for large featured titles, magazine-style content, and major headings.

**Editorial typography**

Used for articles, sections, music stories, and decorative editorial presentation.

**Artist / Album typography**

Used for immersive profile headings and album identity.

**Accent typography**

Used sparingly for special artistic treatments.

A user should not need to replace every application's font just to change the style of a featured headline.

## 6.2 Font customization

Support multiple curated typefaces within appropriate roles.

Aim for a substantially larger selection than the current three presets.

However:

- Do not add fonts blindly.
- Verify redistribution and embedding licenses.
- Avoid excessive font bundle sizes.
- Avoid rendering performance regressions.
- Preserve support for large text and accessibility.
- Provide fallback fonts.
- Ensure long names do not overflow.

Where possible, share typography tokens across screens.

## 6.3 Artist and Album wordmarks

Explore custom artist display fonts and album-specific title treatments.

Allow independent presentation settings where supported.

For artwork that already contains a designed title or artist wordmark, avoid unnecessary duplicate typography.

Design should accommodate both:

1. Text rendered by Sonus.
2. Typography embedded within the original artwork.

---

# 7. DECORATION AND ATMOSPHERE

Replace the limited decoration presentation with a more complete visual system.

Possible effects include:

- Magazine divider lines.
- Decorative framing.
- Soft gradients.
- Ambient background colors.
- Fine grain or texture.
- Subtle glow.
- Atmospheric lighting.
- Edge fading.
- Vignettes.
- Soft glass.
- Editorial underlines.
- Purposeful geometric elements.
- Optional parallax or restrained movement.

Retain configurable decoration intensity, but review its final presentation.

Avoid applying every decorative effect everywhere.

Large headings and immersive features may use stronger effects.

Dense song lists and settings forms should generally remain restrained.

High contrast, reduced motion, and low-effects settings must be respected globally.

---

# 8. GLOBAL APP SHELL AND NAVIGATION

## 8.1 Remove the horizontal top destination tab row

The existing scrolling top navigation includes destinations such as:

- Home.
- Hot 100.
- Insights.
- Tracks.
- Library.
- Playlists.
- Settings.

The destination tab strip should be removed from the top of the app.

Its replacement should free substantial vertical space for content, particularly the Homecoming magazine.

## 8.2 Floating bottom navigation

Design a consolidated floating bottom navigation system.

It should:

- Preserve access to all existing destinations.
- Support quick thumb navigation.
- Respect Android system gesture areas.
- Remain visually consistent across Sonus-controlled screens.
- Avoid obstructing content.
- Work with the mini-player.
- Handle long or numerous destinations without crowding.
- Support accessibility and large-text settings.

Do not simply squeeze every existing top tab into a tiny row of bottom icons.

Audit the existing destination structure and propose the appropriate number of primary destinations, with secondary navigation accessible through a deliberate mechanism.

The exact final layout is subject to visual approval.

## 8.3 Shared application header

Review the Sonus logo, search action, add/import action, and Settings access.

The header should feel cleaner and take up less vertical space.

Preserve existing functionality.

## 8.4 Mini-player integration

The bottom navigation must coordinate with the mini-player.

Avoid two oversized floating bars permanently covering screen content.

Provide safe bottom padding for lists and content surfaces.

## 8.5 Homecoming protection

The Homecoming Living Magazine is complete.

Do not rebuild its editorial content or underlying feature logic.

Only accommodate the shared navigation/header changes and explicitly requested category-color correction.

---

# 9. ARTIST PROFILE REDESIGN

The current Artist Profile is too dashboard-oriented.

The objective is a significantly more immersive, open, artwork-driven artist experience.

## 9.1 Remove the following profile elements

Remove from the Artist Profile presentation:

- The "Your #1 artist" badge.
- The glass listening-summary box.
- The redundant stream and listening-duration summary.
- The circular artist portrait overlapping the hero.
- The large Play All button.
- The Shuffle button.
- The Top Tracks section.

The underlying listening statistics should remain stored and available elsewhere.

These changes must not delete artist analytics or alter playback systems.

## 9.2 New artist hero

Prioritize:

- Large artist header photography.
- Atmospheric artwork transitions.
- Artist name and identity.
- Customizable title presentation.
- Open space.
- Strong visual hierarchy.

The hero should feel like an editorial artist feature rather than a statistics panel.

## 9.3 Discography

Preserve artist-discography functionality.

Continue supporting:

- Albums.
- EPs.
- Singles.
- Live releases.
- Collaborations.
- Structured artist relationships.
- Existing navigation.

Preserve distinction between primary releases and collaboration appearances.

Avoid replacing all discography sections with oversized glass containers.

## 9.4 Artwork fallback

Handle artists with:

- Full header artwork.
- Only a portrait.
- Only release artwork.
- Missing artwork.

The page must remain readable and functional in all cases.

## 9.5 Profile editing

Artist-profile editing actions must be consolidated into Artist Studio, as defined in Section 13.

---

# 10. LIBRARY — STRICT VISUAL PROTECTION

The existing Library selection page is already approved.

It uses a distinctive game-roster-inspired design.

**Do not redesign this page.**

Preserve:

- Artist roster presentation.
- Selected artist layout.
- Artist thumbnails.
- Rankings.
- Search.
- Sorting.
- A–Z controls.
- SELECT ARTIST action.
- Current graphic treatments.
- Existing interaction behavior.

Two explicit changes are permitted.

## 10.1 Remove the featured-artist statistics outer container

Remove the outer white/glass border or container surrounding the selected artist's stat cluster.

Retain the underlying contents:

- Releases.
- Songs.
- Streams.
- Listening duration.
- Top Track.

Preserve their internal layout wherever possible.

Only remove the unnecessary enclosing visual frame.

## 10.2 Accommodate navigation changes

Because the top tab row is being removed, adjust top spacing to use the newly available area.

Do not use this as an opportunity to redesign the roster.

Preserve responsiveness and prevent bottom navigation overlap.

All additional Library visual changes require separate approval.

---

# 11. ALBUM PROFILE REDESIGN

The Album Profile should become an immersive, artwork-driven release experience.

## 11.1 Artwork presentation

Increase the album artwork's prominence substantially.

The opening composition should dedicate approximately the upper half of the visible screen to the release identity.

Allow artwork or its extended atmosphere to bleed naturally into the lower screen.

Support different visual compositions:

- Dark artwork.
- Bright artwork.
- Portrait-oriented promotional imagery.
- Square cover artwork.
- Artwork containing integrated title typography.
- Minimalist covers.
- Artwork with complex visual subjects.

Do not force all albums into one identical composition.

## 11.2 Album metadata

Consolidate repeated information.

The profile should display:

- Version or edition (Standard / Deluxe / other).
- Track count.
- Total runtime.
- Genre.
- Release date.

Use interpunct separators where appropriate.

Example:

**Standard • 11 tracks • 33 min**

**Pop • January 16, 2026**

Allow wrapping into two visually balanced rows on narrow screens.

Do not squeeze long metadata into an unreadable single line.

## 11.3 Edition switcher

Preserve Standard/Deluxe/alternate edition switching.

Position the edition selector near the upper release information, either above or below the metadata based on the approved visual layout.

Avoid duplicate edition titles, repeated counts, and unnecessary labels.

Preserve correct edition-specific artwork, dates, song membership, and order.

## 11.4 Tracklist

Remove the oversized glass container surrounding the entire tracklist.

Tracks should appear directly over the album's background or atmospheric surface.

Use:

- Subtle dividers.
- Clear track numbering.
- Readable titles.
- Appropriate featured artist labels.
- Track duration.
- Overflow actions.
- Current playback indicators.

Preserve playback behavior, queue operations, and edition membership.

## 11.5 Scrolling header

Remove the intrusive locked/sticky title presentation currently shown when scrolling.

Provide a minimal accessible navigation affordance without the visually heavy pinned-title behavior.

The transition from artwork to tracklist should feel natural.

## 11.6 Avoid redundant controls

Do not repeat title, edition, track count, duration, or release date unnecessarily.

Keep essential playback entry points available without adding back oversized control bars that dominate the release presentation.

---

# 12. NOW PLAYING AND MINI-PLAYER

This is one of Expression's major visual workstreams.

## 12.1 New direction

The full player should feel like a cinematic environment derived from the current music.

Replace the separate square-artwork-and-flat-background appearance with an immersive artwork-first composition.

Use:

- Full-bleed or extended artwork.
- Artwork-derived atmosphere.
- Controlled gradients.
- Soft blur.
- Gentle fade transitions.
- Premium glass controls.
- Clear typography.
- Consistent contrast.

## 12.2 Glass usage

Glass is appropriate for Now Playing.

However, avoid thick, boxy, heavily outlined glass cards.

Prefer:

- Lightweight translucent surfaces.
- Gentle blur.
- Rounded control treatments.
- Subtle highlights.
- Minimal borders.

The player should feel layered, not boxed in.

## 12.3 Artwork colors

Extract or derive controlled visual colors from the selected track's artwork.

Use these for:

- Ambient background tint.
- Soft lighting.
- Selected controls.
- Progress accent.
- Gentle atmospheric effects.

Ensure artwork color changes do not compromise readability.

## 12.4 Full-player layout

Preserve:

- Song title.
- Artist.
- Album context.
- Progress and scrubbing.
- Elapsed and remaining time.
- Shuffle.
- Previous.
- Play/pause.
- Next.
- Repeat.
- Queue.
- Lyrics entry point, where supported.
- Existing playback menus.

Reorganize the controls into a coherent hierarchy.

Do not fabricate audio-quality indicators such as Lossless unless the playback pipeline can substantiate them.

## 12.5 Connected swipe gestures

**Mini-player swipe up:** Expand into the full Now Playing screen.

**Full-player swipe down:** Collapse into the mini-player.

This should resemble one continuous surface transitioning between states.

Animation goals:

- Artwork scales and moves smoothly.
- Background atmosphere transitions naturally.
- Extra controls fade in or out.
- Playback never interrupts.
- Gesture behavior remains predictable.

Include interruption handling and accessibility alternatives.

Reduced-motion users must receive an appropriately simplified transition.

## 12.6 Playback safety

Do not rewrite the playback engine simply to achieve a visual animation.

Preserve queue state, seeking, shuffle/repeat, session tracking, qualified listening analytics, and Android Media Session integration.

---

# 13. ARTIST STUDIO REDESIGN

Artist Studio should become the central workspace for editing artists.

## 13.1 Move editing actions from Artist Profile

Move the following existing profile menu operations into Studio:

- Library placement.
- Edit artist name.
- Change banner/header artwork.
- Reposition banner.
- Clear banner.
- Change portrait.
- Reposition portrait.
- Clear portrait.

Retain library removal/deletion operations only in appropriate, clearly protected management flows.

Do not duplicate the moved operations across multiple menus unnecessarily.

## 13.2 Consolidate related operations

Rather than creating one oversized list for every action, organize Studio into clear sections.

Suggested sections:

**Profile Appearance**
- Header image.
- Positioning.
- Title typography.
- Atmosphere.
- Layout preview.

**Artwork**
- Portrait.
- Header.
- Artwork changes and cropping.

**Identity**
- Artist name.
- Merge identity.
- Structured metadata.

**Library Organization**
- Placement.
- Relationships.
- Primary releases.
- Collaborations.

**Metadata**
- MusicBrainz lookup.
- Review.
- Existing provenance and authority controls.

## 13.3 Live profile preview

Add a preview representing the artist's actual profile.

Where practical, preview:

- Artwork changes.
- Banner repositioning.
- Typography.
- Title placement.
- Atmospheric color.
- Layout variants.

Preview state must remain separate from committed changes until explicitly applied.

Support cancellation and reset.

Preserve the existing permanent artist identity and related references.

## 13.4 Studio visual language

Studio controls use the Sonus theme.

The embedded artist preview uses the artist-specific atmosphere.

Avoid generic oversized grey cards for every setting.

Make the workspace more compact, organized, and visually engaging without sacrificing usability.

---

# 14. ALBUM STUDIO / EDIT RELEASE REDESIGN

The current Edit Release screen is functional but excessively long and visually crowded.

The objective is a compact, organized, responsive editing workspace.

## 14.1 Reorganize into logical groups

Suggested organization:

**Overview**
- Artist/project.
- Release identity.
- Genre.
- Release type.
- Release date.
- Live status.
- Leak status.
- Kind.

**Editions**
- Edition selector.
- Add edition.
- Rename/change edition type.
- Change primary edition.
- Delete edition.
- Edition-specific artwork and dates.

**Tracklist**
- Song membership.
- Disc management.
- Automatic numbering.
- Track ordering.
- Drag-and-drop.
- Select/move actions.

**Artwork & Appearance**
- Replace cover.
- Crop.
- Zoom.
- Reposition.
- Remove artwork.
- Preview cover presentation.

**Metadata**
- MusicBrainz matching.
- Proposed changes.
- Provenance and authority.

## 14.2 Reduce clutter

Consolidate related buttons.

For example, edition actions should not all require large independent controls occupying multiple vertical rows.

Use contextual menus for secondary operations and clearly separated destructive actions.

Place closely related actions side by side where screen width permits.

Allow responsive wrapping on narrower screens.

## 14.3 Edition safety

Maintain correct Standard/Deluxe relationships.

Preserve:

- Permanent song identities.
- Edition membership.
- Primary edition assignment.
- Artwork per edition.
- Correct release dates.
- Track order.
- Disc numbering.

Do not accidentally propagate edition-specific changes into unrelated editions.

## 14.4 Track-order editor

Preserve all existing reordering capabilities.

Improve:

- Button spacing.
- Drag handles.
- Disc indicators.
- Title wrapping.
- Multi-select layout.
- Numbering visibility.
- Long-track-name behavior.

No horizontal overflow should occur on the target Android device under ordinary font settings.

Provide accessible alternatives to drag gestures.

## 14.5 Live release preview

Add a preview tied to the selected edition.

It should display a representative version of the new Album Profile, including artwork, atmosphere, typography, and edition metadata.

Editing controls use Sonus branding.

The preview uses the release's artwork identity.

## 14.6 Retain metadata integrity

Preserve:

- User overrides.
- Confirmed review decisions.
- Field-level authority.
- MusicBrainz integration.
- Existing cloud sync.
- Database compatibility.
- Permanent IDs.

Never allow a visual Studio redesign to silently change metadata precedence.

---

# 15. SONUS 100 BRANDING

Across the application, retire the visible name:

**Hot 100 / Sonus Hot 100**

Replace it with:

**Sonus 100**

Use **Sonus Top 100** where a descriptive phrase is more appropriate.

Apply consistently to:

- Navigation.
- Chart headings.
- Home editorial text.
- Moments.
- Insights references.
- Chart detail views.
- Settings descriptions.
- Accessibility labels.
- User-visible notifications.
- Shareable presentation text.

Do not blindly rename database tables, stable identifiers, serialized keys, public APIs, or migration history merely for cosmetic consistency.

Internal renames require a separate compatibility review.

---

# 16. WEEKLY CHART AUDIT — REQUIRED BEFORE ALTERING BEHAVIOR

A major conceptual mismatch was identified in previous planning.

The intended primary Sonus 100 is a **cumulative all-time chart**.

It should not reset its ranking totals weekly.

The intended historical model records periodic snapshots of the cumulative leaderboard.

Example:

- Monday: Snapshot of cumulative ranking.
- Tuesday: Another cumulative snapshot.
- Wednesday: Another cumulative snapshot.
- End of week: Historical weekly reference snapshot.

These snapshots document movement and longevity while lifetime streams continue accumulating.

## 16.1 Required audit

Determine:

1. Which chart currently uses lifetime qualified streams.
2. Which chart uses weekly-only streams.
3. How daily and weekly snapshots are stored.
4. How weeks-on-chart is calculated.
5. How peak position is calculated.
6. How No. 1 streaks and total days are calculated.
7. Which services generate Sonus Moments.
8. Which Homecoming components consume weekly chart records.
9. Which Insights and Wrapped systems depend on chart history.
10. What persists to SQLite, Supabase, and backups.

Produce an impact report before changing chart behavior.

## 16.2 Desired outcome

The official Sonus 100 should represent cumulative chart standings.

Periodic snapshots should document chart history.

A separate "Top Tracks This Week" listening summary may remain available, but it should not masquerade as a resetting official Sonus 100.

## 16.3 Data preservation

Do not delete historical chart records.

Do not manufacture past snapshots.

Do not reinterpret historical weekly measurements as cumulative measurements without evidence.

Do not perform a destructive migration until the necessary behavior and compatibility changes have been approved.

The final chart-semantic correction may require a separately reviewed implementation checkpoint, even if the audit occurs during Expression.

---

# 17. MOMENTS REDESIGN

Moments should adopt the editorial storytelling language introduced by Homecoming.

The inspiration is personalized music news with the richer detail of the existing Moments system.

## 17.1 Visual direction

Replace bulky notification-style cards with an editorial publication layout.

Use:

- Prominent headlines.
- Song and album artwork.
- Publisher identity.
- Readable article summaries.
- Elegant dividers.
- Purposeful typography.
- Chart positions and movement.
- Different story emphasis levels.

Possible story treatments:

- Lead Story.
- Standard Story.
- Milestone Feature.
- Compact Bulletin.

Do not force all stories into identical large containers.

## 17.2 Preserve information

Retain:

- Sonus Daily.
- PulsePop.
- Publisher/category identifiers.
- Event time.
- Associated artwork.
- Current positions.
- Previous positions.
- Climber/faller indicators.
- Number of positions moved.
- No. 1 milestones.
- Other chart achievements.
- View Details functionality.
- Existing navigation.
- Filtering.

This is a presentation redesign, not deletion of the Moments system.

## 17.3 Archive relocation

Remove the Recent/Archive switch from the main Moments presentation.

Move the Moments Archive entry point into Settings.

Preserve all archive records and the existing ability to access historical Moments.

## 17.4 Historical correctness

When displaying old Moments, preserve their original meaning and underlying evidence.

The chart-history audit must determine whether any old event wording needs compatibility handling.

Do not automatically rewrite historical claims.

---

# 18. OTHER SONUS-THEMED DESTINATIONS

The following remain controlled by the selected Sonus theme:

- Sonus 100.
- Insights.
- Tracks.
- Playlists.
- Search.
- Settings.

Apply the new:

- Typography.
- Design tokens.
- Navigation.
- Background surfaces.
- Button styles.
- Dividers.
- Theme colors.
- Decoration rules.

These screens should receive a cohesive Expression treatment, but do not invent unrelated new functionality.

Preserve their controllers, filters, navigation, menus, and data contracts.

Dense information screens should prioritize clarity over decorative excess.

---

# 19. ACCESSIBILITY AND RESPONSIVENESS

All redesigned interfaces must support:

- Appropriate contrast.
- Large text.
- System font scaling.
- Screen readers.
- Accessible button targets.
- Reduced motion.
- High contrast.
- Low-effects mode.
- Keyboard/focus navigation where applicable.
- Narrow-screen layouts.
- Correct Android safe areas.
- Predictable scrolling.
- No horizontal render overflows.

Artwork-driven colors must always have readable fallbacks.

Any new animation must have a low-motion alternative.

Complex glass effects must have a performance-conscious fallback.

---

# 20. PRESERVATION AND SAFETY REQUIREMENTS

These systems are outside the authorization for redesign-related rewrites:

- Permanent Sonus entity IDs.
- Qualified listening history.
- Analytics event semantics.
- Current playback engine.
- Queue persistence and playback behavior.
- Android Media Session integration.
- Artist identity relationships.
- Structured artist credits.
- Album edition inheritance.
- Metadata provenance and authority.
- Import identity resolution.
- Blacklist behavior.
- Offline-first local data.
- Google authentication.
- Supabase account bindings.
- Cloud sync conflict handling.
- Backup and restore safeguards.
- Existing database migrations.
- Historical chart records.

Do not modify them solely to simplify presentation code.

If a design change exposes a genuine underlying contract problem, document it and handle it through a separate testable fix.

---

# 21. IMPLEMENTATION CHECKPOINTS

Do not treat the following as independent releases. They are internal Expression checkpoints.

## Checkpoint A — Baseline Audit and Design Contracts

- Confirm latest merged main.
- Identify existing theme architecture.
- Identify navigation and app-shell architecture.
- Inventory Artist, Album, Studio, Moments, and playback screens.
- Identify existing artwork palette and crop support.
- Identify current tests and stable widget keys.
- Identify Homecoming reuse opportunities.
- Produce implementation map.
- Record unresolved decisions.

Deliverable: Reviewed audit and implementation plan.

## Checkpoint B — Brand Core and Theme System

- Establish approved design tokens.
- Implement new theme catalog.
- Migrate old preferences safely.
- Expand typography roles and approved font catalog.
- Implement decoration rules.
- Update Appearance Settings.

Deliverable: Functional reusable design system.

## Checkpoint C — Application Shell and Navigation

- Replace top destination tabs.
- Implement approved floating bottom navigation.
- Integrate mini-player layout.
- Preserve routes and all destinations.
- Ensure correct spacing and safe areas.

Deliverable: Stable navigation shell.

## Checkpoint D — Artist and Album Profiles

- Implement immersive Artist Profile.
- Remove specified artist widgets.
- Rebuild Album Profile around artwork bleed.
- Consolidate album metadata.
- Remove tracklist glass.
- Preserve edition switching and playback.

Deliverable: Reviewed immersive profile experiences.

## Checkpoint E — Artist and Album Studios

- Consolidate artist menu editing.
- Reorganize both Studios.
- Add previews.
- Improve track-order controls.
- Preserve metadata and edition contracts.

Deliverable: Functional creative editing workspaces.

## Checkpoint F — Now Playing and Mini-Player

- Create immersive artwork presentation.
- Add controlled artwork tinting.
- Implement lightweight glass control styling.
- Build connected expand/collapse gestures.
- Preserve playback continuity.

Deliverable: Stable cinematic player experience.

## Checkpoint G — Moments and Chart Presentation

- Rename visible Hot 100 references.
- Implement editorial Moments layout.
- Relocate archive access.
- Preserve details and story filtering.
- Complete chart-semantic impact audit.
- Only implement chart behavior changes after approval of the migration strategy.

Deliverable: Updated chart presentation, editorial Moments, and documented chart findings.

## Checkpoint H — App-Wide Polish

- Apply approved Sonus theme across remaining destinations.
- Make the limited Library adjustment.
- Verify Homecoming compatibility.
- Fix spacing, overflow, and accessibility regressions.
- Verify theme consistency.

Deliverable: Cohesive application-wide Expression presentation.

## Checkpoint I — Final Regression and Release Validation

- Run complete Flutter test suite.
- Run Flutter analysis.
- Check formatting.
- Check Git diff.
- Validate database and sync contracts where touched.
- Perform Android visual QA.
- Test theme switching.
- Test artwork fallbacks.
- Test navigation and mini-player gestures.
- Test artist and album editing.
- Test long names, large fonts, and narrow layouts.
- Review all modified screens against the design specification.

Deliverable: Release-ready Expression candidate.

---

# 22. CLAUDE DEVELOPMENT OPERATING RULES

For every checkpoint:

1. Inspect current source files before modifying them.
2. Explain the intended changes and affected architecture.
3. Prefer reuse over creating parallel systems.
4. Keep commits scoped and descriptive.
5. Do not delete unrelated code.
6. Do not alter database contracts without verifying migrations.
7. Do not overwrite manual metadata authority.
8. Preserve important widget keys and test contracts unless intentionally updated.
9. Update relevant tests.
10. Run focused tests first.
11. Run broader regressions before merging.
12. Report test counts and analyzer results accurately.
13. Report known limitations and any deferred items.
14. Keep temporary files out of commits.
15. Never claim tests passed unless they were actually run.
16. Do not merge or push without following the established Git workflow and user authorization.

Avoid repeatedly rewriting the same screen because of unresolved visual preferences.

Where design approval is necessary, create a reviewable proposal before implementing that part.

---

# 23. EXPLICITLY OUT OF SCOPE

Do not add these projects to Expression:

- Windows desktop application.
- iPhone or macOS compatibility.
- Remote streaming audio library.
- Shared commercial music catalog.
- Friend accounts or social charts.
- Personal Music Museum.
- Sonus Awards.
- Automatic DJ mixing.
- Audio trimming.
- Song Moments audio bookmarks.
- Full lyrics intelligence.
- Sonus Wrapped presentation.
- New recommendation engine.
- Smart playlists.
- General unrelated feature expansion.

These belong to later updates or deferred research.

Expression must remain focused on presentation, visual architecture, navigation, and the specifically identified chart investigation.

---

# 24. DEFINITION OF DONE

Expression is complete only when:

- Sonus has an approved permanent visual identity.
- The previous theme lineup has been safely replaced.
- The new typography system works across appropriate surfaces.
- Decoration controls behave consistently.
- Global navigation has been redesigned without losing destinations.
- Homecoming remains functional and visually protected.
- Artist Profiles are simplified and immersive.
- Album Profiles use the new bleed presentation.
- The Library remains essentially unchanged except for the authorized adjustments.
- Now Playing and mini-player have the approved artwork-driven presentation and connected gesture behavior.
- Artist and Album Studios are reorganized and functional.
- Live previews work where implemented.
- Moments uses an editorial presentation.
- Moments Archive is accessible through Settings.
- Visible chart branding uses Sonus 100.
- Chart-semantic risks are documented and any behavioral changes are separately approved.
- Existing playback, library editing, analytics, sync, and backup behavior remains correct.
- Full regression testing and Android visual QA pass.

---

# 25. FIRST TASK FOR CLAUDE

**Begin with Checkpoint A only.**

Do not immediately modify the appearance system or start rebuilding pages.

First inspect the current repository and return:

1. Current Git branch, HEAD, and working-tree state.
2. Actual source locations for each affected feature.
3. Existing reusable visual infrastructure.
4. Current theme and font persistence architecture.
5. Navigation and mini-player architecture.
6. Artist/Album artwork and editing contracts.
7. Existing Studios and their editing functionality.
8. Moments and chart dependencies.
9. Relevant test coverage.
10. A proposed staged implementation plan identifying likely risks, required migrations, and decisions requiring design approval.

Classify each major requirement as:

- Existing and reusable.
- Existing but requires modification.
- Missing and must be created.
- Requires further investigation.
- Requires explicit design approval.

After presenting this audit, prepare the first tightly scoped implementation checkpoint.

**Do not fast-track the entire Expression update into a single implementation pass.**

The objective is to build the final visual identity of Sonus carefully, preserve the established architecture, and avoid repeated redesign cycles.

# END — SONUS APP UPDATE 1.5 EXPRESSION MASTER BRIEF

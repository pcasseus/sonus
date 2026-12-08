# Navigation: approved direction

Decisions NV-01 to NV-08 and B4-* in `../DECISION_REGISTER.md`. **Implemented in Checkpoint B4 (EXPR-B4-SHELL).**

## Direction (approved)

- **Entries:** Home, Sonus 100, Library, Insights and More. More holds Tracks, Playlists and Settings.
- **One unified, scroll-aware floating dock.** Scrolling content forward tucks the navigation row away. Scrolling back, reaching the end of the content, or changing page restores it.
- **The mini-player never disappears because of auto-hide.**
- **Swipe model B:** lateral swipes move among the four primary destinations. Tracks, Playlists and Settings open from More as pushed pages with a back control.
- **Safeguards:** no auto-hide while a screen reader is navigating; no dock animation under Reduce motion. Lists always pad for the full dock, so nothing is unreachable.

## Library contract (approved)

- **The Artist Roster keeps its current composition** on every device through responsive sizing, checked by visual regression (goldens and pinned geometry). It is **not** hardcoded to a fixed height.
- The new navigation must give the roster room for its full layout. The lab measured, on the S26, that the roster switches to its compact layout below about 555 dp of height. That is a measurement, not a hardcoded value.
- **The only authorized Library content change** is removing the outer featured-stat container.

## Implementation (B4)

**Structure.** The playback host (below every route) draws one floating dock: the
mini-player row while something is queued, and the shell's navigation row while the
shell is the top route. Routes are laid out above it (reserved layout), so the dock never
covers content and every list keeps its end reachable.

- `AppDestination.primary` = Home, Sonus 100, Library, Insights (dock and swipe order);
  `AppDestination.secondary` = Tracks, Playlists, Settings (More). Enum names, page
  storage keys (`app-page-<name>`) and `AppShellController.requestDestination` are
  unchanged; a request for a secondary destination pushes its page (route name
  `shell/<name>`), with the shell's controller still provided.
- `ShellDockController` (shell ↔ host): navigation content, tuck/reveal. The shell
  attaches on build; changes made mid-frame are announced at the end of the frame.
- `SonusDock` widgets: `SonusDockSurface`, `SonusDockNavigationRow`, `SonusDockMetrics`.
- Header: 52 dp, the Sonus mark and wordmark, Search and Import. Settings moved to More.
  Home's collapsing title row (NAV-HOMECOMING-1) is kept.

**Metrics (S26 Ultra, 384 × 832, 48 dp three-button bar).** Status 40 + header 52;
dock = top margin 6 + mini-player row 64 + navigation row 52 + bottom max(8, inset).
The playing roster is 832 − 92 − 170 = **570 dp**, as before (it was 832 − 144 − 118).
Not hardcoded: the roster still sizes itself from the height left (NV-05); its
allowance for a missing mini-player is now the mini-player row's height.

**Auto-hide.** A user scroll forward (with more than 120 dp still to go) tucks the
navigation row over 220 ms; a scroll back, reaching the end, a destination change or
returning from a pushed page reveals it. The mini-player row never tucks. Disabled on
the Library, with a screen reader (`accessibleNavigation`), with animations disabled and
under Reduce motion.

**Pushed pages.** The navigation row folds away with the shell route's secondary
animation, so pushed pages (More destinations, profiles, Studios, Search, Imports) show
only the mini-player and their own back control. No duplicate navigation controls.

**Text size (no cap; NV-07 superseded).** Labels follow the system text size. When every
label fits its share, all show; otherwise only the selected entry keeps its label
(wrapping to two lines if it must) and the others show their icon, their label still in
the tooltip and read by screen readers. Every entry keeps at least a 48 × 48 dp target;
the row grows with the text and never shrinks below 52 dp.

**Theme.** Surface `raisedSurface` at 94% over the page background (opaque in High
contrast and Low effects), border `border` at 70% (1.5 px full in High contrast), radius
`cardRadius + 8` clamped to 12–28, shadow only when the theme allows glow. Selected pill
`accentPrimary` at 18% (32% High contrast). Artwork backgrounds and magazine colours are
untouched.

**Library.** The outer glass panel around the featured statistics is removed (NV-06);
the grid keeps its exact position and size. No other roster change.

## Known limitations

- The dock's first frame after launch lacks the navigation row (it appears one frame
  later, since the shell attaches while it builds).
- At 1.3× text and above the navigation row is taller than 52 dp, so the Library's
  scrolling layout has a slightly shorter viewport (5 dp at 1.3×).
- Device QA pending: gesture navigation, TalkBack, OEM text sizes, foldables.

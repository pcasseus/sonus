# Navigation: approved direction

Decisions NV-01 to NV-08 in `../DECISION_REGISTER.md`. **Not part of Checkpoint B2.**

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

## Pending

- Dock text cap at 1.3× (NV-07).

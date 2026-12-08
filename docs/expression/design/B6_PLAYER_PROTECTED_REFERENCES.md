# B6: protected reference updates (EXPR-B6-PLAYER-STUDIOS)

Re-recorded 2026-12-08 on `app-update-1.5`. Approval: EXPR-B6-PLAYER-STUDIOS
(App Update 1.5 Expression, Checkpoint B6), which covers the intentional
Now Playing presentation overhaul and nothing else among the protected
screens.

## Review before re-recording

- Every protected scenario was rendered as its baseline test does and
  compared pixel by pixel with the committed reference
  (`test/visual_lab/expression_b4/shell_diff_lab_test.dart`).
- **Roster, Home and navigation: 25 of 25 identical** (0 changed pixels).
  The mini-player change (a distance threshold for swipe-up) is
  behaviour only.
- **Now Playing: 8 of 8 changed, all from the approved design.**
  - The "Now Playing" title is gone (the route is still named for screen
    readers). Close and More sit on small round scrims.
  - A blurred, tone-mapped extension of the cover fills the upper screen
    behind the status bar and fades into the atmosphere; a soft scrim
    keeps the status bar legible.
  - The cover sits at its own shape with a soft depth shadow instead of
    the accent glow. High contrast gives it a border.
  - Queue and Lyrics are glass capsules (48 dp) instead of text buttons.
  - Title, artist, album, progress, elapsed and remaining time, and the
    five transport controls are drawn as before.
- In these headless renders `debugDisableShadows` is on, so the cover's
  depth shadow shows as a flat band under it. That is how this renderer
  draws every BoxShadow; the device blurs it. The B6 lab renders with real
  shadows.

## Geometry (`goldens/now_playing/geometry.json`)

The details column is 2 dp taller (the 48 dp capsules and their spacing),
so where the layout fits the cover to the screen it gives up those 2 dp.
Only Queue and Lyrics change size.

| Scenario | Cover (dp) | Parts moved (dp) |
|---|---|---|
| 360x780, text 1.0 | 263 → 261 | 0 to −2 |
| 360x780, text 1.3 | 236 → 232 | −2 to −4 |
| 384x832, text 1.0 | 315 → 313 | 0 to −2 |
| 384x832, text 1.3 | 288 → 284 | −2 to −4 |
| 412x915, text 1.0 | 372 → 372 | 0 to +2 |
| 412x915, text 1.3 | 371 → 367 | −2 to −4 |

## Changed references (9)

`360x780_track.png`, `412x915_track.png`, `s26_high_contrast.png`,
`s26_monochrome.png`, `s26_monochrome_high_contrast.png`,
`s26_text_1_3.png`, `s26_text_2_0.png`, `s26_track.png`, `geometry.json`.
The manifest records the approval with the changed owned files.

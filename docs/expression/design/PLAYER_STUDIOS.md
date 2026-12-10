# Immersive Now Playing and the Studios (App Update 1.5 Expression, B6)

Authorization: **EXPR-B6-PLAYER-STUDIOS**. Presentation and interaction
only: no change to the playback engine, queue semantics, stream
qualification, listening analytics, the Android media session, schema,
migrations, sync, edition persistence, track identities or ordering
authority.

## 1. Audit and behaviour-contract map (baseline 80ff53e)

### Now Playing

| Area | Baseline | Contract kept |
|---|---|---|
| Route | `NowPlayingPage.routeName` pushed by `openNowPlaying` (one at a time), rising from the bar; the playback host folds the mini-player away while the route shows | Route name, single-instance guard, host fold |
| Layout | `SonusNowPlayingView`: square framed artwork over a flat atmosphere gradient, "Now Playing" app bar title, title/artist/album, progress, controls, Queue and Lyrics text buttons | Keys `now-playing-*` (page, close, more, end-session, artwork, title, artist, album, seek, elapsed, previous, play-pause, next, shuffle, repeat, queue, lyrics, error, empty) |
| Seek | `SonusPlaybackProgress`: drag previews locally and seeks once on release; tap seeks; arrow keys step 5 s; slider semantics | Unchanged |
| Controls | `SonusPlaybackControls`: shuffle, previous, play/pause (loading state), next, repeat; disabled when the coordinator says so | Unchanged; callbacks map to `PlaybackCoordinator` as before |
| Menu | End session (stop, keep queue) | Unchanged |
| Gestures | Mini-player: tap opens; fast upward fling opens; sideways swipe dismisses a paused session. Now Playing: no drag gesture; Close button | Kept; B6 adds swipe-down collapse and a distance threshold for swipe-up |
| Protected | `now_playing` baselines: 8 goldens + `geometry.json`; owned files `sonus_now_playing_view.dart`, `sonus_playback_controls.dart`, `sonus_playback_progress.dart`, `now_playing_page.dart` | Re-recorded only under EXPR-B6-PLAYER-STUDIOS after review (section 4) |

### Artist Studio and the Artist Profile menu

| Action | Baseline location | B6 |
|---|---|---|
| Artist Studio | Profile menu | Profile's single Studio entry |
| Library placement | Profile menu only | Studio, Library organisation |
| Edit name, Merge | Profile menu (name) and Studio | Studio only |
| Header (banner): change with crop, reposition, clear | Profile menu (crop editor); Studio had change/clear without crop | Studio, Artwork, with the crop editor and a preview |
| Portrait: change with crop, reposition, clear | Profile menu; Studio change/clear | Studio, Artwork |
| MusicBrainz | Studio | Studio |
| Remove from library, Delete permanently | Profile menu | Studio, Manage (same confirmations and services) |

Services and controllers used unchanged: `ArtistProfileController`
(rename, artwork, crop, remove), `ArtistMergeService`,
`LibraryOrganizationService` (`showArtistLibraryPlacement`),
`showPermanentDeletion`, MusicBrainz proposal and application services.

### Release Studio

Baseline order: summary, Shared details (artist or project, genre, format,
Live, Leaked, kind, MusicBrainz), edition tabs, then per edition: Name and
release date, Artwork, Edition, Tracklist (track order tools, disc
headings, rows). Kept: every key, section anchors (`initialSection`), the
edition follow-up, PATCH-01 edition rules, PATCH-03 selection, REF-13 disc
management, BUG-09 unavailable songs and the ordering service.

### Track Studio

Credits, version characteristics, released/leak state, enrichment and
field authority are kept as they are; B6 only changes the shared section
presentation (`SonusFormSection`).

## 2. Now Playing (implemented)

- **Backdrop.** `SonusArtworkBleed(vivid: true)` fills the upper 74% behind
  the status bar: the cover decoded at 96 px, blurred once inside its own
  repaint boundary, tone-mapped (`SonusArtworkEnvironment.vividToneMap`:
  more of the cover's colour and light than the profiles' map) and faded
  into the artwork atmosphere. A soft scrim under the status bar keeps it
  legible over bright covers. Low effects and Decoration Off draw no
  extension and no blur; High contrast uses the restrained map.
- **Cover.** `SonusShapedArtwork` at its own shape (aspect 0.66–1.78)
  within the layout's square slot; wide covers rest at its foot, against
  the details. Decoded at display size in 64 px steps. Soft depth shadow
  where glow is allowed; a border under High contrast; the music-note
  placeholder when missing. Image files are never modified; crops and
  edition covers come from the existing resolution.
- **Hierarchy.** Title (B3 display role, word-fit, large text kept),
  primary artist with featured credits, album, progress, elapsed and
  remaining time, transport, then Queue and Lyrics. No visible screen
  title; the route is named "Now Playing" for screen readers. No quality
  badge: Sonus has no verified lossless or hi-res information.
- **Colour.** Gradient, progress, play button, glass and selected controls
  come from the B3 artwork atmosphere, as before.
- **Unchanged.** Every key, the seek interaction, the controls and their
  disabled states, the End session menu, the coordinator calls, queue
  semantics, play counting and the media session.

## 3. Gestures and motion

| Gesture | Behaviour |
|---|---|
| Tap the mini-player | Opens Now Playing (unchanged rise, 320 ms; none under reduced motion) |
| Swipe up on the mini-player | Opens on a fling over 300 dp/s or a deliberate pull of 40 dp |
| Swipe sideways on a paused mini-player | Dismisses the session (unchanged) |
| Swipe down on Now Playing | The page follows the finger with rounding top corners; released past 140 dp or faster than 900 dp/s it slides away and closes, otherwise it springs back (240 ms). Under reduced motion it closes or returns at once |
| Scrollable Now Playing (large text, short screens) | Scrolls first; the pull starts only from the top (overscroll), and pushing back up returns the page before scrolling |
| Horizontal drag on the seek bar | Seeks only; never collapses |
| Drags starting in the system's bottom gesture area | Left to the system |
| Queue and Lyrics | Open their own screens, where their scrolling is theirs |
| Close button | Always available, the accessible alternative to the swipe |

A shared-element flight between the mini-player and the cover is not
possible: the mini-player lives outside the navigator (the playback
host), so the existing rise stays.

## 4. Protected references

`design/B6_PLAYER_PROTECTED_REFERENCES.md`: every protected scenario was
compared pixel by pixel before re-recording. Roster, Home and navigation
are identical; the 8 Now Playing goldens and their geometry were
re-recorded under EXPR-B6-PLAYER-STUDIOS.

## 5. Artist Studio (implemented)

Order: preview, counts, Identity, Artwork, Metadata, Manage.

- **Preview**: the banner across the top fading into the page, the
  portrait overlapping its foot and the name beside it, as the profile
  shows them; updates as soon as either picture changes.
- **Artwork**: banner ("the wide picture at the top of the profile") and
  portrait ("the round picture in Top Artists, Charts and Search; without
  one, the banner is used"), each with a preview at its own shape and Add
  or Replace (crop editor where cropping is available), Reposition (when
  set and croppable) and Clear (when set).
- **Identity**: edit name (a blank name is explained), merge, library
  placement. **Metadata**: MusicBrainz (proposal review unchanged).
  **Manage**: remove from library (same dialog and blocked-by-references
  message) and delete permanently (the App Update 1.2 sheet).
- The Studio returns `ArtistStudioResult`: merged (the profile is
  replaced by the target's) or removed (the profile closes).
- The Artist Profile has one Studio button (`artist-profile-open-studio`)
  instead of its actions menu.

## 6. Release Studio (implemented)

A release preview (cover at its own shape, display title, artist,
edition and track count), flat section headings with hairlines, flat
song rows separated by hairlines with more room above each disc, a
quieter Track order label with text-button tools, and the cover preview
at its own shape. Row content and controls are kept as tested contracts:
number, spelled-out placement (needed at large text and by screen
readers), duration and credits, Move, edit placement and the drag handle.

## 7. Accessibility and performance

- Touch targets stay at least 48 dp (Queue and Lyrics capsules, scrims,
  row controls). Close, Move and edit placement are the non-gesture
  alternatives to swipe and drag.
- 1.3x and 2.0x text: Now Playing scrolls and wraps the title (word-fit);
  Studios wrap; the stat strip wraps whole items at large text.
- High contrast: solid glass with borders, restrained backdrop, bordered
  cover and section lines. Low effects: no blur, no backdrop.
- The backdrop is decoded small once per cover and blurred inside its own
  layer, so playback ticks repaint only the progress; the cover decodes at
  display size in 64 px steps, so small layout changes reuse it. Rapid
  track changes re-resolve only the new paths.

## Evidence

`test/visual_lab/expression_b6/player_studios_lab_test.dart` renders 31
cases: Now Playing (square, portrait, wide, very bright, lettered and
missing artwork; long credits; three phone sizes; 1.3x and 2.0x text;
High contrast, Low effects, Voltage, Daylight; the mini-player; a
half-finished collapse drag) and the three Studios. Before renders were
taken at 80ff53e, after renders and before/after boards at the B6 head;
renders stay outside the repository.

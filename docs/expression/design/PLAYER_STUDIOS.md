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

## Evidence

`test/visual_lab/expression_b6/player_studios_lab_test.dart` renders 31
cases: Now Playing (square, portrait, wide, very bright, lettered and
missing artwork; long credits; three phone sizes; 1.3x and 2.0x text;
High contrast, Low effects, Voltage, Daylight; the mini-player; a
half-finished collapse drag) and the three Studios. Before renders were
taken at 80ff53e; renders stay outside the repository.

# Sonus 1.7 Audio Lab — Audio Architecture Audit

Phase 0 audit. Read-only. Branch `app-update-1.7-audio-lab`, starting commit
`0190dd9b04d897caa8031d71cea665b82a184637` (origin/main, the PR #63 merge of Sonus 1.6).
All paths are relative to the repository root. Statements marked **[inference]** are
reasoning, not something the code states.

---

## 1. Summary

| Area | Current state |
|---|---|
| Engine | One `just_audio` 0.10.6 `AudioPlayer` (one Media3 ExoPlayer 1.4.1) per `PlaybackScope` |
| Queue | The whole queue is one ExoPlayer playlist (`setAudioSources`); ExoPlayer advances natively |
| Overlap | None. Nothing in the domain model can describe two tracks sounding at once |
| Volume / DSP | None: no `setVolume`, fades, crossfade, EQ, loudness, ReplayGain, skip-silence or clipping |
| Gapless | Implicit, from ExoPlayer's playlist behaviour [inference]; not configured or tested |
| Media session | Vendored + patched `audio_service` 0.18.18; one engine-agnostic `SonusAudioHandler`; Android Auto browse/search/voice |
| Audio focus | Only `AudioSessionConfiguration.music()`; everything else is just_audio defaults |
| Native audio | None. Kotlin has no ExoPlayer / AudioTrack / MediaCodec / audiofx code |
| Decoding / PCM | None anywhere (no waveform, no analysis, no FFmpeg) |
| Analytics hook | All subscribers read `PlaybackCoordinator.states`; one logical `PlaybackState` |

**Conclusion:** the current engine cannot produce Fusion transitions. It can't even do a
basic crossfade, because there is one player and the queue advances inside ExoPlayer.
The architecture does have a clean seam (`PlaybackEngine`) that a new engine can
implement without touching the coordinator, media session, analytics or restoration.

---

## 2. Playback engine

### 2.1 Player instances
- The only `AudioPlayer` construction is in
  `lib/features/player/data/engines/support/playback_audio_player.dart:56`
  (`JustAudioPlayerAdapter`: `audioPlayer ?? AudioPlayer()`). It uses the defaults
  `handleInterruptions: true`, `useLazyPreparation: true` and `maxSkipsOnError: 0`.
- `PlaybackAudioPlayer` (`playback_audio_player.dart:4-53`) is a thin test seam. It
  exposes position, duration, currentIndex, playerState and error streams, plus play,
  pause, seek and queue operations. It does **not** expose `setVolume`, speed,
  `androidAudioSessionId` or audio effects.
- `JustAudioPlaybackEngine` (`lib/features/player/data/engines/just_audio_playback_engine.dart`,
  959 lines) wraps the adapter. `PlaybackScope.initState` creates it
  (`lib/features/player/presentation/scopes/playback_scope.dart:91`).
- `PlaybackScope` lives inside `AppRestartScope` (`lib/app/sonus_app.dart:105`). A
  restart or a restore remounts it. The new scope mounts before the old one is
  disposed, so two players can briefly co-exist
  (`sonus_audio_handler.dart:143-146`, `playback_scope.dart:296`).

### 2.2 Sources
- The queue loads as one playlist:
  `setAudioSources(sources, initialIndex, initialPosition, shuffleOrder: SonusShuffleOrder)`
  (`just_audio_playback_engine.dart:189-201`). `ConcatenatingAudioSource` is not used.
- Queue edits go through `insertAudioSource`, `removeAudioSourceAt` and
  `moveAudioSource` (`:510`, `:597`, `:648`).
- URIs (`_audioSourceFor`, `:762-770`): `content://` (SAF) becomes `AudioSource.uri`;
  anything else becomes `AudioSource.file`. The tag is the `songId`.

### 2.3 Controllers and state
- `PlaybackEngine` (`lib/features/player/domain/services/playback_engine.dart:5-36`) is
  the domain interface: one `states` stream and one `currentState`. Its optional
  extensions are `PlaybackDisplayRefresh` (`:40-46`) and `ShuffleOrderPlayback`.
- `PlaybackCoordinator`
  (`lib/features/player/application/controllers/playback_coordinator.dart`, 331 lines)
  is the single authority used by both the UI and the media session. It handles
  playability filtering (`:317-322`), start indices (`:40-87`), and Play next / Add to
  queue / Clear / Dismiss session (`:131-265`).
- `PlaybackState` (`lib/features/player/domain/models/playback_state.dart:7-83`) holds
  queue, status (`idle/loading/ready/playing/paused/completed/failed`), **one**
  position, **one** duration, repeat, shuffle, `transitionCause`, error, and
  next/previous availability.
- `PlaybackTransitionCause`
  (`lib/features/player/domain/models/playback_transition_cause.dart`) is one of
  `automatic`, `skipNext`, `skipPrevious`, `skipToIndex` or `repeated`.
- The engine serialises queue commands through `_inTurn` (`:61-83`). It holds back
  index events while the queue is being edited (`_changingQueue`, `:85-90`,
  `:526-547`), and tracks seeks in flight (`:789-803`).

## 3. Queue, transitions, completion

- **Advancing is native.** ExoPlayer moves to the next item. The engine reacts to
  `currentIndexStream` (`_handleCurrentIndexChanged`, `:845-881`): it resets position
  to 0 and attaches the pending command's cause, or `automatic` if none is pending.
- `ProcessingState.completed` maps to `PlaybackStatus.completed` only at the end of
  the queue (`:888-895`). Between songs there is no Dart completion event.
- Repeat One loops are detected heuristically: a backward position jump of more than
  1 s with no seek in flight produces `repeated` (`:793`, `:807-835`).
- **Gapless:** nothing is configured. **[inference]** ExoPlayer's playlist renders
  consecutive items gaplessly and honours encoder delay and padding metadata
  (LAME/iTunSMPB). This behaviour must be preserved by any replacement engine.
- **Preloading:** none beyond ExoPlayer's own buffering. Artwork is prefetched
  (`NowPlayingArtworkPrefetcher`, `playback_scope.dart:96`).

## 4. Seek, skip, shuffle, repeat

| Command | Behaviour (just_audio_playback_engine.dart) |
|---|---|
| seek | clamps to [0, duration] (`:328-351`) |
| skipNext | under Repeat One, seeks to `adjacentIndex(1)`; otherwise `seekToNext()` (`:358-389`) |
| skipPrevious | after 3 s, restarts the current song; otherwise goes to the previous entry (`:396-434`) |
| skipToIndex | with shuffle on, reorders so the chosen entry plays next (`:441-478`) |
| shuffle | `SonusShuffleOrder` (`data/engines/support/sonus_shuffle_order.dart`); already-played songs stay first (`:672-697`) |
| repeat | maps to `LoopMode` (`:704-721`) |
| play after completion | plays added songs, or replays the final song (`:240-254`, `:307-314`) |

## 5. Session lifecycle and persistence

- `PlaybackRestorationController`
  (`lib/features/player/application/controllers/playback_restoration_controller.dart`)
  saves whenever the index, songs or shuffle order change, when status is not
  `playing`, or every 10 s of position (`:48`, `:168-199`). `saveNow()` also runs on
  app lifecycle pause, hide and detach (`playback_scope.dart:111-119`).
- `PlaybackSessionStore` (`lib/features/player/data/services/playback_session_store.dart:28-65`)
  writes one JSON document to SharedPreferences under `playback.session`: song IDs,
  index, **one position**, shuffle order.
- Restore loads the queue paused and then seeks (`:83-152`).
- Shuffle and repeat persistence are stored separately in `PlaybackPreferencesStore`
  (`playback.preferences`).

## 6. Background playback, media session, Android Auto

- `MediaSessionBootstrap.start()` is called from `lib/main.dart:48`; it runs
  `AudioService.init` (`media_session_bootstrap.dart:27-42`, `:60-75`). The config
  sets `androidStopForegroundOnPause: false` and supports browse/search content style.
- `SonusAudioHandler`
  (`lib/features/player/application/services/media_session/sonus_audio_handler.dart`,
  1,029 lines) "owns no player, no queue and writes no analytics" (`:21-30`).
  - It attaches to the current coordinator (`:104-166`) and forwards commands (`:708-732`).
  - It publishes only changes (`:826-884`). Position is republished only on a jump of
    more than 1.5 s (`:47`, `:906-916`).
  - When the session goes idle it releases the foreground service via
    `SonusForegroundRelease.java`
    (`android/app/src/main/java/com/ryanheise/audioservice/SonusForegroundRelease.java:36-52`).
- `MediaSessionStateMapper` (`media_session_state_mapper.dart:46-140`) builds the
  controls: Previous, Play/Pause, Next, plus custom Shuffle and Repeat.
- Android Auto: browse, search, play from ID or search, a resume card and voice
  requests (`media_browse_catalog.dart`, `voice_request_resolver.dart`,
  handler `:284-367`, `:435-469`). The manifest declares `AudioService` with
  `foregroundServiceType="mediaPlayback"` and the MediaBrowserService filter
  (`android/app/src/main/AndroidManifest.xml:243-253`), plus `MediaButtonReceiver`
  (`:264-270`).
- The vendored patches (`third_party/audio_service/PATCHES.md`) make
  PLAY/PAUSE keycodes call `onPlay`/`onPause` instead of toggling, and forward
  `queueTitle`.

**Implication for Fusion:** the handler is already engine-agnostic. A new engine only
has to emit one logical `PlaybackState`, so media session and Auto need no structural
change. They do need a defined rule for when the "current item" flips during an
overlap (§9).

## 7. Audio focus, interruptions, noisy, routes

- Sonus's only audio-session code is
  `session.configure(const AudioSessionConfiguration.music())`, run before each queue
  load (`just_audio_playback_engine.dart:180`, `:772-783`).
- Everything else comes from just_audio defaults:
  - `play()` activates the session, which requests focus.
  - Becoming-noisy pauses playback.
  - A pause interruption pauses and later resumes.
  - Duck does nothing for usage=media; Android ducks the stream itself on API 26+
    [inference].
- No route-change, Bluetooth or headphone-specific code exists.
- **Risk with two just_audio players:** both would activate the shared
  `AudioSession`, and with `handleInterruptions: true` each would pause and resume
  itself independently. That can desync decks or resume only one.

## 8. Volume, fades, DSP, native code

- **None in Sonus.** `lib/` and `android/app/src` have no `setVolume`, `setSpeed`,
  `setSkipSilenceEnabled`, `AudioPipeline`, `AndroidEqualizer`,
  `AndroidLoudnessEnhancer`, `ClippingAudioSource`, ReplayGain or normalisation code.
  Every "crossfade"/"fade" match is a UI animation (for example
  `lib/core/design/widgets/playback/sonus_now_playing_view.dart:1733`).
- just_audio has these capabilities natively, but Sonus uses none of them: per-player
  `setVolume`, `setSkipSilenceEnabled`, and Equalizer/LoudnessEnhancer bound to
  **that player's** audio session.
- Native channels (`android/app/src/main/kotlin/com/sonus/sonus_next/`):
  - `MainActivity.kt`: `media_session.releaseForeground`, backup `publishNoReplace`, `availableBytes`.
  - `AudioLibraryChannel.kt`: permissions and folder listing.
  - `BackupDocumentChannel.kt`: create/write/read/delete user documents via SAF.
  - `AppInfoChannel.kt`, `LauncherIconChannel.kt`, `SonusArtworkProvider.kt`.
  - There is no ExoPlayer, Media3, AudioTrack, AudioManager, MediaExtractor, MediaCodec or audiofx code.
- Build: `android/app/build.gradle.kts` uses the `flutter.*` SDK defaults (`:9`,
  `:22-23`) and JVM 17. There are no explicit audio dependencies. Media3 ExoPlayer
  **1.4.1** arrives transitively through just_audio 0.10.6.

## 9. Analytics and other state subscribers

All consumers subscribe to `PlaybackCoordinator.states`:

- `PlaybackAnalyticsController`
  (`lib/features/analytics/application/controllers/playback_analytics_controller.dart:32`)
  → `ListeningSessionTracker` (one active session).
- `PlaybackRestorationController` (`:163`), `PlaybackPreferencesController` (`:25`),
  `SonusAudioHandler` (`:108`), `LyricsController` (`:15`), `HomecomingScope`
  (`homecoming_scope.dart:280`), `PlaybackShuffleMode` (`:46`).

How an index change ends a listen depends on the cause. Skips mean `skipped`;
`automatic` and `repeated` mean `completed`. With no cause, the session counts as
completed only if it ended within 2 s of the end
(`playback_analytics_controller.dart:317-367`). An early crossfade would therefore be
misclassified unless the engine reports a new cause. See
`SONUS_1_7_FUSION_FEASIBILITY.md` §6 and `SONUS_1_7_IMPLEMENTATION_PLAN.md` §4.

## 10. Can the current design run two overlapping streams?

**Not as it stands.** Everything below assumes a single stream:

1. `PlaybackEngine`, `PlaybackState` and `PlaybackAudioPlayer` model one stream
   (one index, position, duration and status).
2. ExoPlayer owns "what's next". Overlap needs two decks with Dart (or native code) owning
   the queue cursor. That replaces native advance, `LoopMode`, the shuffle order hand-off,
   `adjacentIndex` and `_handleCurrentIndexChanged`.
3. just_audio on Android:
   - Each `AudioPlayer` is a separate ExoPlayer with its own audio session ID.
   - `setVolume` is a platform-channel call, so a fade curve becomes Dart-timer steps
     (10–50 ms granularity, with jitter) [inference].
   - There is no shared clock. Position is polled at roughly 200 ms, and starting a
     second deck has tens of milliseconds of uncertainty [inference].
   - There is no master bus. Two full-scale decks can clip, and EQ is per deck.
4. Audio focus is handled independently per player (§7).
5. The media session publishes one item and one position (§6).
6. Analytics allows one active session; `ListeningSessionTracker.start` throws if one
   is already active (`listening_session_tracker.dart:164-168`).
7. Persistence saves one position (§5).
8. The Repeat One heuristic and completion detection both assume one player (§3).

**What can be reused:**
- The `PlaybackEngine` seam: a new engine can implement it and keep emitting one
  logical `PlaybackState`.
- `_inTurn` serialisation, `transitionCause`, and the fake/simulated player test seams.
- The engine-agnostic media-session handler and the injectable session configuration.

## 11. Existing playback tests

- `test/features/player/data/engines/just_audio_playback_engine_test.dart`
  (`FakePlaybackAudioPlayer`, `:15`) and `simulated_just_audio_player.dart`. The
  simulated player is used by `queue_progression_regression_test.dart`,
  `shuffle_cycle_test.dart`, `stop_resume_regression_test.dart`,
  `system_controls_regression_test.dart`, `playback_command_lifecycle_test.dart` and
  `test/features/analytics/listening_accounting_hardening_test.dart`.
- Fake engines:
  - `playback_coordinator_test.dart:14`
  - `media_session_test_support.dart:46`
  - `playback_analytics_controller_test.dart:1444`
  - `test/features/homecoming/support/homecoming_playback_fakes.dart:14`
  - `test/support/settings_test_fakes.dart:166`
- Media session: `sonus_audio_handler_test.dart`, browse/voice tests,
  `media_session_state_mapper_test.dart`, `media_session_wiring_test.dart`,
  `android_auto_declaration_test.dart`.
- **Gap:** no test exercises a real ExoPlayer, volume, focus, interruptions or gapless
  boundaries. These can only be verified on a device.

## 12. Baseline at audit time

- `flutter analyze`: **No issues found** (162.7 s).
- Targeted tests: 1,353 passed, 0 failed (see "Baseline at audit time" in the implementation plan).

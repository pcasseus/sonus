# Sonus 1.7 — AutoLyrics AL5: labels, states, settings and the model download

Built 2026-12-15 on branch `pkg7-autolyrics-al5` (from `285605e0`), under the owner's approval of
AL5 and of the model hosting (decision doc `SONUS_1_7_DECISIONS_D3_A6_AL5.md` §7.4, §7.5).
**Everything was built and tested on the Windows development computer. Nothing ran on the phone**,
and no real download was made (section 7).

**Accuracy is unchanged and is not release quality.** No threshold was changed
(`TranscriptionGate` v1, `LyricsAlignmentThresholds.v1`). Transcription stays tier 1
(experimental); O4 stands. Draft labels do not relax the accuracy requirement. Generated lyrics stay
on the device (O5).

## 1. What was built

| Part | Where | What it does |
|---|---|---|
| Hosting decided | `engine/asr_model.dart` | Default: Hugging Face `ggerganov/whisper.cpp` at commit `5359861c…` (immutable); `SONUS_ASR_MODEL_BASE_URL` still overrides |
| Download outcomes | `engine/asr_model_store.dart` | Distinct `networkError`, `fileUnavailable` (404/410), `serverError`, `storageError`; stop polled every 200 ms (also while no data arrives); 60 s stall ends the download; nothing partial kept |
| Model state | `engine/asr_model_controller.dart` | Checking / not downloaded / downloading (progress) / ready / failed (reason); Download, Cancel, Remove |
| Setting | `settings/auto_lyrics_preferences.dart` | `autolyrics.enabled`, **off by default**, device-local SharedPreferences |
| Composition | `auto_lyrics_service.dart` | Turning on records and runs the deferred inventory scan (after 10 s, a page at a time); feeds waiting songs to the O6 queue 20 at a time, queued first, then newest; listener requests; turning off stops all and returns songs to waiting |
| O6 conditions | `work/auto_lyrics_device_signals.dart`, `work/device_power_source.dart`, `DevicePowerChannel.kt` | Charging (any source), battery saver, thermal (moderate or worse, Android 10+) from the device; idle = Sonus not in the foreground; playing = playing or loading. Unknown means "not allowed" |
| Device wiring | `features/player/application/services/auto_lyrics/device_auto_lyrics.dart`, `playback_scope.dart` | Android: `WhisperCppAsrProvider`, AL2 alignment work (`timing`), AL3 transcription work (`transcription`), Wi-Fi check (connectivity_plus, already a dependency), free space (existing storage channel). Provided as `AutoLyricsService?` |
| Store operations | `sqlite_auto_lyrics_status_store.dart` | `waitingSongIds` (read only); `requestRegeneration` (listener only, only while the result is still `generated`) |
| Editing rule | `sqlite_lyrics_provenance_store.dart` | Editing one text of a draft transcription removes the other generated text, so the listener's words show, unlabelled |
| Queue | `work/auto_lyrics_work_queue.dart` | `enqueue(first: true)` for the listener's requests; still bound by O6 |
| Lyrics page | `lyrics_page.dart`, `widgets/auto_lyrics/` | Label in the lyrics scroll, explanation sheet, the AutoLyrics empty states, Regenerate and Remove in the menu |
| Settings | `auto_lyrics_settings_page.dart`, Data & privacy → Lyrics → AutoLyrics | Switch, model status and management, consent dialog |

No schema change. No new dependency. The three MIT notices (whisper.cpp/ggml, the Whisper model,
YaRN) stay registered at startup; the model's MIT licence is satisfied by its notice.

## 2. How the listener's requests map to existing paths

| Action | Path | Notes |
|---|---|---|
| Generate now | `AutoLyricsWorkQueue.request` | **Superseded by section 8**: an immediate attempt without charging/idle, still never during playback |
| Cancel | `queue.cancel`, or `recordOutcome(failed, cancelled)` for a song not yet in the queue | Shows "Generating was stopped." with Try again; also ends a waiting request |
| Try again | `requestRetry` then `AutoLyricsWorkQueue.request` (section 8) | Failed songs only, a time limit included. Never automatic |
| Regenerate lyrics / timing | confirmation, then `requestRegeneration` then `enqueue(first: true)` | Removes only generated text (never as a listener's clear); refused if the listener edited, cleared or replaced it |
| Remove lyrics / timing | confirmation, then the listener's clear (`saveText(…, null)`) | Deliberately cleared: AutoLyrics never fills it again |
| Edit | the existing editor | The edit is the listener's (`user` source, no label, portable, never overwritten) |

## 3. Wording

### 3.1 Approved wording used verbatim (§3.2, §3.3, §7.4)

Generating lyrics… / This happens on your device and can take a few minutes. · Waiting to generate
lyrics / Sonus makes lyrics while your phone is charging and idle. · AI-generated · May contain
errors · Auto-synced · Timing may be off · Auto-synced · Some lines aren't timed · Couldn't make
reliable lyrics for this song / Sonus didn't keep them because they were likely to be wrong. · No
sung words recognised · Couldn't generate lyrics · reason lines (The song's file couldn't be read. ·
There wasn't enough room on your device. · The lyrics model isn't downloaded. · Generating was
stopped. · Something went wrong. · Generating took too long. You can try again. · This song is too
long to generate lyrics for.) · Regenerate lyrics · Regenerate timing · Remove timing · Replace these
generated lyrics? This can't be undone. · Cancel · Generate now · Try again · Add lyrics · Import
from file · About these lyrics and both first sentences · Double tap for details.

Failure codes map to reasons as: `timeLimit` → took too long; `audioTooLong` → too long;
`audioUnavailable`, `audioUndecodable`, `noResult` → file couldn't be read; `cancelled` → stopped;
anything else (`engineError`, `jobError`) → something went wrong. No current job records a storage
or model code; those reasons are mapped for when one does.

### 3.2 New wording for owner review

Lyrics page:
- Menu: **Remove lyrics** (draft; the approved action is "Remove").
- Confirmations: **Remove these generated lyrics?** · **Remove the generated timing?** · buttons
  **Remove**, **Replace** (with the approved "Cancel").
- After Regenerate: **Sonus will generate them again.** · if refused: **These lyrics aren't Sonus's
  anymore, so they weren't changed.**
- The explanation sheet's close button reuses the app's existing **Close**.
- New placement of approved text: a waiting song whose model is not downloaded shows "The lyrics
  model isn't downloaded." as its subtitle (instead of the charging/idle line), and no Generate now.

Settings (Data & privacy → **Lyrics** → **AutoLyrics**):
- Entry: **AutoLyrics** · "Make lyrics on your device for songs that don't have any."
- Switch: **Generate lyrics automatically** · "For songs without lyrics, or without timing. Sonus
  works while your phone is charging and idle, one song at a time."
- **Lyrics model** · **Speech recognition model** · **Not downloaded · about 190 MB** ·
  **Checking…** · **Downloading… N%** · **Downloaded · 190 MB** · **Couldn't download.** + reason ·
  buttons **Download**, **Cancel**, **Remove**, **Try again**, **Use mobile data**.
- Consent: **Download the lyrics model?** · "AutoLyrics needs a speech recognition model, about 190
  MB. Sonus downloads it once from Hugging Face, over Wi-Fi, and then it runs on your device, even
  offline. Your music never leaves your device. Hugging Face, which hosts the file, can see your
  internet address when it sends it." · **Not now** / **Download**.
- Remove: **Remove the lyrics model?** · "AutoLyrics can't make lyrics until you download it again.
  Lyrics already made are kept."
- **How it works**: **On your device** · "Lyrics are made on this device. Your music is never
  uploaded. Generated lyrics stay on this device and aren't included in backups or sync." · **Lyrics
  may contain errors** · "Generated lyrics are marked in the lyrics view. Edit them and they become
  your lyrics. Lyrics from your files and your own lyrics are never replaced."
- Download reasons: "Connect to Wi-Fi to download the model, or use mobile data." · "Couldn't
  connect. Check your connection and try again." · "The model isn't available to download right now.
  Try again later." · "The download server had a problem. Try again later." · "The downloaded file
  wasn't complete or correct, so it was deleted. Try again." · "Sonus couldn't save the model on this
  device." · "Downloading the model isn't available in this version." · not enough room reuses the
  approved "There wasn't enough room on your device."

All strings live in `lib/features/player/presentation/widgets/auto_lyrics/auto_lyrics_wording.dart`.

## 4. Placement and accessibility (§3.4)

- The label is the first item of the lyrics scroll content (`SonusLyricsView.header`), never a
  banner; the Now Playing compact preview does not use it (its protected baseline passes unchanged).
- `auto_awesome` for AI-generated, `schedule` for auto-synced; the text carries the meaning.
- Screen readers: "<label>. Double tap for details", as a button. 44 × 44 minimum target; reachable
  and activated by keyboard (tested).
- Colour: the theme's secondary text colour when it reaches 4.5:1 on both the page background and
  the surface, otherwise the primary text colour. Tested for every theme, with and without high
  contrast.
- Every state and the settings page lay out at 320 dp with 2× text. Buttons are at least 48 dp. The
  states use static icons (no animation), so reduced motion needs nothing extra.

## 5. Tests (Windows host, targeted, `--concurrency=1`)

Logs: `C:\Projects\Sonus\test_runs\2026-12-15-pkg7-autolyrics-al5\`.

| File | What |
|---|---|
| `engine/asr_model_store_test.dart` | Default hosting and override; 404/410, other HTTP errors, connection failure, mid-file drop, stop while stalled, stall timeout, write failure, download after Remove |
| `engine/asr_model_controller_test.dart` | Phases, progress, Cancel (no file kept), failure then retry, Wi-Fi only by default, damaged file |
| `auto_lyrics_al5_store_test.dart` | Waiting order; regeneration (draft, timing, refused after edit/clear, refused for non-generated); edit rule |
| `auto_lyrics_service_test.dart` | Off by default; scan then O6 runs; not charging; model gate; off returns songs to waiting; Generate now; Cancel/Try again; time limit only on request; change events; Remove |
| `work/auto_lyrics_device_signals_test.dart` | Safe unknown, change events, power report parsing, lifecycle/playback/power binding |
| `work/auto_lyrics_work_queue_test.dart` | + front-of-queue request still bound by O6 |
| `lyrics_page_auto_lyrics_test.dart` | Labels, icons, semantics, target size, keyboard, sheet texts, no label on other sources or after edit, contrast in every theme, every state and its actions, reasons, Regenerate/Remove, 320 dp |
| `auto_lyrics_settings_page_test.dart` | Off by default, consent before download, progress and Cancel, Remove, failure reasons, mobile data, switch offers download, Data & privacy entry, 320 dp |
| `playback_scope_auto_lyrics_test.dart` | Created, started, fed, provided, disposed; none without a factory |
| Kotlin `DevicePowerReportTest` | Charging sources, thermal threshold, keys |

Final targeted run (`15-final-targeted.log`): `test/core/lyrics/`, `test/features/player/presentation/
pages/`, `…/scopes/`, the lyrics controller, track lyrics, `test/features/player/data`,
`test/features/settings/presentation/pages/`, `sonus_playback_components_test.dart`,
`widget_test.dart` and `test/visual_baselines/` (compared only, nothing re-recorded): **858 passed,
0 failed**. Kotlin `:app:testProdDebugUnitTest` for `com.sonus.sonus_next.autolyrics.*`: **25 passed,
0 failed** (3 new). `flutter analyze`: no issues. The full suite was not run (targeted only).

## 6. Owner decisions this work ran into

1. **"Generate now" and O6.** Decided by the owner on 2026-12-15 (decision doc §8.2); built as
   described in section 8.
2. **Backlog.** Decided by the owner on 2026-12-15 (decision doc §8.3): a separate opt-in, off by
   default; built as described in section 8.
3. The new wording in section 3.2 and section 9.

## 7. Not verified (needs the phone, after QA is authorised)

- **Background reliability.** Work runs only while the Sonus process is alive and not in the
  foreground. Android may freeze or kill a backgrounded app that is not playing, so work may in
  practice rarely run; there is no WorkManager job or foreground service for AutoLyrics. Unverified.
  **Addressed in section 11** (WorkManager background recognition, 2026-12-24); its behaviour on the
  phone is still unverified.
- That `sonus/device_power` reports arrive (charging, power save, thermal) on the phone, including
  in the background.
- The real download from Hugging Face (never performed; all tests use fakes), its speed, and the
  Wi-Fi check (connectivity_plus treats any Wi-Fi as unmetered, including a metered hotspot).
- Free-space reporting before download on the phone.
- Everything in AL3 §8: speed, memory, heat, battery, library loading, decoding of real files.
- Visual appearance on the phone (only host widget tests ran; no screenshots were taken).

## 8. Owner decisions round 2: as built (2026-12-15)

Built on branch `pkg8-autolyrics-decisions` (from `a29a85ae`) under decision doc §8.2 and §8.3.
Host tests only; nothing ran on the phone. No schema change, no new dependency, no threshold or
accuracy change; generated lyrics stay on the device.

### 8.1 Generate now (§8.2)

"Generate now" (and "Try again", which is the same immediate attempt after a failure) is an
explicit request for one song: `AutoLyricsService.generateNow` / `tryAgain` →
`AutoLyricsWorkQueue.request`. Requested songs are kept in their own first-in-first-out list and
run under `AutoLyricsWorkPolicy.decideRequested`; every automatic song keeps `decide` (full O6),
before, during and after a request.

| Condition | Automatic work (O6) | Generate now |
|---|---|---|
| AutoLyrics on, model downloaded | required | required (otherwise not offered: `unavailable`) |
| Charging | required | **not required** |
| Idle (Sonus not in the foreground) | required | **not required** |
| Not playing (playing or loading) | required | required: **waits** (see below) |
| Not too warm | required | required: **refused / stopped** (see below) |
| Battery saver off | required | required: **refused / stopped** (not one of the two conditions the owner let a request override) |
| Per-song time limit (5 min) | yes | yes, the same budget; recorded as `timeLimit` |
| Cool-down between songs (2 min, 15 after a time limit) | yes | yes, the same (part of the thermal safeguards) |
| One song at a time | yes | yes: never preempts the running song |
| Cancel | yes | yes, at the next step; "Generating was stopped." |
| On-device only | yes | yes (same jobs; nothing uploaded) |

Behaviour chosen, and why:

- **During playback: deferred, not refused.** The Lyrics page is mostly opened while music plays,
  so refusing would make Generate now nearly useless and push the listener to retry by hand. The
  request is kept; the page shows "Waiting to generate lyrics" with *Sonus will start when the
  music stops, so playback isn't interrupted.* and only Cancel. It starts as soon as playback stops
  (playing or loading counts as playing). If playback starts while it runs, it stops at its next
  step, keeps its checkpoint, and waits again (it then also waits for the cool-down after that
  run). The request lives in memory: if Sonus is closed it is not resumed as a request (the song
  stays waiting; nothing starts by itself).
- **Another song running: waits, never preempts.** The conservative option: one song at a time is
  kept strictly; the running song is never stopped for a request. Requests run before automatic
  songs. In practice an automatic song is stopped anyway as soon as the listener opens Sonus (not
  idle), and the request then starts. A song that is running automatically when it is requested
  carries on; if it is stopped before it finishes, it goes on as the request. The page says *Sonus
  is finishing another song first. This one is next.*
- **Cool-down: kept.** The rest between songs is part of the thermal safeguards, so a request waits
  for it: *Sonus will start after a short rest, so your phone stays cool.*
- **Thermal: refused at once, or stopped.** The existing O6 thermal signal is used (Android
  `THERMAL_STATUS_MODERATE` or worse, Android 10+), which is stricter than "severe or critical". No
  Kotlin change. Asking while the device is too warm changes nothing and shows *Your phone is too
  warm to generate lyrics now. Try again when it has cooled down.* A request that is waiting or
  running when the device becomes too warm is ended (at the next step) and recorded once as
  `failed` with the new failure code `deviceTooWarm` (shown as *Generating stopped because your
  phone got too warm. You can try again.*, with Try again). It is never retried automatically.
- **Battery saver:** the same as thermal, with `batterySaver` and its own lines.
- **Generate now works for any waiting song**, whether or not the existing library is included.

New failure codes (stored in the existing `failure_code` text column; no schema change):
`deviceTooWarm`, `batterySaver`. Both are retryable on request (`canRetryOnRequest`).

### 8.2 Existing library (§8.3)

- **Definition.** The *existing library* is every song whose library row was created
  (`songs.created_at`, UTC) **at or before the moment AutoLyrics was first turned on on this
  device**. That moment is recorded once, device-locally, in SharedPreferences
  (`autolyrics.existing_library_cutoff`, UTC ISO-8601), when the switch is first turned on; turning
  AutoLyrics off and on again never moves it. A device that turned AutoLyrics on with an earlier
  build (scan already requested, no recorded moment) uses the scan's `startedAt`, which is the same
  moment. If the moment cannot be read, every song counts as existing (nothing starts on a guess).
  A song restored or synced into the library keeps its original `created_at`, so it counts by when
  it was first added, not when it arrived on the device. A re-import of a song already in the
  library keeps its row and therefore stays existing.
- **Turning AutoLyrics on** still records and runs the resumable inventory scan (status rows for
  every song that misses lyrics), but only songs added afterwards are handed to the O6 queue. The
  existing library is not transcribed.
- **Include songs already in your library** (Settings → AutoLyrics, second switch, off by default,
  `autolyrics.include_existing`, device-local; available only while AutoLyrics is on): when on, the
  existing songs are handed to the queue too, under O6, 20 at a time, newest detected first,
  resumable (the status rows are the progress; nothing else to store).
- **Turning it off** returns the existing songs the queue holds to waiting (`pending` → `none`,
  need and attempt count kept, no outcome recorded); one running automatically stops at its next
  step and returns to waiting too (the owner asked for unstarted songs; stopping the running one
  as well is the conservative reading of "off"). Outcomes already recorded stay. Songs the listener
  asked for (Generate now) carry on. New songs stay queued.
- **Songs added after AutoLyrics was turned on** are processed automatically under O6. They reach
  the queue at the next refill (a change of device conditions, a job starting or ending, the model
  becoming ready, or the scan completing), as in AL5.
- **The Lyrics page** for a waiting existing song (not included) shows *This song was already in your
  library when AutoLyrics was turned on. Tap Generate now, or include your existing library in
  AutoLyrics settings.* with Generate now.

Storage: SharedPreferences only (the mechanism AL5 already uses). No schema change.

### 8.3 Tests (Windows host, targeted, `--concurrency=1`)

Logs: `C:\Projects\Sonus\test_runs\2026-12-15-pkg8-autolyrics-decisions\`.

| File | What |
|---|---|
| `work/auto_lyrics_work_queue_request_test.dart` (new) | Request policy overrides only charging/idle; runs not charging/not idle while automatic songs wait; playback defers and resumes from checkpoint; too warm / battery saver end a waiting or running request with its reason (never retried); time limit; Cancel running and waiting; never preempts; automatic song requested mid-run; outcomes refused; cancel all; releasing automatic songs (waiting and running) |
| `auto_lyrics_service_decisions_test.dart` (new) | Turning on does not start the existing library; new songs processed under O6; opt-in processes it under O6; opt-in remembered; opt-in off returns songs to waiting with status kept (waiting and running); cutoff recorded once; earlier-build cutoff; Generate now not charging/not idle for an existing song; page sees it start; deferred during playback with notification; second request waits; cool-down shown; too warm / battery saver refused; too warm mid-run then Try again; time limit; Cancel; unavailable when off / no model; off returns a request to waiting |
| `auto_lyrics_service_test.dart` (updated) | Tests that relied on the existing library being processed now include it explicitly; Generate now runs without charging |
| `auto_lyrics_al5_store_test.dart` (updated) | `waitingSongIds(addedAfter:)`, `songsAddedAfter` |
| `lyrics_page_auto_lyrics_test.dart` (updated) | Each request wait line with Cancel only; Generating… after Generate now; refusal messages (Generate now, Try again); the new failure reasons; existing-song line; 320 dp at 2× text |
| `auto_lyrics_settings_page_test.dart` (updated) | The existing-library switch: off by default, disabled while AutoLyrics is off, toggles |

Results: the six new/changed files together, three separate runs (`09-stability-1..3.log`):
**117 passed, 0 failed** each time. Broad targeted run (`07-targeted.log`; the same set as section 5:
`test/core/lyrics/`, player pages/scopes, lyrics controller, track lyrics, player data, settings
pages, playback components, `widget_test.dart`, `test/visual_baselines/` compared only, nothing
re-recorded): **915 passed, 1 failed**. The failure is `engine/asr_model_controller_test.dart`
"downloads with progress to ready" (temp `.part` path not found under load); this branch does not
touch the model engine or that test, and the file passed alone three times (`08-asr-controller-rerun-1..3.log`,
6/6 each). It is a pre-existing load-sensitive test, reported, not fixed here. `flutter analyze`: no
issues (`10-analyze.log`). No Kotlin change, so no Gradle run. The full suite was not run.

### 8.4 Not verified

Everything in section 7 still applies. In addition: whether a deferred request starts promptly on the
phone when playback stops (it needs the Sonus process alive and the playback report), whether the
thermal report arrives while Sonus is in the foreground on the phone, and real run times of an
immediate attempt on battery.

## 9. Wording for owner review (round 2)

**Nothing here is approved.** New strings added for decisions §8.2 and §8.3, exactly as implemented
(`auto_lyrics_wording.dart`):

Lyrics page, under the approved title "Waiting to generate lyrics":
- Generate now asked, during playback: **Sonus will start when the music stops, so playback isn't
  interrupted.**
- Generate now asked, another song first: **Sonus is finishing another song first. This one is
  next.**
- Generate now asked, during the rest between songs: **Sonus will start after a short rest, so your
  phone stays cool.**
- Generate now asked, about to start: **Starting…**
- An existing song, existing library not included: **This song was already in your library when
  AutoLyrics was turned on. Tap Generate now, or include your existing library in AutoLyrics
  settings.**

Lyrics page, messages after tapping Generate now or Try again:
- **Your phone is too warm to generate lyrics now. Try again when it has cooled down.**
- **Battery saver is on. Turn it off to generate lyrics now.**

Lyrics page, reason lines under the approved "Couldn't generate lyrics":
- `deviceTooWarm`: **Generating stopped because your phone got too warm. You can try again.**
- `batterySaver`: **Generating stopped because battery saver came on. You can try again.**

Settings → AutoLyrics, second switch:
- Title: **Include songs already in your library**
- Subtitle: **Songs you add after turning on AutoLyrics are always included. Turn this on to include
  the songs you already had too. Sonus works through them while your phone is charging and idle.**

Unchanged but now worth re-reading against the new behaviour (not edited): the approved waiting
line "Sonus makes lyrics while your phone is charging and idle." (still true for automatic work)
and the draft switch subtitle "…Sonus works while your phone is charging and idle, one song at a
time." (true for automatic work; Generate now is the exception).

## 10. Round 3 (2026-12-15)

The owner approved the wording in §3.2 and §9 with corrections; see
`SONUS_1_7_DECISIONS_D3_A6_AL5.md` §9 for the final confirmations (no generic "Replace";
Remove/Regenerate buttons name their action; Remove re-checks provenance after the dialog).

## 11. Background execution: resumable and cancellable (2026-12-24)

Built on branch `pkg23-autolyrics-background` (from `4fea0ecb`). **Host tests only; nothing ran on
the phone.** No threshold, gate or accuracy rule changed (`TranscriptionGate` v1,
`LyricsAlignmentThresholds.v1`); no schema change; no network use; nothing is uploaded.

### 11.1 The gap

Section 7: AutoLyrics worked only inside the running Sonus process, under O6 (charging, Sonus not in
the foreground, not playing, no battery saver, not too warm). Those are exactly the moments Android
freezes or kills a backgrounded app that is not playing, so in practice the O6 queue would rarely
get CPU time, and a run cut off by process death was simply lost.

### 11.2 Mechanisms considered

The app targets SDK 36 with minimum SDK 24 (Flutter defaults, `android/app/build.gradle.kts`).
Recognition is native already (`AsrTranscriptionRun`: model check, MediaCodec decode to 16 kHz,
whisper.cpp); the gate, the alignment and every write live in Dart over SQLite. The model is about
190 MB on disk and several hundred MB in memory while it runs.

| Option | Why not (or why) |
|---|---|
| Foreground service (`dataSync`, or `mediaProcessing` on Android 15+) | Needs a visible, persistent notification, which on Android 13+ needs the `POST_NOTIFICATIONS` runtime prompt: a user-visible change the owner has not seen. Cannot be started from the background on Android 12+ (the background-start restriction), which is when O6 work would start. Android 15 limits `dataSync` and `mediaProcessing` to 6 hours per 24. Play policy asks for a justification of each type. Rejected for now; listed as an owner option (11.9). |
| WorkManager long-running worker (`setForeground`) | Is a foreground service underneath: the same notification, prompt and background-start problems. Rejected. |
| WorkManager expedited work | Quota-limited and meant for short, user-initiated tasks; before Android 12 it runs as a foreground service with a notification. Rejected. |
| WorkManager worker that boots a headless `FlutterEngine` and runs the Dart queue | Would reuse the Dart code as-is, but: every plugin registers again in a second engine (`audio_service` is not designed for two engines; `sqflite` would open the same database file from two engines in one process); Dart start-up spends part of the job window and adds memory next to a several-hundred-MB model; the app's `main` is not a headless entry point. Hard to make safe without the phone. Rejected. |
| **WorkManager worker running the existing Kotlin recognition, keeping its result for Dart** | **Chosen.** A plain JobScheduler job: no notification, no runtime permission, survives process death and reboot, runs under charging and storage constraints. Only the recognition (the heavy part) runs in the job; the gate, alignment and store stay in Dart, unchanged, so results are exactly as consistent as the app's own runs. |

### 11.3 Design

```
Dart AutoLyricsService ──updatePlan──▶ AutoLyricsBackgroundChannel ──▶ plan.bin (no-backup)
                                                    │                    │
                                   WorkManager unique chain ◀────────────┘
                                                    ▼
                         AutoLyricsBackgroundWorker → BackgroundWorkStep
                           (O6 check, process gate, AsrTranscriptionRun, watchdog)
                                                    ▼
                                    results/<sha256 key>.json (no-backup)
                                                    ▼
 Dart ingest lane ◀── BackgroundTranscriptProvider ◀── AutoLyricsBackgroundResults
 (same jobs: gate, alignment, store)
```

- **The plan (Dart decides).** Whenever the queue changes, the service hands Android the automatic
  songs it holds (the running automatic song first, then the waiting ones; at most 50), each with
  its audio file and audio signature as the jobs choose it (`audioBindings`), plus the verified
  model (path, size, SHA-256), the recognition settings and the O6 budget. So the existing-library
  rule (§8.2), the model gate and the queue's order apply unchanged. Songs the listener asked for
  ("Generate now") are never handed over: requests stay in memory, as decided in §8.1. An unchanged
  plan is not sent again. Kotlin validates every field and stores the plan versioned and
  CRC-checked (`BackgroundPlan`, written atomically). AutoLyrics off, or no ready model, sends an
  empty plan, which cancels the work.
- **The work.** One unique WorkManager chain (`sonus.autolyrics.background`), constraints: charging,
  battery not low, storage not low; no network. Each run handles **one song** and then schedules
  the next run after the O6 cool-down (2 minutes, 15 after a time limit), which also keeps every run
  well inside JobScheduler's 10-minute window. When the O6 conditions do not hold, the run
  schedules a fresh check in 15 minutes (only while charging) rather than piling up back-off.
- **O6 in the worker** (`BackgroundGate`, same order as `AutoLyricsWorkPolicy.decide`): charging;
  idle = no Sonus activity resumed (`MainActivity.onResume/onPause`); battery saver off; nothing
  playing (Sonus's own playing-or-loading state, reported by the app, **and** any app's music,
  `AudioManager.isMusicActive`, which is stricter than the app); thermal status below Android's
  "moderate" (Android 10+). Unknown power or audio state counts as "not allowed". The conditions are
  read before the run and every second during it; losing any stops the run at once.
- **Budget and cancellation.** The per-song budget (5 minutes) is enforced by the watchdog; a run
  that uses it up is kept as a `time_limit` failure, which Dart records as the existing retryable
  `timeLimit` (never retried automatically). A run stopped by the system, by a lost condition, by
  the app's **Cancel** (`cancelSong`), by the song leaving the plan, or by AutoLyrics being turned
  off (`stopAll`) keeps nothing; `AsrTranscriptionRun` stops hashing, decoding or the engine
  through the existing cancel paths. Turning AutoLyrics off also deletes the plan and every kept
  result.
- **One recognition per process** (`AsrRunGate`): the app's own runs (through
  `AutoLyricsAsrChannel`) and the worker share one gate, so the model is never loaded twice. The
  loser is refused at once (`busy`), never queued, so the Dart queue's time limit never ticks while
  waiting; when the worker releases the gate the app is told (`resultsChanged`) and its queue goes
  on (`AutoLyricsWorkQueue.wake`). The app's run is never stopped by the worker.
- **Results.** One JSON file per song in `noBackupFilesDir/auto_lyrics/background/results/`, named by
  the SHA-256 of (song, audio path, audio signature, model SHA-256, settings), written atomically
  (temporary file, `fsync`, rename). It holds either the engine's transcript JSON with its SHA-256,
  or a failure of the song itself (audio unavailable, undecodable, too long, engine error, time
  limit). Engine or model problems keep nothing and blame no song, as in the app.
- **Using results (Dart).** `AutoLyricsBackgroundResults` accepts a result only if its version, song,
  audio path, audio signature, model SHA-256, settings and transcript SHA-256 all match; anything
  else is deleted and the song is recognised again. `BackgroundTranscriptProvider` sits in front of
  the whisper.cpp provider: every job (automatic, request, alignment or transcription) first uses a
  matching kept result, so **a song finished in the background is never recognised twice**, and
  the job then runs the **same** gate, alignment and store as always.
- **The ingest lane** (`AutoLyricsWorkQueue.ingest`, `AutoLyricsWorkPolicy.decideIngest`). At start,
  when the model becomes ready, and whenever the worker stores a result while the app runs, songs
  with a kept result that still wait go to a third list. Using a kept result runs no engine (gate,
  alignment, one database write), so it needs only AutoLyrics on and **nothing playing**; it needs
  no rest and starts none, and runs after requests and before automatic songs. The existing-library
  rule applies here too (an existing song's kept result is not used unless the library is included
  or the listener asks for that song). A kept result that turns out unusable sends the song back to
  automatic work without holding the queue. A result is deleted once its song has an outcome, and
  **Try again** and **Regenerate** delete it first, so they always make a new run.

### 11.4 Resume semantics

- **Per song.** The unit of resumption is one song: a recognition interrupted mid-song (unplugged,
  Sonus opened, music started, process killed, job window over) is redone from the start next time.
  whisper.cpp cannot checkpoint a decode, so nothing partial is kept, consistent with "nothing
  partial stored as complete" (AL3 §5).
- **Finished recognitions are never redone**: a stored result survives process death and reboot,
  and the worker skips any plan song that already has one.
- **The plan survives** the app being closed; WorkManager keeps the chain across reboots.

### 11.5 Files

Kotlin (`android/app/src/main/kotlin/com/sonus/sonus_next/autolyrics/`): `AsrRunGate.kt`,
`BackgroundPlan.kt`, `BackgroundResult.kt`, `BackgroundWorkStep.kt` (pure JVM, unit-tested);
`AutoLyricsBackgroundWorker.kt` (worker, Android conditions, scheduler), `AutoLyricsBackgroundChannel.kt`;
`AutoLyricsAsrChannel.kt` (holds the gate); `MainActivity.kt` (binding, resumed flag).
Gradle: `androidx.work:work-runtime:2.9.1`.

Dart (`lib/core/lyrics/auto_lyrics/`): `work/background/auto_lyrics_background_scheduler.dart`,
`work/background/auto_lyrics_background_results.dart`,
`work/background/background_transcript_provider.dart`; `work/auto_lyrics_work_queue.dart` (ingest
lane, `wake`), `work/auto_lyrics_work_policy.dart` (`decideIngest`), `auto_lyrics_service.dart`
(plan, results, cancel/off), `sqlite_auto_lyrics_status_store.dart` (`audioBindings`, read only),
`engine/whisper_cpp_asr_provider.dart` (`backgroundEngine`, shared failure codes),
`alignment/asr_word_timestamps.dart` (`AsrRequest.audioSignature`), both jobs (pass the signature);
`lib/features/player/application/services/auto_lyrics/device_auto_lyrics.dart` (wiring).

### 11.6 Dependency and manifest

`androidx.work:work-runtime` 2.9.1, Apache-2.0 (with its AndroidX dependencies: Room, SQLite
framework, Startup, Lifecycle; all Apache-2.0). Plain `Worker`, no `-ktx`. Its manifest adds, through
the normal merge (the app's own `AndroidManifest.xml` is unchanged): the `androidx.startup`
initializer, WorkManager's job service and receivers, and the install-time permission
`RECEIVE_BOOT_COMPLETED` (so scheduled work survives a reboot; no prompt). It also declares its
`SystemForegroundService`, which Sonus never starts (no worker calls `setForeground`).
`ACCESS_NETWORK_STATE` was already present. WorkManager keeps its own small database in no-backup
storage.

### 11.7 Tests (Windows host, targeted)

Logs: `C:\Projects\Sonus\test_runs\2026-12-24-pkg23-autolyrics-background\`.

| File | What |
|---|---|
| Kotlin `BackgroundPlanTest` | Valid plan, not runnable without model/songs/setting, every field range-checked, file round trip and replace, torn/foreign files refused |
| Kotlin `BackgroundResultTest` | Exact contract file (also parsed by the Dart test), escaping, failures, key depends on file/signature/model/settings, atomic store, clear |
| Kotlin `BackgroundWorkStepTest` | First song without a result, then the next, never twice; nothing without a runnable plan; each O6 condition blocks; condition lost mid-run stops and keeps nothing, same song next; system stop → retry; budget → `time_limit` + long rest; app cancel → dropped; yields to the app's run; song failure kept; engine/model problems blame no song; crash releases the gate; chaining without back-off |
| Kotlin `AsrRunGateTest` | One run at a time; old lease never releases a newer run; only the matching background run is cancelled, never the app's |
| `work/background/auto_lyrics_background_results_test.dart` | Reads the Kotlin contract file; same settings key; refuses damaged/foreign/other-version/hash-mismatch; deletes results for another file/signature/model/settings; leaves temporary files; discard; the provider uses a kept transcript or failure (time limit → `timeLimit`), falls back to the engine otherwise, honours a stop, kept-only mode |
| `work/background/auto_lyrics_background_scheduler_test.dart` | Channel arguments match the keys Kotlin reads; empty plan; cancel/stop/playing/folder; failures not thrown; `resultsChanged`; plan equality |
| `work/auto_lyrics_work_queue_ingest_test.dart` | `decideIngest`; ingest runs not charging/not idle while automatic songs wait; no rest before or after; waits for playback; stopped mid-run by playback then resumes; unusable result → automatic, queue not held; requests first; outcomes never ingested; cancel / cancel all / release include the list; `wake` |
| `auto_lyrics_service_background_test.dart` | Plan with audio files and budget; nothing while off; off → `stopAll`; no model → nothing; requests never handed over; playback reported; kept result stored at start without charging or the engine, then deleted; result stored while running used at once; nothing used during playback; existing library not included → result not used, kept; outcome → deleted; Cancel → `cancelSong` + deleted; Try again never uses a kept result; unchanged plan not resent; `audioBindings` |
| `engine/whisper_cpp_asr_provider_test.dart` (2 added) | Background engine spec only when available; shared failure codes |

Results: section 11.10.

### 11.8 Not verified (needs the phone)

- That WorkManager actually runs the job while charging with Sonus closed, how often, and after a
  reboot; the effect of app standby buckets and of OEM battery managers (some kill or defer jobs of
  apps that were swiped away).
- Recognition speed, memory and heat inside a job (AL3 §8 still applies), and whether one song fits
  the job window on the phone (5-minute budget inside a 10-minute window).
- That `onResume`/`onPause`, `isMusicActive` and the thermal status behave as assumed on the phone,
  and that a frozen app process is woken correctly when its job runs.
- That results stored while Sonus was closed appear on the Lyrics page at the next start.

### 11.9 Owner decisions

1. **Dependency and permission**: `androidx.work` (Apache-2.0) and the install-time
   `RECEIVE_BOOT_COMPLETED` it brings (no prompt, no notification). Needed for work that survives
   the app being closed.
2. **Using kept results outside O6**: a result recognised under O6 in the background is stored
   when the app runs and nothing plays, even on battery or with Sonus open, so the Lyrics page can
   change from "Waiting to generate lyrics" to the generated draft while the listener uses Sonus.
   The alternative (store only under O6 too) would make background results appear rarely.
3. **Stricter "playing"** in the worker: music from any app blocks background recognition.
4. **No foreground service.** If the owner wants faster progress (for example a "Generating
   lyrics…" notification while charging overnight), that is a separate decision: it needs the
   notification permission prompt on Android 13+, its own wording, and is limited to 6 hours a day on
   Android 15.
5. No new wording; the approved line "Sonus makes lyrics while your phone is charging and idle."
   stays true.

### 11.10 Results

- Kotlin `:app:testProdDebugUnitTest --tests 'com.sonus.sonus_next.autolyrics.*'` (`04-kotlin.log`):
  **51 passed, 0 failed** (26 new: plan 5, result 6, step 12, gate 3).
- Dart, `--concurrency=1`, `test/core/lyrics/`, `test/features/player/presentation/scopes/`,
  `lyrics_page_auto_lyrics_test.dart`, `auto_lyrics_settings_page_test.dart`
  (`06-dart-targeted.log`): **421 passed, 0 failed** (49 new).
- `flutter analyze` (whole project): no issues.
- The full suite was not run (targeted only). Nothing ran on the phone; no APK was built.

### 11.11 Owner approval and safeguards (2026-12-24)

The owner approved `androidx.work` with its reboot permission, saving a finished background result
whenever AutoLyrics is on and Sonus is not playing (charging and idle apply to recognition, not to
the commit), and no foreground service or notification. Safeguards checked on the branch:

- **Off means off.** The background work is stopped (plan deleted, results cleared, work cancelled)
  *before* "off" is remembered, so a crash in between can only leave AutoLyrics on with nothing
  queued, never off with a job WorkManager would restore. A worker re-reads the plan before it
  starts, every second while it runs and before it stores, so a job already running, or one
  restored after a reboot, stops and keeps nothing once the plan is gone, no longer runnable, has
  another model, or no longer holds its song (`BackgroundWorkStep.stillPlanned`). Deleting the plan
  and clearing the results happen under the same lock (`BackgroundLock`) as a run's decision to
  store and to schedule the next run, so a finishing run can never store or re-schedule after
  "off".
- **Existing library.** Whatever put an existing song in the queue (for example Regenerate), the
  plan never holds it without the opt-in; turning the opt-in off takes the songs out of the plan
  before the choice is remembered.
- **Saving.** Kept results are saved through the unchanged jobs: ownership and provenance are read
  again inside the write transaction (`LyricsRows.merge`, the detection re-check); listener,
  provider and cleared lyrics are never touched; withheld and failed results store no text; the
  draft marker, confidence and tier are kept. Playback starting, Cancel, or AutoLyrics off before
  the commit defers or stops it at the job's last check (after the kept result is read, before
  the transaction); a deferred song keeps its result and is saved when playback stops. The commit
  itself is one short SQLite transaction (no engine); the Lyrics page is told through the existing
  `songChanges`.
- **Idle.** "Idle" is O6's definition (no Sonus activity in the foreground), checked by the worker
  before and during every run. WorkManager's device-idle constraint is not used: it is a different,
  much stricter notion (screen off and unused for a long time), and WorkManager does not allow a
  back-off policy together with it.

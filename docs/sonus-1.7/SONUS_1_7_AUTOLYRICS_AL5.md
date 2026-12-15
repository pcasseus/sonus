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
| Generate now | `AutoLyricsWorkQueue.enqueue(first: true)` | Front of the queue; **still waits for O6** (see section 6) |
| Cancel | `queue.cancel`, or `recordOutcome(failed, cancelled)` for a song not yet in the queue | Shows "Generating was stopped." with Try again |
| Try again | `requestRetry` then `enqueue(first: true)` | Failed songs only, a time limit included. Never automatic |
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

1. **"Generate now" and O6.** It is implemented conservatively: it moves the song to the front of
   the queue, but the song still runs only while charging, idle and not playing. While the listener
   is on the Lyrics page Sonus is in the foreground, so it never runs at that moment. Whether an
   explicit, one-song "Generate now" may run outside charging/idle (still never during playback) is
   the owner's call (AL0 §10 O6 listed it as the alternative).
2. **Backlog.** Once on, the existing library (found by the inventory scan) is processed one song at
   a time under O6, newest detected first. This follows the AL5 instruction; AL0's D6-A wording
   ("backlog opt-in and bounded") would instead need a separate backlog switch.
3. The new wording in section 3.2.

## 7. Not verified (needs the phone, after QA is authorised)

- **Background reliability.** Work runs only while the Sonus process is alive and not in the
  foreground. Android may freeze or kill a backgrounded app that is not playing, so work may in
  practice rarely run; there is no WorkManager job or foreground service for AutoLyrics. Unverified.
- That `sonus/device_power` reports arrive (charging, power save, thermal) on the phone, including
  in the background.
- The real download from Hugging Face (never performed; all tests use fakes), its speed, and the
  Wi-Fi check (connectivity_plus treats any Wi-Fi as unmetered, including a metered hotspot).
- Free-space reporting before download on the phone.
- Everything in AL3 §8: speed, memory, heat, battery, library loading, decoding of real files.
- Visual appearance on the phone (only host widget tests ran; no screenshots were taken).

# Sonus 1.7: QA-only PCM capture and automated listening QA

Branch `pkg10-pcm-capture` (based on `7bd5c9e6`, the frozen QA build). This is QA tooling: it
never ships in production, records only Sonus QA's own mixer output, and is started only by an
adb command.

## 1. What it records

While a capture runs, the native mixer (`MixerBus.render`, the render thread) hands each block to
a read-only tap (`PcmTap`). One capture produces three files:

| File | Content |
|---|---|
| `pcm-<UTC time>-<label>.wav` | 32-bit float, 6 channels, at the bus rate (the device's output rate, usually 48 kHz): `out.L, out.R` = the final mix written to the AudioTrack (after master gain/ducking and the true-peak limiter); `deck0.L/R`, `deck1.L/R` = each deck's ring audio before EQ and gains (decoded, gapless-trimmed, resampled). Frame *i* is bus frame `busStartFrame + i`. |
| `….blocks.csv` | One line per render block: bus frame, frames, `uptimeNs` (render-thread clock), and per deck the block offset, frames asked, frames got, ring index read and state (0 idle, 1 playing, 2 underrun, 3 finished). |
| `….json` | Sidecar (`schema: sonus.pcmCapture/1`): sample rate, channel layout, `busStartFrame`, `mixLatencyFrames` (limiter delay between deck channels and output), start/end wall clock and uptime, AudioTrack underrun counts at start/end, drop counters, stop reason, and the event log (below). |

Events (each with `busFrame` = the bus frame being rendered when it happened, `uptimeNs`, and for
control events `latencyFrames` = output + limiter latency at that moment):

- Player (`SonusMixPlayer`): `load`, `setNext` (with the plan), `play`, `pause`, `seek`,
  `playbackState`, `mediaItemTransition` (reason 1 = automatic/gapless), `primaryRestart` (the
  primary deck was flushed and restarted, e.g. a seek or new item), `deckPreRollStart` (the
  restarted deck took its first frame: `startFrame`, `waitedFrames` since the restart, `ringFrames`
  then, `reason` = `preRolled`, `endOfStream` or `timeout`), `duck`, `transitionStart`
  (plan: `planKind`, `origin`, fade start/exit/entry/crossover ms, curves, and the scheduled
  `startFrame`/`crossoverFrame`/`exitFrame`, deck gains), `transitionCrossover`,
  `transitionRelease`, `transitionCancel`.
- Deck sinks (`DeckAudioSink`, with the deck and the ring index they apply at): `sinkConfigure`
  (rate, channels, encoding, encoder delay/padding), `sinkDiscontinuity`, `sinkFlush`, `sinkPlay`,
  `sinkPause`, `sinkEndOfStream`.
- Derived by the writer from the block records: `deckRenderStart`, `deckRenderStop`,
  `deckUnderrun` (frames the deck should have played while its ring was empty), `deckReadJump`
  (a ring flush applied), `deckFinished`, `captureGap` (blocks the capture itself dropped, written
  as zeros so alignment holds), `outputUnderrun` (AudioTrack `getUnderrunCount()` increased).

Ring indices in sink events are mapped to bus frames with the block records (the analyser does
this), so a gapless boundary is located to the exact frame.

It never records a microphone, another app, calls, notifications or the system mix: the only input
is the float buffer the mixer is about to write to its own AudioTrack, and the decks' own rings.

## 2. Gating: impossible in production

- `PcmCaptureGate` exists in two flavor source sets: `src/prod/kotlin/.../PcmCaptureGate.kt` is a
  constant no-op (`COMPILED_IN = false`, `install()` returns null) and the prod flavor contains no
  capture class at all (the capture lives only in `src/qa/kotlin/.../mix/capture/`).
- In the qa flavor the capture is installed only if `BuildConfig.SONUS_PCM_CAPTURE` is true. That
  field is `false` unless the build is asked for the capture with
  `--dart-define=SONUS_PCM_CAPTURE=true` (decoded from Flutter's `dart-defines` Gradle property) or
  `-PsonusPcmCapture=true`. The prod flavor's field is hard-coded `false`.
- Even then nothing is recorded until an explicit adb request (section 4).
- Tests: `PcmCaptureGateProdTest` (testProd) asserts the prod gate and BuildConfig flag are false
  and that the capture classes are absent from the prod classpath; run it with
  `-PsonusPcmCapture=true` to show the flag cannot reach prod. `PcmCaptureSessionTest` (testQa)
  asserts the qa gate follows the flag.

The main-source changes are passive hooks: `MixerBus.tap` (null unless a capture runs),
`DeckAudioSink(diagnostics = null)`, and `capture?.event(...)` calls in `SonusMixPlayer` whose
arguments are not even evaluated when `capture` is null. No new player, session or AudioTrack is
created: the one-logical-media-session architecture is unchanged.

## 3. Performance safeguards

- Disabled (production, or a qa build without the flag): one volatile field read per render block
  and a null check per deck; no allocation.
- Capturing: the render thread copies the block's floats into preallocated memory and then into a
  preallocated lock-free single-producer/single-consumer ring (2 s), plus one fixed-size block
  record; it never waits, locks or allocates. If the rings are full the whole block is dropped and
  counted (`drops` in the sidecar, `captureGap` event) — the audio path is never blocked.
- A separate low-priority writer thread (`sonus-pcm-capture`) drains every 20 ms to the WAV,
  CSV and sidecar.
- Bounded: at most 180 s of bus time per capture (default 30 s; also ends 10 min of wall time after
  its length if playback stays paused), one capture at a time, events capped at 20 000, and a new
  capture is refused when kept captures plus the new one would exceed 1 GiB or leave less than
  256 MiB free. 180 s at 48 kHz is about 207 MB.

## 4. Building, triggering and pulling

### Build (orchestrator; never replaces the installed QA APK without the owner's approval)

From the worktree root, in PowerShell:

```
.\tool\build-qa.ps1 --dart-define=SONUS_PLAYBACK_ENGINE=nativeMix --dart-define=SONUS_PCM_CAPTURE=true
```

This is the frozen QA build's command plus the capture flag, so it is the same app with the same
package (`com.sonus.sonus_next.qa`) and signing key. Installing it with `adb install -r` **replaces
the installed frozen QA APK** (its data is kept). That needs the owner's approval first.

### Trigger (adb only)

The receiver is registered at runtime when the native player starts, guarded by
`android.permission.DUMP` (held by the adb shell, not grantable to apps). No permission prompt,
no MediaProjection, no UI.

```
adb shell am broadcast -p com.sonus.sonus_next.qa -a com.sonus.sonus_next.qa.PCM_CAPTURE_START --ei seconds 60 --es label block1-gap
adb shell am broadcast -p com.sonus.sonus_next.qa -a com.sonus.sonus_next.qa.PCM_CAPTURE_STOP
adb shell am broadcast -p com.sonus.sonus_next.qa -a com.sonus.sonus_next.qa.PCM_CAPTURE_STATUS
adb logcat -s SonusPcmCapture
```

The broadcast's result data says `started …`, `refused: …`, `stopping …` or the status. A build
without the flag answers with no data (nothing registered). The label keeps only letters, digits,
`-` and `_` (40 max).

### Pull (into the QA evidence folder only)

```
adb shell run-as com.sonus.sonus_next.qa ls -l files/qa-pcm-capture
adb exec-out run-as com.sonus.sonus_next.qa cat files/qa-pcm-capture/<name>.wav > <evidence dir>\<name>.wav
adb exec-out run-as com.sonus.sonus_next.qa cat files/qa-pcm-capture/<name>.json > <evidence dir>\<name>.json
adb exec-out run-as com.sonus.sonus_next.qa cat files/qa-pcm-capture/<name>.blocks.csv > <evidence dir>\<name>.blocks.csv
```

In PowerShell 5.1 `>` re-encodes binary output; pull from Git Bash (or `cmd /c "adb exec-out … > file"`).

## 5. Host analyser

`tool/audio_qa/analyse.py` runs with the research venv
(`C:\Projects\Sonus\research\autolyrics-al0\venv\Scripts\python.exe`: numpy, scipy, soundfile,
PyAV; nothing else is installed or needed):

```
<venv>\Scripts\python.exe tool\audio_qa\analyse.py <capture>.wav [--source first.mp3 --source second.mp3]
    [--personality subtle|balanced|bold] [--leveling on|off] [--oversample 4|16] [--out-dir DIR]
```

`--source` files are local read-only copies of the songs, in the order the capture plays them.
Output: `<capture>.report.json` and `.report.md` (measurements only, no audio). Exit code 0 pass,
1 review, 2 fail. Unit tests (synthetic signals; each detector shown to fire and not fire):

```
<venv>\Scripts\python.exe -m unittest discover -s tool/audio_qa/tests -v
```

### Checks and thresholds (constants in `sonus_audio_qa/checks.py`)

| Check | Measures | Verdict |
|---|---|---|
| `capture_integrity` | frames the capture itself dropped | pass 0, else review (regions excluded) |
| `deck_underruns` | deck ring empty while playing, from the block records | fail if any inside playback; within 500 ms of a (re)start it is `startup_latency` (info) |
| `output_underruns` | AudioTrack `getUnderrunCount()` increases | fail if not within 0.5 s of play/pause/seek/load; review if there |
| `render_stalls` | render-thread wall-clock gap minus block length | review if > 80 ms while playing (audible only beyond the AudioTrack buffer) |
| `gapless_boundary` | at each gapless stream change (mapped `sinkConfigure`): engine-added silence = deck underrun frames ±1 s + output silent (< −60 dBFS / 10 ms) while the deck input is music (> −50 dBFS); ring flushes; and how much of the silence heard is in the decoded source | pass ≤ 1 ms, review ≤ 5 ms, fail > 5 ms or any ring flush |
| `dropouts` | digital-zero runs ≥ 1 ms in the output with music (> −50 dBFS) within 50 ms on both sides | fail if not in any deck input; info if in the source |
| `clicks` | second-difference spike > 10× its local (5 ms) RMS and > 0.01 | fail if not at the same place (±3 frames) in a deck input; review if in the deck input within 5 ms of a gapless stream boundary (the ingest's splice could have made it: check with `--source`); else info |
| `clipping_true_peak` | runs ≥ 3 samples ≥ 0.9999, samples > 1.0, true peak by 4× (or 16×) polyphase oversampling | fail on clipping or > 0 dBTP; review > −0.5 dBTP (limiter ceiling −1 dBTP); else pass |
| `transition_envelope` | per transition: least-squares deck gains in 20 ms windows (output ≈ g_out·deck_out + g_in·deck_in, limiter delay compensated, normalised to the gains before/after) vs the plan's curves; first/last audible (> 0.05) times vs plan; exact deck start/stop frames from the block records | pass ≤ 0.03 gain error and ≤ 25 ms; review ≤ 0.10 / ≤ 60 ms; else fail |
| `overlap_loudness` | max momentary loudness in the overlap vs the 95th percentile around it | review if > +3 LU |
| `loudness_jump` | BS.1770 gated loudness of 5 s before vs after each boundary | leveling on: pass ≤ 2 LU, review ≤ 4 LU, else fail; leveling off/unknown: info, review > 6 LU |
| `beat_alignment` (heuristic) | onset-envelope (spectral flux) cross-correlation in the overlap, folded by the beat period | blend: pass ≤ 20 ms, else review; fade: info |
| `vocal_overlap` (heuristic) | seconds where both decks are voice-like (energy concentrated 250–4000 Hz, harmonic, > −45 dBFS) at levels within 10 dB after the planned gains | review > 2 s (listen) |
| `source_alignment`, `start_truncation`, `end_truncation` | with `--source`: the played deck audio located in the decoded source by normalised cross-correlation; music (> −50 dBFS) not played at the start/end | tolerance 50 ms, or 60 ms for MP3s without a LAME/Xing header (decoder delay/padding unknown); fail beyond |
| `music_drop` | outgoing song of a transition: seconds of music after the exit | Subtle 0 s (trailing silence only), Balanced min(5 s, 2 %), Bold min(10 s, 5 %) of the recording, + tolerance |

The report separates these measured results from what needs a person: whether a transition is
musical, whether a silence is intended, whether flagged vocal overlap clashes, whether a loudness
change is the music's own dynamics, and anything after the AudioTrack.

## 6. Off-device reproduction

`GaplessBoundaryTest` (both flavors) feeds synthetic "files" (one continuous tone cut in two, with
junk where encoder delay and padding are) through `DeckPcmIngest` into `MixerBus` exactly as
ExoPlayer does at a gapless stream change (`handleDiscontinuity()`, `configure()` with the new
trims; the MP3 codec's own drain-and-flush is not a sink call), paced by ring back-pressure, and
asserts sample-accurate continuity. `CaptureEvidenceTest` (qa) records the same renders and an
equal-power blend through the real capture writer for the analyser:

```
cd android
.\gradlew.bat :app:testQaDebugUnitTest -PsonusMixEvidenceDir=C:\Projects\Sonus\test_runs\<run>\offline
```

## 7. Cleanup

Captures are evidence and are never deleted automatically. After pulling what is needed:

```
adb shell run-as com.sonus.sonus_next.qa rm -r files/qa-pcm-capture
```

On the host, delete pulled WAVs from the QA evidence folder once their reports are written; keep
the `.report.*`, `.json` and `.blocks.csv` files (no audio). Uninstalling Sonus QA or clearing its
data also removes them. To return to the frozen QA build, reinstall
`apk_builds\2026-12-16-qa-7bd5c9e6` (owner approval as for any install).

## 8. Privacy limits

- Sonus QA's own playback only; never production Sonus, never microphone or other audio.
- Captures stay on the phone in the app's private storage and in the local QA evidence folder;
  never uploaded, never committed. Reports contain numbers only (no audio, no lyrics).
- Source songs are read from local read-only copies; the originals are never modified.
- Keep captures short (the default is 30 s) and delete WAVs when their analysis is done.

## 9. What it cannot measure

- Anything after the app's AudioTrack: Android's mixer, system effects/EQ, Bluetooth codecs,
  device DSP, speaker or headphone response. The capture is what Sonus hands to Android.
- Audio rendered but then discarded by an AudioTrack flush (a seek or new item drops up to
  `latencyFrames` already rendered); events record the latency so this can be accounted for.
- Whether a mix sounds musically good. The checks find defects; taste needs listening.
- The beat and vocal checks are heuristics and only prompt a listen.
- Defects made before the deck ring (decoder, gapless trim, resampler, the splice between two
  streams) are in the deck channels too, so output-vs-deck attribution cannot see them; the
  `--source` comparison (alignment, truncation) and the boundary rules above are what catch them.
- Boundary positions come from ring indices: exact without resampling, within about 1 ms (the
  resampler's half-filter) when the deck resamples.

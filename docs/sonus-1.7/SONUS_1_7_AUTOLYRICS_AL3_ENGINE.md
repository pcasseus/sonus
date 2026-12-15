# Sonus 1.7 — AutoLyrics AL3: the on-device recogniser and draft transcription

Built 2026-12-15 on branch `pkg6-autolyrics-al3` (from `2a5e6407`), under the owner's AL3
authorisation of 2026-12-15. **Everything here was built and tested on the Windows development
computer. Nothing was run on the phone**, so phone speed, memory, heat, battery and background
behaviour are unverified (section 8).

**Accuracy is not release quality.** The engine is the one AL0 measured (`small.en`, about 31 %
host word error rate on 20 songs). Owner decision O4 stands: that is draft quality and is not
the release standard. Transcribed lyrics are stored only as experimental draft text (tier 1),
and production-quality automatic lyrics (tier 3) are still **not met**.

## 1. What was built

| Part | Where | What it does |
|---|---|---|
| whisper.cpp v1.9.6, vendored | `android/app/src/main/cpp/third_party/whisper.cpp` | MIT, CPU only, unmodified; non-CPU backends removed (`SONUS_VENDOR.md`) |
| Recogniser layer (C++) | `android/app/src/main/cpp/sonus_asr.{h,cpp}` | 16 kHz PCM in, transcript JSON out; AL0's settings; cancellation through whisper.cpp's abort and encoder callbacks |
| JNI glue | `android/app/src/main/cpp/sonus_asr_jni.cpp` | Argument and result conversion only |
| Native build | `android/app/src/main/cpp/CMakeLists.txt`, `whisper_build_flags.cmake`, `android/app/build.gradle.kts` | `libsonus_asr.so` for arm64-v8a and x86_64 |
| Kotlin pipeline | `android/app/src/main/kotlin/.../autolyrics/` | Model integrity check, then decode to 16 kHz in memory, then recognition; `sonus/autolyrics_asr` channel |
| Dart engine binding | `lib/core/lyrics/auto_lyrics/engine/` | `WhisperCppAsrProvider`, model catalog, hosting setting, verified download, licence notices |
| Draft transcription (AL3) | `lib/core/lyrics/auto_lyrics/transcription/` | Gate, stored form, job; queue adapter in `work/auto_lyrics_transcription_work.dart` |
| Host harness | `tool/autolyrics_asr_host/` | Builds the C++ layer on Windows to test it without a phone |

**Replaceable.** Dart sees only `AsrWordTimestampProvider`. Another engine or model implements that
interface, and a model is one `AsrModelDescriptor` entry. AL2 alignment and AL3 transcription use
the same provider.

**Enabled by AL5 (2026-12-15), off by default.** At AL3 nothing in the app created the work queue,
downloaded a model or called the recogniser. AL5 (`SONUS_1_7_AUTOLYRICS_AL5.md`) adds the setting
(off by default), the consent and download screen, the labels, and the composition that runs the
queue with this engine once the listener turns AutoLyrics on and downloads the model.

## 2. On the device only

- The audio is decoded on the device by the existing MediaCodec pipeline (`AudioDecodeJob`,
  `MonoResampler`), at 16 kHz mono, into an off-heap buffer that the engine reads in place. The
  PCM never goes to Dart and is never written to storage.
- The engine runs in-process on the CPU. No code path opens a network connection except the model
  download (section 3), which fetches a model file and sends no audio or lyrics.

## 3. The model: pinned, verified, hosted on Hugging Face (decided)

| Model | File | Size | SHA-256 |
|---|---|---|---|
| **Default:** `small.en` q5_1 (the one AL0 measured) | `ggml-small.en-q5_1.bin` | 190,098,681 | `bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30` |
| `small.en` f16 (pinned by the licence review) | `ggml-small.en.bin` | 487,614,201 | `c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d` |

Both values are the Hugging Face LFS values of `ggerganov/whisper.cpp` at commit `5359861c…`. The
q5_1 file AL0 downloaded matches them.

- **Before every load** the Kotlin layer checks the file's exact size and SHA-256
  (`AsrModelVerifier`). A file that does not match is never loaded, and the engine reports itself
  unavailable; no song is blamed. A verified file is remembered by path, size and modification
  time, so it is hashed once per change.
- **Download (O9)** (`AsrModelStore.download`):
  - refused without a location, without the listener's consent, on a metered network (unless the
    listener allows mobile data), or without room for the file plus 200 MB;
  - written to `<name>.part` and hashed as it arrives;
  - kept only if size and SHA-256 match, otherwise deleted; a stop, a dropped connection, an HTTP
    error, a stall (60 s with no data) or a write failure also deletes it;
  - outcomes are distinct (AL5): `networkError`, `fileUnavailable` (HTTP 404/410), `serverError`
    (any other status), `storageError`, `notEnoughSpace`, `meteredNetwork`, `integrityFailed`,
    `cancelled`; a stop is honoured within 200 ms even while no data arrives;
  - the model can be deleted from the store and downloaded again.
- **Hosting: decided (owner, 2026-12-15, decision doc §7.5).** The default is Hugging Face,
  `https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/`,
  an immutable commit, never `main` (`AsrModelHosting.huggingFaceDefault`). It stays configurable:
  `--dart-define=SONUS_ASR_MODEL_BASE_URL=https://…/` overrides it without a code change. Only an
  `https` folder with no credentials or query is accepted. Free, no account, no recurring cost;
  Hugging Face sees the device's IP address when the file is fetched (stated in the consent
  dialog), and no audio or lyrics. `AsrModelHosting.undecided()` remains for tests and builds that
  switch the download off.
- Models live in the app-private support folder (`auto_lyrics/models`), outside backups and sync.

## 4. Cancellation, time limit and the O6 safeguards

- `AsrRequest.shouldStop` (the queue's token: per-song time limit, conditions lost, cancel,
  stop-all) is polled every 200 ms during a run. When it answers true, Dart sends `cancel`. Kotlin
  then stops whichever step is running: hashing, decoding, or the engine, through the native cancel
  flag that whisper.cpp's abort callback reads during computation.
- A cancelled run returns no transcript, even if the engine had finished: Kotlin and Dart both check
  the stop again after the engine returns.
- One recognition at a time: the channel refuses a second run (`busy`). Its thread runs at minimum
  priority. The 5-minute / 2-minute / 15-minute budget and cool-downs of `AutoLyricsWorkQueue` apply
  unchanged, and remain provisional until the device benchmark.
- Recordings over 20 minutes are refused before the engine runs (`audioTooLong`).

## 5. Outcomes, and nothing partial stored as complete

| Native result | Dart | Status recorded |
|---|---|---|
| Model missing, damaged or unloadable; no library for this ABI | `AsrEngineUnavailable` | Nothing. The song waits |
| Cancelled | `AsrCancelled` | Nothing (or the queue's retryable `timeLimit`) |
| Audio missing or unreadable / undecodable / too long | `AsrEngineFailure` | `failed`, `audioUnavailable` / `audioUndecodable` / `audioTooLong`. Retry only on request |
| Engine error, malformed output | `AsrEngineFailure` | `failed`, `engineError` |
| Transcript | gate (section 6) | `generated`, `withheld` or `skippedInstrumental` |

AL2 alignment uses the same mapping. Its new branch records `AsrEngineFailure` reasons instead of a
generic `engineError`.

## 6. Draft transcription (AL3) and how it is kept apart

`AutoLyricsTranscriptionJob` runs only for songs whose need is `transcription`: no trusted text, and
not provider text or text the listener cleared.

**`TranscriptionGate` v1** (`algorithm_version` 1). These are the AL0 proposals; they are
provisional and not validated (O3):
- sound tags dropped;
- no recognised word means `skippedInstrumental`;
- a loop of 6 identical segments, fewer than 10 words, or a song mean word probability below 0.85
  means `withheld`;
- each segment is a line; a line below 0.5 mean probability, or not after the previous line, is
  left out (uncertain generated text is not shown);
- no line left means `withheld`.

**Stored form and separation:**
- The plain and synced texts are both stored with source `generated`: lowest precedence, never
  replacing any other text, device-local (O5). They carry the song's mean word probability as
  confidence.
- The synced text starts with `[sonus-transcribed:v1]`, which LRC readers skip.
- The status records `method = transcription`, quality tier 1 (experimental transcription), the
  engine and model (`whisper.cpp v1.9.6 small.en q5_1`), the gate version and the audio signature.
- So draft transcription is distinguishable from AL2 timing of trusted text (tier 2,
  `[sonus-aligned:…]`) and from all imported or user lyrics. How the player labels it is AL5, for
  owner approval.

**Gate behaviour on AL0's host transcripts.** Research script
`research/autolyrics-al3/scripts/al3_gate_eval.dart`; Windows host; 20 songs:

| Decision | Songs | Their AL0 word error rate |
|---|---|---|
| generated | 16 | 8, 11, 12, 14, 17, 21, 23, 27, 27, 28, 30, 33, 36, 36, 50, **67 %** |
| withheld (low confidence) | 3 | 36, 50, 56 % |
| skippedInstrumental | 1 | Avercage "Embers": a **sung** song where the recogniser output only `[MUSIC]` |

- One song with 67 % word error was stored as draft (confidently wrong), as AL0 predicted.
- The line filter removed only 8 of the 717 lines of the generated songs.
- "skippedInstrumental" means "no words recognised", not "verified instrumental". The AL5 wording
  should say that (input for the AL5 approval).
- The gate suppresses the worst output. It does not make the rest correct.

## 7. Verified on the computer

| Check | Result |
|---|---|
| C++ layer, Windows build with the app's flags | Builds (MSVC 14.51, CMake 3.22.1, Ninja) |
| JSON escaping (10 cases incl. invalid UTF-8) | Pass |
| Cancel before start | Returns at once without loading the model |
| Not a model file | `model_error` |
| Cancel 3 s into a song | Stopped **0.42 s** after the request, no transcript |
| Same output as AL0's whisper-cli (b5907) | 3 of 4 songs identical: words, DTW times, probabilities within 5e-5. "LUNABLIND – Vision" diverged (279 vs 304 words) after the first difference. The cause is plausibly different floating-point paths between the official prebuilt (runtime CPU-variant DLLs) and this build in a beam search near a tie. Not investigated further |
| Host speed (8 threads, i9-13980HX; **not** a phone number) | 0.09–0.17 × real time on 4 songs |
| Android build, NDK 28.2 | `libsonus_asr.so` for arm64-v8a and x86_64; arm64 2.9 MB stripped |
| Android library dependencies | `liblog`, `libm`, `libdl`, `libc` only: **no OpenMP runtime**, C++ runtime linked statically (LLVM libc++, Apache-2.0 with LLVM exception) |
| 16 KB page alignment | `LOAD` segments aligned to 0x4000 |
| Kotlin unit tests | 141 pass (22 new: verifier, PCM collector, pipeline order, cancellation, errors, 44.1 → 16 kHz resampling) |
| Dart tests | AutoLyrics 200 pass (67 new). Lyrics and player domain: 272 pass. `flutter analyze` clean |

Host evidence: `research/autolyrics-al3/` (`host-runs/`, build logs, gate results) and
`test_runs/2026-12-15-pkg6-autolyrics-al3/`.

## 8. Not verified (needs the phone, after QA is authorised)

- Speed, peak memory, heat and battery on the phone (AL0 section 9 benchmark). The time budget
  values stay provisional until then.
- That the APK's library loads on the phone, and that results match the host.
- Background execution and WorkManager: AL5 adds a `DeviceWorkSignals` binding (power from
  `sonus/device_power`, idle from the app lifecycle, playback from the coordinator), but no
  WorkManager job. **Background transcription on the phone is not verified.**
- Decoding of the owner's real files to 16 kHz (the JVM test covers the resampler only).
- The download from the real host (Hugging Face): never performed; tests use fakes only.

## 9. Licences

Notices registered at startup (`registerAutoLyricsEngineLicenses`):
- whisper.cpp / ggml, "Copyright (c) 2023-2026 The ggml authors";
- the Whisper model, "Copyright (c) 2022 OpenAI";
- YaRN, "Copyright (c) 2023 Jeffrey Quesnelle and Bowen Peng".

Each carries the full MIT text. The vendored tree contains no GPL or LGPL text. The build flags are
CPU-only, with no OpenMP, llamafile or KleidiAI, as the licence review requires.

## 10. Still owner decisions

Model hosting and AL5 wording were decided on 2026-12-15 (AL5 built, see
`SONUS_1_7_AUTOLYRICS_AL5.md`). Still open: the AL5 wording that record lists for review, "Generate
now" outside the O6 conditions, O3 threshold approval, device QA.

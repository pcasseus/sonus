# Sonus 1.7 Audio Lab: F0-1-D device measurement QA

**Date:** 2026-12-13, about 20:50–21:25 UTC.
**Branch:** `app-update-1.7-audio-lab`.
**Authorisation:** owner, 2026-12-13 ("F0-1-D — Android Device Measurement QA").

**Verdict: F0-1 is accepted.** On the device, all six acceptance criteria were met. Getting
there took one performance fix found during this QA (D-2). Three device-specific limitations
are recorded below and carried forward; none of them is an acceptance criterion.

## 1. Device and build

- **Device:**
  - Samsung Galaxy S26 Ultra (SM-S948U), serial `R3GL30AN86B`, the recorded QA phone.
  - Android 17 (API 37), build `S948USQS6BZK4`, SoC SM8850, arm64-v8a.
  - The phone was on USB power throughout, at a battery level of 37–43 %.
  - Thermal status was recorded before and after every pass (see §3).
- **Harness:** the F0-1 decode harness (`lib/debug/audio_decode_harness`), built as a profile
  build of the separate QA identity `com.sonus.sonus_next.qa` with `tool/build-qa.ps1`.
  - `f767c19`: versionCode 499488, APK SHA-256 `74866c25…892d`. Used for P0 and P1.
  - `f39951b`: versionCode 499510, APK SHA-256 `67167e25…86fd9`. Used for P1v2 to P5. It
    adds the resampler fix.
- **Install:**
  - Both builds replaced the existing QA package in place (`adb install -r`). The signer was
    the same (`92dd91c7…76ab`) and the versionCode higher (496535 → 499488 → 499510).
  - The QA package kept its first-install time (2026-12-11 07:02:54), so its own data was
    kept. The harness does not read or use that data.

## 2. Safety verification

| Check | Before | After | Result |
|---|---|---|---|
| Production `com.sonus.sonus_next`: versionCode, versionName, first install, last update, signature, flags | 497630 · 1.6.0 · 2026-10-25 23:05:14 · 2026-12-12 08:53:57 · sig 8cbfc942 | identical (checked after each install and at the end) | Unchanged |
| Production app launched or running during QA | not running | not running; never launched | Untouched |
| Production data, listening history, streams, charts | not opened, read or written | (same) | Untouched |
| System settings: rotation, font scale, bold text, animation scales, stay-awake, `wm size`/`density` | recorded | identical | Unchanged |
| MediaStore audio rows | 1,239 | 1,239; no row under the QA folder | Unchanged |
| Library audio files | read only (decode) | n/a | Not modified |
| QA app `READ_MEDIA_AUDIO` | not granted | granted for P1–P5, then revoked | Restored |
| Network / uploads | none | none | No audio left the phone |

- **Fixtures:** they live only in the QA app's private folder,
  `Android/data/com.sonus.sonus_next.qa/files/f01d/fixtures`. MediaStore does not index that
  folder, and no other app can read it.
- **Other changes on the phone:** none, apart from the QA package itself.
- **Tooling:** `simpleperf` was copied to `/data/local/tmp` for a profiling attempt, which the
  kernel refused (perf events unavailable). It was deleted.
- **Screen and app state:** the phone was returned to the launcher.

## 3. Method

- **Measurement:** the harness ran *measurement plans*, JSON files placed in its own folder
  (`f01d/plan.json`). Each plan decodes every source in full several times and cancels it
  several times, at 30 % of the expected output.
  - Every run is written to `f01d/results/<plan>.jsonl` and logged as
    `SONUS_DECODE_MEASUREMENT {json}`.
  - Native timings (elapsed time, realtime factor, cancel latency) are measured in Kotlin.
  - The cancel round trip and time to first chunk are measured in Dart.
- **Sources:**

  | Group | Files | Covers |
  |---|---|---|
  | **Real library files (read-only), R1–R6** | MP3 CBR 320, 192 and 128 kb/s; MP3 VBR (~111 kb/s); AAC-LC in M4A; Samsung's sample M4A | All MP3/AAC at 44.1 kHz. The Samsung M4A turned out to be Dolby E-AC3-JOC, 6 channels at 48 kHz. |
  | **Generated fixtures, G1–G6** | 4 min of synthetic music-like stereo, encoded on the PC with libsndfile 1.2.2 | FLAC 44.1 kHz/16-bit, FLAC 48 kHz/24-bit, Opus in Ogg at 48 kHz, MP3 VBR 48 kHz, MP3 CBR 48 kHz, MP3 VBR 44.1 kHz |
  | **Error fixtures, E2–E6** | random bytes as `.mp3`, a FLAC cut at 40 %, a text file named `.flac`, an empty file, an MP3 with 50 kB overwritten mid-file | Unreadable, malformed and damaged input |

  The generator, manifest and SHA-256 hashes are in `test_runs`; the device copies matched
  the PC copies hash for hash.
- **Access paths:**
  - absolute file paths;
  - MediaStore `content://media/external/audio/media/<id>`;
  - a true SAF document `content://com.android.externalstorage.documents/document/…`, chosen
    in the system picker (DocumentsUI) from the harness;
  - before permission was granted: a path, a MediaStore URI and an ungranted SAF URI.
- **Playback contention (P4):**
  - The harness's own plain just_audio/ExoPlayer player looped a FLAC fixture at volume 0.15
    while it decoded. The player was inside the QA app, with no Sonus engine, queue or history.
  - The system mixer (`dumpsys media.audio_flinger`) was sampled every ~10 s. Per-track
    underruns, frames ready and server position were recorded.
- **Thermal status:**
  - 0 before every pass.
  - Rose to 1 (light) once, at the end of P1 on the slow build.
  - Stayed 0 through all passes on the fixed build.

## 4. Defects found and fixed

| # | Found | Defect | Fix | Regression test |
|---|---|---|---|---|
| D-1 | Before the device run (reading the picker plugin) | The harness's "Pick audio files" used `file_picker`, which on Android **copies** each picked file into the app cache and returns the copy, so a "SAF" measurement would have decoded a file path. | `f767c19`: the harness uses the `saf` package's `ACTION_OPEN_DOCUMENT` picker and decodes the provider's `content://` document. | Harness widget/boundary tests; verified on device (P5 decoded a `com.android.externalstorage.documents` URI). |
| D-2 | P1 on device | **Decoding was too slow.** The realtime factor was 14.4–22×; Opus (14.4×) and 48 kHz MP3 (15.1×) missed the 15× target, and speed fell further as the phone warmed. The decode threads were ~87 % busy in the app process (from per-thread CPU time; perf sampling is blocked on this kernel). A JVM benchmark showed the resampler alone ran at ~20× real time. It evaluated the windowed-sinc kernel for every tap of every output: a double-precision position, table interpolation and branches. | `f39951b`: a precomputed polyphase resampler. The rates reduce to P/Q, the normalised taps of each phase are computed once from the same kernel table, and each output is a plain multiply-add. Positions are exact integers. Output is unchanged: identical frame counts, peak and RMS for all 12 sources (old and new builds); repeats are bit-stable. | `MonoResamplerTest.resamplingIsFastEnoughForDeviceDecoding` fails on the old resampler and passes on the new one (60 s of 48 kHz stereo took 0.2 s with warm-up included). There is also a test for the many-phase fallback path. All filter, timing, length and block-invariance tests pass unchanged. |

Result of D-2 on the device, for the same 12 sources: **14.4–22.3× before, 47.2–109.5×
after.**

## 5. Measurements (device, measured)

All figures below were measured on the phone. Realtime factor = decoded audio duration ÷
native decode time. "Peak mem Δ" = the peak rise in the app process's Java heap plus native
heap during a decode.

#### P0 errors (build f767c19, before audio permission)

| Case | Outcome | Code | Decoded |
|---|---|---|---|
| R1-path-noperm | failed | permission_denied | 0.0 s |
| R1-media-noperm | failed | permission_denied | 0.0 s |
| E1-missing | failed | not_found | 0.0 s |
| E2-corrupt | failed | unreadable | 0.0 s |
| E3-truncated | completed | - | 95.9 s |
| E4-text | failed | unreadable | 0.0 s |
| E5-empty | failed | unreadable | 0.0 s |
| E6-damaged | completed | - | 234.3 s |
| E7-media-missing | failed | not_found | 0.0 s |
| E8-remote | failed | invalid_argument | 0.0 s |
| E9-relative | failed | invalid_argument | 0.0 s |
| E10-saf-nogrant | failed | permission_denied | 0.0 s |
| E11-dir | failed | unreadable | 0.0 s |

#### P1 formats, file path (build f767c19, BEFORE resampler fix)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| R1-mp3-cbr320-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 182.4 s | 20.5x / 21.0x | 8.69 s | 85 ms | 15.2 MB | 1.7 / 2.2 ms | 3 full, 3 cancelled |
| R2-mp3-cbr192-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 139.7 s | 18.0x / 18.0x | 7.75 s | 91 ms | 22.5 MB | 1.9 / 2.4 ms | 3 full, 3 cancelled |
| R3-mp3-cbr128-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 172.3 s | 16.5x / 17.7x | 9.76 s | 88 ms | 20.5 MB | 3.7 / 4.5 ms | 3 full, 3 cancelled |
| R4-mp3-vbr-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 244.8 s | 16.5x / 16.7x | 14.69 s | 94 ms | 17.7 MB | 2.1 / 2.5 ms | 3 full, 3 cancelled |
| R5-aac-m4a | audio/mp4a-latm / c2.android.aac.decoder | 44100 Hz, 2 ch | 152.2 s | 15.6x / 15.6x | 9.73 s | 93 ms | 18.0 MB | 2.2 / 2.8 ms | 3 full, 3 cancelled |
| R6-m4a-samsung | audio/eac3-joc / c2.dolby.eac3.decoder.eac3-joc | 48000 Hz, 6 ch | 218.8 s | 18.3x / 18.6x | 11.73 s | 112 ms | 20.8 MB | 4.0 / 4.4 ms | 3 full, 3 cancelled |
| G1-flac-44k16 | audio/flac / c2.sec.flac.decoder | 44100 Hz, 2 ch | 239.8 s | 22.2x / 22.3x | 10.73 s | 79 ms | 21.9 MB | 2.8 / 3.4 ms | 3 full, 3 cancelled |
| G2-flac-48k24 | audio/flac / c2.sec.flac.decoder | 48000 Hz, 2 ch | 239.8 s | 20.4x / 20.6x | 11.66 s | 75 ms | 20.6 MB | 2.4 / 3.0 ms | 3 full, 3 cancelled |
| G3-opus-48k | audio/opus / c2.android.opus.decoder | 48000 Hz, 2 ch | 240.0 s | 14.4x / 14.4x | 16.64 s | 104 ms | 21.7 MB | 1.9 / 2.5 ms | 3 full, 3 cancelled |
| G4-mp3-vbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 15.1x / 15.1x | 15.85 s | 91 ms | 20.3 MB | 2.2 / 2.9 ms | 3 full, 3 cancelled |
| G5-mp3-cbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 15.1x / 15.2x | 15.78 s | 87 ms | 21.0 MB | 1.8 / 2.3 ms | 3 full, 3 cancelled |
| G6-mp3-vbr-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 240.0 s | 15.9x / 16.0x | 15.03 s | 96 ms | 23.7 MB | 2.1 / 2.7 ms | 3 full, 3 cancelled |

#### P1b re-run while diagnosing (f767c19)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| G4-mp3-vbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 16.5x / 19.2x | 12.78 s | 88 ms | 25.2 MB | - | 2 full, 0 cancelled |
| R1-mp3-cbr320-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 182.4 s | 17.7x / 18.3x | 9.98 s | 74 ms | 4.8 MB | - | 2 full, 0 cancelled |

#### P1c re-run while diagnosing (f767c19)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| G4-mp3-vbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 15.1x / 16.1x | 15.00 s | 87 ms | 17.6 MB | - | 2 full, 0 cancelled |
| R1-mp3-cbr320-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 182.4 s | 16.6x / 16.7x | 10.93 s | 85 ms | 16.1 MB | - | 2 full, 0 cancelled |

#### P1v2 formats, file path (build f39951b, after fix)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| R1-mp3-cbr320-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 182.4 s | 63.2x / 64.5x | 2.83 s | 38 ms | 19.0 MB | 0.9 / 1.2 ms | 3 full, 3 cancelled |
| R2-mp3-cbr192-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 139.7 s | 62.3x / 63.5x | 2.20 s | 35 ms | 23.3 MB | 0.9 / 1.2 ms | 3 full, 3 cancelled |
| R3-mp3-cbr128-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 172.3 s | 63.7x / 64.3x | 2.68 s | 36 ms | 22.2 MB | 1.1 / 1.4 ms | 3 full, 3 cancelled |
| R4-mp3-vbr-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 244.8 s | 63.7x / 63.8x | 3.83 s | 35 ms | 17.7 MB | 0.8 / 1.0 ms | 3 full, 3 cancelled |
| R5-aac-m4a | audio/mp4a-latm / c2.android.aac.decoder | 44100 Hz, 2 ch | 152.2 s | 57.6x / 57.9x | 2.63 s | 42 ms | 16.7 MB | 0.9 / 1.2 ms | 3 full, 3 cancelled |
| R6-m4a-samsung | audio/eac3-joc / c2.dolby.eac3.decoder.eac3-joc | 48000 Hz, 6 ch | 218.8 s | 47.2x / 47.3x | 4.63 s | 52 ms | 19.7 MB | 1.9 / 2.2 ms | 3 full, 3 cancelled |
| G1-flac-44k16 | audio/flac / c2.sec.flac.decoder | 44100 Hz, 2 ch | 239.8 s | 107.7x / 109.5x | 2.19 s | 30 ms | 24.0 MB | 3.2 / 3.9 ms | 3 full, 3 cancelled |
| G2-flac-48k24 | audio/flac / c2.sec.flac.decoder | 48000 Hz, 2 ch | 239.8 s | 93.1x / 93.2x | 2.57 s | 39 ms | 21.2 MB | 2.9 / 3.5 ms | 3 full, 3 cancelled |
| G3-opus-48k | audio/opus / c2.android.opus.decoder | 48000 Hz, 2 ch | 240.0 s | 49.0x / 49.0x | 4.90 s | 48 ms | 15.3 MB | 1.2 / 1.6 ms | 3 full, 3 cancelled |
| G4-mp3-vbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 49.9x / 50.2x | 4.79 s | 37 ms | 16.4 MB | 1.1 / 1.4 ms | 3 full, 3 cancelled |
| G5-mp3-cbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 51.8x / 51.8x | 4.63 s | 38 ms | 21.7 MB | 1.0 / 1.4 ms | 3 full, 3 cancelled |
| G6-mp3-vbr-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 240.0 s | 54.5x / 54.7x | 4.39 s | 34 ms | 20.5 MB | 1.4 / 1.7 ms | 3 full, 3 cancelled |

#### P2 MediaStore content:// (f39951b)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| M1-mp3-cbr320-44k-mediastore | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 182.4 s | 55.6x / 55.8x | 3.27 s | 41 ms | 19.0 MB | 1.3 / 1.7 ms | 3 full, 3 cancelled |
| M2-mp3-cbr192-44k-mediastore | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 139.7 s | 54.9x / 55.5x | 2.52 s | 35 ms | 25.9 MB | 1.4 / 1.8 ms | 3 full, 3 cancelled |
| M3-mp3-cbr128-44k-mediastore | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 172.3 s | 54.5x / 54.7x | 3.15 s | 40 ms | 20.3 MB | 1.9 / 2.2 ms | 3 full, 3 cancelled |
| M4-mp3-vbr-44k-mediastore | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 244.8 s | 54.8x / 55.0x | 4.45 s | 38 ms | 25.6 MB | 1.4 / 1.8 ms | 3 full, 3 cancelled |
| M5-aac-m4a-mediastore | audio/mp4a-latm / c2.android.aac.decoder | 44100 Hz, 2 ch | 152.2 s | 54.8x / 54.9x | 2.77 s | 43 ms | 24.1 MB | 1.8 / 2.2 ms | 3 full, 3 cancelled |
| M6-m4a-samsung-mediastore | audio/eac3-joc / c2.dolby.eac3.decoder.eac3-joc | 48000 Hz, 6 ch | 218.8 s | 43.2x / 43.3x | 5.06 s | 50 ms | 29.4 MB | 2.7 / 3.0 ms | 3 full, 3 cancelled |

#### P3 22050 Hz output (f39951b)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| R1-mp3-cbr320-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 182.4 s | 54.8x / 56.1x | 3.26 s | 42 ms | 24.1 MB | 1.0 / 1.3 ms | 2 full, 2 cancelled |
| R5-aac-m4a | audio/mp4a-latm / c2.android.aac.decoder | 44100 Hz, 2 ch | 152.2 s | 54.5x / 55.2x | 2.76 s | 42 ms | 24.1 MB | 1.5 / 1.8 ms | 2 full, 2 cancelled |
| G2-flac-48k24 | audio/flac / c2.sec.flac.decoder | 48000 Hz, 2 ch | 239.8 s | 92.8x / 93.3x | 2.57 s | 33 ms | 24.6 MB | 2.1 / 2.4 ms | 2 full, 2 cancelled |
| G3-opus-48k | audio/opus / c2.android.opus.decoder | 48000 Hz, 2 ch | 240.0 s | 49.1x / 49.3x | 4.87 s | 43 ms | 20.4 MB | 1.6 / 2.0 ms | 2 full, 2 cancelled |
| G4-mp3-vbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 50.1x / 50.1x | 4.79 s | 38 ms | 22.6 MB | 1.1 / 1.5 ms | 2 full, 2 cancelled |

#### P4 during playback (f39951b)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| R1-mp3-cbr320-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 182.4 s | 58.0x / 59.4x | 3.07 s | 37 ms | 23.9 MB | 1.3 / 1.6 ms | 3 full, 3 cancelled; player not playing 0 / not ready 0 of 245 samples |
| R4-mp3-vbr-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 244.8 s | 58.5x / 58.6x | 4.18 s | 39 ms | 21.3 MB | 1.0 / 1.3 ms | 3 full, 3 cancelled; player not playing 0 / not ready 0 of 330 samples |
| R6-m4a-samsung | audio/eac3-joc / c2.dolby.eac3.decoder.eac3-joc | 48000 Hz, 6 ch | 218.8 s | 43.1x / 43.2x | 5.07 s | 53 ms | 21.8 MB | 5.6 / 5.9 ms | 3 full, 3 cancelled; player not playing 0 / not ready 0 of 401 samples |
| G3-opus-48k | audio/opus / c2.android.opus.decoder | 48000 Hz, 2 ch | 240.0 s | 48.7x / 48.7x | 4.93 s | 46 ms | 19.4 MB | 1.2 / 1.5 ms | 3 full, 3 cancelled; player not playing 0 / not ready 0 of 385 samples |
| G4-mp3-vbr-48k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 48000 Hz, 2 ch | 240.0 s | 52.2x / 53.7x | 4.47 s | 36 ms | 24.3 MB | 1.1 / 1.5 ms | 3 full, 3 cancelled; player not playing 0 / not ready 0 of 357 samples |

#### P5 SAF document via the system picker (f39951b)

| Source | Codec / decoder | Input | Audio | RTF min / median | Decode (median) | First chunk (median) | Peak mem Δ (max) | Cancel native / round trip (max) | Runs |
|---|---|---|---|---|---|---|---|---|---|
| S1-saf-mp3-44k | audio/mpeg / c2.sec.mp3.decoder.mpeg | 44100 Hz, 2 ch | 172.3 s | 61.0x / 61.0x | 2.83 s | 60 ms | 11.2 MB | 1.4 / 1.8 ms | 1 full, 1 cancelled |

### 5.1 Playback during decoding (P4)

- **Player:** during all 30 runs its state stayed playing/ready. Out of 1,718 samples taken
  every 50 ms, none was not-playing or not-ready.
- **System mixer:** 8 samples were taken across the run.

  | Mixer measure | Result |
  |---|---|
  | Underruns on the harness track | **0** in every sample |
  | Frames ready | always equal to the buffer size (21,192): the buffer stayed full |
  | Raw underrun counters, every mixer thread | `partial=0 empty=0` |
  | Server position | advanced 76.16 s of audio in 76 s of wall time: continuous playback |

- **Decoding while playing:** 43.1–59.4×, within a few percent of the same sources without
  playback.
- **Glitches:** no gaps, glitches or interruptions were observed.
- **Track latency:** the player's track reported ~649 ms, a deep buffer. That buffer is part of
  why decoding cannot starve it.

## 6. Acceptance

| Criterion (plan §13) | Measured | Result |
|---|---|---|
| Decodes representative MP3 CBR/VBR, AAC, FLAC and Opus at 44.1 and 48 kHz | All 12 sources completed, 3 of 3 runs each, with ordered contiguous chunks. E-AC3-JOC 6-channel also decodes. | **Pass** |
| File and SAF access | File paths: 12 sources. MediaStore `content://`: 6. SAF DocumentsProvider document via the system picker: 1 (MP3). Without permission: structured `permission_denied`. | **Pass** |
| ≥ 15× real time on the phone | Fixed build: minimum **43.1×**, median 55.0×, maximum 111.9× (80 full decodes, P1v2–P5) | **Pass** (after D-2) |
| Cancels within 100 ms | 80 of 80 cancellations stopped. Native latency: maximum **5.6 ms**, median 1.1 ms. Round trip to Dart: maximum 5.9 ms. | **Pass** |
| Structured errors, not crashes | 13 error cases, all structured (`permission_denied`, `not_found`, `unreadable`, `invalid_argument`). 0 crashes, 0 fatal signals, 0 exceptions in ~26,000 log lines. | **Pass** |
| No unexpected interruption of ordinary playback | P4 as in §5.1: 0 underruns, 0 player interruptions, continuous mixer position | **Pass** |

## 7. Device-specific limitations and observations (carried forward)

1. **FLAC ends about 0.2 s short on this phone.**
   - G1 (44.1 kHz) decoded 239.815 s of a 240.000 s file; G2 (48 kHz) decoded 239.786 s.
     MP3 fixtures came out exact (2,646,000 frames = 240.000 s).
   - Our end-of-stream handling keeps data in the final buffer, so the loss is in the platform
     FLAC path: the extractor or Samsung's `c2.sec.flac.decoder`.
   - This matters for ending analysis (the Fusion vision says to preserve artistic endings).
   - **Follow-up:** compare `c2.android.flac.decoder`, and decide whether to pad or report
     the shortfall (F0-1 follow-up, or F1-1).
2. **Damaged files decode "successfully".**
   - A FLAC truncated at 40 % completes with the 95.9 s that exist.
   - An MP3 with 50 kB overwritten mid-file completes with 234.3 s of 240: the decoder
     resynchronises and drops the damaged frames silently.
   - Neither raises an error. Analysis must compare the decoded duration with the container
     duration rather than trust completion alone.
3. **Samples exceed 1.0.** Loud MP3 masters peaked at 1.093–1.096. The Dart model's doc
   comment now says the range is not clamped.
4. **Smaller observations:**
   - Opus and 48 kHz MP3 are the slowest common formats (~49–54×). Dolby E-AC3-JOC 6-channel
     is the slowest overall (43–47×).
   - The MediaStore `content://` route costs about 10–15 % against a direct path.
   - All are far above target.
5. **Not covered:**
   - SAF was exercised with one document (MP3) through the picker.
   - No cloud-backed or offline document providers.
   - No sustained multi-hour decoding.
   - The memory probe does not see codec memory in Samsung's codec process
     (`samsung.software.media.c2`).
   - Encoder delay is still not compensated (Opus reports +3 ms).

## 8. Evidence

- **In the repository:** `docs/sonus-1.7/f0-1-device-qa/*.jsonl`. These are all 253 run
  records, sanitized: library paths, song names and MediaStore ids are replaced by test ids.
- **Outside the repository:** `C:\Projects\Sonus\test_runs\2026-12-13-f01d-device-qa\`. It
  holds:
  - the raw records;
  - both harness logcats (by process id);
  - the plans;
  - fixtures with the generator, manifest and hashes;
  - both APKs with SHA-256 sums;
  - the baseline and after snapshots (package, settings);
  - the device state log;
  - the audio-flinger samples;
  - picker screenshots;
  - the table and summary scripts.

# Sonus 1.7 Audio Lab — F0-2 Audio Analysis Core v1

Ticket F0-2, authorised 2026-12-13. Branch `app-update-1.7-audio-lab`, built on F0-1
(`3336a35`, device-accepted). This report covers algorithms, reference values, tests,
performance, the FLAC end-of-stream investigation, limitations and open questions.

**Status: ACCEPTED by the owner (2026-12-13). Implemented, and verified on the device (F0-2-D, §9).**
- Measured on a Galaxy S26 Ultra (SM-S948U, Android 17 / API 37), with the QA harness only.
- Every documented pass criterion is met.
- The device session found one defect, now fixed (`aeb5ef5`): decoder priming trims were
  reported as missing audio.
- The FLAC shortfall is explained (§6). It is a Samsung platform behaviour and remains
  reported as incomplete.
- §5 keeps the host figures. The device figures are in §9.

---

## 1. What F0-2 adds

A reusable, read-only analysis of one local recording:

| Output | Source | Resolution |
|---|---|---|
| Leading/trailing silence, digital-silence parts, internal silent gaps | mono analysis stream | 10 ms windows |
| Integrated loudness (BS.1770-4), relative gate, loudness range (EBU 3342), momentary curve | **full-rate, all-channel** decoder PCM | 100 ms segments, 400 ms blocks |
| Sample peak, true peak (4× oversampled), samples over full scale | **full-rate, all-channel** decoder PCM | per recording (per 100 ms on the wire) |
| Energy curve (RMS dBFS) | mono analysis stream | 100 ms |
| Waveform min/max | mono analysis stream | 10 ms buckets, reducible |
| Completeness: decoded against declared duration, decoder trace | decoder stats | — |

**It never modifies:** playback, the engine, the queue, listening qualification, charts,
identities, source files, lyrics, cloud sync, backups, settings, navigation or any UI. It has
no production caller. A boundary test (`audio_decode_harness_test`) enforces both:
- no file in `lib/` outside the analysis code and `lib/debug/` imports it;
- the analysis code imports no database, identity, lyrics, feature, app, Supabase, sqflite or
  audio_service code.

It creates no cache table and no migration, and starts no library scan.

### Why a native measurement path

The F0-1 stream is mono, downmixed and resampled to 11,025 or 22,050 Hz. That is fine for
silence, energy and waveform, but not for loudness or true peak:
- BS.1770 weights each channel after K-weighting at the source rate. A downmix measures a
  different signal: out-of-phase content cancels, and L+R sums coherently.
- True peak needs the source samples oversampled ≥ 4×. Resampling to 11 kHz removes the very
  inter-sample peaks being measured. A mono peak is neither a sample peak nor a true peak.

So the narrowly scoped addition is a native **`LevelMeter`**. It reads the decoder's own PCM
(every channel, source rate) before the mono reduction. It is opt-in per decode
(`measureLevels`), and when the option is off the protocol is unchanged.

---

## 2. Architecture

```
MediaCodec PCM (n channels, source rate)
   ├─► LevelMeter (Kotlin, decode thread) ─► `levels` events, 10 segments per event
   │      K-weighting → weighted mean square / 100 ms
   │      sample peak, overs, 4× true peak
   └─► MonoResampler (F0-1) ─► `chunk` events (mono, 11,025 / 22,050 Hz)

Dart root isolate (events arrive here):
   AudioAnalysisService / AudioAnalysisJob
      MonoWindowAccumulator  (10 ms: mean square, min, max — no PCM kept)
      LevelAccumulator       (100 ms segments)
   on `completed` → AnalysisSnapshot (plain typed data)
      → Isolate.run(finaliseAnalysis)   (silence, gating, LRA, curves, completeness)
      → immutable AudioAnalysis
```

**Files:**
- Native: `LevelMeter.kt` (`LevelMeter`, `KWeightingFilter`, `TruePeakEstimator`).
- Native changes:
  - `AudioDecodeJob` gets the `measureLevels` option and batching.
  - `MediaCodecPcmSource` gets the stream trace and an optional decoder name.
  - The contracts and `AudioDecodeChannel` carry the new event, arguments and trace.
- Dart, `lib/core/audio/analysis/`:
  - `analysis_parameters.dart`
  - `audio_analysis_models.dart`
  - `analysis_accumulators.dart`
  - `analysis_computations.dart`
  - `audio_analysis_service.dart`
- Dart protocol:
  - `AudioDecodeLevels`, `AudioStreamTrace`;
  - the `measureLevels` and `decoderName` options;
  - protocol checks.
- Debug harness: plans gain `analyse` and `decoderName`; `analysis_plan_record.dart`.

**Protocol additions** (backwards compatible; F0-1 callers see no change):
- `start` takes `measureLevels` (bool) and `decoderName` (diagnostics only, validated against
  `[A-Za-z0-9._-]{1,128}` on both sides).
- The `levels` event carries:
  - `firstSegment`, `sampleRate`, `channels`;
  - `channelWeights` (Float64), `knownLayout`, `oversampling`;
  - `frames` (Int32), `weightedMeanSquare` (Float64);
  - `samplePeak` and `truePeak` (Float32), `overs` (Int32).
- Dart rejects the following as `protocol` errors:
  - levels that were not requested;
  - levels that arrive before info;
  - segments that are not contiguous;
  - arrays of unequal length;
  - a change of rate;
  - a completed decode whose level frames do not equal `inputFrames`.
- Terminal stats carry a `trace`:
  - input units, with first and last input timestamps;
  - output buffers, with first and last output timestamps;
  - the frames in the last buffer and in the end-of-stream buffer;
  - whether end-of-stream arrived;
  - **timestamp gaps**: output that started later than the previous buffer ended.

**Threading.** Flutter delivers platform-channel events on the root isolate, so chunks
arrive there whatever we do. Each chunk is reduced at once to 10 ms statistics. That costs
0.052 ms per second of audio (host JIT; §5), about 0.3 % of one core at 50× decode speed. The
PCM is not retained. The O(n) and sorting work of finalisation runs in a background isolate
(`Isolate.run`). Moving accumulation off the root isolate as well would mean copying every
chunk a second time for no measurable gain. It can be revisited if device profiling (§9)
shows a cost.

**Immutability and caching.** `AudioAnalysis` and its parts are `@immutable` plain data
(numbers, strings, enums, typed lists). They cross isolates unchanged and have a `toJson()`
summary.

`AudioAnalysis.currentVersion = 1` is the future cache's `analysis_version`. Bump it with any
algorithm or default-parameter change. Every parameter is explicit in `AnalysisParameters`
and serialisable.

---

## 3. Algorithms and their reference basis

### 3.1 Silence (`detectSilence`)

- **Windows:** 10 ms of the mono stream. Window k spans frames ⌊k·rate/100⌋ to
  ⌊(k+1)·rate/100⌋, so boundaries are exact and never drift.
- **Reference level:** the frame-weighted RMS of every window above the absolute floor.
- **Threshold:** `clamp(reference − 45 dB, −90 dBFS, −60 dBFS)`.
  - Modern masters (RMS above about −15 dBFS) get −60.
  - A −23 dBFS-RMS recording gets −68.
  - Quiet classical (around −50) gets the −90 floor, so soft passages are never "silence".
- **A window is sound** if its RMS ≥ threshold **or** its peak ≥ threshold + 20 dB. A lone
  click is never trimmed.
- **Digital silence:** window peak ≤ −120 dBFS. It is reported separately from low-level noise
  (`leadingDigital`, `trailingDigital`).
- **Boundaries:**
  - leading silence runs from the start to the first sound window;
  - trailing silence runs from the end of the last sound window to the end of the decoded
    audio;
  - fades count as sound until they fall below the threshold, so they are preserved.
- **Minimum duration:** silent runs inside the recording count as `gaps` only from 1 s
  (configurable). They are never boundaries.
- **Missing audio is not silence.** When the end was not decoded (§3.6), `trailing` and
  `trailingDigital` are `null` and `trailing_silence_unknown` is reported.
- **Precision:** one window (10 ms), plus the resampler's ±0.7 ms filter spread at 11,025 Hz.
- **Detection only:** nothing is trimmed and playback is unchanged.

### 3.2 Loudness (BS.1770-4, native K-weighting plus Dart gating)

- **K-weighting:** the two biquads (high shelf, then RLB high pass), derived per sample rate
  from the analogue prototypes (the libebur128 formulation), with double-precision state.
  - At 48 kHz the coefficients equal **ITU-R BS.1770-4 Tables 1–2** within 1e-6 (tested).
  - At 44.1 and 96 kHz the frequency response relative to 1 kHz matches **pyloudnorm 0.1.1**
    within 0.05 dB from 25 Hz to 15 kHz (tested).
  - pyloudnorm itself reads about 0.04 dB low in absolute terms: it rounds the filter
    constants. Ours gives the BS.1770 calibration value (−20.00 LUFS for a stereo 1 kHz sine
    at −20 dBFS).
- **Channel weights:**
  - 1.0 for L, R and C; 1.41 for the surrounds; 0 for LFE.
  - 6 channels are read as 5.1 and 8 as 7.1, in Android's canonical order.
  - Other channel counts use 1.0 for every channel and report `assumed_channel_layout`.
- **Segments:** the weighted mean square per 100 ms. Segment k spans source frames
  ⌊k·rate/10⌋ to ⌊(k+1)·rate/10⌋.
- **Blocks:** 400 ms (4 segments), stepped by 100 ms (75 % overlap). A short final segment is
  left out of every block.
- **Gating:**
  - absolute gate −70 LUFS (blocks strictly above it pass);
  - relative gate = power mean of the passing blocks − 10 LU;
  - integrated loudness = power mean of the blocks that pass both gates.
- **Loudness range (EBU Tech 3342):** 3 s short-term blocks every 100 ms, absolute gate
  −70 LUFS, relative gate −20 LU, then the 95th minus the 10th percentile (nearest rank).
- **When no value can be reported:**

  | Case | Integrated loudness | Loudness range | Limitation reported |
  |---|---|---|---|
  | Under 400 ms | `null` | `null` | `too_short_for_loudness` |
  | Every block at or below −70 LUFS | `null` | — | `below_absolute_gate` |
  | Under 3 s | — | `null` | `too_short_for_loudness_range` |
  | No levels measured | `null` | `null` | `levels_unavailable` (no sample or true peak either) |

### 3.3 Peaks

- **Sample peak:** the largest |x| on any channel of the decoder's PCM. It is never clamped,
  and `overs` counts samples with |x| > 1.
- **True peak:** the BS.1770-4 Annex 2 approach.
  - Oversampling is 4× below 96 kHz, 2× below 192 kHz, and none from 192 kHz.
  - The interpolator is a 49-tap Hann-windowed sinc in polyphase form.
  - The true peak is the largest absolute oversampled value, and never below the sample
    peak.
- **Measured accuracy** (against analytic sine amplitudes, `LevelMeterTest`):

  | Content | Error of the true-peak reading |
  |---|---|
  | Tones up to 0.36 × rate (15.9 kHz at 44.1 kHz) | −0.04 to +0.11 dB |
  | Crest halfway between samples (sample peak up to 3.01 dB low) | −0.04 to +0.11 dB |
  | 0.4 × rate (17.6 kHz at 44.1 kHz) | under-reads by up to 0.31 dB |
  | Closer to Nyquist | under-reads by more |

  - The small over-read near 15 kHz is passband ripple, which errs on the safe side for
    clipping checks.
  - Under-reading close to Nyquist is a documented limitation of any short 4× interpolator.
- **Analysis-stream peak:** the mono stream's peak is reported only as `analysisStreamPeak`.
  Without levels, `samplePeak` and `truePeak` are `null`; a mono peak is never labelled
  either.

### 3.4 Energy curve

- RMS dBFS of the mono stream per 100 ms, built from ten frame-weighted windows. Point k spans
  frames ⌊k·rate/10⌋ to ⌊(k+1)·rate/10⌋, the same boundaries as the windows.
- A point with no energy holds −120 dBFS.
- `startOf(k)` and `indexAt(time)` give exact time mapping.
- A step change lands in the right 100 ms point. A fade gives a constant slope (tested to
  ±0.1 dB per point).
- For a future Fusion planner there is also `LoudnessAnalysis.momentaryLufs`: K-weighted,
  every 100 ms, over 400 ms blocks.

### 3.5 Waveform peaks

- The min and max of the mono stream per 10 ms window, unclamped.
- `reduce(f)` merges f buckets. It is deterministic, and `reduce(a).reduce(b) == reduce(a·b)`.
- Bucket k spans windows k·f to (k+1)·f. `startOf(k)` is the exact frame time; for example,
  window 75 at 11,025 Hz starts at frame 8,268, which is 749.93 ms.
- No editor UI was built.

### 3.6 Completeness (decoded-duration validation)

`decoded = inputFrames / inputSampleRate`. It is compared with the container's declared
duration:

| Format class | Tolerance | Basis |
|---|---|---|
| Lossless (`audio/flac`, `audio/x-flac`, `audio/raw`, WAV) | 5 ms | The container declares an exact sample count (FLAC STREAMINFO) |
| Lossy | max(100 ms, 0.1 % of declared) | Containers estimate duration and add encoder delay and padding. F0-1-D measured −73 to +39 ms on intact files |

Outcomes:
- **`shorterThanDeclared`:** status **`incomplete`**. `missing` = declared − decoded,
  `trailing_silence_unknown` is reported, and trailing silence is `null`. Values describe the
  decoded audio only.
- **`longerThanDeclared`:** reported (`decoded_longer_than_declared`). Nothing is missing.
- **`noDeclaredDuration`:** completeness cannot be checked (`duration_unverified`).
- **Timestamp gaps from the trace:** status `incomplete` with `timestamp_gaps`. Times after a
  gap are on the decoded timeline.
- **No end-of-stream from the decoder:** status `incomplete` with `no_end_of_stream`.
- **Cancelled or failed:** no values at all (`hasValues == false`).

---

## 4. Tests and validated reference values

All tests use synthetic signals; no recordings are committed.

### Kotlin (`./gradlew :app:testProdDebugUnitTest --tests 'com.sonus.sonus_next.audiodecode.*'`)

All 67 tests pass. Of these, 24 are new: `LevelMeterTest` (17) and `AudioDecodeJobLevelsTest` (7).
F0-2-D added `OutputTimelineTest` (6), so the total is now 73, all passing.

| Check | Reference | Result |
|---|---|---|
| K-filter coefficients at 48 kHz | BS.1770-4 Tables 1–2 | equal within 1e-6 |
| Stereo 1 kHz at −23 dBFS, 44.1 and 48 kHz | EBU Tech 3341: −23.0 LUFS | within ±0.05 in every segment |
| Mono 1 kHz at −20 dBFS | −23.01 LUFS (mean square 0.005, K gain cancels −0.691) | within ±0.05 |
| Response 25 Hz–15 kHz at 44.1, 48 and 96 kHz, relative to 1 kHz | pyloudnorm 0.1.1 | within ±0.05 dB |
| 1 kHz absolute level at 44.1, 48 and 96 kHz | BS.1770 calibration, −20.00 LUFS | within ±0.015 |
| One channel of two | −3.01 dB | within ±0.01 |
| 5.1 weights | BS.1770-4: surrounds 1.41, LFE 0 | exact |
| 20 Hz attenuation | K-curve | more than 10 dB down |
| True peak, fs/4 sine at 45° phase | +3.01 dB above the sample peak (analytic 1.0) | within 0.1 dB |
| True peak, frequency sweep and straddled crests | analytic amplitude | −0.1 to +0.15 dB (−0.5 at 0.4 fs) |
| Peaks above 0 dBFS (1.25, −1.5) | — | unclamped, 2 overs counted |
| Segment boundaries (44.1, 48, 22.05, 8 and 44.101 kHz) | ⌊k·rate/10⌋ | exact; frames sum to the input |
| Block-size independence (1,152 vs 4,096) | — | identical segments |
| Job: segment count, batching, order before terminal | 2.55 s → 26 segments, batches of 10, 10, 6 | as expected |
| Job: failed, cancelled, channel change, trace passthrough | — | no partial flush; no further levels; fails; passes through |
| Meter speed, 60 s of 48 kHz stereo (JVM) | under 1.5 s | about 0.18 s |

### Dart

- `test/core/audio/analysis`: 81 tests, all passing.
- Decoding: 9 new channel-protocol tests in `method_channel_audio_decoder_test`.
- Debug harness: 4 new tests in `decode_measurement_plan_test` and 1 new in
  `audio_decode_harness_test`.
- Targeted regression set (`test/core/audio`, `test/debug`, `test/features/player`,
  `test/features/analytics`, `test/core/lyrics`): 1,431 passed, 0 failed. F0-1 had 1,336;
  the 95 added are the F0-2 tests.
- `flutter analyze` (whole project): no issues. `dart format`: no changes.
- **After F0-2-D** (`aeb5ef5` plus the docs):
  - targeted regression set: 1,433 passed, 0 failed (2 new harness tests);
  - `test/core` + `test/debug`: 1,272 passed;
  - `flutter analyze`: no issues.

| Group | Reference values |
|---|---|
| EBU Tech 3341 cases 1–5 | −23.0 / −33.0 / −23.0 / −23.0 / −23.0 LUFS, ±0.1. All pass |
| EBU Tech 3342 cases 1–4 | LRA 10 / 5 / 20 / 15 LU, ±1. All pass |
| Gating, worked exactly | Silence/−23/silence: −23 + 10·log₁₀(100/103), 103 of 197 blocks. −23 then −40: relative gate −23 + 10·log₁₀(½(1+10^−1.7)) − 10; integrated −23 + 10·log₁₀((98.5 + 1.5·10^−1.7)/100). Both within 1e-9 |
| Gate edges | −75 LUFS: none, 0 of 97 blocks. −69 LUFS: −69. 300 ms: no blocks |
| Silence | Leading 2 s and trailing 1.5 s digital silence (±10 ms). −100 dBFS noise is silence but not digital. A −55 dBFS passage in a loud mix is not silence. A quiet recording drops the threshold to −90. Fade-out and fade-in crossings within ±20 ms of the analytic crossing. A 1.5 s gap is reported; 0.5 s is not. A click is sound. Fully silent; noise-only; 50 ms; empty. Chunking (1 / 333 / 11,025 frames) gives identical JSON |
| Energy and waveform | Exact window boundaries at 11,025 and 22,050 Hz. Bucket min/max equal a brute-force scan. Values above full scale kept. `reduce` composes. −40 → −10 dBFS step lands at point 20 (−43.01 → −13.01). Fade slope −1 dB per point. Deterministic |
| Completeness (F0-1-D cases) | FLAC G1 missing 184,308 µs → `shorterThanDeclared`. MP3 −44/−32, AAC −13, E-AC3 −73 and Opus +3 ms → `matches`. Truncated FLAC (E3) and damaged MP3 (E6) → `shorterThanDeclared`. Timestamp gaps and a missing end-of-stream → incomplete |
| Result | Short decode → `incomplete`, trailing `null`, missing 2 s. No levels → no loudness and no sample or true peak (`analysisStreamPeak` only). +0.77 dBFS sample peak and +1.66 dBTP true peak → `exceedsFullScale` |
| Pipeline | Background isolate equals inline. Repeat analysis is identical. Two concurrent jobs stay independent. Cancel → `cancelled`, decoder cancelled, accumulators released. Decoder failure keeps its code (also `busy`). Stream ends without a terminal event → failed. Stream error → failed. Completed without info → failed. Final computation throws → failed. Subscription released. Rate passed through |
| Regression (bug found in F0-2) | A slow final computation must not be taken for a lost decode. This failed before the fix: the decode stream's `onDone` raced the isolate |

---

## 5. Performance

**Host only (Windows, JIT, flutter test; JVM for Kotlin). Not device figures.**

| Measure | 4 min | 10 min | 60 min |
|---|---|---|---|
| Root-isolate accumulation | 12.3 ms | 31.4 ms | 186.9 ms (0.052 ms per s of audio) |
| Final computation, inline | 11.0 ms | 15.2 ms | 17.0 ms |
| Final computation, `Isolate.run` (wall) | 6.1 ms | 12.0 ms | 14.0 ms |
| Retained state | 309 KiB | 773 KiB | 4.6 MiB |

- **Memory is bounded per minute of audio:** 12 bytes per 10 ms window plus 12 bytes per
  100 ms segment, about 77 KiB per minute. No PCM is retained, and accumulators are released
  as soon as the snapshot is taken or the job ends.
- **Native level meter (JVM, host):**
  - 60 s of 48 kHz stereo is metered in about 0.18 s, roughly 330× real time.
  - The work is about 60 multiply-adds per sample: 4 × 13 polyphase taps plus two biquads.
  - On the phone this runs on the decode thread, beside the resampler. Before the change,
    F0-1-D decoding was 43–112×.
  - **On the device the meter is far slower than the host suggested** (§9.2):
    - it roughly halves throughput, to about 28× on 44.1 kHz stereo and 22× on 48 kHz;
    - that is still above the 15× target.
    - The likely reason is that the decode threads run at background priority, which on
      this phone usually means its efficiency cores. That cause is not verified.
- **Playback interference:** none was measured on the device (§9.5).

---

## 6. FLAC ending discrepancy (§3 of the brief)

### Device result (F0-2-D): the cause is Samsung's FLAC extractor and decoder pair

Evidence: `docs/sonus-1.7/f0-2-device-qa/f02d-flac-*.jsonl` and
`dumpsys media.extractor`. There were 21 sources: the 18 variants plus G1, G2 and E3.

1. **MediaExtractor behaviour.**
   - The phone opens FLAC with Samsung's own `SFLACExtractor`
     (`/system/lib64/extractors/libsflacextractor.so`). It ranks ahead of AOSP's
     `libflacextractor.so`.
   - It does not deliver FLAC frames. It delivers unframed byte chunks (`inpS` 102,400)
     with sample time **0 on every unit**.
   - So the input units are not the FLAC frames:
     - 281 units for 322 frames (44.1/16, whole, c5);
     - 1,605 units for 704 frames (96/16, c0).
   - The extractor reports the duration correctly.
2. **MediaCodec output.** `c2.sec.flac.decoder` parses the frames itself and stamps the
   output timestamps itself. It returns whole frames only.
3. **Decoder selection.** The default for FLAC is `c2.sec.flac.decoder`. AOSP's
   `c2.android.flac.decoder` is installed and can be selected. Fed the same unframed chunks,
   it loses **2–52 %** of the audio, with output timestamps 0, on 20 of 21 files. That rules
   out switching decoders as a fix.
4. **Final frame and end-of-stream.** With the Samsung decoder, the last **0–2 frames** are
   missing on 14 of 21 files.
   - A partial final frame (+1,234 frames) is usually lost. G1 and G2 lose a whole frame as
     well.
   - The loss is deterministic per file: the repeat runs were identical.
   - Flagging end-of-stream on the last data buffer, rather than on a separate empty one,
     changed nothing. That was tried as an experiment, measured identical, and not kept.
5. **Bit depth, rate and compression level.** All of them have files that are affected and
   files that are not:
   - 44.1/16 c0 and c8 were exact, but 44.1/16 c5 lost 1,234 frames;
   - 96/16 c0 lost 722 frames.
   - The loss tracks how the extractor's 100 KiB chunks fall against the last frames, not
     any single parameter.
6. **Declared versus decoded frames.**
   - STREAMINFO is always correct, confirmed by libsndfile.
   - The shortfall ranges from 0 to 10,240 frames.
   - It is reported as `shorterThanDeclared` whenever it is over 5 ms. The one exception:
     48k/16 c0 lost 82 frames (1.7 ms), which is inside the lossless tolerance.
7. **Samsung-specific:** very probably.
   - Both components involved are Samsung's own.
   - AOSP's extractor would hand the decoder one frame per unit with timestamps.
   - This was not verified on a non-Samsung device.

**Fix:** none is possible within scope.
- MediaExtractor gives an app no way to choose the extractor plugin.
- The AOSP decoder is worse.
- Correct audio would need a FLAC parser of Sonus's own, which is out of scope here and is
  an architecture decision.
- **Missing audio is never padded.**

Affected analyses stay `incomplete` (`decoded_shorter_than_declared`), with trailing
silence `null` and `trailing_silence_unknown`. This was verified on all 14 short files: none
reported a trailing-silence value.

### Off-device findings (before F0-2-D)

1. **Source.**
   - The fixtures are complete.
     - STREAMINFO declares 10,584,000 frames (G1, 44.1 kHz, 16-bit) and 11,520,000 frames
       (G2, 48 kHz, 24-bit).
     - libsndfile 1.2.2 decodes every frame of both.
   - The phone decoded exactly **2,582 × 4096 = 10,575,872** frames (G1) and
     **2,810 × 4096 = 11,509,760** (G2).
     - Both files use 4,096-frame blocks.
     - G1 has 2,584 FLAC frames, the last being 4,032. G2 has 2,813, the last being 2,048.
   - So the device path returns **whole FLAC frames and omits the final 2 (G1) and 3 (G2)**:
     184.3 ms and 213.3 ms.
   - The loss is in the platform's FLAC path, either the extractor (MediaExtractor) or
     `c2.sec.flac.decoder`, not in Sonus's pipeline:
     - the same Kotlin path returns exact counts for MP3, at 2,646,000 frames = 240.000 s on
       G4–G6;
     - the end-of-stream buffer's data is kept (`drainOutput`).
   - Which of the two platform components is at fault is **not established**. F0-1-D
     recorded no per-unit trace. F0-2 adds that trace (input units and timestamps against
     output) plus a diagnostic `decoderName` override, which settle it in one device run
     (§9).
2. **Missing samples or wrong declaration:** samples are truly missing. The declared
   240.000 s is correct (STREAMINFO, confirmed by an independent decoder).
3. **Variation.**
   - Two data points so far: 16/44.1 kHz lost 2 frames and 24/48 kHz lost 3. The loss is in
     whole frames, not constant in time.
   - The 40 %-truncated FLAC (E3) also decoded to a whole number of blocks
     (1,032 × 4,096).
   - Encoder variation is untested: only libsndfile was available.
   - 18 variant fixtures are prepared for the device run (§9): 44.1, 48 and 96 kHz; 16- and
     24-bit; final block partial or whole; compression levels 0, 5 and 8.
4. **Detectable by end-of-stream validation:** yes. 184 ms short of an exact lossless
   declaration fails the 5 ms tolerance, so G1, G2 and E3 are `shorterThanDeclared`, and the
   analysis is `incomplete` with trailing silence unknown.
5. **Correction without fabricated samples:**
   - If `c2.android.flac.decoder` returns every frame, a narrow fix is possible: prefer that
     decoder for FLAC in analysis.
   - If both decoders lose the frames, the extractor is at fault. The fix would then be a
     FLAC parser of our own, which is out of scope.
   - Padding with zeros would fabricate audio, and is **not** done.
   - **No correction is made in F0-2,** because the cause is not established. Results are
     marked incomplete instead.

### Truncated and damaged files that complete without error

- **Truncated FLAC (E3):** STREAMINFO still declares 240 s and 95.9 s is decoded, so it is
  `shorterThanDeclared` and `incomplete`.
- **MP3 with 50 kB overwritten (E6):** 234.3 s of 240.0 s, so `shorterThanDeclared` and
  `incomplete`.
  - Device: the decoder keeps timestamps across its resync. The trace reports one real gap
    of 130.6 ms at output buffer 4,599 (about 120 s, the damaged middle). It also reports a 25.1 ms priming trim at
    buffer 1, which is not counted as missing (§9.4).
- **No declared duration:** `duration_unverified`. A truncation then cannot be proven; that is
  reported, not hidden.

---

## 7. Limitations and risks

- **FLAC on Samsung devices** (§6): 0–2 trailing frames are lost by the platform. The
  analysis is reported `incomplete`. It is not corrected.
- **True peak:** under-reads by up to 0.31 dB at 0.4 fs, more near Nyquist (49-tap
  interpolator). It is never below the sample peak.
  - On the device, the worst case among the reference files was −0.22 dB, on G1 FLAC.
  - **Not resolved.**
- **Float sources above 0 dBFS:** Android's raw decoder delivers 16-bit PCM. Overs are
  clipped before Sonus sees them.
  - Device Q7: the file's sample peak is +2.92 dBFS, and Sonus reports 0.00 dBFS with
    `exceedsFullScale`.
  - Loudness is unaffected.
- **Level meter cost** on the device: about 55 % of decode throughput (§9.2).
- **Channel layouts** other than mono, stereo, 5.1 and 7.1 assume equal weights; this is
  reported.
- **Silence timing:** ±10 ms (window resolution), on the decoded timeline.
  - Encoder delay and padding (MP3/AAC priming) are not compensated (F0-1 limitation). On
    this phone the decoders trim the priming themselves, and the trace reports the trim as
    `leadingTrimUs`.
  - After a timestamp gap, times are offset by the gap.
- **Lossy durations:** the 100 ms / 0.1 % tolerance accepts small real truncations in lossy
  files (under 100 ms).
- **Silence, energy curve and waveform** describe the mono downmix: out-of-phase stereo
  content reads low.
  - Device Q3: fully antiphase stereo (L = −R) is reported `entirelySilent`, although its
    loudness is correctly −19.99 LUFS.
  - Loudness and peaks do not have this problem: they are full-resolution, and identical at
    11,025 and 22,050 Hz.
- **Isolate:** accumulation stays on the root isolate by design (§2).
  - On the device, the final computation took at most 7.6 ms.
  - Throughput without the meter equals decode-only (§9.2).
- **Concurrency:**
  - the native limit is two decodes; a third analysis fails with `busy`;
  - there is no queue, which is F1-2's job;
  - analysis and harness decodes share the limit.
- **Very long recordings:** about 4.6 MiB of retained state per hour of audio. No cap is
  enforced.

## 8. Open questions

1. ~~FLAC root cause~~: answered in §6, Samsung's extractor and decoder pair. Open:
   - whether Sonus ever wants its own FLAC parser for exact lossless analysis. That is an
     architecture decision for after F0-2.
2. ~~Timestamps across resync~~: yes, for Samsung's MP3 decoder (E6, §9.4).
3. Should F1-1 store the 10 Hz energy curve (the plan proposed 4 Hz), and both mono and
   K-weighted curves?
4. Should a lossy shortfall smaller than the tolerance ever be reported, for example from
   the trace's input timestamps?
5. The F1-1 schema proposal lists status values `complete|partial|failed`. F0-2's outcomes
   are `complete|incomplete|cancelled|failed`, and cancelled results are never cached. The
   proposed mapping is incomplete → partial.

## 9. Device verification (F0-2-D, 2026-12-13)

### 9.1 Session

- **Device:** Galaxy S26 Ultra SM-S948U, Android 17 (API 37), build
  CP2A.260605.016.S948USQS6BZK4.
- **Installed:** only the QA harness `com.sonus.sonus_next.qa`.
  - Installed in place: vc 499510 → 499596 → 499599 (EOS experiment) → 499602 → 499618
    → **499622 (`aeb5ef5`, final)**.
  - The signer was checked before every install: APK SHA-256 cert `92dd91c7…776ab`, the same
    as the installed package.
- **Production Sonus untouched:** vc 497630, update time 2026-12-12 08:53:57, not running.
- **Phone state restored and checked against the baseline:**
  - system settings, rotation, display and animations unchanged;
  - 1,239 MediaStore audio rows;
  - QA `READ_MEDIA_AUDIO` granted only for the session, then revoked;
  - the phone returned to the launcher.
- **Raw evidence:** `C:\Projects\Sonus\test_runs\2026-12-13-f02d-device-qa`.
- **Sanitised records:** `docs/sonus-1.7/f0-2-device-qa/`. Library paths are replaced; the
  directory also holds the fixture generator, the reference script and the summary scripts.
- **Builds used:**
  - Plans P1–P4, Q and D ran on `a9daaa2`.
  - The gap re-measurement and the playback plan E ran on `aeb5ef5`.
  - The fix only changes per-buffer bookkeeping. E's RTF, 28.2× on R1, equals P2's 28.4×.
- **Sources:** R1–R6 are real library files (MP3 CBR 320/192/128, MP3 VBR, AAC M4A, Samsung
  E-AC-3 M4A). G1–G6 are the F0-1-D fixtures.

### 9.2 Performance (on the device, full-rate multichannel level meter on unless stated)

| Plan | Runs | RTF min | RTF median | RTF max | Peak memory Δ | Cancel, native max (median) | Cancel round trip max |
|---|---|---|---|---|---|---|---|
| P1 decode only (F0-1 path, same build) | 36 | 47.2× | 59.3× | 118.3× | 26.6 MB | 3.35 ms (0.98) | 3.7 ms |
| P2 analysis, levels on, 11,025 Hz | 36 | **21.7×** | 28.3× | 45.1× | 37.7 MB | 4.66 ms (1.29) | 5.3 ms |
| P3 analysis, levels off | 24 | 42.8× | 58.5× | 104.9× | 39.0 MB | — | — |
| P4 analysis, levels on, 22,050 Hz | 12 | 22.4× | 28.0× | 41.8× | 36.3 MB | — | — |
| E analysis during playback | 15 | **21.4×** | 28.2× | 31.3× | 28.1 MB | 8.79 ms (1.27) | 9.4 ms |
| F0-1-D reference (vc 499510) | — | 43.1× | 55.0× | 111.9× | 29.4 MB | 5.57 ms | — |

Per source (median RTF):

| Source | Decode | Levels | No levels | 22,050 | Playback | Levels ÷ decode |
|---|---|---|---|---|---|---|
| R1 MP3 320 44.1k | 63.1 | 28.4 | 63.4 | 29.0 | 28.2 | 0.45 |
| R2 MP3 192 44.1k | 62.8 | 28.4 | 63.8 | 27.9 | — | 0.45 |
| R3 MP3 128 44.1k | 64.4 | 28.3 | 64.2 | 28.2 | — | 0.44 |
| R4 MP3 VBR 44.1k | 64.0 | 28.3 | 62.8 | 28.1 | 28.3 | 0.44 |
| R5 AAC 44.1k | 58.2 | 27.8 | 55.1 | 27.7 | — | 0.48 |
| R6 E-AC-3 48k | 47.5 | 32.4 | 42.9 | 31.7 | 30.4 | 0.68 |
| G1 FLAC 44.1/16 | 116.5 | 45.1 | 103.2 | 41.8 | — | 0.39 |
| G2 FLAC 48/24 | 107.6 | 41.3 | 93.3 | 38.5 | — | 0.38 |
| G3 Opus 48k | 49.6 | 21.8 | 47.7 | 22.4 | 21.6 | 0.44 |
| G4 MP3 VBR 48k | 53.7 | 23.2 | 50.0 | 23.2 | 22.4 | 0.43 |
| G5 MP3 CBR 48k | 52.6 | 25.4 | 50.0 | 23.4 | — | 0.48 |
| G6 MP3 VBR 44.1k | 56.2 | 28.3 | 54.9 | 26.7 | — | 0.50 |

- **The extra cost of loudness and true peak is the native meter.**
  - With levels off, analysis runs at decode-only speed, so the Dart accumulation and
    finalisation cost nothing measurable. The final computation took at most 7.6 ms.
  - With levels on, throughput falls to 38–68 % of decode-only. 44.1 kHz stereo is flat at
    about 28× whatever the codec, which shows the meter is the limiting stage.
  - The rate of the mono analysis stream (11,025 or 22,050 Hz) does not matter.
- **CPU:** the QA process used about 105 % of one core while running (maximum 155 %). The
  decode threads used up to 97 % of one core. This was sampled from `/proc/<pid>/stat`, since
  simpleperf is blocked by the kernel.
- **Memory:** process RSS was at most 295 MB and VmHWM at most 302 MB (Flutter profile
  build). The per-decode native peak Δ was at most 39 MB.
- **Thermal:** the status was 0 at the start and reached 1 ("light") during the P2 analysis
  runs, staying there. It never went above 1. The battery went from 32.8 to 38.5 °C while
  charging over USB. No throttling was visible: the RTF in the last plan (E) equals P2's.
- **Cancellation** (analysis path, levels on, at 30 %):
  - every run ended `cancelled` with no values;
  - native latency was at most 8.79 ms (R6 E-AC-3 during playback), with a median of
    1.3 ms;
  - the Dart round trip was at most 9.4 ms.

### 9.3 Correctness against independent references

**References.** These were computed on the PC from the same files, decoded by libsndfile:
- integrated loudness: pyloudnorm 0.1.1 with exact BS.1770 filters (`DeMan`);
- loudness range: an EBU 3342 implementation of our own;
- true peak: 16× polyphase oversampling;
- energy curve: computed at 11,025 Hz.

The tools are `compute_references.py` and `compare_correctness.py`, and the fixtures come
from `make_quality_fixtures.py`.

| Fixture | Check | Device | Reference |
|---|---|---|---|
| Q1 EBU 3341 case 5 (FLAC/MP3/Opus) | integrated | −22.97 / −22.98 / −22.98 LUFS | −22.98 (spec −23.0 ± 0.1) |
| Q1 | LRA | 6.00 LU | 6.00 |
| Q2 EBU 3342 case 4 | LRA | 15.00 LU | 15.00 (spec 15 ± 1) |
| Q3 antiphase L = −R | integrated / true peak | −19.99 LUFS / −19.99 dBTP | −19.99 / −19.99 |
| Q4 fs/4 at 45° | sample / true peak | −3.46 dBFS / −0.34 dBTP | −3.46 / −0.33 |
| Q5 2 s + 5 s + 1.5 s silence | leading / trailing | 2.000 s / 1.490 s (11,025), 1.500 s (22,050) | 2.000 / 1.500 |
| Q6 3 s fade over 60 dB | trailing | 1.610 s | 1.6145 s (derived from the threshold −70.72) |
| Q8 5.1, tone on a surround only | integrated | −21.51 LUFS | −21.52 (weight 1.41) |
| Q9 5.1, tone on LFE only | integrated | none (below gate) | LFE excluded |
| Q7 float WAV, overs to 1.4 | sample peak | 0.00 dBFS, `exceedsFullScale` | +2.92: **clipped by the platform** (§7) |
| G1–G6 (music-like) | integrated | Δ ≤ 0.004 LU | |
| G1–G6 | true peak | Δ −0.02 to −0.06 dB; **G1 −0.22 dB** (known high-frequency under-read) | |
| G1–G6 | LRA | 0.67–0.70 LU | 0.53–0.54 (Δ about 0.15 LU, not resolved; the percentile method is the likely cause) |
| All Q and G | energy curve, 100 ms | RMS Δ ≤ 0.02 dB; max 0.74 dB (G1); Opus only on its final partial point | |

- **Mono reduction does not contaminate loudness or true peak:**
  - every value is identical at 11,025 and 22,050 Hz;
  - on Q3 the mono stream peak is 0.0 while the loudness and true peak are full-scale
    correct.
  - It does affect silence: Q3 reads as `entirelySilent` (§7).
- **Chunk ordering and timestamps:** `orderingOk` on every decode-only run. The trace
  timestamps are monotonic, and the first-output and last-output times are consistent with
  the decoded duration.
- **Completeness:** see §6 and §9.4.

### 9.4 Defect found and fixed: priming trim reported as missing audio (`aeb5ef5`)

- **Symptom:**
  - 10 of 12 MP3 and E-AC-3 analyses were `incomplete` (`timestamp_gaps`), each with one
    gap of 3.3–25.1 ms;
  - yet the decoded duration matched the declared one.
- **Cause, shown with a diagnostics build** (`6538fcd`, plan `f02d-gap-trace`):
  - the gap always comes before output buffer 1, the second buffer;
  - the first buffer plus the gap is exactly one regular frame:
    - G4: 623 + 529 = 1,152;
    - G6: 47 + 1,105 = 1,152;
    - R2: 1,007 + 145 = 1,152;
    - R6 (E-AC-3): 1,151 + 385 = 1,536.
  - Samsung's decoders trim the priming samples from the first frame but stamp the shortened
    buffer at the frame's start.
- **Fix:**
  - `OutputTimeline` reports exactly that pattern as `leadingTrimUs`;
  - every other late start still counts. E6's real 130.6 ms gap at buffer 4,599 is still
    reported, together with its 25.1 ms trim.
  - Regression test `OutputTimelineTest`: 3 of 6 tests fail without the rule.
- **Re-measured** (`f02d-gap-fixed`): all 10 are `complete` with `missingUs` 0. FLAC and E6
  are unchanged and `incomplete`.

**Damaged and truncated files** (plan D, 2 runs plus a cancellation each):
- E2 (random bytes), E4 (text named .flac) and E5 (empty) fail as `unreadable`.
- E3 (FLAC truncated to 40 %) is `incomplete`:
  - missing 144.1 s;
  - trailing silence `null`;
  - loudness is measured over the decoded part only.
- E6 (damaged MP3) is `incomplete` with a missing 5.73 s and one timestamp gap.
- There were no crashes and no ANRs. The cancellations ended `cancelled`. No partial result
  was reported as complete.

### 9.5 Analysis during playback (plan E)

- **Set-up:**
  - the QA playback probe played G1 FLAC at volume 0.15;
  - meanwhile R1, R4, R6, G3 and G4 were analysed with levels on, 3 full runs plus 3
    cancellations each.
- **Playback:**
  - playback position advanced exactly with wall time on every run (drift 0 ms);
  - no stalled or not-ready samples and no state changes.
  - `dumpsys media.audio_flinger`: **0 partial and 0 empty underruns** in all 144 counter
    readings (18 samples × 8 mixer threads).
- **Analysis:** RTF 21.4–31.3×, all 15 complete, all 15 cancellations clean. The decoders
  coexisted with playback's FLAC decoder without contention errors.

### 9.6 Acceptance

| Criterion (§9 before verification) | Result |
|---|---|
| RTF ≥ 15× with levels, on the device | **Pass:** minimum 21.4× (Opus 48 kHz during playback); median 28.2× |
| 0 underruns during playback | **Pass:** 0 / 0 in 144 readings; probe drift 0 ms |
| Trace explains the FLAC shortfall | **Pass:** Samsung `SFLACExtractor` sends unframed chunks; `c2.sec.flac.decoder` drops 0–2 tail frames (§6) |

- **Additional checks passed:**
  - correctness against independent references (§9.3);
  - damaged and incomplete handling (§9.4);
  - cancellation.
- **One defect was found and fixed** (§9.4).
- **Limitations that remain** (§7):
  - Samsung FLAC tail loss, reported incomplete;
  - the true-peak high-frequency under-read;
  - mono-based silence;
  - platform clipping of float overs;
  - LRA about 0.15 LU above the reference on low-LRA music;
  - the meter's cost.

**F0-2 meets every documented acceptance criterion on the device.**

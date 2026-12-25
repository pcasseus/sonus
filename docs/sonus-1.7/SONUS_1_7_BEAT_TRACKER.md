# Sonus 1.7 Fusion: on-device beat and downbeat tracker

Status: ported and verified on the development computer (2026-12-17). Not yet built into the
app. Not yet run on a phone (Fusion QA checkpoint).

## Why

Fusion's own beat/downbeat heuristic (F6) works on simple material but fails on real music: on
the 20-song JamendoLyrics research corpus it gave downbeats for only 3 songs, and its beats
agree with Beat This! at F 0.78. Beat-aligned, phrase-aware transitions need reliable beats and
downbeats.

## Model and licence

- Beat This! (Foscarin, Schlüter, Widmer, ISMIR 2024), Institute of Computational Perception,
  JKU Linz: https://github.com/CPJKU/beat_this, revision
  `b95c8ab0c58c2d9fcfd40508ae8dffbc05ac4f5c`. Code and published weights: MIT ("Copyright (c)
  2024 Institute of Computational Perception, JKU Linz, Austria"). The README notes that some
  training audio was copyrighted or under limited Creative Commons licences and leaves the
  assessment to the user; the weights themselves are published under MIT.
- Shipped model: `small0` (2.1 M parameters), converted to half precision: 4.5 MB.
- Runtime: the ggml already vendored with whisper.cpp (MIT, CPU only, same build flags). No new
  library. Owner decision 2026-12-17: ggml port (not ONNX Runtime, which would add about 30 MB
  to the APK).
- Research-only dependencies never ship: PyTorch, torchaudio, soxr (LGPL-2.1), ONNX Runtime.

## The port

`android/app/src/main/cpp/beat_tracker/beat_tracker.{h,cpp}`:

- Front end: 22050 Hz mono, Hann 1024, hop 441 (50 fps), magnitude / sqrt(1024), the model's own
  128-band mel filterbank (shipped in the weights file), log1p(1000 x).
- Network: stem convolution, three frequency/time partial-transformer blocks, six rotary
  transformer layers, summed beat/downbeat head; batch norms folded; exact (erf) GELU; flash
  attention (no 1500 x 1500 score matrices).
- Whole song: 30 s chunks with 6-frame borders, earlier chunk wins; peaks above probability 0.5
  within +/-70 ms; downbeats moved to the nearest beat (Beat This! "minimal" post-processing,
  no DBN).
- Sonus addition, for beat matching: each single-frame peak is moved to the vertex of the
  parabola through its logit and its two neighbours (at most half a frame), so times are not
  on the 20 ms grid. The host tool's `--no-refine` gives the unrefined times.

## Verification (development computer)

| Check | Result |
|---|---|
| Every stage vs PyTorch (one 30 s chunk) | max relative difference about 7e-4; logits within 1.6e-3 |
| Spectrogram vs torchaudio (242 s song) | max difference 1.2e-4 |
| Whole-song beats/downbeats vs PyTorch, 20 real songs, f32 | F 1.000 / 1.000 on every song |
| Same, f16 weights | mean 1.000 / 1.000, lowest 0.997 / 0.995 |
| Speed, 1 thread (PC) | 6 % of real time (about 14 s for a 4 min song) |
| Sub-frame refinement, 12 synthetic clips delayed 0/5/10/15 ms (5,285 beats) | jitter around each clip's own offset: p95 20.0 ms unrefined, 11.3 ms refined; RMS 7.7 to 5.9 ms. A constant +11 ms offset to the labels remains in both; it is the same on both decks of a mix, so it cancels |

Model quality (research results, `research/fusion-eval/results/beat-this-v0/FINDINGS.md`): on a
12-clip synthetic set with exact labels, beats F 0.96 and downbeats F 0.94; on real songs the
small model agrees with the full model at beats 0.96 and downbeats 0.93. Real-music accuracy
against human labels has not been measured (the corpus has none). Audio band-limited to 11025 Hz
(the app's analysis rate) loses a little (0.94 / 0.92), so the tracker gets its own 22050 Hz
decode.

## In the app

- **Android.** The tracker is built into `libsonus_asr.so` beside whisper.cpp, so the APK has one
  copy of ggml. The f16 weights (`assets/beat_tracker/beat_this_small0_f16_v1.sbtw`, 4.5 MB) are
  copied once to no-backup storage and checked by size and SHA-256 before every run; a copy that
  does not match is deleted. `BeatTrackingRun` decodes the file to 22050 Hz mono in memory
  (at most 20 minutes) and runs the tracker. Every step can be cancelled. Channel
  `sonus/beat_tracker` (`track`, `cancel`, `available`) runs one file at a time on a
  low-priority thread.
- **Dart.** `MethodChannelBeatTracker` queues runs, because the native side refuses a second as
  busy. `AudioAnalysisJob` asks it for beats after its own decode, only when the rhythm analysis
  runs (QA builds with `SONUS_RHYTHM_ANALYSIS`; release builds never). Cancelling the analysis
  cancels the tracker. If the tracker is unavailable or fails, the F6 heuristic's beats are kept.
  Analysis version 4 marks the change, so QA caches are analysed again; version 5 marks the
  refined beat times.
- **Facts kept** (`tracked_rhythm.dart`). The tracker gives times only. Every confidence is
  measured from the beats; none is calibrated against labelled music.
  - Tempo: the median of 9-beat least-squares slopes. Its confidence is the share of steady
    windows (within 3 %) times the share of the music that the beats span.
  - Beats: confidence is the share of regular intervals (within a factor of 1.33 of the median)
    times the same coverage.
  - Downbeats: claimed only when four beats per bar is the most common bar length. Their
    confidence is the share of bars that hold exactly four beats, gated by the existing 0.6
    minimum. Other meters are unknown.
  - Phrases: the F6 phrase rule applied to the tracker's bars.
- **Licence.** Beat This! (code and weights, MIT, Institute of Computational Perception,
  JKU Linz) is on the app's licences page with the ggml and Whisper notices.

On the 20 real songs (`research/fusion-eval/results/tracked-rhythm-v0`):
- 19 get four-beat downbeats; Moon_I_Mean is unknown (not four-beat bars).
- Downbeat confidence: 15 songs at 0.77 or more, and three borderline at 0.60 to 0.63, which
  pass the 0.6 gate.
- Beat confidence is below 0.8 on 5 songs (0.55 to 0.78). These are where the tracker's beats
  have gaps or doubled beats.

## Still to verify

- Speed, memory and battery on the phone (Fusion checkpoint).
- Whether the tracker's resampler (the app's `MonoResampler`, cutoff at about 9.9 kHz) costs
  anything against the research decode.
- Whether the measured confidences above separate good grids from bad ones. That needs
  human-labelled music, which the corpus does not have; until then the gates stay conservative.

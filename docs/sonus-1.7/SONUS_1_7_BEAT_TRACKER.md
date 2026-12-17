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

## Verification (development computer)

| Check | Result |
|---|---|
| Every stage vs PyTorch (one 30 s chunk) | max relative difference about 7e-4; logits within 1.6e-3 |
| Spectrogram vs torchaudio (242 s song) | max difference 1.2e-4 |
| Whole-song beats/downbeats vs PyTorch, 20 real songs, f32 | F 1.000 / 1.000 on every song |
| Same, f16 weights | mean 1.000 / 1.000, lowest 0.997 / 0.995 |
| Speed, 1 thread (PC) | 6 % of real time (about 14 s for a 4 min song) |

Model quality (research results, `research/fusion-eval/results/beat-this-v0/FINDINGS.md`): on a
12-clip synthetic set with exact labels, beats F 0.96 and downbeats F 0.94; on real songs the
small model agrees with the full model at beats 0.96 and downbeats 0.93. Real-music accuracy
against human labels has not been measured (the corpus has none). Audio band-limited to 11025 Hz
(the app's analysis rate) loses a little (0.94 / 0.92), so the tracker gets its own 22050 Hz
decode.

## Still to verify

Speed, memory and battery on the phone (Fusion checkpoint), and how its confidence is gated
before Fusion acts on it.

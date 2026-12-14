# Sonus 1.7 — F6 Fusion musical analysis: tempo, beats, downbeats, phrases (draft plan section)

Status: **draft for owner review**, branch `pkg3-fusion-analysis` (based on 42d4b19).
Scope: F6-1, F6-2 and F6-3 only, as pure Dart analysis behind the existing F0-2 pipeline and
the F1-1 cache. Nothing here changes playback, transitions, the queue or listening accounting.
F6-4 (`beatMix`), F6-5 to F6-7, and every Fusion transition (F5, gated on D3) are not
implemented.

All accuracy figures are from **synthetic, labelled signals** on the host. All cost figures are
**Windows host numbers, not phone benchmarks**. No real recording was used, and none is committed.

---

## 1. What was built

| Ticket | Delivered | Where |
|---|---|---|
| F6-1 | Streaming onset envelope (Bark-band log spectral flux, a low-band flux, band levels, chroma) and tempo estimation with a calibrated confidence and octave handling | `lib/core/audio/analysis/rhythm/onset_accumulator.dart`, `real_fft.dart`, `rhythm_signal.dart`, `tempo_estimation.dart` |
| F6-2 | Beat tracking by dynamic programming (Ellis 2007), per active segment, with beat refinement, per-beat strength and a calibrated grid confidence; the evaluation suite | `beat_tracker.dart`, `rhythm_analysis.dart`; `test/core/audio/analysis/rhythm/` |
| F6-3 | Downbeat (four-beat bars only) and phrase-boundary (4/8/16 bars) heuristics, conservative, each with confidence | `meter_analysis.dart` |
| Cache | Results stored in the **existing reserved v55 columns**; a compact event-list blob format; no schema change | `analysis_cache/analysis_curve_codec.dart`, `cached_audio_analysis.dart`, `analysis_cache_repository.dart` |

**Pipeline.** `AudioAnalysisJob` feeds each decoded chunk of the mono analysis stream to an
`OnsetAccumulator` as well as to the F0-2 window accumulator. Only reduced features are kept
(about 51 KiB per minute of audio, never the PCM). `finaliseAnalysis`, which runs in the
background isolate, calls `computeRhythm`, and the result is `AudioAnalysis.rhythm`.
`AnalysisParameters.rhythm` (`RhythmParameters`) holds every tunable. `enabled: false` skips
the onset work entirely.

**Unchanged.** Every F0-2 measurement (silence, loudness, peaks, energy, waveform) is
byte-for-byte the same with or without rhythm. A pipeline test checks this.

---

## 2. Algorithms and parameters

### 2.1 F6-1 Onset envelope

- **Input:** the F0-2 mono analysis stream (11,025 Hz by default; 22,050 Hz supported).
- **Frames:** 50 per second (20 ms hop). Frame k is centred on sample ⌊k·rate/50⌋.
- **Window:** a Hann window, the smallest power of two ≥ 40 ms (512 points at 11,025 Hz, 46 ms;
  1,024 at 22,050 Hz). The FFT is a pure-Dart real FFT (an N/2 complex radix-2 plus the split
  step), checked against a direct DFT.
- **Spectral flux:** the mean over 21 Bark bands (20 Hz to Nyquist) of the half-wave-rectified
  rise of the band level in dB. Low-band flux is the same over the bands below 200 Hz (kick and
  bass).
- **Level-relative floor.** This is the key design choice. Band levels are clamped at
  `loud − 55 dB`, where `loud` is a peak-hold of the frame level with a 1 dB/s release
  (`fluxRangeDb = 55`, `loudReleaseDbPerSecond = 1`, absolute floor −100 dB).
  - With a fixed −90 dB floor, a quiet hat rising from an empty band scored like a kick. That
    caused double-tempo errors in 22 of 135 cases.
  - The relative floor removes those errors, and keeps quiet recordings working: −20 dB gain
    gives the same tempo and beats (tested).
- **Also stored per frame:** 7 octave-band levels (half-dB bytes). Per 100 ms: a 12-bin chroma
  from 400 Hz to 5 kHz (bytes, scaled to the loudest class). These are used by F6-3.
- **Activity:**
  - A frame is active within 40 dB of the 95th-percentile frame level, and above −80 dB.
  - Active runs separated by less than 1 s of inactivity form a **segment**.
  - Beats are never placed outside segments.
  - Fewer than 8 s of active audio gives "tempo unknown (too_little_audio)".
- **Onset envelope:** flux minus its 1 s local mean (rectified), zero outside segments, divided
  by its standard deviation.

### 2.2 F6-1 Tempo

1. **Salience** of a beat period τ is the mean normalised, unbiased autocorrelation at τ, 2τ,
   3τ and 4τ (a comb), times a wide log-normal prior (centre 120 BPM, σ = 1.5 octaves).
   - It is evaluated on a 0.5 % log grid from 30 to 300 BPM, and the best value is refined to
     0.05 %.
2. **Candidate beat levels:**
   - every salience peak in the beat range of 50–215 BPM that reaches at least 30 % of the best;
   - plus the ×4, ×2, ×½ and ×¼ octaves of the best.
   - Each is refined (±2 %), and beats are tracked at it (§2.3).
3. **Level choice (octave handling).** Take the fastest level that meets both conditions:
   - its alternate beats are about equally strong: the mean onset ratio of the stronger to the
     weaker parity is below `octaveContrast = 2.0`, with parity restarting in each segment;
   - its beats sit on onsets at least 75 % as strong as the strongest level's.
   - A subdivision level, such as eighth-note hats, has a strong/weak alternation, so the slower
     level wins. Even pulses, such as a 200 BPM click, keep the faster level.
4. **Reported BPM:** the median of least-squares slopes over 9-beat windows of the tracked beats
   (every 4 beats, within a segment). This is precise to well under 0.1 % on steady material.
   `stability` is the share of windows within 3 % of it.
5. **Confidence:** the estimated probability that the tempo is right within 2 % at this level or
   an octave of it. It is a logistic model on two features, fitted on one synthetic set and
   checked on two others (§4.4):
   - `competitorRatio`: the strongest tempo **not** at 1, 2, 3, 4, ½, ⅓ or ¼ times the chosen
     one, over the strongest related one. 3:2 counts as a rival.
   - `levelMargin`: how clearly the octave decision was made.
   - The model is `conf = σ(4.85 − 4.51·competitorRatio + 0.48·levelMargin)`.
   - It is **capped at 0.5 when competitorRatio ≥ 0.85**: a rival nearly as strong, such as a
     polyrhythm or two equally plausible readings, is reported as ambiguous.
   - Signs were constrained to make sense. A fit with more features calibrated slightly better
     on synthetic data, but had counter-intuitive signs (shorter clips scored more confident), so
     it was rejected.

### 2.3 F6-2 Beat tracking (dynamic programming)

- This is Ellis (2007), as in librosa.
- **Local score:** the onset envelope smoothed by a Gaussian of σ = period/32.
- **Recursion:** C[t] = s[t] + max over p ∈ [t − 2τ, t − τ/2] of (C[p] − 100·ln²((t − p)/τ)).
  A chain may start anywhere: the max is floored at 0.
- **Ending and trimming:**
  - The last beat is the last local maximum of C that reaches half the median of its local
    maxima.
  - Weak leading and trailing beats (below half the RMS beat strength) are trimmed.
- **Per segment.** Each active segment is tracked separately, so tracking restarts after a
  silence and no beat is invented inside one.
- **Refinement:** each beat moves to the largest onset within ±1 frame and is refined by a
  parabola.
  - The measured systematic offset was about 0 ms on clicks and drums, so
    `onsetLatencySeconds = 0`.
  - The 46 ms window does reach a lone click one 20 ms frame early. The parabola absorbs this
    for real attacks.
- **Per-beat strength:** the onset at the beat over the median beat onset, capped at 1.
- **Grid confidence:** the estimated probability that F ≥ 0.8 at ±70 ms, as
  `σ(1.45 − 2.53·competitorRatio + 2.86·levelMargin)`, with the same ambiguity cap.

### 2.4 F6-3 Downbeats (conservative)

- **Scope:** only four-beat bars are claimed. The analysis runs per beat run, meaning the beats
  inside one active segment.
- **Accent of each beat:** a standardised, weighted sum of four cues:

  | Cue | Weight |
  |---|---|
  | Low-band onset (kick and bass on the one) | 1.0 |
  | Chroma cosine distance between the 4 beats from this one and the 4 before (chords change at bar lines) | 1.5 |
  | RMS band-level difference of the same windows | 0.5 |
  | The onset itself | 0.5 |

- **Phase:** the phase (0–3) with the highest mean accent wins.
- **Confidence of a run:**
  - σ(1.5·(t − 3)), where t is a t-statistic of the winner over the runner-up;
  - times the share of 8-bar blocks that agree;
  - then times √(beat confidence).
- **Unknown when:**
  - a 3-beat grouping fits clearly better (t₃ > t₄ + 1): `not_four_beat_bars`;
  - the confidence is below **0.6**: `ambiguous`.
- **Per-downbeat strength:** local agreement within ±4 bars.

### 2.5 F6-3 Phrase boundaries (conservative)

- **Requirement:** downbeats.
- **Per-bar features:** mean chroma, band levels and level.
- **Novelty at bar j:** how much the 4 bars after j differ from the 4 before, in fixed units:

  novelty = chroma distance / 0.2 + band-level RMS difference / 3 dB + |level change| / 3 dB.

- **Bars that qualify:** both windows must hold complete, consecutive bars in one segment. This
  excludes bars spanning a silence or the truncated last bar.
- **Peaks:** a boundary is a local maximum within ±2 bars, with confidence
  σ(3·(novelty − 1.2)) × downbeat confidence, reported at **≥ 0.5**.
- **Tag:** each boundary carries the bars since the previous reported one (4, 8 or 16, else 0).
- **Empty versus unknown:** an empty list with downbeats known means "no clear boundary"
  (stored as an empty blob, not NULL).

---

## 3. Persistence (F1-1 cache) and versioning

### 3.1 No schema change

Schema change: **none**. Results use the reserved v55 columns: `tempo_bpm`,
`tempo_confidence`, `beat_grid`, `downbeat_offsets` and `phrase_boundaries`. `vocal_likelihood`
stays NULL. No migration is needed, so this does not collide with v57.

### 3.2 Blob format

The event-list blob is `SE`, format 1. Each event takes 6 bytes:

| Field | Encoding |
|---|---|
| Time | u32, ms |
| Strength | u8, ×255 |
| Tag | u8 |

The header holds the kind, the overall confidence (u16 ×65535) and `beatsPerBar`. 480 beats take
about 2.9 KB. The decoder never guesses: bad magic, format, kind, length or decreasing times are
a `FormatException`, and the row is then stale.

### 3.3 What is kept

| Case | Kept |
|---|---|
| Normal result | Tempo, beats, downbeats and phrases |
| Decoder skipped audio mid-stream (`timestamp_gaps`) | Tempo only. Beat times would be on the decoded timeline, not the file's |
| Missing tail (the Samsung FLAC tail) | Everything. Earlier beat times are valid |
| Mono cancellation suspected | No rhythm at all. The onsets come from the mono stream |
| Failed row | Nothing |

### 3.4 Read checks

A row is unreadable, and therefore stale, when it has:
- beats or downbeats without a tempo;
- phrases without downbeats;
- a tempo of 0 or less, or a confidence outside 0..1;
- rhythm on a failed row;
- a blob in the wrong column.

### 3.5 Version bump and its effect

- **Owner decision (2026-12-14): the rhythm analysis is off in normal builds** until its
  real-world performance and main-thread cost are validated on the phone (§8 Q1–Q3).
  - The controlled activation path is the build flag `--dart-define=SONUS_RHYTHM_ANALYSIS=true`
    (`rhythmAnalysisActivated`), for QA builds only. `tool/build-release.ps1` never sets it.
  - Without the flag, `RhythmParameters.enabled` is false, no onset envelope is computed, and
    **`AudioAnalysis.currentVersion` stays 1**: the analysis and the cache behave exactly as
    before F6, and nothing is re-analysed.
- **With the flag, `AudioAnalysis.currentVersion` is 2**, under the existing rule: bump on any
  algorithm or default change.
- **Effect with the flag:**
  - every cached version-1 row is **stale** on lookup;
  - each recording is decoded and analysed again **the next time it is queued** (D6: current and
    upcoming tracks only; nothing scans the library);
  - the re-analysed row gains its rhythm. `removeOtherVersions` can clear old rows.
- **Cost:** one extra decode per previously cached song, spread over normal listening.
  Silence, loudness, peaks and curves come out identical.
- **Session-only results** (non-MP3) were never stored, so they are unaffected.
- **Two tests pin version 1** (normal builds); they are unchanged from before F6:
  - `completeness_test.dart` "the summary JSON is plain data";
  - `decode_measurement_plan_test.dart` "an analysis record carries the result…".

---

## 4. Evaluation (F6-2 requirement)

### 4.1 Method

- **Signals:** `test/core/audio/analysis/rhythm/rhythm_test_signals.dart` builds labelled audio
  from synthetic instruments:
  - kick (pitch sweep), snare (noise plus tone), hat (high-passed noise) and click;
  - triad pads changing per bar, with a bass on the root.
  - Every beat, downbeat and section start is known by construction.
- **Styles:**
  - click (plain, or with an accented bar);
  - rock (kick 1 and 3, snare 2 and 4, eighth hats, chord per bar);
  - swing (off-beats at 2/3);
  - syncopated (kick on 1, the and of 2 and the and of 3, sixteenth hats, chords pushed an eighth
    early);
  - waltz (3/4).
- **Conditions:** tempo drift (linear ±3 % on the grid; up to ±8 % in calibration), a 3 s
  digital silence gap, and white noise at 6 dB and 0 dB SNR (−3 dB in calibration).
- **Tempos:** 60–200 BPM in 10 BPM steps (15 tempos × 10 variants = 150 grid tracks, 40 s each).
- **Metrics:**
  - tempo within 2 % ("±2 %"), and octave-tolerant (×1, ×2, ×½, ×3, ×⅓ within 2 %);
  - beat F-measure, one-to-one at ±70 ms;
  - absolute offset of matched beats;
  - downbeat F (right: F ≥ 0.8; wrong: F < 0.5);
  - phrase precision and recall at ±70 ms;
  - confidence reliability tables and the Brier score.
- **Reproducing:** `flutter test -j 1 --dart-define=F6_REPORT=true
  test/core/audio/analysis/rhythm/rhythm_evaluation_test.dart` prints these tables. Without the
  define the test only asserts regression floors set just under these values.

### 4.2 Tempo and beats (grid, 135 four-beat tracks)

| Category | n | Tempo ±2 % | Octave-tolerant | Beat F (±70 ms) | Median abs offset | p95 abs offset |
|---|---|---|---|---|---|---|
| click | 15 | 100 % | 100 % | 0.996 | 2.9 ms | 11.8 ms |
| click, accented bar | 15 | 100 % | 100 % | 0.996 | 2.1 ms | 11.4 ms |
| rock (kick/snare/8th hats/chords) | 15 | 100 % | 100 % | 0.996 | 1.0 ms | 8.1 ms |
| swing (8ths at 2:1) | 15 | 100 % | 100 % | 0.996 | 1.1 ms | 8.2 ms |
| syncopated (16ths, pushed chords) | 15 | 73 % | 100 % | 0.906 | 1.2 ms | 7.9 ms |
| rock, drift ±3 % | 15 | 100 % | 100 % | 0.996 | 3.7 ms | 8.3 ms |
| rock, 3 s silence gap | 15 | 100 % | 100 % | 0.993 | 1.0 ms | 8.2 ms |
| rock, white noise 6 dB SNR | 15 | 87 % | 100 % | 0.924 | 1.4 ms | 7.7 ms |
| rock, white noise 0 dB SNR | 15 | 67 % | 93 % | 0.786 | 2.0 ms | 9.0 ms |
| **all** | 135 | **92 %** | **99 %** | **0.954** | **1.6 ms** | **10.0 ms** |

**Reading the table:**
- Every ±2 % miss outside 0 dB SNR is an **octave** error: the syncopated pattern is genuinely
  eighth-heavy, and is read at double or half tempo. Such a miss gives F ≈ 0.67.
- The single non-octave miss is at 0 dB SNR.
- No beat was placed inside a silence gap.

### 4.3 Downbeats and phrases

| Category | n | Downbeats reported | Right (F ≥ 0.8) | Wrong (F < 0.5) | Unknown (reason) |
|---|---|---|---|---|---|
| click | 15 | 0 | 0 | 0 | ambiguous 13, not_four_beat_bars 2 |
| click, accented bar | 15 | 7 | 7 | 0 | ambiguous 7, not_four_beat_bars 1 |
| rock | 15 | 13 | 13 | 0 | ambiguous 2 |
| swing | 15 | 14 | 14 | 0 | ambiguous 1 |
| syncopated | 15 | 0 | 0 | 0 | ambiguous 15 |
| rock, drift ±3 % | 15 | 12 | 12 | 0 | ambiguous 3 |
| rock, 3 s silence gap | 15 | 3 | 3 | 0 | ambiguous 12 |
| rock, noise 6 dB | 15 | 10 | 10 | 0 | ambiguous 5 |
| rock, noise 0 dB | 15 | 5 | 4 | 0 | ambiguous 10 |
| waltz (3/4) | 15 | 0 | 0 | 0 | not_four_beat_bars 15 |
| **4/4 total** | 135 | **64** | **63** | **0** | |

**Downbeats.** Precision is 63/64 (one partial at 0 dB SNR) with **zero wrong** reports. Coverage
is about 47 % of four-beat tracks: the heuristic says unknown whenever the bar is not marked. Bars
are unmarked with:
- unaccented clicks;
- syncopated chords that anticipate the bar;
- short runs either side of a silence.

Waltzes are never reported as four-beat bars.

**Phrases:**
- **Section tracks:** 16 tracks (rock with 8-bar sections, swing with 16-bar sections, 60–200
  BPM). Of 48 true boundaries, **48 were reported and all 48 are right** (precision 100 %,
  recall 100 %), and every non-first boundary carries its section length (8 or 16).
- **Negatives:** a 60 s loop without sections gives no boundaries, and none appears at silence
  gaps.

### 4.4 Confidence calibration

- **Fitting:** the two logistic models were fitted on one random synthetic set (seed 11, 300
  tracks plus 60 arrhythmic and polyrhythmic) and checked on seeds 22 and 33.
- **Random set:** each track mixes these at random:
  - style;
  - tempo of 60–200 BPM;
  - drift of 0–8 %;
  - SNR of +10 to −3 dB;
  - gaps;
  - length of 12–30 s.
- **The test's own check** (seed 33, 150 tracks, 117 with a tempo; the other 33 were mostly
  heavy noise and reported "no tempo"):

| Tempo confidence | n | Mean confidence | Observed octave-tolerant accuracy |
|---|---|---|---|
| 0.0–0.2 | 8 | 0.13 | 0.38 |
| 0.2–0.4 | 3 | 0.24 | 0.33 |
| 0.4–0.6 | 22 | 0.49 | 0.73 |
| 0.6–0.8 | 7 | 0.78 | 1.00 |
| 0.8–0.9 | 25 | 0.86 | 0.96 |
| 0.9–1.0 | 52 | 0.95 | 0.96 |

| Beat confidence | n | Mean confidence | Observed share with F ≥ 0.8 |
|---|---|---|---|
| 0.0–0.2 | 9 | 0.11 | 0.33 |
| 0.2–0.4 | 11 | 0.35 | 0.45 |
| 0.4–0.6 | 31 | 0.50 | 0.81 |
| 0.6–0.8 | 33 | 0.70 | 0.64 |
| 0.8–0.9 | 28 | 0.86 | 0.93 |
| 0.9–1.0 | 5 | 0.92 | 1.00 |

- **Brier scores:** tempo 0.100, beats 0.189.
- **Arrhythmic and polyrhythmic inputs:** white noise, random pads, Poisson clicks and 3:2
  polyrhythms give a mean tempo confidence of 0.35, maximum 0.91.
  - The maximum is a 3:2 polyrhythm whose faster stream dominates. That stream is reported, and
    it is a real pulse.
- **The 0.4–0.6 band is under-confident** (0.73 observed). This is the deliberate ambiguity cap.
- **Caution:** this is calibration **on synthetic data**. Real music has other rivals and other
  base rates. The thresholds must be re-checked on the owner's library (§8).

---

## 5. Cost (Windows host, not phone)

**Measurement:** a 240 s synthetic track at 124 BPM with 8-bar sections, fed in chunks of 8,192
frames, median of 5 runs after 2 warm-ups.
- **AOT:** `dart compile exe` on the code before a final, behaviour-free refactor (the growable
  list type).
- **JIT:** `flutter test` on the final code.

| | 11,025 Hz | 22,050 Hz |
|---|---|---|
| Onset accumulation, on the root isolate, per audio minute | 17.7 ms (AOT), 17.1 ms (JIT) | 34.7 ms (AOT), 36.5 ms (JIT) |
| F0-2 10 ms window accumulation, for comparison (JIT) | 3.1 ms | 5.3 ms |
| Largest single 8,192-frame chunk | ≤ 1.1 ms (AOT) | ≤ 1.1 ms (AOT) |
| Final rhythm computation, background isolate, per audio minute | 2.7–2.9 ms | 2.7 ms |
| Onset features kept during the decode | 51 KiB per minute | 51 KiB per minute |
| Stored per song (4 min, 120 BPM) | about 2.9 KB beats + 0.8 KB downbeats + phrases; tempo 2 REAL | same |

**Reading:**
- The onset work is about 5× the F0-2 per-chunk work. It is still under 2 % of a second of CPU
  per minute of audio on this host.
- **Phone estimate (unverified):** F0-2-D measured a decode median of about 28× real time with
  levels. If the phone is 3–5× slower than this host, the root isolate would spend roughly 1.5–3 %
  of its time on onset work while an analysis runs.
- Rhythm memory, **estimated from buffer sizes and not measured**, peaks at about 0.5 MB for a
  4-minute song. That covers the features, the doubling growable buffers and the snapshot copy
  sent to the isolate, plus the FFT tables (about 20 KB).
- **None of this is a phone measurement** (§8, Q1–Q3).

---

## 6. Limitations

1. **Synthetic only.** No real recording was evaluated: none is in the repository, and no
   royalty-free corpus was fetched (no network). Real music brings things the synthetic set
   lacks:
   - soft or legato onsets;
   - rubato;
   - live tempo wander beyond 3 %;
   - dense mixes;
   - genre-specific accents (reggae on 2 and 4, trap half-time, dance off-beat hats);
   - long ambient intros.
2. **Octave errors** remain on eighth-heavy patterns (27 % of the syncopated set). The
   octave-tolerant figure is 99 %. For mixing at matching tempos this is mostly harmless, but a
   pair can look incompatible at the 2× level.
3. **Tempo is one number.** Drift over ±3 % lowers confidence (`stability`), and the beats follow
   the drift, but tempo changes and tempo sections are not modelled.
4. **Downbeats are four-beat bars only, with one phase per run.** An inserted 2/4 bar or a phase
   change inside a run is not detected. Coverage is deliberately low (about 47 % on the grid).
5. **Phrases depend on audible section changes** (harmony, instrumentation, level). Repetitive
   music with subtle changes reports none. A section change that is not on a 4-bar window
   boundary can land ±1 bar off; this was not measured on real music.
6. **Mono stream.** Content that cancels in the mono downmix gives no rhythm in the cache (§3).
   The 11,025 Hz stream ignores content above 5.5 kHz, so hats count less.
7. **3:2 polyrhythms** with a dominant stream may report that stream with high confidence.
8. **The ±70 ms F-measure is the usual MIR tolerance, not the §9 `beatMix` bar.** §9 asks for a
   median ≤ 10 ms and p95 ≤ 20 ms **on the rendered mix**.
   - Beat-time offsets here are a median of 1.6 ms and p95 of 10 ms (synthetic).
   - That is encouraging, but it is not that metric.

---

## 7. What meets the bar, and what stays off

§2 and §0.1 say experimental features are enabled only if they pass §9. §9 for experimental
features is a **listening** bar (Layer 2), plus, for `beatMix`, the rendered-mix alignment metric
(Layer 1). Neither can be run yet: no consumer exists (F6-4 is not implemented, and F5 and D3 are
pending).

| Capability | Analysis status | Objective (synthetic) result | Enablement |
|---|---|---|---|
| Tempo + confidence (F6-1) | Computed and cached for every analysed song | Meets the synthetic objective bar (±2 % octave-tolerant 99 %; conf ≥ 0.9 → 96 % right) | **Data only.** No behaviour uses it. Any consumer should gate at confidence ≥ 0.8 until real-music calibration |
| Beat grid + confidence (F6-2) | Computed and cached | Meets the synthetic objective bar (mean F 0.954; offsets 1.6 ms median, 10 ms p95) | **Data only.** `beatMix` stays **off**: it is not implemented, and its §9 bar is unmeasured |
| Downbeats (F6-3) | Computed and cached when confident | Precise when reported (63/64, 0 wrong), coverage about 47 % | **Stays off** for any consumer until real-music evaluation |
| Phrase boundaries (F6-3) | Computed and cached when downbeats exist | 48/48 on synthetic sections | **Stays off** for any consumer (phrase-aligned entry, outro trimming) until listening-evaluated |

The analysis itself is **off in normal builds** (owner decision, 2026-12-14): it runs only in
builds made with `--dart-define=SONUS_RHYTHM_ANALYSIS=true`, until device QA Q1–Q3 validate its
real-world performance and main-thread cost. Normal builds keep the previous analysis and cache
behaviour exactly (version 1, no re-analysis).

**Synthetic versus real music:** every accuracy figure in §4 comes from synthetic signals. No
real-song accuracy has been measured yet. Real-music checks use appropriately licensed fixtures
only, kept outside the repository, and are reported separately from the synthetic results.

**Experimental gate (owner, 2026-12-14):** a tempo confidence of at least 0.8 may gate `beatMix`
once F6-4 is authorised. It is an experimental gate, not evidence that beat-matched transitions
are release-ready.

---

## 8. Device QA items (none run: no phone access in this package)

- **Q1 Cost on the phone:**
  - root-isolate time of `OnsetAccumulator.add` per chunk and per audio minute;
  - total analysis RTF with and without rhythm, during playback, at 11,025 Hz;
  - target: no UI jank (frame build under 16 ms during analysis), and RTF still ≥ 15×.
- **Q2 Memory:** peak RSS delta during a 10-minute track, with rhythm on and off.
- **Q3 Thermal and battery:** thermal status ≤ 1 across a 30-minute queue with analysis running.
- **Q4 Real-music accuracy:** on 30 or more owner tracks across genres (pop, rock, electronic,
  hip-hop, jazz/swing, classical, live), on device or on the owner's machine, never committed:
  - compare the reported BPM with known BPMs;
  - tap-along or label beats for 5 or more tracks;
  - re-check that confidence ≥ 0.8 means "right" (octave-tolerant).
- **Q5 Downbeats and phrases by ear:** for tracks where they are reported, mark whether the "one"
  and the section starts are right. Count "wrong when reported", which should be near zero.
- **Q6 Re-analysis after upgrade:** confirm that previously cached songs are re-analysed once
  when queued (version 2), and that nothing else changes (loudness levelling and waveforms
  identical).

---

## 9. Open questions for the owner

1. *Answered 2026-12-14:* off in normal playback until Q1–Q3 pass; a build flag activates it.
2. *Answered by 1:* normal builds keep version 1, so nothing is re-analysed until activation.
3. Which royalty-free or public-domain material may be used for a host-only real-music check?
   It would be fetched by the owner, kept outside the repository and never committed.
4. *Answered 2026-12-14:* 0.8, as an experimental gate only.

---

## 10. Tests

| File | What it covers |
|---|---|
| `test/core/audio/analysis/rhythm/onset_accumulator_test.dart` | FFT against a direct DFT; chunk-size invariance; frame count and size; silence; click timing |
| `test/core/audio/analysis/rhythm/rhythm_analysis_test.dart` | Tempo, beats, level invariance, 22,050 Hz, gaps and octave cases; "unknown rather than wrong" cases (disabled, short, silence, noise, polyrhythm cap, unaccented clicks, waltz, loop without sections); downbeats and phrases |
| `test/core/audio/analysis/rhythm/rhythm_evaluation_test.dart` | The evaluation above, with regression floors |
| `test/core/audio/analysis_cache/rhythm_cache_test.dart` | Event codec (fixed bytes, malformed input); mapper rules; SQLite round trip; unreadable rows; a version-1 row is stale |
| `test/core/audio/analysis/audio_analysis_service_test.dart` (3 added) | Rhythm through the service; F0-2 values unchanged; isolate equals inline; a 4 s file gets "tempo unknown" |

# Sonus 1.7 Audio Lab — Sonus Fusion Feasibility

Phase 0 audit and recommendation. Nothing here is implemented. Evidence for the
current engine is in `SONUS_1_7_AUDIO_ARCHITECTURE_AUDIT.md`. Statements marked
**[inference]** or **[estimate]** still need measuring on a device; the plan says
which ticket measures each one.

> **Owner decisions, 2026-12-13** (implementation plan §0):
> - **D4:** the recommended C2 architecture (§4) is approved for **investigation and prototyping
>   only**. The F2 prototype must demonstrate feasibility before production adoption is
>   authorised. `JustAudioPlaybackEngine` stays the fallback.
> - **D6:** analysis covers the current and upcoming tracks only, so the optional charging or idle
>   batch analysis in §5 is not planned.
> - **D7:** time-stretching is deferred.
> - **Fusion vision (§0.1):** the musical-analysis rows in §5 marked Experimental are implemented
>   and listening-evaluated in 1.7. They are enabled only when they meet the quality bar.
>
> **Planning amendment (F0-2, 2026-12-13):** Fusion is an intelligent automatic mixing system, not a crossfade. Its pipeline is Analyze → Generate Candidates → Evaluate → Select → Execute (§9; planning only). The central experience: *"Turn on Fusion. Press Play. Sonus handles the rest."* F0-2 implements the first analysis layer only (`SONUS_1_7_F0_2_ANALYSIS_CORE.md`).
>
> F0-1 (decode measurement) is implemented and device-accepted (F0-1-D, 2026-12-13): on the Galaxy S26 Ultra, analysis decoding runs at 43–112× real time (median 55×) and cancels within 6 ms; see the implementation plan §13.1 and `SONUS_1_7_F0_1_DEVICE_QA.md`. The other estimates in §5 remain estimates.

> F0-2 is device-verified (F0-2-D, 2026-12-13), with full analysis including loudness and
> true peak:
> - 21–45× real time, median 28×;
> - no playback underruns while analysing.
>
> Samsung's FLAC path loses 0–2 trailing frames, so FLAC tails are reported `incomplete`. See
> `SONUS_1_7_F0_2_ANALYSIS_CORE.md` §6 and §9.

---

## 1. What Fusion requires technically

"Enable Fusion, press Play, and Sonus handles the mixing" breaks down into five
capabilities. Each one depends on the ones above it.

| # | Capability | Needs |
|---|---|---|
| 1 | **Decode and analyse** the outgoing and incoming tracks before the transition | PCM access to local files (File and SAF `content://`), a background thread, a cache |
| 2 | **Plan** the transition: where it starts, how long it lasts, its shape and kind | Silence, loudness, energy, tempo/beat/downbeat, phrase and vocal-likelihood data, plus rules |
| 3 | **Play two tracks at once** with independent position, controlled overlap and a shared timeline | Two decoders feeding one output, or two synchronised players |
| 4 | **Shape the sound**: gain curves, EQ swaps (for example low-cut on the outgoing bass), loudness match, a limiter | Per-deck DSP and a master bus |
| 5 | **Stay correct around the edges**: skip/seek/queue edits mid-transition, interruptions, Bluetooth, background, Android Auto, accounting | One owner of the logical "current track", focus and session |

Today Sonus has none of the five (audit §1, §8).

## 2. Timing precision: what "musically coherent" demands

- **Fades and blends** (no beat alignment) tolerate start-time errors of about 50 ms
  or more without anyone noticing.
- **Beat-aligned mixes** do not. At 120 BPM a beat lasts 500 ms. Kick drums
  misaligned by more than about 10–20 ms sound "flammed" (doubled), and drift
  accumulates over an 8–16 bar overlap unless the tempos match. [estimate, standard
  DJ/audio-engineering tolerance; verified in ticket F2]
- **Gain automation** must be smooth per sample, or ramped at least every few
  milliseconds. Steps of 20–50 ms on loud material produce audible zipper noise.
- **Clipping**: two correlated full-scale signals can sum to +6 dB. A master limiter,
  or pre-attenuation, is required.

These numbers decide the architecture.

## 3. Architecture options

### A. Existing engine with extensions (single just_audio player)
- **Can do:** gapless (already implicit), trimming silence with
  `ClippingAudioSource` or `setSkipSilenceEnabled`, per-track volume for loudness
  normalisation, a "dip" (fade out, then fade in) without overlap, and EQ via
  `AndroidEqualizer` on the single session.
- **Cannot do:** any overlap. ExoPlayer plays one playlist item at a time.
- **Verdict:** cannot satisfy Fusion or even conventional crossfade. It is useful only
  for normalisation and silence trimming before a new engine exists.

### B. Two coordinated just_audio players (A/B decks, Dart-controlled)
- **Can do:** real overlap; blends and long crossfades driven by Dart-timed
  `setVolume`; per-deck `AndroidEqualizer`.
- **Limits:**
  - Starting the second deck has no common clock, giving an estimated ±20–60 ms
    uncertainty that varies by device and Bluetooth path. That is too loose for beat
    alignment. [estimate]
  - Gain ramps are platform-channel steps, so zipper risk on loud material.
  - There is no master bus or limiter, so clipping risk.
  - Two audio sessions with independent interruption handling (audit §7).
  - Two Equalizer instances whose bands differ by device.
  - The queue has to move out of ExoPlayer into Dart, which rewrites the shuffle,
    repeat and index logic.
- **Cost:** moderate code change, no native code, battery roughly 1.3–1.6× during
  overlaps only. [estimate]
- **Verdict:** gives good-sounding blends and fades. **Cannot reliably give
  beat-aligned mixing, sample-accurate curves or clip protection.** It would also
  rewrite the queue logic, the most fragile part of the engine, only to be replaced
  again later.

### C. Dedicated native Android mixing engine
Two decoders feed one native mixer, which writes one output stream. Two variants:

- **C1. Raw MediaExtractor/MediaCodec decoders → mixer → AudioTrack.**
  - Full control.
  - But Sonus must re-implement what ExoPlayer already does well: container parsing
    quirks, **gapless encoder delay and padding** (LAME/iTunSMPB), accurate seeking
    in VBR MP3, `content://` data sources and error recovery.
  - High risk of regressing continuous albums.
- **C2. Two Media3 ExoPlayer "decks" whose custom `AudioSink` writes PCM into one
  native mixer bus → one AudioTrack.** (Recommended; details in §4.)
  - ExoPlayer keeps everything it already does well: extraction, codecs, gapless
    metadata, seeking, SAF URIs, error reporting.
  - Sonus owns the mixer, so it gets sample-accurate gain automation, EQ, loudness
    gain, a master limiter, one output, one audio focus owner and one clock.
  - Media3's `DefaultRenderersFactory.buildAudioSink` / `ForwardingAudioSink` is the
    supported hook. The sink's back-pressure (`handleBuffer` returning false) lets the
    mixer pace both decks.
- **Cost:**
  - New Kotlin module (engine, mixer, sink, method/event channels) and a direct
    Media3 dependency. It must be version-aligned with the Media3 1.4.1 that
    just_audio pulls in, or just_audio must be retired from the build.
  - A new Dart `PlaybackEngine` implementation.
- **Verdict:** the only option that meets every Fusion requirement in §2. It is the
  highest effort and highest risk, which is why the plan stages it (PoC first,
  playback parity next, Fusion features last).

### D. Other options considered
- **FFmpeg-based engine (ffmpeg_kit):** the package was retired upstream in 2025, it
  is large (+20–40 MB), carries LGPL/GPL obligations, and duplicates codecs Android
  already has. Rejected.
- **Media3 `CompositionPlayer` (Transformer preview):** experimental, designed for
  editing preview rather than background queue playback with a media session.
  Rejected for playback. It is worth re-evaluating for **rendered export** (Studio)
  in a later release.
- **Pre-rendering each transition to a file and playing it through the existing
  engine:** sample-accurate and simple to play. But it breaks on every skip, seek or
  queue edit inside the window, doubles decode work and needs storage. It is also a
  playback model nobody can reason about. Rejected.
- **Oboe/AAudio C++ output:** lower latency than AudioTrack, but latency doesn't
  matter for music playback, and it adds NDK maintenance. AudioTrack is sufficient.
  Revisit only if F2 measurements show underruns.

### Trade-off matrix

| | A | B | C1 | **C2** |
|---|---|---|---|---|
| Overlap | ✗ | ✓ | ✓ | ✓ |
| Beat-aligned (≤10–20 ms) | ✗ | ✗ (unreliable) | ✓ | ✓ |
| Sample-accurate gain / no zipper | n/a | ✗ | ✓ | ✓ |
| Master limiter / clip safety | n/a | ✗ | ✓ | ✓ |
| Consistent EQ across devices | ✗ | ✗ | ✓ (own biquads) | ✓ |
| Gapless albums preserved | ✓ | needs work | **risky** | ✓ (ExoPlayer) |
| Codec/SAF/seek robustness | ✓ | ✓ | risky | ✓ |
| One focus/session owner | ✓ | ✗ | ✓ | ✓ |
| Battery during overlap [estimate] | 1× | ~1.5× | ~1.3× | ~1.3× |
| Integration risk | low | medium-high (queue rewrite) | high | high, staged |
| Maintenance | low | medium | high | medium-high |

## 4. Recommended architecture (C2, staged)

```
Dart                                     Kotlin (app module)
─────────────────────────────            ──────────────────────────────────────────
PlaybackCoordinator (unchanged)
  └─ NativeMixPlaybackEngine  ──method──▶ SonusMixEngine (owns queue cursor, plans)
       implements PlaybackEngine ◀─events─   ├─ Deck A: ExoPlayer ─▶ DeckAudioSink ─┐
       emits ONE logical PlaybackState      ├─ Deck B: ExoPlayer ─▶ DeckAudioSink ─┤
FusionPlanner (Dart, pure, tested)          │                                       ▼
  └─ uses TrackAnalysis records             └─ MixerBus: per-deck gain automation,
TrackAnalysisService (Dart isolate)              per-deck EQ (biquads), loudness gain,
  └─ PCM from native decode channel              master limiter ─▶ one AudioTrack
```

The pieces:

- **The planner lives in Dart** as pure functions taking two analysis records and
  settings, returning a `TransitionPlan`: kind, start offsets, durations, curves and
  EQ moves. It is deterministic, unit-testable with the existing infrastructure, and
  easy to iterate.
- **The engine executes the plan natively** at sample accuracy. Once a plan is
  scheduled, Dart is not on the audio-timing path.
- **Analysis:** native code decodes and decimates (MediaExtractor/MediaCodec or a
  headless ExoPlayer). The algorithms run in a Dart isolate on reduced PCM (mono,
  about 11–22 kHz) and the results are cached (§5).
- **One logical state.** The engine reports a single current track. The "current
  item" flips at the transition's **handoff point** (the overlap midpoint, see the
  accounting rules in the plan). Media session, lock screen, Android Auto, analytics,
  lyrics and restoration keep seeing one track.
- **Focus and session:** the engine owns one AudioTrack with media/music attributes.
  It keeps the existing `audio_session` focus contract, and interruptions pause the
  whole engine, not one deck.
- **Fallback:** `JustAudioPlaybackEngine` stays in the build as a kill switch for at
  least one release (a debug or settings flag, not user-visible). If the native engine
  fails to initialise, Sonus falls back to it with Fusion unavailable.

## 5. Musical analysis: feasibility per feature

| Feature | Method | Confidence | Tier |
|---|---|---|---|
| Leading/trailing silence | Windowed RMS vs absolute (−60 dBFS) and relative (−45 dB below the track's loudness) thresholds; minimum durations | High | **Proven-class** |
| Loudness | ITU-R BS.1770-4 integrated LUFS and true-peak estimate | High | **Proven-class** |
| Energy curve | Short-term RMS/LUFS at 100–500 ms resolution; outro/intro energy slope | High | **Proven-class** |
| Waveform peaks | Min/max per bucket (also feeds Studio) | High | **Proven-class** |
| Onsets / tempo | Spectral-flux onset envelope plus autocorrelation or comb-filter tempo | Medium-high on steady-beat music; low on rubato, live or ambient | Experimental |
| Beat grid | Dynamic-programming beat tracker (Ellis 2007) on the onset envelope | Medium | Experimental |
| Downbeat / phrase | Bar-level energy and chroma novelty, plus 4/8/16-bar grouping heuristics | Low-medium | Experimental |
| Vocal likelihood | Band-energy ratio in 300 Hz–3.4 kHz with harmonicity/flux heuristics | Low-medium (no ML) | Experimental, conservative use only |
| Key / harmonic compatibility | Chroma template matching | Medium | Deferred (nice-to-have) |
| Continuous-album detection | Same album and edition, consecutive track numbers, tail/head energy above the silence threshold, gapless metadata | High | **Proven-class** (protection rule) |

**Dependency licensing:** do not adopt aubio (GPL), Essentia (AGPL) or Rubber Band
(GPL/commercial). The algorithms above are well documented and small enough to
implement and test in Dart. **Tempo matching by time-stretching** (needed when tempos
differ by more than about 2–3%) would need a library such as Signalsmith Stretch
(MIT) or SoundTouch (LGPL). That is **deferred** and needs an explicit dependency
decision. Fusion v1 does beat-aligned mixes only when the tempos already agree.

**Cost [estimate, measured in F0]:**
- Decoding a 4-minute track at 20–50× realtime takes about 5–12 s of one background
  core.
- Analysis of decimated mono PCM takes about 1–3 s in an AOT Dart isolate.
- Peak memory is a few MB, because PCM is streamed and decimated, never held whole at
  44.1 kHz stereo.
- The result is a compact record of a few KB, plus a peaks blob of about 10–40 KB.

**When analysis runs:**
1. For the **next** track as soon as it becomes next (just-in-time, low-priority
   thread, cancelled if the queue changes).
2. For the current track on first play.
3. Optionally in batch while charging and idle (WorkManager). That needs a product
   decision (decision D6 in the plan).

**Where results live:** a device-local table keyed by the media file's
`audio_signature` (content identity, survives moves and retagging), with an
`analysis_version` column. Results are recomputable, so they are never synced and
not backed up. All of this is on-device. **No audio ever leaves the device.**

## 6. Transition planning model (Fusion v1 → v2)

**Kinds:**
- `gapless`: continuous albums and intentional segues. No overlap and no fade.
- `cut`: a clean cut after trimming trailing/leading silence.
- `fade`: a short equal-power crossfade, 1.5–4 s.
- `blend`: a longer energy-matched overlap, 4–12 s, with an optional low-frequency
  swap.
- `beatMix` (v2): a beat-aligned overlap of 4–16 bars, only when tempos match within
  tolerance and the beat confidence is high on both sides.

**Personality** (Subtle / Balanced / Bold) changes the bounds, not the logic:

| | Subtle | Balanced | Bold |
|---|---|---|---|
| Max overlap | ~4 s | ~8 s | ~16 bars or 12 s |
| beatMix allowed | no | high confidence only | medium confidence |
| EQ swap | no | yes on blends | yes, deeper |
| Trailing outro trimming | silence only | silence plus low-energy fade-out tail | up to a phrase boundary |

**Guards:** any failed guard downgrades the transition (beatMix → blend → fade →
cut/gapless) and never escalates it.
- Continuous-album or intentional-silence detection gives `gapless`, or a natural
  pause, always.
- Missing or low-confidence analysis gives the conventional crossfade setting, or
  gapless.
- Vocal likelihood high on both sides of the overlap window gives a shorter overlap
  or `fade`.
- A tempo ratio outside tolerance, or low beat confidence, rules out `beatMix`.
- A predicted overlap peak above −1 dBTP after gain applies attenuation; the limiter
  is the backstop.
- Live albums (crowd noise tails) or tracks shorter than 60 s get conservative bounds.
- A skip, seek or queue edit during a transition cancels it at once. The next state
  is computed from the user's command and the outgoing deck is released.

**Repeat One:** the plan applies a transition from the track to itself only if the
user enables it. Default is gapless restart, matching today's behaviour.

## 7. Platform behaviours the engine must preserve

- **Bluetooth and headphones:** with one output stream, mixing is unaffected by the
  output latency. Position reported to the UI must account for
  `AudioTrack.getTimestamp`. Becoming-noisy pauses the whole engine.
- **Background and lock screen:** the engine lives in the app process under
  audio_service's foreground service. Decks are created and released inside it, and
  the idle release path stays unchanged (`SonusForegroundRelease`).
- **Android Auto:** the engine is invisible to it. It sees one session and one queue,
  as today.
- **Codecs and sample rates:** ExoPlayer decodes. The mixer resamples each deck to
  the output rate (a high-quality polyphase or windowed-sinc resampler) when the
  deck rates differ. The output rate is the device's native rate
  (`AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE`).
- **Missing or corrupt files:** a deck error during preparation cancels the
  transition. The engine skips per the existing playability rules and never leaves a
  silent hang.
- **Cleanup:** every cancelled transition releases the incoming or outgoing deck
  within one buffer period. A leak test runs on the device (plan §11).

## 8. Feasibility verdict

- **Proven-class and feasible for 1.7:** native two-deck engine with playback parity,
  conventional crossfade, gapless, silence trimming, loudness normalisation, a master
  limiter, and Fusion v1 (cut/fade/blend chosen from silence, loudness and energy
  analysis, with continuous-album protection and personalities).
- **Experimental and feasible behind a flag, shipped only if it meets the quality
  bar:** beat/downbeat analysis, `beatMix` at matching tempos, EQ swaps, and
  vocal-overlap avoidance.
- **Deferred:** time-stretched tempo matching, key-aware mixing, ML vocal/stem
  separation, and cloud analysis (excluded unless authorised).
- **Top risks:**
  1. Native engine parity with today's gapless, focus, seek and queue behaviour.
  2. Media3 version alignment with just_audio.
  3. Beat-tracking reliability across genres.
  4. Accounting correctness during overlap.
  5. Battery and thermal cost of just-in-time analysis.

  Each one has a mitigating ticket in the plan.

---

## 9. Fusion intelligence pipeline (owner planning amendment, F0-2)

**Planning only. Nothing in this section is implemented.** F0-2 does not build candidate
generation, beat matching, harmonic analysis, machine learning or scoring. Each needs its own
ticket and authorisation.

**The central experience:** *"Turn on Fusion. Press Play. Sonus handles the rest."*

Fusion is an intelligent automatic mixing system, not a crossfade. The user makes no
per-transition choices; the quality of every transition is Sonus's responsibility. The §6
transition kinds (gapless, cut, fade, blend, beatMix) are the *vocabulary* Fusion chooses
from. They are not the system itself.

### 9.1 Pipeline

**Analyze → Generate Candidates → Evaluate → Select → Execute**

1. **Analyze.**
   - Per recording, just in time (D6: current and upcoming tracks only).
   - F0-2 is the first layer: silence boundaries, BS.1770 loudness and range, true peak, a
     100 ms energy curve, momentary loudness, waveform peaks, and completeness, so that
     missing audio is never mistaken for silence.
   - Later layers come from the investigation list below.
   - Results are versioned and cached (F1).
2. **Generate candidates.**
   - For each pair of tracks, propose several concrete transitions, not one. Each candidate
     is a fully specified plan: kind, outgoing exit point, incoming entry point, overlap,
     gain and EQ automation.
   - Conservative candidates (gapless, cut, a short fade) are always included.
3. **Evaluate.**
   - Score each candidate against measurable criteria:
     - energy continuity;
     - loudness match;
     - predicted peak (≤ −1 dBTP);
     - phrase alignment;
     - beat alignment and tempo ratio;
     - vocal collision;
     - harmonic compatibility;
     - respect for intentional silence and album continuity.
   - Each score carries a confidence derived from the confidence of the analysis it used.
4. **Select.**
   - Choose a sophisticated candidate only with **high confidence**.
   - Otherwise fall back conservatively. A failed guard or low confidence always moves
     towards gapless, cut or fade, never towards a riskier mix (the §6 guards).
   - The selection is deterministic for the same inputs and settings.
5. **Execute.**
   - The native engine (C2) renders the selected plan sample-accurately.
   - A skip, seek or queue change cancels it at once.
   - Listening accounting follows §4 of the plan.

### 9.2 Future investigation (each a separate, authorised ticket)

- **Phrase and structure:** intro, verse, chorus and outro sections, and phrase boundaries
  (typically 8 or 16 bars), so exits and entries fall on musical boundaries.
- **Beat grid and downbeats:** tempo, beat positions and bar starts, each with a
  confidence.
- **Vocal overlap:** vocal likelihood over time, so two vocals are not layered.
- **Harmonic compatibility:** key and mode estimation and compatibility rules. This is
  deferred research (§8) and stays out of the 1.7 scope unless authorised.
- **Energy and emotional progression:** how intensity rises and falls across a transition
  and across a listening session, built on the F0-2 energy and momentary-loudness curves.
- **Multiple candidates, evaluation and high-confidence selection** (§9.1): the scoring
  model, confidence calibration, and listening evaluation against the §9 criteria of the
  plan.
- **Conservative fallbacks:** proven gapless, cut and fade behaviour whenever confidence is
  low or analysis is missing, incomplete (F0-2 `incomplete` status) or failed.
- **Optional local preference learning:** on-device only, opt-in, never uploaded. Signals
  such as skips just after a transition could tune the candidate weights. This needs a
  privacy review and an explicit product decision before any design work.

### 9.3 What F0-2 contributes and what it does not decide

- **Contributes:** the analysis foundation for Analyze, and the confidence-relevant
  completeness signal.
  - An `incomplete` analysis (for example the Samsung FLAC end shortfall) must make Fusion
    choose a conservative transition at that track's end.
    - On the S26 Ultra this applies to most FLAC files. 14 of 21 test files were short by
      up to 0.21 s, so FLAC track endings cannot be trusted to the sample.
  - The device-measured budget for a library scan (F0-2-D) is about 28× real time per
    analysis job on 44.1 kHz stereo; the full-rate level meter dominates that cost.
    - A 4-minute track takes about 8.5 s.
    - Two jobs can run concurrently.
    - Throughput, not quality, is the lever if F1 needs faster scanning.
  - Silence and energy come from a mono downmix, so strongly out-of-phase material can read
    as quiet. Transition logic should treat a stereo track that reads as silent but has a
    measured loudness as suspect.
- **Does not decide:** candidate kinds beyond §6, scoring weights, model choices, or
  whether learning is in scope. These are reserved for the owner.

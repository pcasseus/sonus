# Sonus 1.7 Audio Lab — Implementation Plan

Phase 0 deliverable. **Nothing in this plan is approved for implementation until the owner
reviews it.** Branch `app-update-1.7-audio-lab`; it starts at `0190dd9` (origin/main = Sonus 1.6).

Companion reports, all in this folder:
- `SONUS_1_7_AUDIO_ARCHITECTURE_AUDIT.md` (current engine, with evidence)
- `SONUS_1_7_FUSION_FEASIBILITY.md` (options, recommended engine, analysis)
- `SONUS_1_7_LYRICS_AND_STUDIO_GAP_AUDIT.md` (lyrics, Studio, Song Moments, settings, navigation)

---

## 1. Recommended architecture

1. **Native two-deck mix engine (Feasibility §4, option C2).**
   - Two Media3 ExoPlayer decks, each with a custom `AudioSink` that feeds one Kotlin `MixerBus`.
   - The bus applies sample-accurate gain automation, per-deck biquad EQ, loudness gain and a
     master limiter, and writes to one `AudioTrack`.
   - Dart reaches it through `NativeMixPlaybackEngine implements PlaybackEngine`, which emits
     **one logical `PlaybackState`**.
   - The coordinator, media session, Android Auto, analytics, lyrics and restoration keep their
     current single-track contract.
2. **Fusion planning in pure Dart.**
   - `FusionPlanner.plan(outgoing, incoming, settings) → TransitionPlan` is deterministic and
     unit-testable. The native engine executes the plan.
3. **On-device analysis.**
   - Native code decodes and decimates the audio. A Dart isolate runs the algorithms: silence,
     BS.1770 loudness, energy, peaks, and later onsets, tempo, beats and phrases.
   - Results are cached per `audio_signature`. No audio leaves the device.
4. **One settings authority.**
   - `PlaybackPreferences` and its store are extended *additively* into the Audio & Playback
     model.
   - The Settings tile and the Full Player shortcut open the same page.
5. **Studio data is non-destructive metadata.**
   - Edits and marks reference the permanent `songs.id`. They are portable in backups, local to
     the device, and not synced in 1.7.
6. **Kill switch.**
   - `JustAudioPlaybackEngine` stays in the build for at least the 1.7 cycle.
   - If the native engine fails to initialise, Sonus falls back to it and Fusion becomes
     unavailable.

## 2. Proven vs experimental

| Tier | Capabilities | Ships when |
|---|---|---|
| **Proven-class** (well-understood techniques) | Native engine parity, gapless, conventional crossfade, silence trimming, loudness normalisation, limiter, Fusion v1 (cut / fade / blend from silence, loudness and energy), continuous-album protection, personalities, Studio trims and fades, Song Moments, lyrics offset, editing, import and export | Passes its tests, device QA and the §9 listening criteria |
| **Experimental** (behind a developer flag until it passes the bar) | Beat and downbeat tracking, `beatMix` at matching tempos, EQ bass-swap, vocal-overlap avoidance, phrase-boundary outro trimming | Shipped only if §9 acceptance is met; otherwise it stays flagged off and Fusion v1 behaviour applies |
| **Deferred** | Time-stretch tempo matching, key-aware mixing, ML stems, rendered export, Moments collections, cloud sync of Studio data, online lyrics (until D5), word-level lyrics, a manual pair editor (until Fusion v1 is accepted) | A later release or an explicit decision |

## 3. Proposed domain and database models

The local schema goes from v54 to **v55** (analysis cache, ticket F1) and **v56** (Studio and
marks, ticket S1). Each migration only adds tables (`CREATE TABLE IF NOT EXISTS`), with no
downgrade and no existing row touched. Each new table is classified in
`backup_table_coverage.dart`, and the physical table count in `backup_physical_schema_test.dart`
is updated from 60.

**v55 `audio_analysis`** (device-local, derived, not backed up, not synced)
```
audio_signature TEXT PK      -- media_file_bindings.audio_signature (content identity)
analysis_version INTEGER     -- algorithm version; stale rows are recomputed
duration_ms, sample_rate, channels
leading_silence_ms, trailing_silence_ms
integrated_lufs REAL, true_peak_dbtp REAL, loudness_range_lu REAL
energy_curve BLOB            -- quantised short-term loudness, e.g. 4 Hz
peaks BLOB                   -- waveform min/max buckets (Studio)
tempo_bpm REAL NULL, tempo_confidence REAL NULL         -- experimental
beat_grid BLOB NULL, downbeat_offsets BLOB NULL         -- experimental
phrase_boundaries BLOB NULL, vocal_likelihood BLOB NULL -- experimental
status TEXT CHECK (complete|partial|failed), failure_reason TEXT NULL
analysed_at TEXT
```
The table is keyed by content rather than `song_id`, so moving or retagging a file reuses the
result, and identical copies share it.

**v56 `audio_edits`** (portable in backups, local, not synced in 1.7; UI name pending decision D2)
```
id TEXT PK ('edit_<uuid>'), song_id TEXT NOT NULL FK songs(id) ON DELETE CASCADE
name TEXT NOT NULL, start_ms INTEGER NOT NULL DEFAULT 0, end_ms INTEGER NULL
fade_in_ms INTEGER NOT NULL DEFAULT 0, fade_out_ms INTEGER NOT NULL DEFAULT 0
fade_in_curve TEXT, fade_out_curve TEXT   -- permanent keys: linear|equalPower|exponential
gain_db REAL NOT NULL DEFAULT 0
source_signature TEXT NULL  -- audio_signature at creation, to flag "the file changed"
is_default INTEGER NOT NULL DEFAULT 0     -- play this edit instead of the original
created_at, updated_at, deleted_at NULL
CHECK (end_ms IS NULL OR end_ms > start_ms)
```

**v56 `song_marks`** (portable, local; UI name pending D2; no `moment` substring anywhere)
```
id TEXT PK ('mark_<uuid>'), song_id TEXT NOT NULL FK songs(id) ON DELETE CASCADE
start_ms INTEGER NOT NULL, end_ms INTEGER NULL  -- NULL = point marker
title TEXT, note TEXT, is_preferred_preview INTEGER NOT NULL DEFAULT 0
sort_order INTEGER, created_at, updated_at, deleted_at NULL
```

**Later, with ticket F8: `fusion_pair_rules`** (manual pair overrides, local)
```
from_song_id, to_song_id, mode (auto|gapless|cut|fade|blend|beatMix), overrides JSON, updated_at
```

**Merges and deletions.** When two duplicates merge, edits and marks are repointed to the kept
song, using the same remap path as listening (`merge_history_remap.dart`). Permanent song
deletion cascades to them.

**Settings model.** Fields added to `PlaybackPreferences` in the same versioned document, using
per-field fallback and permanent keys:
```
fusionEnabled (false), fusionStyle (subtle|balanced|bold = balanced)
crossfadeSeconds (0 = off, 1..12)       -- used when Fusion is off
gapless (true)
trimLeadingSilence (false), trimTrailingSilence (false)
normalization (off|track|album = off)
eqPreset (flat|...), eqBands (custom)   -- only when the engine honours it
fusionExclusions: protectContinuousAlbums (true, not user-disableable in v1)
```

**Playback domain.**
- `PlaybackTransitionCause` gains `fused` (an automatic transition through a plan). Analytics maps
  it to `completed`.
- `PlaybackState` keeps one logical track. An optional `transition` field (kind, progress)
  exists for UI only.

## 4. Proposed listening-accounting rules (decision D3)

The existing rules are unchanged unless listed here: a 30 s threshold, or the short-track rule;
wall-clock audible time; one qualified play per session; forward seeks add nothing. Each rule is
a test that is written before its feature.

| # | Rule | Why |
|---|---|---|
| R1 | **One primary track at a time.** During an overlap, the outgoing track's session stays primary until the **handoff point** (the overlap midpoint). At the handoff the engine emits the index change with cause `fused`. The outgoing session ends `completed` and the incoming one starts. | Overlap time is never counted twice, and the tracker's one-session model (`listening_session_tracker.dart:164-168`) stays valid |
| R2 | **The incoming audio before the handoff is not counted.** The incoming track must reach the threshold on audible primary time alone. | Conservative: a song never qualifies on a faded-in intro |
| R3 | **Skipped silence and trimmed regions add nothing**, because they are never played (wall-clock time already excludes them). | Matches today's seek behaviour |
| R4 | **Edits count for the original song.** A play of an `audio_edit` is attributed to its `song_id`. The threshold uses the **original** song's duration, so a 20 s edit of a 4-minute song can never qualify. A local, nullable `playback_sessions.audio_edit_id` is kept out of the cloud payload until a capability exists. | No split chart entities; trimming can't lower the bar |
| R5 | **Mark and excerpt replays never count.** Segment playback, editor preview, waveform scrubbing and pair-transition preview run in **non-counting mode**: no session, no segments, no qualified play. | Stops the biggest inflation path (looped excerpts) |
| R6 | **Engine-issued seeks are tracked.** All Fusion and engine seeks go through the engine's seek tracking, so they are never read as Repeat One loops (`just_audio_playback_engine.dart:789-835` semantics). | Avoids false `repeated` sessions |
| R7 | **Cancelled transitions.** A skip during an overlap ends the outgoing session (`skipped`, or `completed` if past the handoff) and starts the user's target as today. The incoming deck's pre-handoff time is discarded (R2). | Predictable |
| R8 | **History is immutable.** No historical session or qualified play is rewritten or reinterpreted. New columns are nullable, and null keeps the legacy meaning. | Protects charts, Moments and history |
| R9 | **The near-end label** (`_wasNearTrackEnd`, 2 s) uses the effective end: the trailing-silence start, or the edit's end. Natural ends are then labelled `completed`, not `skipped`. | Continue Listening and completion metrics stay right |

Reported only, out of scope: `AnalyticsSummary.qualifiedListeningDuration` sums each play's
qualification snapshot (about 30 s) rather than real listening time
(`analytics_summary_service.dart:84-86`).

## 5. Dependencies and technical risks

| Risk | Impact | Mitigation |
|---|---|---|
| Media3 version alignment (just_audio pins 1.4.1) | Build conflicts, duplicate classes | F2 pins Media3 1.4.1, the same artefacts. Retiring just_audio is decided only after F3 parity |
| Native engine parity (gapless, focus, noisy, seek, queue, shuffle, repeat, restore, Auto) | Regressions in core playback | F3 runs the entire existing player and analytics regression on a fake of the new engine, then a device parity checklist; the kill switch stays |
| Beat tracking unreliable across genres | Bad-sounding beat mixes | Experimental tier with confidence gates; the downgrade chain never escalates; §9 bar |
| Accounting during overlap | Chart integrity | R1–R9 are tests first; full analytics regression; device QA comparing counts |
| Analysis cost (CPU, heat, battery) | Device experience | Analysis runs just-in-time for the next track only, on a low-priority thread, and can be cancelled; F0 measures it; idle batch analysis needs D6 |
| AudioSink back-pressure or clock bugs | Drift, underruns | F2 PoC measures underruns and timing; fallback to C1 or Oboe is evaluated only if they occur |
| Clipping on overlaps | Distortion | Pre-attenuation from LUFS and true-peak plus a master limiter; §9 metric |
| Naming collisions (Moments, versions) | Guard and grep confusion, user confusion | Internal names `song_marks` and `audio_edits`; UI names are D2 |
| Header and dock change | Layout and test churn | D1 first; changes isolated in ticket N1 |
| Lyrics provider terms and privacy | Legal and trust | D5; local lyrics work proceeds without it |

**New dependencies, needing approval in their own tickets:**
- direct `androidx.media3:media3-exoplayer` (already present transitively);
- nothing else is planned for v1.

A time-stretch library (Signalsmith Stretch, MIT) is deferred to its own decision.

## 6. Phases and tickets

Every ticket is independently testable, has its own targeted tests, and gets a local commit.
The full suite runs only at phase close-out (risk-based regression policy).

### Phase F0 — Measurement foundation (no user-visible change)
- **F0-1 Native decode channel and analysis harness** (first ticket, §13).
- **F0-2 Analysis core v1 in a Dart isolate.** Silence, BS.1770 loudness and true peak, energy
  curve, peaks. Tests use synthetic signals: generated tones, noise, silence gaps and click
  tracks at known BPM, so no copyrighted fixtures are committed.

### Phase F1 — Analysis cache
- **F1-1 Schema v55 `audio_analysis`**, with DAO, backup classification (deviceLocal) and
  migration tests.
- **F1-2 `TrackAnalysisService`.** Just-in-time analysis of the current and next track,
  cancellation, failure records and version invalidation.

### Phase F2 — Two-track mixing proof of concept (debug only)
- **F2-1 `SonusMixEngine` PoC.** Two Media3 decks → `DeckAudioSink` → `MixerBus` → `AudioTrack`.
  It plays two chosen local files with a scripted equal-power crossfade at a chosen point.
  - It is reachable only from a debug screen and is not wired to the queue.
  - Measured: transition start error (sample position logged against the plan), underruns, CPU,
    memory, battery during a 30-minute loop, and audible zipper or clicks.
  - Exit criteria: zero underruns on the phone at the normal buffer size; gain automation
    rendered per sample; deck start alignment of 1 ms or better against the plan in the mixer
    timeline.
- **F2-2 Mixer DSP.** Biquad EQ per deck, loudness gain and a true-peak-aware limiter, each with
  JVM unit tests on generated buffers.

### Phase F3 — Native engine playback parity (no Fusion yet)
- **F3-1 `NativeMixPlaybackEngine`, single-deck.** Queue cursor, gapless via the deck playlist,
  seek, skip, shuffle (`SonusShuffleOrder` semantics), repeat, completion and errors.
- **F3-2 Focus, noisy, interruptions and route changes** owned once; media session and foreground
  release unchanged.
- **F3-3 Restoration and Android Auto parity.**
- **F3-4 Regression transplant.** Run every existing engine, queue, shuffle, stop/resume,
  system-controls and listening-hardening test against a simulated native engine.
- Device parity QA follows. **This is the go/no-go gate for the native engine.**

### Phase F4 — Proven audio settings
- **F4-1 Audio & Playback settings model and page.**
  - Fields added additively; Settings tile renamed.
  - The guard test is revised per control.
  - Full Player menu shortcut "Audio & Playback" pushes the same page.
- **F4-2 Conventional crossfade** (when Fusion is off) and **gapless** toggle, plus the accounting
  rules R1, R2, R6, R7 and the `fused` cause.
- **F4-3 Silence trimming** (leading and trailing), with R3 and R9.
- **F4-4 Loudness normalisation** (track and album) and the limiter.
- **F4-5 EQ presets**, only if mixer EQ passes F2-2 quality checks.

### Phase F5 — Fusion v1 (proven-class)
- **F5-1 `FusionPlanner` v1.** Kinds: gapless, cut, fade, blend. Uses silence, loudness and
  energy; personalities; guards; downgrade chain.
- **F5-2 Continuous-album and intentional-silence protection**, and live-album bounds.
- **F5-3 Mid-transition robustness.** Skip, seek, queue edit, shuffle toggle, pause, focus loss,
  Bluetooth drop, app background, Auto.
- **F5-4 Quality evaluation round 1** (§9). Fusion v1 ships only if it passes.

### Phase F6 — Fusion musical analysis (experimental)
- **F6-1** Onset envelope and tempo estimation, with confidence.
- **F6-2** Beat-grid tracking (dynamic programming) and its evaluation against labelled click and
  synthetic beats.
- **F6-3** Downbeat and phrase heuristics (4/8/16 bars).
- **F6-4** `beatMix` at matching tempo (within ±2%) with phrase-aligned entry.
- **F6-5** EQ bass-swap during blends and beat mixes.
- **F6-6** Vocal-likelihood heuristic and its overlap guard.
- **F6-7** Quality evaluation round 2. Each experimental feature is enabled only if it passes.

### Track S — Sound Studio and marks (after F1 for waveform; playback depends on F3)
- **S1** Schema v56 `audio_edits` and `song_marks`, DAOs, merge remap, backup portable
  classification and restore tests.
- **N1** Navigation, after D1: the Audio Lab header disc (Search → Audio Lab → Imports → Settings),
  an empty workspace page, and updated header and dock tests and accessibility checks.
- **S2** Waveform view from the cached peaks: zoom, playhead and an accessible numeric
  alternative.
- **S3** Marks: create, name, annotate and list per song; replay in non-counting mode (R5);
  preferred preview.
- **S4** Edits: trim and fades with live preview through the mix engine (non-counting), saving
  multiple edits per song, a default edit, and accounting rule R4.
- **S5** (deferred) Rendered export: MediaCodec AAC plus MediaMuxer to a SAF document.

### Track L — Lyrics (independent; can interleave)
- **L1** Apply the stored `offset_ms` on read, plus tests. This is a defect-class gap.
- **L2** Offset control in the Lyrics page (±50 or 100 ms steps, reset) through `setUserOffset`.
- **L3** Per-song import of .lrc or .txt, and a manual plain or synced editor, through
  `saveUserEdit`.
- **L4** Tap-along synchronisation tool in Audio Lab, with per-line retiming saved as a user edit.
- **L5** Export to .lrc or .txt through the create-document channel.
- **L6** Embedded FLAC, Vorbis and MP4 lyrics reading.
- **L7** (gated by D5) Authorised online discovery: consent switch off by default, licence tiers
  enforced.

### Track F8 — Manual pair transition editor (after F5 acceptance; optional for 1.7)

## 7. Integration sequencing

```
F0 ─▶ F1 ─▶ F2 ─▶ F3 (go/no-go) ─▶ F4 ─▶ F5 (ship gate) ─▶ F6 (flagged) ─▶ F8
          └─▶ S1 ─▶ N1 ─▶ S2 ─▶ S3 ─▶ S4 (needs F3)
L1 ─▶ L2 ─▶ L3 ─▶ L4 (needs N1 for workspace) ─▶ L5 ─▶ L6      L7 (needs D5)
```

**Fusion quality comes first.** If time runs short, cut F6, S4, S5, L4–L7 and F8, in that order,
before compromising F3 parity or F5 quality.

## 8. Regression and device validation

- **Per ticket:** targeted tests only (the risk-based policy).
- **Phase close-outs** for F3, F5 and the release candidate: the full suite at `-j 2`.
- **New automated suites:**
  - accounting rules R1–R9 (tracker and controller with a simulated mix engine);
  - planner property tests: determinism, never escalating on failed guards, continuous albums
    always gapless;
  - mixer JVM tests: gain curve shape, limiter ceiling, EQ response, resampler quality;
  - migration v55 and v56, backup round-trip, merge remap;
  - settings and navigation widget tests at 2× text and 320 dp.
- **Device parity checklist** (F3; repeated at F5 and RC, only inside authorised QA sessions):
  - gapless live and classical albums;
  - skip, seek and queue edits during playback and during a transition;
  - shuffle and repeat all/one;
  - Bluetooth connect and disconnect, wired unplug (noisy), phone call and notification ducking;
  - lock screen and notification controls; Android Auto (DHU);
  - background for 30 minutes;
  - restore after app kill;
  - an unreadable or missing file in the queue; SAF and file-path sources; mixed sample rates
    (44.1 and 48 kHz) and codecs (MP3 VBR, AAC, FLAC, Opus);
  - a 2-hour soak with battery, thermal and memory recorded;
  - resource leak check after 100 cancelled transitions.

## 9. Fusion quality-validation strategy

Proving that two tracks overlap is not enough. Validation has three layers.

**Layer 1 — Objective, automated** (synthetic signals in CI; real pairs offline on the owner's
machine or device, never committed)

| Metric | Acceptance |
|---|---|
| True peak in the transition window | ≤ −1.0 dBTP after the limiter; limiter gain reduction ≤ 3 dB for ≥ 95% of pairs |
| Loudness continuity (short-term LUFS, 3 s) | No dip or bump > 4 LU across the window, unless the plan is `cut` or `gapless` |
| Unintended silence | No gap > 300 ms where the plan is not `gapless`, `cut` or protected silence |
| Beat alignment (beatMix only) | Median onset offset ≤ 10 ms, p95 ≤ 20 ms across the overlap (onset cross-correlation of the rendered mix) |
| Tempo guard | No `beatMix` with a tempo ratio outside ±2% |
| Vocal overlap | Overlap seconds with vocal likelihood > 0.6 on both decks ≤ 1.5 s (Balanced) |
| Continuous albums and intentional silence | 100% are rendered `gapless` (or natural pause): zero fades or overlaps |
| Determinism | The same analysis and settings always give the same plan |
| Robustness | 0 crashes, leaks or stuck states across the scripted interruption matrix (skip, seek, queue edit or focus loss at 10%, 50% and 90% of the window) |
| Fallback | Missing or failed analysis gives the conventional crossfade or gapless, 100% of the time |

**Layer 2 — Structured listening evaluation** (owner as the panel)
- **Corpus:** 60 or more pairs from the owner's library, 5 or more per category. Categories:
  - similar tempo, incompatible tempo;
  - quiet into loud, loud into quiet;
  - vocal into vocal, instrumental sections;
  - abrupt endings, long intros and outros;
  - live recordings, continuous albums, intentional silence;
  - genre and energy changes.
- **Protocol:**
  - blind and randomised: Fusion vs conventional crossfade vs gapless;
  - each rated 1 to 5 ("broken", "awkward", "acceptable", "smooth", "sounds intentional");
  - "would you skip because of this transition?" yes or no;
  - rendered on device (no cloud), with the ratings sheet kept in `_internal/`.
- **Acceptance for Fusion v1:**
  - median rating ≥ 4;
  - ≥ 80% of pairs ≥ 4;
  - **zero** pairs rated 1;
  - Fusion beats crossfade in ≥ 70% of paired comparisons;
  - the protected categories (continuous albums, intentional silence) all rated ≥ 4.
- **Acceptance for each experimental feature:** it must raise the median of the category it
  targets and create no new rating-1 cases. Otherwise it stays flagged off.

**Layer 3 — Real-use trial.** One week of daily listening with Fusion Balanced, with a "flag this
transition" debug action that logs the plan and analysis (device-local). Every flagged transition
is triaged before release.

**What automation cannot verify:** whether a transition "sounds intentional", genre-specific
taste, perceived phrase fit, and lyrical or emotional clashes. These remain listening judgements,
and are why Layer 2 is a ship gate.

## 10. Non-goals and deferred capabilities (1.7)

- No uploading of audio, fingerprints or analysis to any external service.
- No modification of source audio files or tags.
- No time-stretch or pitch-shift tempo matching; no key-aware mixing; no ML stem or vocal
  separation.
- No cloud sync of edits, marks or analysis; no Supabase migration in 1.7.
- No online lyrics provider until D5; no word-level karaoke.
- Audio Lab is not added to the bottom dock, and no Audio Lab UI appears in Android Auto.
- No rendered export unless S5 is pulled in explicitly.
- No changes to existing qualification thresholds, historical events, Moments or chart rules
  beyond R1–R9.
- iOS is out of scope; the native engine is Android-only.

## 11. Expected acceptance criteria for 1.7

1. **Native engine.** The parity checklist passes with no regression in gapless, focus, media
   session, Android Auto, restore or accounting. The kill switch works.
2. **Fusion v1.** It meets §9 Layer 1 and Layer 2, with Subtle, Balanced and Bold audibly
   distinct. Enabling Fusion needs no other configuration.
3. **Settings.** Every automatic preference lives only in Settings → Audio & Playback. The Full
   Player shortcut opens the same page, and playback continues uninterrupted on return.
4. **Accounting.** R1–R9 are covered by tests. A device QA session shows no duplicate or
   phantom qualified plays across 50 Fusion transitions, 20 skips mid-transition and 20 mark
   replays.
5. **Studio.** Edits and marks round-trip through backup and restore, survive duplicate merges,
   never alter files, and never create qualified plays from previews.
6. **Lyrics.** The offset is applied and adjustable; per-song import, editing and export work;
   provenance precedence is respected.
7. **Navigation.** The header order is Search → Audio Lab → Imports → Settings (per D1). All
   controls are at least 48 dp and pass the 2× text and high-contrast tests.
8. **Quality gates.** `flutter analyze` is clean; the full suite passes at the RC; device QA
   evidence is archived.

## 12. Owner decisions required before or during implementation

| # | Decision | Needed before |
|---|---|---|
| D1 | Settings in the header: does it leave the bottom dock (6 destinations), or appear in both? | N1 |
| D2 | User-facing names for "Song Moments" (clash with chart Moments) and "versions" (clash with `songs.version_label`) | S3 / S4 UI |
| D3 | Approve accounting rules R1–R9 | F4-2 |
| D4 | Approve the native engine (C2) and a direct Media3 dependency | F2 |
| D5 | Online lyrics: allowed at all? Which provider? Terms and consent wording | L7 |
| D6 | Background batch analysis while charging and idle (WorkManager) | After F1 |
| D7 | Time-stretch dependency (later release) | F6+ |
| D8 | Fate of `lyrics-restore-wip` (68b2698) and the lyrics cloud upload gate (outside 1.7 scope) | Any time |

## 13. Recommended first implementation ticket

**F0-1 — Native decode channel and analysis measurement harness.**
- **Scope:**
  - A Kotlin `AudioDecodeChannel` (MediaExtractor and MediaCodec, on a background thread). It
    takes a file path or `content://` URI and streams decimated mono PCM (a fixed 11,025 or
    22,050 Hz, float32 chunks) to Dart through an EventChannel. It supports cancellation and
    reports codec, sample rate, channels and duration.
  - A debug-only screen that decodes a chosen library song and reports decode time, realtime
    factor and peak memory.
- **Not in scope:** schema changes, playback changes or user-visible UI.
- **Why first:**
  - Every Fusion analysis, the Studio waveform, and the go/no-go cost estimates depend on it.
  - It touches no playback, accounting or persistence code.
  - It turns the feasibility estimates (§5 of the feasibility report) into measurements.
- **Tests:**
  - Dart contract tests with a fake channel: chunk ordering, cancellation, error mapping.
  - A Kotlin unit test of the decimation filter on generated buffers.
  - A device measurement on 10 representative files (MP3 CBR and VBR, AAC, FLAC, Opus, 44.1
    and 48 kHz), run in an authorised device session.
- **Acceptance:**
  - Decodes all of those formats from File and SAF sources.
  - Realtime factor ≥ 15× on the phone.
  - Cancels within 100 ms.
  - Never throws into Dart for an unreadable file (structured error).

---

## Baseline at audit time (commit 0190dd9)

- `flutter pub get`: OK.
- `flutter analyze`: **No issues found.**
- Targeted tests: **1,353 passed, 0 failed, 0 skipped** (`-j 2`). They cover:
  - `test/features/player`;
  - `test/features/analytics`;
  - `test/core/lyrics`;
  - `test/core/database/lyrics_provenance_migration_test.dart`;
  - the lyrics import tests under `test/features/import`.
- The full suite was not run, per the risk-based regression policy (no code changed). The last
  recorded full run before this branch was 10,531 passed, 46 skipped, 0 failed at 53492e2.
